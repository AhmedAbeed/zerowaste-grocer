"""
app/services/admin_service.py
Business logic for Branch Creation auto-seeding, Staff role/branch management,
Global Master Catalog curation, and branch-specific catalog assignment.
"""
from datetime import date, timedelta
import re
from typing import List, Optional
from fastapi import HTTPException, status
from sqlalchemy import func
from sqlalchemy.orm import Session

from app.core.security import get_password_hash, normalize_role
from app.models.models import (
    Category,
    ChatParticipant,
    ChatThread,
    DismissedRecommendation,
    InventorySnapshot,
    MasterProduct,
    ModelFeedback,
    OrderItem,
    Product,
    ProductBatch,
    Store,
    User,
    WasteLog,
)
from app.schemas.api_schemas import (
    BranchCatalogItemResponse,
    BranchCatalogOverviewResponse,
    BranchDetailResponse,
    BranchManagerInfo,
    CreateMasterProductRequest,
    GeneratedCredentialResponse,
    MasterProductResponse,
    StaffUserResponse,
)
from app.services.messaging_service import MANAGERS_GROUP_KEY, _ensure_managers_group

DEFAULT_SEEDED_PASSWORD = "password123"


def _resolve_category(db: Session, category_name: str) -> Category:
    cleaned = category_name.strip().lower()
    cats = db.query(Category).all()
    for c in cats:
        if c.name.strip().lower() == cleaned:
            return c
    raise HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail=f"Unknown category '{category_name}'. Allowed: Produce, Dairy, Bakery, Butchery.",
    )


def _canonical_sku(sku: str) -> str:
    return re.sub(r"-S\d+$", "", sku.strip().upper())


def ensure_master_catalog_seeded(db: Session) -> List[MasterProduct]:
    """
    Idempotently seeds master_products from the existing unique canonical catalog SKUs
    if master_products is currently empty.
    """
    existing = db.query(MasterProduct).order_by(MasterProduct.id.asc()).all()
    if existing:
        return existing

    seen_skus = set()
    seeded: List[MasterProduct] = []
    products = db.query(Product).order_by(Product.store_id.asc(), Product.id.asc()).all()
    for p in products:
        sku_key = _canonical_sku(p.sku)
        if sku_key in seen_skus:
            continue
        seen_skus.add(sku_key)
        mp = MasterProduct(
            sku=sku_key,
            name=p.name.strip(),
            category_id=p.category_id,
            unit_cost=p.unit_cost,
            unit_price=p.unit_price,
            shelf_life_days=p.shelf_life_days,
            safety_stock=p.safety_stock,
            is_perishable=p.is_perishable,
        )
        db.add(mp)
        seeded.append(mp)

    if seeded:
        db.commit()
        for mp in seeded:
            db.refresh(mp)
    return seeded


def _unique_username_and_email(db: Session, prefix: str, store_id: int) -> tuple[str, str]:
    base_username = f"{prefix}_{store_id}"
    candidate_user = base_username
    candidate_email = f"{base_username}@zerowaste.com"
    suffix = 1
    while (
        db.query(User)
        .filter((User.username == candidate_user) | (User.email == candidate_email))
        .first()
        is not None
    ):
        candidate_user = f"{base_username}_{suffix}"
        candidate_email = f"{base_username}_{suffix}@zerowaste.com"
        suffix += 1
    return candidate_user, candidate_email


def auto_seed_branch_staff(
    db: Session,
    store: Store,
    existing_manager: Optional[User] = None,
) -> List[GeneratedCredentialResponse]:
    """
    Automatically provisions Manager, Auditor, and Clerk default accounts
    for a newly created branch with default password 'password123'.
    """
    roles_to_create = ["auditor", "clerk"] if existing_manager else ["manager", "auditor", "clerk"]
    credentials: List[GeneratedCredentialResponse] = []

    for role in roles_to_create:
        username, email = _unique_username_and_email(db, role, store.id)
        role_title = role.capitalize()
        full_name = f"{store.name} {role_title}"
        user = User(
            username=username,
            email=email,
            hashed_password=get_password_hash(DEFAULT_SEEDED_PASSWORD),
            full_name=full_name,
            role=role,
            store_id=store.id,
            is_active=True,
        )
        db.add(user)
        db.flush()
        credentials.append(
            GeneratedCredentialResponse(
                role=role,
                username=username,
                email=email,
                default_password=DEFAULT_SEEDED_PASSWORD,
                full_name=full_name,
            )
        )

    # Sync Managers Group membership cleanly so the new branch manager can chat immediately
    _ensure_managers_group(db)
    return credentials


