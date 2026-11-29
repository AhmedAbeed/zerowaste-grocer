"""
app/services/messaging_service.py
Business logic, strict RBAC/branch isolation helpers, idempotent seeders,
and optional WebSocket ConnectionManager for ZeroWaste Grocer messaging.
"""
from datetime import datetime, timedelta
from typing import Dict, Any, List, Optional, Tuple
from fastapi import HTTPException, WebSocket, status
from sqlalchemy.orm import Session

from app.core.security import (
    get_user_assigned_stores,
    normalize_role,
    verify_branch_access,
)
from app.models.models import ChatMessage, ChatParticipant, ChatThread, Store, User
from app.schemas.api_schemas import (
    ChatContactResponse,
    ChatMessageResponse,
    ChatParticipantSummary,
    ChatThreadResponse,
)

MANAGERS_GROUP_KEY = "managers_group"


class ThreadConnectionManager:
    """In-memory WebSocket connection registry per thread (single-worker support)."""

    def __init__(self) -> None:
        self._connections: Dict[int, List[WebSocket]] = {}

    async def connect(self, thread_id: int, websocket: WebSocket) -> None:
        await websocket.accept()
        self._connections.setdefault(thread_id, []).append(websocket)

    def disconnect(self, thread_id: int, websocket: WebSocket) -> None:
        conns = self._connections.get(thread_id)
        if not conns:
            return
        if websocket in conns:
            conns.remove(websocket)
        if not conns:
            self._connections.pop(thread_id, None)

    async def broadcast(self, thread_id: int, payload: Dict[str, Any]) -> None:
        conns = list(self._connections.get(thread_id, []))
        if not conns:
            return
        stale: List[WebSocket] = []
        for ws in conns:
            try:
                await ws.send_json(payload)
            except Exception:
                stale.append(ws)
        for ws in stale:
            self.disconnect(thread_id, ws)


ws_connection_manager = ThreadConnectionManager()


def resolve_user_from_claims(db: Session, current_user: Dict[str, Any]) -> User:
    """
    Resolves the authenticated JWT claims to a persisted DB User and enforces
    non-admin branch assignment rules.
    """
    raw_role = current_user.get("role_id") or current_user.get("role", "")
    canonical_role = normalize_role(str(raw_role))
    assigned = get_user_assigned_stores(current_user)

    user: Optional[User] = None
    raw_id = current_user.get("id") or current_user.get("sub")
    if raw_id is not None and str(raw_id).isdigit():
        user = db.query(User).filter(User.id == int(str(raw_id))).first()

    if user is None:
        lookup_email = str(current_user.get("email") or current_user.get("sub") or "").strip()
        if lookup_email:
            user = (
                db.query(User)
                .filter((User.email == lookup_email) | (User.username == lookup_email))
                .first()
            )

    if canonical_role != "admin" and not assigned and (user is None or user.store_id is None):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="User has no branch assignment.",
        )

    if user is None or not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authenticated user record not found.",
        )

    return user


def can_pair_chat(actor: User, target: User) -> Tuple[bool, Optional[int], str]:
    """
    Enforces allowed 1-to-1 communication topology:
    - Store Manager <-> Enterprise Admin (scoped to manager's branch)
    - Store Manager <-> Clerk / Auditor within the exact same store_id
    """
    if actor.id == target.id:
        return False, None, "Cannot create a direct conversation with yourself."

    actor_role = normalize_role(actor.role)
    target_role = normalize_role(target.role)

    if {actor_role, target_role} == {"admin", "manager"}:
        manager = actor if actor_role == "manager" else target
        if manager.store_id is None:
            return False, None, "Manager does not have an assigned branch."
        return True, manager.store_id, ""

    if "manager" in {actor_role, target_role} and (
        {"clerk", "auditor"} & {actor_role, target_role}
    ):
        if actor.store_id is None or target.store_id is None:
            return False, None, "User has no branch assignment."
        if actor.store_id != target.store_id:
            return (
                False,
                None,
                f"Access denied: cross-branch direct messaging between branch {actor.store_id} and branch {target.store_id} is forbidden.",
            )
        return True, actor.store_id, ""

    return (
        False,
        None,
        "Access denied: clerks and auditors may only message their branch Store Manager.",
    )


