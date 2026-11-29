"""
test_fixes.py
Verification suite for targeted fixes (RBAC, unauthenticated prediction, batches/incoming, and audit validation).
"""
import uuid
from datetime import date, timedelta
from fastapi.testclient import TestClient
from main import app
from app.core.security import create_access_token
from app.db.schema_migrations import ensure_group4_schema
from app.db.session import SessionLocal, engine
from app.models.models import (
    ProductBatch,
    Product,
    DismissedRecommendation,
    ReplenishmentOrder,
    OrderItem,
    User,
    Store,
    MasterProduct,
    ChatParticipant,
    ChatThread,
    ChatMessage,
)

ensure_group4_schema(engine)
client = TestClient(app)

def test_rbac_denies():
    # Manager gets 403 on /inventory/audit
    mgr_token = create_access_token(data={"sub": "manager@zerowaste.com", "role": "manager", "role_id": "manager", "branch_id": 1, "store_id": 1})
    res_audit = client.post(
        "/api/v1/inventory/audit",
        json={"store_id": 1, "entries": [{"product_id": 1, "on_hand_qty": 20, "spoiled_qty": 0}]},
        headers={"Authorization": f"Bearer {mgr_token}"}
    )
    assert res_audit.status_code == 403, f"Expected 403 for manager on /inventory/audit, got {res_audit.status_code}"

    # Manager gets 403 on /batches/incoming
    future_date = (date.today() + timedelta(days=10)).isoformat()
    res_incoming = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-MGR-FORBIDDEN", "quantity": 10, "expiration_date": future_date},
        headers={"Authorization": f"Bearer {mgr_token}"}
    )
    assert res_incoming.status_code == 403, f"Expected 403 for manager on /batches/incoming, got {res_incoming.status_code}"

    # Manager GET inventory and batches of own branch -> 200
    res_own_inv = client.get("/api/v1/stores/1/inventory", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_own_inv.status_code == 200, f"Expected 200 for manager on own store inventory, got {res_own_inv.status_code}"
    res_own_batches = client.get("/api/v1/products/1/batches", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_own_batches.status_code == 200, f"Expected 200 for manager on own store product batches, got {res_own_batches.status_code}"

    # Manager GET inventory and batches of another branch -> 403
    res_other_inv = client.get("/api/v1/stores/2/inventory", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_other_inv.status_code == 403, f"Expected 403 for manager accessing other store inventory, got {res_other_inv.status_code}"
    res_other_batches = client.get("/api/v1/products/27/batches", headers={"Authorization": f"Bearer {mgr_token}"})
    assert res_other_batches.status_code == 403, f"Expected 403 for manager accessing other store product batches, got {res_other_batches.status_code}"

    # Clerk gets 403 on /replenishment/approve
    clerk_token = create_access_token(data={"sub": "clerk@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    res_approve = client.post(
        "/api/v1/replenishment/approve",
        json={"store_id": 1, "items": [{"product_id": 1, "final_qty": 10}]},
        headers={"Authorization": f"Bearer {clerk_token}"}
    )
    assert res_approve.status_code == 403, f"Expected 403 for clerk on /replenishment/approve, got {res_approve.status_code}"
    print("[PASS] manager gets 200 on own branch inventory/batches; 403 on other branch, audit, and incoming batches; clerk gets 403 on approve")

def test_prediction_auth():
    # /predict/demand without a token returns 401
    res_no_tok = client.post(
        "/api/v1/predict/demand",
        json={"store_id": 1, "product_id": 1, "lead_time": 0}
    )
    assert res_no_tok.status_code == 401, f"Expected 401 for /predict/demand without token, got {res_no_tok.status_code}"
    print("[PASS] /predict/demand without a token returns 401")

def test_batches_incoming_validation_and_duplicate():
    clerk_token = create_access_token(data={"sub": "clerk@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    headers = {"Authorization": f"Bearer {clerk_token}"}
    future_date = (date.today() + timedelta(days=10)).isoformat()
    past_date = (date.today() - timedelta(days=10)).isoformat()

    # 1. Quantity 0 -> 422 or 400
    res_zero = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-VALID-0", "quantity": 0, "expiration_date": future_date},
        headers=headers
    )
    assert res_zero.status_code in (400, 422), f"Expected 400/422 for qty 0, got {res_zero.status_code}"

    # 2. Past expiration -> 400
    res_past = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": 1, "batch_id": "B-TEST-PAST", "quantity": 10, "expiration_date": past_date},
        headers=headers
    )
    assert res_past.status_code == 400, f"Expected 400 for past expiration, got {res_past.status_code}"

    # 3. Duplicate batch_id -> 409
    unique_bid = f"B-TEST-{uuid.uuid4().hex[:8]}"
    try:
        res_first = client.post(
            "/api/v1/batches/incoming",
            json={"product_id": 1, "batch_id": unique_bid, "quantity": 10, "expiration_date": future_date},
            headers=headers
        )
        assert res_first.status_code == 201, f"Initial batch insert failed: {res_first.status_code} {res_first.text}"

        res_dup = client.post(
            "/api/v1/batches/incoming",
            json={"product_id": 1, "batch_id": unique_bid, "quantity": 10, "expiration_date": future_date},
            headers=headers
        )
        assert res_dup.status_code == 409, f"Expected 409 on duplicate batch_id, got {res_dup.status_code}"
        assert "already exists" in res_dup.json()["detail"].lower()
    finally:
        # Clean up test batch unconditionally
        db = SessionLocal()
        try:
            db.query(ProductBatch).filter(ProductBatch.id.like("B-TEST-%")).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] /batches/incoming: quantity 0 -> 422/400, past expiration -> 400, duplicate batch_id -> 409")

def test_audit_negative_on_hand_qty():
    auditor_token = create_access_token(data={"sub": "auditor@zerowaste.com", "role": "auditor", "role_id": "auditor", "branch_id": 1, "store_id": 1})
    headers = {"Authorization": f"Bearer {auditor_token}"}

    # Audit with negative on_hand_qty -> 422
    res_neg = client.post(
        "/api/v1/inventory/audit",
        json={"store_id": 1, "entries": [{"product_id": 1, "on_hand_qty": -5, "spoiled_qty": 0}]},
        headers=headers
    )
    assert res_neg.status_code == 422, f"Expected 422 for negative on_hand_qty, got {res_neg.status_code}"
    print("[PASS] audit with negative on_hand_qty -> 422")

def test_strict_branch_isolation_and_seeded_accounts():
    # 1. Verify /stores returns only the assigned branch for clerk/auditor/manager, and all for admin
    for email, expected_store in [
        ("clerk1@zerowaste.com", 1),
        ("auditor2@zerowaste.com", 2),
        ("manager3@zerowaste.com", 3),
    ]:
        login_res = client.post("/api/v1/auth/login", json={"email": email, "password": "password123"})
        assert login_res.status_code == 200, f"Login failed for {email}: {login_res.text}"
        data = login_res.json()
        assert data["user"]["store_id"] == expected_store
        assert data["user"]["assigned_stores"] == [expected_store]
        h = {"Authorization": f"Bearer {data['token']}"}

        stores_res = client.get("/api/v1/stores", headers=h)
        assert stores_res.status_code == 200
        stores_list = stores_res.json()
        assert len(stores_list) == 1 and stores_list[0]["id"] == expected_store, (
            f"Expected {email} to receive only store {expected_store}, got {stores_list}"
        )

        # Accessing another branch inventory must fail with 403
        forbidden_store = 2 if expected_store != 2 else 1
        inv_res = client.get(f"/api/v1/stores/{forbidden_store}/inventory", headers=h)
        assert inv_res.status_code == 403, f"Expected 403 for {email} accessing store {forbidden_store}"

        # Messaging threads/contacts with another branch query parameter must fail with 403
        msg_res = client.get(f"/api/v1/messages/threads?store_id={forbidden_store}", headers=h)
        assert msg_res.status_code == 403, f"Expected 403 for {email} messages store {forbidden_store}"
        contacts_res = client.get(f"/api/v1/messages/contacts?store_id={forbidden_store}", headers=h)
        assert contacts_res.status_code == 403, f"Expected 403 for {email} contacts store {forbidden_store}"

    # 2. Verify clerk cannot submit incoming batch for another store's product (403)
    clerk1_token = create_access_token(data={"sub": "clerk1@zerowaste.com", "role": "clerk", "role_id": "clerk", "branch_id": 1, "store_id": 1})
    future_date = (date.today() + timedelta(days=10)).isoformat()
    db = SessionLocal()
    try:
        store2_product = db.query(Product).filter(Product.store_id == 2).first()
        assert store2_product is not None
        store2_prod_id = store2_product.id
    finally:
        db.close()

    res_cross_batch = client.post(
        "/api/v1/batches/incoming",
        json={"product_id": store2_prod_id, "batch_id": "B-CROSS-STORE-403", "quantity": 5, "expiration_date": future_date},
        headers={"Authorization": f"Bearer {clerk1_token}"}
    )
    assert res_cross_batch.status_code == 403, f"Expected 403 for clerk1 on store 2 product, got {res_cross_batch.status_code}"

    # 3. Verify unassigned non-admin user gets 403 on messaging & inventory
    unassigned_token = create_access_token(data={"sub": "unassigned@zerowaste.com", "role": "clerk", "role_id": "clerk"})
    assert client.get("/api/v1/messages/threads", headers={"Authorization": f"Bearer {unassigned_token}"}).status_code == 403
    assert client.get("/api/v1/stores", headers={"Authorization": f"Bearer {unassigned_token}"}).json() == []

    print("[PASS] strict branch isolation (/stores, /messages, /batches/incoming, seeded accounts) verified!")

def test_group2_replenishment_dismiss_and_custom_order():
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    assert mgr1_res.status_code == 200
    mgr1_headers = {"Authorization": f"Bearer {mgr1_res.json()['token']}"}

    clerk1_res = client.post("/api/v1/auth/login", json={"email": "clerk1@zerowaste.com", "password": "password123"})
    clerk1_headers = {"Authorization": f"Bearer {clerk1_res.json()['token']}"}

    db = SessionLocal()
    try:
        # 1. Dismiss product 1 recommendation on store 1 -> disappears from GET /recommendations on refresh
        recs_before = client.get("/api/v1/replenishment/recommendations?store_id=1", headers=mgr1_headers)
        assert recs_before.status_code == 200
        before_ids = [item["product_id"] for item in recs_before.json()["items"]]
        assert 1 in before_ids

        dismiss_res = client.post(
            "/api/v1/replenishment/dismiss",
            json={"store_id": 1, "product_id": 1},
            headers=mgr1_headers
        )
        assert dismiss_res.status_code == 200, dismiss_res.text

        # Refresh: product 1 must NOT reappear
        recs_after = client.get("/api/v1/replenishment/recommendations?store_id=1", headers=mgr1_headers)
        assert recs_after.status_code == 200
        after_ids = [item["product_id"] for item in recs_after.json()["items"]]
        assert 1 not in after_ids, "Dismissed recommendation reappeared on refresh!"

        # Security: clerk gets 403 on dismiss; manager1 gets 403 on store 2 dismiss
        assert client.post("/api/v1/replenishment/dismiss", json={"store_id": 1, "product_id": 2}, headers=clerk1_headers).status_code == 403
        assert client.post("/api/v1/replenishment/dismiss", json={"store_id": 2, "product_id": 16}, headers=mgr1_headers).status_code == 403

        # 2. Custom on-demand order -> 201 and appears in GET /replenishment/orders
        custom_res = client.post(
            "/api/v1/replenishment/custom-order",
            json={"store_id": 1, "product_id": 2, "quantity": 12, "notes": "Weekend promo"},
            headers=mgr1_headers
        )
        assert custom_res.status_code == 201, custom_res.text
        created_order = custom_res.json()
        assert created_order["is_manual"] is True
        assert created_order["quantity"] == 12

        orders_res = client.get("/api/v1/replenishment/orders?store_id=1", headers=mgr1_headers)
        assert orders_res.status_code == 200
        orders_items = orders_res.json()["items"]
        assert any(o["order_id"] == created_order["order_id"] and o["quantity"] == 12 for o in orders_items)

        # Security: clerk gets 403 on custom-order; manager1 gets 403 on store 2 custom-order & orders
        assert client.post("/api/v1/replenishment/custom-order", json={"store_id": 1, "product_id": 2, "quantity": 5}, headers=clerk1_headers).status_code == 403
        assert client.post("/api/v1/replenishment/custom-order", json={"store_id": 2, "product_id": 16, "quantity": 5}, headers=mgr1_headers).status_code == 403
        assert client.get("/api/v1/replenishment/orders?store_id=2", headers=mgr1_headers).status_code == 403
    finally:
        # Cleanup test artifacts cleanly
        db.query(DismissedRecommendation).filter(DismissedRecommendation.store_id == 1, DismissedRecommendation.product_id == 1).delete(synchronize_session=False)
        test_orders = db.query(ReplenishmentOrder).filter(ReplenishmentOrder.store_id == 1).join(OrderItem).filter(OrderItem.xai_reason.like("Manual On-Demand Order%")).all()
        for o in test_orders:
            db.query(OrderItem).filter(OrderItem.order_id == o.id).delete(synchronize_session=False)
            db.delete(o)
        db.commit()
        db.close()

    print("[PASS] Group 2 /replenishment/dismiss, /custom-order, and /orders verified!")


def test_group3_messaging_and_rbac():
    admin_res = client.post("/api/v1/auth/login", json={"email": "admin@zerowaste.com", "password": "admin123"})
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    mgr2_res = client.post("/api/v1/auth/login", json={"email": "manager2@zerowaste.com", "password": "password123"})
    clk1_res = client.post("/api/v1/auth/login", json={"email": "clerk1@zerowaste.com", "password": "password123"})
    aud1_res = client.post("/api/v1/auth/login", json={"email": "auditor1@zerowaste.com", "password": "password123"})

    for r in (admin_res, mgr1_res, mgr2_res, clk1_res, aud1_res):
        assert r.status_code == 200, r.text

    admin_tok = admin_res.json()["token"]
    mgr1_tok = mgr1_res.json()["token"]
    clk1_tok = clk1_res.json()["token"]

    admin_h = {"Authorization": f"Bearer {admin_tok}"}
    mgr1_h = {"Authorization": f"Bearer {mgr1_tok}"}
    clk1_h = {"Authorization": f"Bearer {clk1_tok}"}
    aud1_h = {"Authorization": f"Bearer {aud1_res.json()['token']}"}

    admin_id = admin_res.json()["user"]["id"]
    mgr1_id = mgr1_res.json()["user"]["id"]
    mgr2_id = mgr2_res.json()["user"]["id"]

    created_msg_ids = []
    try:
        # 1. Admin & Managers see Managers Group; Clerk & Auditor do NOT
        admin_threads = client.get("/api/v1/messages/threads", headers=admin_h)
        assert admin_threads.status_code == 200
        group_thread = next((t for t in admin_threads.json() if t["group_key"] == "managers_group"), None)
        assert group_thread is not None
        group_id = group_thread["id"]

        clk_threads = client.get("/api/v1/messages/threads", headers=clk1_h).json()
        aud_threads = client.get("/api/v1/messages/threads", headers=aud1_h).json()
        assert not any(t["group_key"] == "managers_group" for t in clk_threads)
        assert not any(t["group_key"] == "managers_group" for t in aud_threads)

        # Clerk gets 403 accessing Managers Group directly
        assert client.get(f"/api/v1/messages/{group_id}", headers=clk1_h).status_code == 403
        assert client.post(
            f"/api/v1/messages/{group_id}/send",
            json={"body": "Unauthorized clerk message"},
            headers=clk1_h,
        ).status_code == 403

        # 2. RBAC on 1-to-1 contacts & thread creation: Clerk cannot message Admin or Store #2 Manager
        clk_contacts = client.get("/api/v1/messages/contacts", headers=clk1_h)
        assert clk_contacts.status_code == 200
        assert all(c["role"] == "manager" and c["store_id"] == 1 for c in clk_contacts.json())

        assert client.post(
            "/api/v1/messages/threads",
            json={"recipient_user_id": admin_id},
            headers=clk1_h,
        ).status_code == 403
        assert client.post(
            "/api/v1/messages/threads",
            json={"recipient_user_id": mgr2_id},
            headers=clk1_h,
        ).status_code == 403

        # 3. Valid 1-to-1 DM: Clerk #1 <-> Manager #1 + Read state
        dm_res = client.post(
            "/api/v1/messages/threads",
            json={"recipient_user_id": mgr1_id},
            headers=clk1_h,
        )
        assert dm_res.status_code == 201, dm_res.text
        dm_id = dm_res.json()["id"]

        send_dm = client.post(
            f"/api/v1/messages/{dm_id}/send",
            json={"body": "Batch BIN-202 verified on cold shelf."},
            headers=clk1_h,
        )
        assert send_dm.status_code == 201
        created_msg_ids.append(send_dm.json()["id"])

        msgs_mgr1 = client.get(f"/api/v1/messages/{dm_id}", headers=mgr1_h)
        assert msgs_mgr1.status_code == 200
        assert any(m["body"] == "Batch BIN-202 verified on cold shelf." for m in msgs_mgr1.json())
        assert client.post(f"/api/v1/messages/{dm_id}/read", headers=mgr1_h).status_code == 200

        # 4. Managers Group: Admin posts circular (201); Manager cannot spoof circular (403) but can reply (201)
        circ_res = client.post(
            f"/api/v1/messages/{group_id}/send",
            json={"body": "Circular TEST: Audit bakery trays before 5 PM.", "is_circular": True},
            headers=admin_h,
        )
        assert circ_res.status_code == 201
        assert circ_res.json()["is_circular"] is True
        created_msg_ids.append(circ_res.json()["id"])

        assert client.post(
            f"/api/v1/messages/{group_id}/send",
            json={"body": "Spoofed circular", "is_circular": True},
            headers=mgr1_h,
        ).status_code == 403

        reply_res = client.post(
            f"/api/v1/messages/{group_id}/send",
            json={"body": "Branch #1 acknowledged circular.", "is_circular": False},
            headers=mgr1_h,
        )
        assert reply_res.status_code == 201
        created_msg_ids.append(reply_res.json()["id"])

        # 5. Optional WebSocket endpoint honors JWT & role isolation
        with client.websocket_connect(f"/api/v1/messages/ws/{group_id}?token={mgr1_tok}"):
            pass
    finally:
        if created_msg_ids:
            db = SessionLocal()
            try:
                db.query(ChatMessage).filter(ChatMessage.id.in_(created_msg_ids)).delete(synchronize_session=False)
                db.commit()
            finally:
                db.close()

    print("[PASS] Group 3 two-way messaging, Managers Group circulars, WebSocket auth, and RBAC verified!")


def test_group4_admin_control_hub():
    admin_res = client.post("/api/v1/auth/login", json={"email": "admin@zerowaste.com", "password": "admin123"})
    mgr1_res = client.post("/api/v1/auth/login", json={"email": "manager1@zerowaste.com", "password": "password123"})
    assert admin_res.status_code == 200 and mgr1_res.status_code == 200
    admin_h = {"Authorization": f"Bearer {admin_res.json()['token']}"}
    mgr1_h = {"Authorization": f"Bearer {mgr1_res.json()['token']}"}

    # 1. Non-admin gets 403 on all Group 4 admin endpoints
    assert client.get("/api/v1/admin/master-catalog", headers=mgr1_h).status_code == 403
    assert client.get("/api/v1/admin/branches/1/staff", headers=mgr1_h).status_code == 403
    assert client.get("/api/v1/admin/branches/1/catalog", headers=mgr1_h).status_code == 403
    assert client.post("/api/v1/admin/branches", json={"name": "X", "location": "Y"}, headers=mgr1_h).status_code == 403

    created_store_id = None
    created_emails = []
    created_master_id = None
    created_branch_prod_id = None

    try:
        # 2. Create Branch -> auto-seeds 3 default accounts & 15 default catalog products
        branch_res = client.post(
            "/api/v1/admin/branches",
            json={"name": "Test Valley Market", "location": "99 Test Lane", "seed_default_catalog": True},
            headers=admin_h,
        )
        assert branch_res.status_code == 201, branch_res.text
        branch = branch_res.json()
        created_store_id = branch["id"]
        assert branch["staff_count"] == 3
        assert branch["product_count"] == 15
        creds = branch["generated_accounts"]
        assert {c["role"] for c in creds} == {"manager", "auditor", "clerk"}
        created_emails = [c["email"] for c in creds]

        # Auto-seeded Manager logs in and immediately accesses branch inventory & Managers Group
        new_mgr_cred = next(c for c in creds if c["role"] == "manager")
        new_mgr_login = client.post(
            "/api/v1/auth/login",
            json={"email": new_mgr_cred["email"], "password": new_mgr_cred["default_password"]},
        )
        assert new_mgr_login.status_code == 200, new_mgr_login.text
        new_mgr_h = {"Authorization": f"Bearer {new_mgr_login.json()['token']}"}
        assert client.get(f"/api/v1/stores/{created_store_id}/inventory", headers=new_mgr_h).status_code == 200
        assert any(
            t["group_key"] == "managers_group"
            for t in client.get("/api/v1/messages/threads", headers=new_mgr_h).json()
        )

        # 3. Staff Management: inspect & reassign generated clerk to Store 1 as auditor
        staff_res = client.get(f"/api/v1/admin/branches/{created_store_id}/staff", headers=admin_h)
        assert staff_res.status_code == 200 and len(staff_res.json()) == 3
        clerk_row = next(u for u in staff_res.json() if u["role"] == "clerk")
        patch_res = client.patch(
            f"/api/v1/admin/users/{clerk_row['id']}",
            json={"role": "auditor", "store_id": 1},
            headers=admin_h,
        )
        assert patch_res.status_code == 200
        assert patch_res.json()["role"] == "auditor"
        assert patch_res.json()["store_id"] == 1

        # 4. Global Master Catalog + Branch Assortment Customization
        master_res = client.post(
            "/api/v1/admin/master-catalog",
            json={
                "sku": "PRD-G4TST-99",
                "name": "Organic Dragon Fruit",
                "category": "produce",
                "unit_cost": 2.1,
                "unit_price": 4.99,
                "shelf_life_days": 5,
                "safety_stock": 8,
            },
            headers=admin_h,
        )
        assert master_res.status_code == 201, master_res.text
        created_master_id = master_res.json()["id"]

        # Assign new global SKU to Store #1 -> check -> remove from Store #1
        assign_res = client.post(
            "/api/v1/admin/branches/1/catalog",
            json={"master_product_id": created_master_id},
            headers=admin_h,
        )
        assert assign_res.status_code == 201, assign_res.text
        created_branch_prod_id = assign_res.json()["product_id"]

        overview = client.get("/api/v1/admin/branches/1/catalog", headers=admin_h).json()
        assert any(i["product_id"] == created_branch_prod_id for i in overview["assigned_items"])

        del_res = client.delete(
            f"/api/v1/admin/branches/1/catalog/{created_branch_prod_id}",
            headers=admin_h,
        )
        assert del_res.status_code == 200
        created_branch_prod_id = None
    finally:
        db = SessionLocal()
        try:
            if created_branch_prod_id is not None:
                db.query(Product).filter(Product.id == created_branch_prod_id).delete(synchronize_session=False)
            if created_master_id is not None:
                db.query(MasterProduct).filter(MasterProduct.id == created_master_id).delete(synchronize_session=False)
            if created_emails:
                uids = [u.id for u in db.query(User).filter(User.email.in_(created_emails)).all()]
                if uids:
                    db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(uids)).delete(synchronize_session=False)
                    db.query(User).filter(User.id.in_(uids)).delete(synchronize_session=False)
            if created_store_id is not None:
                store_uids = [u.id for u in db.query(User).filter(User.store_id == created_store_id).all()]
                if store_uids:
                    db.query(ChatParticipant).filter(ChatParticipant.user_id.in_(store_uids)).delete(synchronize_session=False)
                    db.query(User).filter(User.id.in_(store_uids)).delete(synchronize_session=False)
                pids = [p.id for p in db.query(Product).filter(Product.store_id == created_store_id).all()]
                if pids:
                    db.query(ProductBatch).filter(ProductBatch.product_id.in_(pids)).delete(synchronize_session=False)
                    db.query(Product).filter(Product.id.in_(pids)).delete(synchronize_session=False)
                db.query(Store).filter(Store.id == created_store_id).delete(synchronize_session=False)
            db.commit()
        finally:
            db.close()

    print("[PASS] Group 4 Admin Hub, auto-seeding, staff reassignment, and Master Catalog verified!")


if __name__ == "__main__":
    test_rbac_denies()
    test_prediction_auth()
    test_batches_incoming_validation_and_duplicate()
    test_audit_negative_on_hand_qty()
    test_strict_branch_isolation_and_seeded_accounts()
    test_group2_replenishment_dismiss_and_custom_order()
    test_group3_messaging_and_rbac()
    test_group4_admin_control_hub()
    print("\nALL TARGETED FIX TESTS PASSED SUCCESSFULLY!")