def seed_branch_default_catalog(db: Session, store_id: int) -> int:
    """Clones all Global Master Catalog products into [store_id] with starter stock."""
    masters = ensure_master_catalog_seeded(db)
    today = date.today()
    added = 0
    for mp in masters:
        existing = (
            db.query(Product)
            .filter(Product.store_id == store_id, Product.sku == mp.sku)
            .first()
        )
        if existing:
            if not existing.is_active:
                existing.is_active = True
                added += 1
            continue

        prod = Product(
            store_id=store_id,
            category_id=mp.category_id,
            sku=mp.sku,
            name=mp.name,
            unit_cost=mp.unit_cost,
            unit_price=mp.unit_price,
            shelf_life_days=mp.shelf_life_days,
            safety_stock=mp.safety_stock,
            is_perishable=mp.is_perishable,
            is_active=True,
        )
        db.add(prod)
        db.flush()

        init_qty = max(10, mp.safety_stock + 8)
        db.add(
            ProductBatch(
                id=f"INIT-{store_id}-{mp.id}-{prod.id}",
                product_id=prod.id,
                received_date=today,
                expiration_date=today + timedelta(days=max(2, mp.shelf_life_days)),
                initial_quantity=init_qty,
                remaining_quantity=init_qty,
                current_discount_pct=0.0,
            )
        )
        added += 1

    db.flush()
    return added


def build_branch_detail(
    db: Session,
    store: Store,
    generated_accounts: Optional[List[GeneratedCredentialResponse]] = None,
) -> BranchDetailResponse:
    mgr = (
        db.query(User)
        .filter(User.store_id == store.id, User.role == "manager", User.is_active.is_(True))
        .order_by(User.id.asc())
        .first()
    )
    mgr_info = (
        BranchManagerInfo(
            id=mgr.id,
            username=mgr.username,
            full_name=mgr.full_name,
            email=mgr.email,
        )
        if mgr
        else None
    )
    staff_count = (
        db.query(func.count(User.id))
        .filter(User.store_id == store.id, User.is_active.is_(True))
        .scalar()
        or 0
    )
    prod_count = (
        db.query(func.count(Product.id))
        .filter(Product.store_id == store.id, Product.is_active.is_(True))
        .scalar()
        or 0
    )
    stock_sum = (
        db.query(func.sum(ProductBatch.remaining_quantity))
        .join(Product, Product.id == ProductBatch.product_id)
        .filter(
            Product.store_id == store.id,
            Product.is_active.is_(True),
            ProductBatch.remaining_quantity > 0,
        )
        .scalar()
        or 0
    )
    return BranchDetailResponse(
        id=store.id,
        name=store.name,
        location=store.location,
        lat=store.lat,
        lon=store.lon,
        manager=mgr_info,
        staff_count=staff_count,
        product_count=prod_count,
        active_stock=stock_sum,
        generated_accounts=generated_accounts or [],
    )


def serialize_staff_user(user: User, store_name: Optional[str]) -> StaffUserResponse:
    return StaffUserResponse(
        id=user.id,
        username=user.username,
        email=user.email,
        full_name=user.full_name,
        role=normalize_role(user.role),
        store_id=user.store_id,
        store_name=store_name,
        is_active=user.is_active,
    )


def sync_user_managers_group_membership(db: Session, user: User) -> None:
    group = db.query(ChatThread).filter(ChatThread.group_key == MANAGERS_GROUP_KEY).first()
    if not group:
        return
    canonical = normalize_role(user.role)
    existing = (
        db.query(ChatParticipant)
        .filter(ChatParticipant.thread_id == group.id, ChatParticipant.user_id == user.id)
        .first()
    )
    if canonical in {"admin", "manager"}:
        if existing is None:
            db.add(ChatParticipant(thread_id=group.id, user_id=user.id, last_read_at=None))
    elif existing is not None:
        db.delete(existing)


def serialize_master_product(mp: MasterProduct) -> MasterProductResponse:
    cat_name = mp.category.name.lower() if mp.category else "produce"
    return MasterProductResponse(
        id=mp.id,
        sku=mp.sku,
        name=mp.name,
        category=cat_name,
        unit_cost=mp.unit_cost,
        unit_price=mp.unit_price,
        shelf_life_days=mp.shelf_life_days,
        safety_stock=mp.safety_stock,
        is_perishable=mp.is_perishable,
    )


def create_master_product(
    db: Session,
    request: CreateMasterProductRequest,
) -> MasterProduct:
    ensure_master_catalog_seeded(db)
    sku_clean = request.sku.strip().upper()
    name_clean = request.name.strip()
    if not sku_clean or not name_clean:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Product SKU and name cannot be empty.",
        )

    existing = (
        db.query(MasterProduct)
        .filter(func.upper(MasterProduct.sku) == sku_clean)
        .first()
    )
    if existing:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"SKU '{sku_clean}' already exists in the Global Master Catalog.",
        )

    cat = _resolve_category(db, request.category)
    mp = MasterProduct(
        sku=sku_clean,
        name=name_clean,
        category_id=cat.id,
        unit_cost=request.unit_cost,
        unit_price=request.unit_price,
        shelf_life_days=request.shelf_life_days,
        safety_stock=request.safety_stock,
        is_perishable=True,
    )
    db.add(mp)
    db.commit()
    db.refresh(mp)
    return mp


