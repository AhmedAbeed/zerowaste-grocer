"""
app/api/v1/endpoints/messages.py
Two-way internal messaging REST + optional WebSocket endpoints enforcing
strict role-pair permissions and branch isolation.
"""
from datetime import datetime
from typing import List, Optional
from fastapi import (
    APIRouter,
    Depends,
    HTTPException,
    Query,
    WebSocket,
    WebSocketDisconnect,
    status,
)
from sqlalchemy.orm import Session

from app.core.security import (
    get_current_user,
    normalize_role,
    verify_branch_access,
    verify_token,
)
from app.db.session import SessionLocal, get_db
from app.models.models import ChatMessage, ChatParticipant, ChatThread, User
from app.schemas.api_schemas import (
    ChatContactResponse,
    ChatMessageResponse,
    ChatThreadResponse,
    CreateDirectThreadRequest,
    MarkThreadReadResponse,
    SendMessageRequest,
)
from app.services.messaging_service import (
    MANAGERS_GROUP_KEY,
    _get_or_create_direct_thread_internal,
    can_pair_chat,
    ensure_default_threads_and_seed,
    list_allowed_contacts,
    resolve_user_from_claims,
    serialize_message,
    serialize_thread,
    verify_thread_access,
    ws_connection_manager,
)

router = APIRouter(prefix="/messages", tags=["messages"])


@router.get(
    "/threads",
    response_model=List[ChatThreadResponse],
    status_code=status.HTTP_200_OK,
    summary="List chat threads accessible by the authenticated user",
)
def list_threads(
    store_id: Optional[int] = None,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    actor_role = normalize_role(actor.role)
    if actor_role != "admin":
        verify_branch_access(current_user, store_id)

    ensure_default_threads_and_seed(db)

    memberships = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.user_id == actor.id)
        .all()
    )
    participant_by_thread = {m.thread_id: m for m in memberships}
    if not participant_by_thread:
        return []

    threads = (
        db.query(ChatThread)
        .filter(ChatThread.id.in_(participant_by_thread.keys()))
        .order_by(ChatThread.updated_at.desc(), ChatThread.id.asc())
        .all()
    )

    results: List[ChatThreadResponse] = []
    for thread in threads:
        if thread.thread_type == "GROUP" or thread.group_key == MANAGERS_GROUP_KEY:
            if actor_role not in {"admin", "manager"}:
                continue
        elif thread.thread_type == "DIRECT":
            if actor_role == "admin" and store_id is not None and thread.store_id != store_id:
                continue
            if actor_role != "admin" and thread.store_id is not None:
                if store_id is not None and thread.store_id != store_id:
                    continue
        results.append(serialize_thread(db, thread, actor, participant_by_thread[thread.id]))

    # Keep Managers Group pinned cleanly at the top when present, sorted by recent activity otherwise
    results.sort(key=lambda t: t.last_message_at or "", reverse=True)
    results.sort(key=lambda t: 0 if t.group_key == MANAGERS_GROUP_KEY else 1)
    return results


@router.get(
    "/contacts",
    response_model=List[ChatContactResponse],
    status_code=status.HTTP_200_OK,
    summary="List authorized 1-to-1 messaging contacts for the authenticated user",
)
def get_contacts(
    store_id: Optional[int] = None,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    return list_allowed_contacts(db, current_user, actor, store_id=store_id)


@router.post(
    "/threads",
    response_model=ChatThreadResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Open or create an authorized 1-to-1 direct conversation",
)
def create_or_get_direct_thread(
    request: CreateDirectThreadRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)

    raw_target = str(request.recipient_user_id).strip()
    target: Optional[User] = None
    if raw_target.isdigit():
        target = db.query(User).filter(User.id == int(raw_target)).first()
    if target is None:
        target = (
            db.query(User)
            .filter((User.email == raw_target) | (User.username == raw_target))
            .first()
        )
    if target is None or not target.is_active:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Recipient user '{request.recipient_user_id}' not found.",
        )

    allowed, store_id, err_detail = can_pair_chat(actor, target)
    if not allowed:
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail=err_detail)

    if normalize_role(actor.role) != "admin" and store_id is not None:
        verify_branch_access(current_user, store_id)

    thread = _get_or_create_direct_thread_internal(db, actor, target, store_id)
    db.commit()
    db.refresh(thread)
    participant = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == thread.id, ChatParticipant.user_id == actor.id)
        .first()
    )
    return serialize_thread(db, thread, actor, participant)