def _ensure_managers_group(db: Session) -> ChatThread:
    """Ensures the shared Managers Group thread exists and includes all admins and managers."""
    group = db.query(ChatThread).filter(ChatThread.group_key == MANAGERS_GROUP_KEY).first()
    now = datetime.utcnow()
    if group is None:
        admin_user = db.query(User).filter(User.role == "admin").order_by(User.id.asc()).first()
        group = ChatThread(
            thread_type="GROUP",
            group_key=MANAGERS_GROUP_KEY,
            title="Managers Group",
            store_id=None,
            created_by_user_id=admin_user.id if admin_user else None,
            created_at=now - timedelta(days=1),
            updated_at=now,
        )
        db.add(group)
        db.flush()

    eligible_users = (
        db.query(User)
        .filter(User.is_active.is_(True), User.role.in_(["admin", "manager"]))
        .all()
    )
    existing_ids = {
        p.user_id
        for p in db.query(ChatParticipant).filter(ChatParticipant.thread_id == group.id).all()
    }
    for u in eligible_users:
        if u.id not in existing_ids:
            db.add(ChatParticipant(thread_id=group.id, user_id=u.id, last_read_at=None))
    db.flush()
    return group


def _get_or_create_direct_thread_internal(
    db: Session,
    user_a: User,
    user_b: User,
    store_id: Optional[int],
) -> ChatThread:
    a_threads = {
        p.thread_id
        for p in db.query(ChatParticipant).filter(ChatParticipant.user_id == user_a.id).all()
    }
    b_threads = {
        p.thread_id
        for p in db.query(ChatParticipant).filter(ChatParticipant.user_id == user_b.id).all()
    }
    shared_ids = a_threads & b_threads
    if shared_ids:
        existing = (
            db.query(ChatThread)
            .filter(ChatThread.id.in_(shared_ids), ChatThread.thread_type == "DIRECT")
            .first()
        )
        if existing is not None:
            return existing

    now = datetime.utcnow()
    thread = ChatThread(
        thread_type="DIRECT",
        group_key=None,
        title=f"{user_a.full_name} & {user_b.full_name}",
        store_id=store_id,
        created_by_user_id=user_a.id,
        created_at=now,
        updated_at=now,
    )
    db.add(thread)
    db.flush()
    db.add(ChatParticipant(thread_id=thread.id, user_id=user_a.id, last_read_at=None))
    db.add(ChatParticipant(thread_id=thread.id, user_id=user_b.id, last_read_at=None))
    db.flush()
    return thread