def get_branch_catalog_overview(db: Session, store: Store) -> BranchCatalogOverviewResponse:
    ensure_master_catalog_seeded(db)
    branch_products = (
        db.query(Product)
        .filter(Product.store_id == store.id, Product.is_active.is_(True))
        .order_by(Product.id.asc())
        .all()
    )
    assigned_skus = {_canonical_sku(p.sku) for p in branch_products}

    assigned_items: List[BranchCatalogItemResponse] = []
    for p in branch_products:
        stock = sum(b.remaining_quantity for b in p.batches if b.remaining_quantity > 0)
        assigned_items.append(
            BranchCatalogItemResponse(
                product_id=p.id,
                sku=p.sku,
                name=p.name,
                category=p.category.name.lower() if p.category else "produce",
                unit_cost=p.unit_cost,
                unit_price=p.unit_price,
                shelf_life_days=p.shelf_life_days,
                safety_stock=p.safety_stock,
                current_stock=stock,
                is_active=p.is_active,
            )
        )

    all_masters = db.query(MasterProduct).order_by(MasterProduct.id.asc()).all()
    available = [
        serialize_master_product(mp)
        for mp in all_masters
        if mp.sku.strip().upper() not in assigned_skus
    ]

    return BranchCatalogOverviewResponse(
        store_id=store.id,
        store_name=store.name,
        assigned_items=assigned_items,
        available_master_items=available,
    )


def add_master_product_to_branch(
    db: Session,
    store: Store,
    master_product_id: int,
) -> BranchCatalogItemResponse:
    ensure_master_catalog_seeded(db)
    mp = db.query(MasterProduct).filter(MasterProduct.id == master_product_id).first()
    if not mp:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Master product #{master_product_id} not found.",
        )

    mp_sku = _canonical_sku(mp.sku)
    candidate_skus = [mp_sku, f"{mp_sku}-S{store.id}"]
    existing = (
        db.query(Product)
        .filter(
            Product.store_id == store.id,
            func.upper(Product.sku).in_(candidate_skus),
        )
        .first()
    )
    if existing:
        if existing.is_active:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"SKU '{mp.sku}' is already active in branch #{store.id}.",
            )
        existing.is_active = True
        existing.name = mp.name
        existing.category_id = mp.category_id
        existing.unit_cost = mp.unit_cost
        existing.unit_price = mp.unit_price
        existing.shelf_life_days = mp.shelf_life_days
        existing.safety_stock = mp.safety_stock
        db.commit()
        db.refresh(existing)
        stock = sum(b.remaining_quantity for b in existing.batches if b.remaining_quantity > 0)
        return BranchCatalogItemResponse(
            product_id=existing.id,
            sku=existing.sku,
            name=existing.name,
            category=existing.category.name.lower() if existing.category else "produce",
            unit_cost=existing.unit_cost,
            unit_price=existing.unit_price,
            shelf_life_days=existing.shelf_life_days,
            safety_stock=existing.safety_stock,
            current_stock=stock,
            is_active=True,
        )

    prod = Product(
        store_id=store.id,
        category_id=mp.category_id,
        sku=mp.sku,
        name=mp.name,
        unit_cost=mp.unit_cost,
        unit_price=mp.unit_price,
        shelf_life_days=mp.shelf_life_days,
        safety_stock=mp.safety_stock,
        is_perishable=mp.is_perishable,
        is_active=True,
    )
    db.add(prod)
    db.commit()
    db.refresh(prod)
    return BranchCatalogItemResponse(
        product_id=prod.id,
        sku=prod.sku,
        name=prod.name,
        category=prod.category.name.lower() if prod.category else "produce",
        unit_cost=prod.unit_cost,
        unit_price=prod.unit_price,
        shelf_life_days=prod.shelf_life_days,
        safety_stock=prod.safety_stock,
        current_stock=0,
        is_active=True,
    )


def remove_product_from_branch(db: Session, store_id: int, product_id: int) -> None:
    prod = (
        db.query(Product)
        .filter(Product.id == product_id, Product.store_id == store_id)
        .first()
    )
    if not prod:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Product #{product_id} not found in branch #{store_id}.",
        )

    has_history = any([
        db.query(OrderItem.id).filter(OrderItem.product_id == product_id).first() is not None,
        db.query(WasteLog.id).filter(WasteLog.product_id == product_id).first() is not None,
        db.query(ProductBatch.id).filter(ProductBatch.product_id == product_id).first() is not None,
        db.query(InventorySnapshot.id).filter(InventorySnapshot.product_id == product_id).first() is not None,
        db.query(DismissedRecommendation.id).filter(DismissedRecommendation.product_id == product_id).first() is not None,
        db.query(ModelFeedback.id).filter(ModelFeedback.product_id == product_id).first() is not None,
    ])
    if has_history:
        prod.is_active = False
    else:
        db.delete(prod)
    db.commit()