@router.get(
    "/{thread_id}",
    response_model=List[ChatMessageResponse],
    status_code=status.HTTP_200_OK,
    summary="Fetch chronological messages for an authorized chat thread",
)
def get_thread_messages(
    thread_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    messages = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.asc(), ChatMessage.id.asc())
        .all()
    )

    if messages:
        participant.last_read_at = max(datetime.utcnow(), messages[-1].created_at)
    else:
        participant.last_read_at = datetime.utcnow()
    db.commit()

    return [serialize_message(db, m, actor) for m in messages]


@router.post(
    "/{thread_id}/send",
    response_model=ChatMessageResponse,
    status_code=status.HTTP_201_CREATED,
    summary="Send a message (or admin circular in Managers Group) to a chat thread",
)
async def send_thread_message(
    thread_id: int,
    request: SendMessageRequest,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    body_clean = request.body.strip()
    if not body_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Message body cannot be empty.",
        )

    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    actor_role = normalize_role(actor.role)
    if request.is_circular and (
        actor_role != "admin" or thread.group_key != MANAGERS_GROUP_KEY
    ):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only Enterprise Admin can post circulars in the Managers Group.",
        )

    now = datetime.utcnow()
    msg = ChatMessage(
        thread_id=thread.id,
        sender_user_id=actor.id,
        body=body_clean,
        is_circular=request.is_circular,
        created_at=now,
    )
    db.add(msg)
    thread.updated_at = now
    participant.last_read_at = now
    db.commit()
    db.refresh(msg)

    serialized = serialize_message(db, msg, actor)
    ws_payload = serialized.model_dump()
    ws_payload["is_mine"] = False  # Recipients evaluate sender_id vs their own user_id
    await ws_connection_manager.broadcast(thread.id, ws_payload)

    return serialized


@router.post(
    "/{thread_id}/read",
    response_model=MarkThreadReadResponse,
    status_code=status.HTTP_200_OK,
    summary="Mark all messages in a thread as read for the current user",
)
def mark_thread_read(
    thread_id: int,
    db: Session = Depends(get_db),
    current_user: dict = Depends(get_current_user),
):
    actor = resolve_user_from_claims(db, current_user)
    ensure_default_threads_and_seed(db)
    thread, participant = verify_thread_access(db, current_user, actor, thread_id)

    latest = (
        db.query(ChatMessage)
        .filter(ChatMessage.thread_id == thread.id)
        .order_by(ChatMessage.created_at.desc(), ChatMessage.id.desc())
        .first()
    )
    now = datetime.utcnow()
    participant.last_read_at = max(now, latest.created_at) if latest else now
    db.commit()

    return MarkThreadReadResponse(status="ok", thread_id=thread.id, unread_count=0)


@router.websocket("/ws/{thread_id}")
async def thread_websocket(
    websocket: WebSocket,
    thread_id: int,
    token: Optional[str] = Query(default=None),
):
    """
    Optional JWT-authenticated WebSocket listener for real-time thread updates.
    REST polling remains the primary mobile/web transport.
    """
    auth_token = token
    if not auth_token:
        auth_header = websocket.headers.get("authorization", "")
        if auth_header.lower().startswith("bearer "):
            auth_token = auth_header[7:].strip()

    if not auth_token:
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return

    db = SessionLocal()
    try:
        claims = verify_token(auth_token)
        actor = resolve_user_from_claims(db, claims)
        verify_thread_access(db, claims, actor, thread_id)
    except HTTPException:
        db.close()
        await websocket.close(code=status.WS_1008_POLICY_VIOLATION)
        return
    finally:
        db.close()

    await ws_connection_manager.connect(thread_id, websocket)
    try:
        while True:
            await websocket.receive_text()
    except WebSocketDisconnect:
        ws_connection_manager.disconnect(thread_id, websocket)