def ensure_default_threads_and_seed(db: Session) -> ChatThread:
    """
    Idempotently initializes Managers Group circulars and starter 1-to-1 operational threads.
    """
    group = _ensure_managers_group(db)

    existing_group_msgs = (
        db.query(ChatMessage).filter(ChatMessage.thread_id == group.id).count()
    )
    if existing_group_msgs == 0:
        now = datetime.utcnow()
        admin = (
            db.query(User).filter(User.role == "admin").order_by(User.id.asc()).first()
        )
        mgr1 = (
            db.query(User)
            .filter(User.email == "manager1@zerowaste.com")
            .first()
            or db.query(User)
            .filter(User.role == "manager", User.store_id == 1)
            .first()
        )

        if admin:
            m1 = ChatMessage(
                thread_id=group.id,
                sender_user_id=admin.id,
                body="Circular: Expect +20% produce & dairy traffic this weekend. Review markdown candidates twice daily.",
                is_circular=True,
                created_at=now - timedelta(hours=5),
            )
            m2 = ChatMessage(
                thread_id=group.id,
                sender_user_id=admin.id,
                body="Circular: Cold-chain expiry audits must be logged before 6 PM across Branches #1, #2, and #3.",
                is_circular=True,
                created_at=now - timedelta(hours=2),
            )
            db.add_all([m1, m2])
            if mgr1:
                m3 = ChatMessage(
                    thread_id=group.id,
                    sender_user_id=mgr1.id,
                    body="Metro Downtown acknowledged — our morning produce markdown batch is already live.",
                    is_circular=False,
                    created_at=now - timedelta(hours=1, minutes=30),
                )
                db.add(m3)
            group.updated_at = now - timedelta(hours=1, minutes=30)

            # Seed sample Direct threads for Branch #1..#3 so Inbox has immediate demo activity
            if mgr1:
                dm_admin_mgr = _get_or_create_direct_thread_internal(
                    db, admin, mgr1, mgr1.store_id
                )
                db.add(
                    ChatMessage(
                        thread_id=dm_admin_mgr.id,
                        sender_user_id=admin.id,
                        body="Branch #1 check-in: how is dairy spoilage trending after yesterday's discount run?",
                        is_circular=False,
                        created_at=now - timedelta(minutes=45),
                    )
                )
                dm_admin_mgr.updated_at = now - timedelta(minutes=45)

        for store_id in (1, 2, 3):
            mgr = (
                db.query(User)
                .filter(User.email == f"manager{store_id}@zerowaste.com")
                .first()
                or db.query(User)
                .filter(User.role == "manager", User.store_id == store_id)
                .first()
            )
            clk = (
                db.query(User)
                .filter(User.email == f"clerk{store_id}@zerowaste.com")
                .first()
                or db.query(User)
                .filter(User.role == "clerk", User.store_id == store_id)
                .first()
            )
            aud = (
                db.query(User)
                .filter(User.email == f"auditor{store_id}@zerowaste.com")
                .first()
                or db.query(User)
                .filter(User.role == "auditor", User.store_id == store_id)
                .first()
            )
            if mgr and clk:
                dm_clk = _get_or_create_direct_thread_internal(db, mgr, clk, store_id)
                if db.query(ChatMessage).filter(ChatMessage.thread_id == dm_clk.id).count() == 0:
                    db.add(
                        ChatMessage(
                            thread_id=dm_clk.id,
                            sender_user_id=mgr.id,
                            body="Please verify incoming dairy batch expiry tags on Dock A and log them in Catalog.",
                            is_circular=False,
                            created_at=now - timedelta(minutes=30),
                        )
                    )
                    dm_clk.updated_at = now - timedelta(minutes=30)
            if mgr and aud:
                dm_aud = _get_or_create_direct_thread_internal(db, mgr, aud, store_id)
                if db.query(ChatMessage).filter(ChatMessage.thread_id == dm_aud.id).count() == 0:
                    db.add(
                        ChatMessage(
                            thread_id=dm_aud.id,
                            sender_user_id=mgr.id,
                            body="Let me know once today's produce & bakery closing audit numbers are posted.",
                            is_circular=False,
                            created_at=now - timedelta(minutes=20),
                        )
                    )
                    dm_aud.updated_at = now - timedelta(minutes=20)

    db.commit()
    return group


def verify_thread_access(
    db: Session,
    current_user: Dict[str, Any],
    actor: User,
    thread_id: int,
) -> Tuple[ChatThread, ChatParticipant]:
    """Verifies actor membership, role eligibility, and branch isolation for [thread_id]."""
    thread = db.query(ChatThread).filter(ChatThread.id == thread_id).first()
    if thread is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Thread {thread_id} not found.",
        )

    actor_role = normalize_role(actor.role)

    if thread.group_key == MANAGERS_GROUP_KEY or thread.thread_type == "GROUP":
        if actor_role not in {"admin", "manager"}:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Access denied: only Store Managers and Enterprise Admin can access Managers Group.",
            )
        participant = (
            db.query(ChatParticipant)
            .filter(ChatParticipant.thread_id == thread.id, ChatParticipant.user_id == actor.id)
            .first()
        )
        if participant is None:
            participant = ChatParticipant(thread_id=thread.id, user_id=actor.id, last_read_at=None)
            db.add(participant)
            db.commit()
            db.refresh(participant)
        return thread, participant

    # Direct 1-to-1 thread: must be a registered participant and respect branch isolation
    participant = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id, ChatParticipant.user_id == actor.id)
        .first()
    )
    if participant is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Access denied: you are not a participant of this conversation.",
        )

    if actor_role != "admin" and thread.store_id is not None:
        verify_branch_access(current_user, thread.store_id)

    return thread, participant


def serialize_thread(
    db: Session,
    thread: ChatThread,
    actor: User,
    participant: ChatParticipant,
) -> ChatThreadResponse:
    participants = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id)
        .all()
    )
    participant_summaries: List[ChatParticipantSummary] = []
    other_users: List[User] = []
    for part in participants:
        u = db.query(User).filter(User.id == part.user_id).first()
        if not u:
            continue
        participant_summaries.append(
            ChatParticipantSummary(
                user_id=str(u.id),
                name=u.full_name,
                role=normalize_role(u.role),
                store_id=u.store_id,
            )
        )
        if u.id != actor.id:
            other_users.append(u)

    store_name: Optional[str] = None
    if thread.store_id is not None:
        store = db.query(Store).filter(Store.id == thread.store_id).first()
        if store:
            store_name = store.name

    last_msg = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.desc(), ChatMessage.id.desc())
        .first()
    )
    last_sender_name: Optional[str] = None
    if last_msg and last_msg.sender_user_id:
        sender = db.query(User).filter(User.id == last_msg.sender_user_id).first()
        if sender:
            last_sender_name = sender.full_name

    unread_query = db.query(ChatMessage).filter(
        ChatMessage.thread_id == thread.id,
        (ChatMessage.sender_user_id.is_(None)) | (ChatMessage.sender_user_id != actor.id),
    )
    if participant.last_read_at is not None:
        unread_query = unread_query.filter(ChatMessage.created_at > participant.last_read_at)
    unread_count = unread_query.count()

    if thread.thread_type == "GROUP":
        title = thread.title
        subtitle = "Enterprise Admin & All Branch Managers"
    else:
        other = other_users[0] if other_users else actor
        title = other.full_name
        role_label = normalize_role(other.role).capitalize()
        subtitle = f"{role_label} • {store_name}" if store_name else role_label

    return ChatThreadResponse(
        id=thread.id,
        thread_type=thread.thread_type,
        group_key=thread.group_key,
        title=title,
        subtitle=subtitle,
        store_id=thread.store_id,
        store_name=store_name,
        unread_count=unread_count,
        last_message=last_msg.body if last_msg else None,
        last_message_sender=last_sender_name,
        last_message_at=last_msg.created_at.isoformat() if last_msg else thread.updated_at.isoformat(),
        last_message_is_circular=last_msg.is_circular if last_msg else False,
        participants=participant_summaries,
    )


def serialize_message(db: Session, msg: ChatMessage, actor: User) -> ChatMessageResponse:
    sender = (
        db.query(User).filter(User.id == msg.sender_user_id).first()
        if msg.sender_user_id
        else None
    )
    sender_name = sender.full_name if sender else "System"
    sender_role = normalize_role(sender.role) if sender else "admin"
    return ChatMessageResponse(
        id=msg.id,
        thread_id=msg.thread_id,
        sender_id=str(msg.sender_user_id or ""),
        sender_name=sender_name,
        sender_role=sender_role,
        body=msg.body,
        is_circular=msg.is_circular,
        created_at=msg.created_at.isoformat(),
        is_mine=(msg.sender_user_id == actor.id),
    )


def list_allowed_contacts(
    db: Session,
    current_user: Dict[str, Any],
    actor: User,
    store_id: Optional[int] = None,
) -> List[ChatContactResponse]:
    actor_role = normalize_role(actor.role)
    if actor_role != "admin":
        verify_branch_access(current_user, store_id)

    stores_by_id = {s.id: s.name for s in db.query(Store).all()}
    candidates = (
        db.query(User)
        .filter(User.is_active.is_(True), User.id != actor.id)
        .order_by(User.store_id.asc(), User.role.asc(), User.id.asc())
        .all()
    )
    contacts: List[ChatContactResponse] = []
    for candidate in candidates:
        allowed, thread_store_id, _ = can_pair_chat(actor, candidate)
        if not allowed:
            continue
        if store_id is not None and thread_store_id != store_id:
            continue
        contacts.append(
            ChatContactResponse(
                user_id=str(candidate.id),
                name=candidate.full_name,
                role=normalize_role(candidate.role),
                store_id=candidate.store_id,
                store_name=stores_by_id.get(candidate.store_id) if candidate.store_id else "Enterprise HQ",
                email=candidate.email,
            )
        )
    return contacts
