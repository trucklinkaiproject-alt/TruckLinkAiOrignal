"""
ml/api/admin_routes.py

Privileged server-side endpoints for Admin-Managed Broker & Driver accounts.
Security guarantees:
- Every route requires a verified Firebase ID token with custom claim `admin: true`
  and an active record in Firestore `Admins/{uid}`.
- Uses Firebase Admin SDK strictly server-side; never exposes service account keys.
- Never stores plaintext passwords in Firestore and never retrieves passwords.
- Sets `emailVerified=true` on admin-created Auth users without disabling global verification.
- Never fabricates GPS locations for drivers.
"""

import logging
import secrets
import string
from typing import Dict, Any, List, Optional
from fastapi import APIRouter, Depends, HTTPException, Query, status

from api.auth import verify_admin_token
from api.schemas import (
    CreateBrokerRequest,
    UpdateBrokerRequest,
    CreateDriverRequest,
    UpdateDriverRequest,
    CreateShipperRequest,
    ResetPasswordRequest,
    AdminAccountCreatedResponse,
    AdminActionResponse,
    SetAdminClaimRequest,
    BroadcastNotificationRequest,
    BroadcastNotificationResponse,
)

logger = logging.getLogger("trucklink.admin")

try:
    import firebase_admin
    from firebase_admin import auth as fb_auth
    from firebase_admin import firestore as fb_firestore
    from google.cloud.firestore_v1.base_query import FieldFilter
    ADMIN_SDK_AVAILABLE = True
except ImportError:
    ADMIN_SDK_AVAILABLE = False
    FieldFilter = None

router = APIRouter(prefix="/admin", tags=["Admin Account Management"])


def _get_db():
    if not ADMIN_SDK_AVAILABLE or not firebase_admin._apps:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Firebase Admin SDK is not initialized.",
        )
    return fb_firestore.client()


def _generate_secure_password(length: int = 12) -> str:
    """Generates a cryptographically strong temporary password meeting Firebase policy."""
    upper = secrets.choice(string.ascii_uppercase)
    lower = secrets.choice(string.ascii_lowercase)
    digit = secrets.choice(string.digits)
    symbol = secrets.choice("!@#$%^&*")
    pool = string.ascii_letters + string.digits + "!@#$%^&*"
    rest = [secrets.choice(pool) for _ in range(max(length - 4, 8))]
    chars = list(upper + lower + digit + symbol) + rest
    secrets.SystemRandom().shuffle(chars)
    return "".join(chars)


def _write_audit_log(
    db,
    admin_ctx: Dict[str, Any],
    action: str,
    target_collection: str,
    target_id: str,
    details: Optional[Dict[str, Any]] = None,
):
    try:
        db.collection("AuditLogs").add({
            "adminId": admin_ctx.get("uid", ""),
            "adminEmail": admin_ctx.get("email", ""),
            "action": action,
            "targetCollection": target_collection,
            "targetId": target_id,
            "timestamp": fb_firestore.SERVER_TIMESTAMP,
            "details": details or {},
        })
    except Exception as e:
        logger.warning(f"Failed to write AuditLog ({action}): {e}")


def _recompute_broker_vehicle_types(db, broker_id: str):
    """Keeps Broker.vehicle_types synchronized with active drivers in their fleet."""
    if not broker_id:
        return
    try:
        broker_ref = db.collection("Broker").document(broker_id)
        if not broker_ref.get().exists:
            return

        v_types = set()
        if FieldFilter is not None:
            drivers_query = db.collection("Driver").where(filter=FieldFilter("broker_id", "==", broker_id))
        else:
            drivers_query = db.collection("Driver").where("broker_id", "==", broker_id)

        for doc in drivers_query.stream():
            d = doc.to_dict() or {}
            st = str(d.get("status", "active")).lower().strip()
            vt = str(d.get("vehicle_type") or d.get("vehicleType") or "").strip()
            if st not in ("blocked", "suspended", "inactive") and vt:
                v_types.add(vt)

        v_list = sorted(v_types)
        broker_ref.set(
            {
                "vehicle_types": v_list,
                "vehicleTypes": v_list,
                "updated_at": fb_firestore.SERVER_TIMESTAMP,
                "updatedAt": fb_firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
    except Exception as e:
        logger.warning(f"Failed to recompute vehicle_types for broker {broker_id}: {e}")


def _delete_subcollections(doc_ref, subcollection_names: List[str]):
    for sub_name in subcollection_names:
        sub_ref = doc_ref.collection(sub_name)
        while True:
            docs = list(sub_ref.limit(400).stream())
            if not docs:
                break
            batch = doc_ref._client.batch()
            for d in docs:
                batch.delete(d.reference)
            batch.commit()


def _count_active_orders(db, field_names: List[str], target_uid: str) -> int:
    inactive_statuses = {"completed", "cancelled", "rejected", "declined"}
    seen_ids = set()
    for field in field_names:
        try:
            if FieldFilter is not None:
                docs = db.collection("Orders").where(filter=FieldFilter(field, "==", target_uid)).stream()
            else:
                docs = db.collection("Orders").where(field, "==", target_uid).stream()
            for doc in docs:
                data = doc.to_dict() or {}
                st = str(data.get("status", "pending")).lower().strip()
                if st not in inactive_statuses:
                    seen_ids.add(doc.id)
        except Exception as e:
            logger.debug(f"Active orders check on {field} notice: {e}")
    return len(seen_ids)


# ─────────────────────────────────────────────────────────────────────────────
# Broker Admin Endpoints
# ─────────────────────────────────────────────────────────────────────────────

@router.post("/brokers", response_model=AdminAccountCreatedResponse, status_code=status.HTTP_201_CREATED)
def create_broker_account(
    req: CreateBrokerRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()

    # Determine password (provided or cryptographically generated)
    if req.generate_password or not req.password:
        chosen_password = _generate_secure_password()
    else:
        chosen_password = req.password

    # Prevent duplicate Firebase Auth accounts
    try:
        fb_auth.get_user_by_email(req.email)
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"An account with email '{req.email}' already exists in Firebase Authentication.",
        )
    except HTTPException:
        raise
    except Exception:
        # Not found -> proceed to creation
        pass

    is_blocked = req.status == "blocked"
    display_company = (req.company_name or "").strip() or req.name.strip()

    try:
        user_record = fb_auth.create_user(
            email=req.email,
            password=chosen_password,
            display_name=display_company,
            email_verified=req.auto_verify_email,
            disabled=is_blocked,
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to create Firebase Auth account: {str(e)}",
        )

    uid = user_record.uid

    try:
        fb_auth.set_custom_user_claims(uid, {"role": "Broker", "admin_created": True})

        broker_doc = {
            "uid": uid,
            "broker_id": uid,
            "brokerId": uid,
            "name": display_company,
            "fullName": req.name.strip(),
            "companyName": display_company,
            "email": req.email,
            "phone": req.phone.strip(),
            "address": (req.address or "").strip(),
            "location": (req.address or req.city or "").strip(),
            "city": (req.city or "").strip(),
            "role": "Broker",
            "status": "blocked" if is_blocked else "online",
            "availability_status": "offline" if is_blocked else "online",
            "is_online": not is_blocked,
            "isVerified": req.is_verified,
            "created_by_admin": True,
            "created_by_admin_uid": admin_ctx["uid"],
            "email_verified_by_admin": req.auto_verify_email,
            "rating": 0.0,
            "broker_rating": 0.0,
            "overall_rating": 0.0,
            "reviews": 0,
            "total_reviews": 0,
            "review_count": 0,
            "acceptance_rate": 0.0,
            "completion_rate": 0.0,
            "cancellation_rate": 0.0,
            "total_requests": 0,
            "accepted_requests": 0,
            "completed_requests": 0,
            "cancelled_requests": 0,
            "vehicle_types": [],
            "vehicleTypes": [],
            "createdAt": fb_firestore.SERVER_TIMESTAMP,
            "created_at": fb_firestore.SERVER_TIMESTAMP,
            "updatedAt": fb_firestore.SERVER_TIMESTAMP,
            "updated_at": fb_firestore.SERVER_TIMESTAMP,
        }

        db.collection("Broker").document(uid).set(broker_doc)
        _write_audit_log(
            db,
            admin_ctx,
            "ADMIN_CREATED_BROKER",
            "Broker",
            uid,
            {
                "email": req.email,
                "companyName": display_company,
                "emailVerified": req.auto_verify_email,
                "isVerified": req.is_verified,
            },
        )
    except Exception as e:
        # Roll back Auth user if Firestore creation fails to keep Auth & Firestore consistent
        try:
            fb_auth.delete_user(uid)
        except Exception:
            pass
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Failed to initialize Broker profile in Firestore: {str(e)}",
        )

    return AdminAccountCreatedResponse(
        success=True,
        uid=uid,
        role="Broker",
        email=req.email,
        email_verified=req.auto_verify_email,
        temporary_password=chosen_password,
        message=f"Broker account '{display_company}' created with Firebase Authentication and Firestore profile.",
    )


@router.patch("/brokers/{broker_id}", response_model=AdminActionResponse)
def update_broker_account(
    broker_id: str,
    req: UpdateBrokerRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    broker_ref = db.collection("Broker").document(broker_id)
    snap = broker_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Broker document not found.")

    update_payload: Dict[str, Any] = {
        "updatedAt": fb_firestore.SERVER_TIMESTAMP,
        "updated_at": fb_firestore.SERVER_TIMESTAMP,
    }

    if req.name is not None:
        update_payload["fullName"] = req.name.strip()
        if req.company_name is None:
            update_payload["name"] = req.name.strip()
    if req.company_name is not None:
        comp = req.company_name.strip()
        update_payload["companyName"] = comp
        update_payload["name"] = comp
    if req.phone is not None:
        update_payload["phone"] = req.phone.strip()
    if req.address is not None:
        update_payload["address"] = req.address.strip()
        update_payload["location"] = req.address.strip()
    if req.city is not None:
        update_payload["city"] = req.city.strip()
    if req.is_verified is not None:
        update_payload["isVerified"] = req.is_verified

    auth_disabled: Optional[bool] = None
    if req.status is not None:
        if req.status == "blocked":
            update_payload["status"] = "blocked"
            update_payload["availability_status"] = "offline"
            update_payload["is_online"] = False
            auth_disabled = True
        elif req.status in ("offline", "active"):
            # "active" = unblock: restore access but do not fake live presence;
            # the broker goes online from the app themselves.
            update_payload["status"] = "offline"
            update_payload["availability_status"] = "offline"
            update_payload["is_online"] = False
            auth_disabled = False
        else:
            update_payload["status"] = "online"
            update_payload["availability_status"] = "online"
            update_payload["is_online"] = True
            auth_disabled = False

    try:
        auth_kwargs: Dict[str, Any] = {}
        if auth_disabled is not None:
            auth_kwargs["disabled"] = auth_disabled
        if "name" in update_payload:
            auth_kwargs["display_name"] = update_payload["name"]
        if auth_kwargs:
            fb_auth.update_user(broker_id, **auth_kwargs)
    except Exception as e:
        logger.warning(f"Auth update notice for broker {broker_id}: {e}")

    broker_ref.set(update_payload, merge=True)
    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_UPDATED_BROKER",
        "Broker",
        broker_id,
        {k: v for k, v in update_payload.items() if k not in ("updatedAt", "updated_at")},
    )

    return AdminActionResponse(
        success=True,
        uid=broker_id,
        disabled=auth_disabled,
        message="Broker profile updated successfully.",
    )


@router.post("/brokers/{broker_id}/reset-password", response_model=AdminActionResponse)
def reset_broker_password(
    broker_id: str,
    req: ResetPasswordRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    broker_ref = db.collection("Broker").document(broker_id)
    snap = broker_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Broker not found.")

    temp_pwd: Optional[str] = None
    reset_link: Optional[str] = None

    try:
        user_record = fb_auth.get_user(broker_id)
        if req.new_password or req.generate_password:
            temp_pwd = req.new_password or _generate_secure_password()
            fb_auth.update_user(broker_id, password=temp_pwd)

        if req.generate_reset_link and user_record.email:
            reset_link = fb_auth.generate_password_reset_link(user_record.email)
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to reset broker password: {str(e)}",
        )

    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_RESET_BROKER_PASSWORD",
        "Broker",
        broker_id,
        {"method": "temporary_password" if temp_pwd else "reset_link"},
    )

    return AdminActionResponse(
        success=True,
        uid=broker_id,
        temporary_password=temp_pwd,
        reset_link=reset_link,
        message="Broker password updated securely. Never stored in database.",
    )


@router.delete("/brokers/{broker_id}", response_model=AdminActionResponse)
def delete_broker_account(
    broker_id: str,
    force: bool = Query(False, description="Allow deletion even if active orders exist"),
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    broker_ref = db.collection("Broker").document(broker_id)
    snap = broker_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Broker not found.")

    active_orders = _count_active_orders(db, ["broker_id", "brokerId"], broker_id)
    if active_orders > 0 and not force:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Broker has {active_orders} active order(s). Deactivate/block the account instead or confirm forced removal.",
        )

    # Unlink assigned drivers gracefully without deleting driver accounts or order history
    for field in ("broker_id", "brokerId"):
        try:
            q = (
                db.collection("Driver").where(filter=FieldFilter(field, "==", broker_id))
                if FieldFilter is not None
                else db.collection("Driver").where(field, "==", broker_id)
            )
            for drv_doc in q.stream():
                drv_doc.reference.set(
                    {
                        "broker_id": None,
                        "brokerId": None,
                        "broker_name": None,
                        "request_status": None,
                        "updated_at": fb_firestore.SERVER_TIMESTAMP,
                    },
                    merge=True,
                )
        except Exception as e:
            logger.warning(f"Driver unlink notice on broker delete: {e}")

    # Delete Broker subcollections (preserve root Orders & Reviews)
    _delete_subcollections(
        broker_ref,
        ["IncomingRequests", "DriverNetwork", "DriverRequests", "Reviews", "Notifications", "fcmTokens"],
    )
    broker_ref.delete()

    try:
        fb_auth.delete_user(broker_id)
    except Exception as e:
        logger.warning(f"Auth deletion notice for broker {broker_id}: {e}")

    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_DELETED_BROKER",
        "Broker",
        broker_id,
        {"activeOrdersAtDeletion": active_orders, "ordersPreserved": True},
    )

    return AdminActionResponse(
        success=True,
        uid=broker_id,
        message="Broker account and authentication credentials deleted. Linked drivers unlinked and business order records preserved.",
    )


# ─────────────────────────────────────────────────────────────────────────────
# Driver Admin Endpoints
# ─────────────────────────────────────────────────────────────────────────────

@router.post("/drivers", response_model=AdminAccountCreatedResponse, status_code=status.HTTP_201_CREATED)
def create_driver_account(
    req: CreateDriverRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()

    if req.generate_password or not req.password:
        chosen_password = _generate_secure_password()
    else:
        chosen_password = req.password

    # Prevent duplicate Firebase Auth accounts
    try:
        fb_auth.get_user_by_email(req.email)
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"An account with email '{req.email}' already exists in Firebase Authentication.",
        )
    except HTTPException:
        raise
    except Exception:
        pass

    broker_id = (req.broker_id or "").strip() or None
    broker_name: Optional[str] = None
    if broker_id:
        broker_snap = db.collection("Broker").document(broker_id).get()
        if not broker_snap.exists:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Assigned Broker '{broker_id}' does not exist.",
            )
        b_data = broker_snap.to_dict() or {}
        broker_name = b_data.get("companyName") or b_data.get("name") or "Assigned Broker"

    is_blocked = req.status == "blocked"
    is_available = bool(req.vehicle_available and not is_blocked)

    try:
        user_record = fb_auth.create_user(
            email=req.email,
            password=chosen_password,
            display_name=req.name.strip(),
            email_verified=req.auto_verify_email,
            disabled=is_blocked,
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to create Firebase Auth account for driver: {str(e)}",
        )

    uid = user_record.uid

    try:
        fb_auth.set_custom_user_claims(uid, {"role": "Driver", "admin_created": True})

        driver_doc = {
            "uid": uid,
            "driver_id": uid,
            "driverId": uid,
            "name": req.name.strip(),
            "driver_name": req.name.strip(),
            "email": req.email,
            "phone": req.phone.strip(),
            "cnic": (req.cnic or "").strip(),
            "licenseNumber": (req.license_number or "").strip(),
            "role": "Driver",
            "vehicle_type": req.vehicle_type,
            "vehicleType": req.vehicle_type,
            "vehicle_number": req.vehicle_number.strip().upper(),
            "vehicleNumber": req.vehicle_number.strip().upper(),
            "vehicle_available": is_available,
            "is_available": is_available,
            "truck_details_completed": True,
            "onboarding_completed": True,
            "broker_id": broker_id,
            "brokerId": broker_id,
            "broker_name": broker_name,
            "request_status": "accepted" if broker_id else None,
            "availability_status": "offline",
            "is_online": False,
            "manual_offline": False,
            "status": "blocked" if is_blocked else ("active" if req.auto_verify_email else "unverified"),
            # NEVER assign fake GPS coordinates; live location is populated when driver logs in
            "driver_latitude": None,
            "driver_longitude": None,
            "driver_rating": 0.0,
            "rating": 0.0,
            "total_trips": 0,
            "completed_trips": 0,
            "cancelled_trips": 0,
            "total_reviews": 0,
            "created_by_admin": True,
            "created_by_admin_uid": admin_ctx["uid"],
            "email_verified": req.auto_verify_email,
            "email_verified_by_admin": req.auto_verify_email,
            "verification_status": "Verified" if req.auto_verify_email else "Waiting for Verification",
            "createdAt": fb_firestore.SERVER_TIMESTAMP,
            "created_at": fb_firestore.SERVER_TIMESTAMP,
            "updatedAt": fb_firestore.SERVER_TIMESTAMP,
            "updated_at": fb_firestore.SERVER_TIMESTAMP,
        }

        db.collection("Driver").document(uid).set(driver_doc)

        if broker_id:
            db.collection("Broker").document(broker_id).collection("DriverNetwork").document(uid).set(
                {**driver_doc, "addedAt": fb_firestore.SERVER_TIMESTAMP}
            )
            _recompute_broker_vehicle_types(db, broker_id)

        _write_audit_log(
            db,
            admin_ctx,
            "ADMIN_CREATED_DRIVER",
            "Driver",
            uid,
            {
                "email": req.email,
                "vehicleType": req.vehicle_type,
                "vehicleNumber": req.vehicle_number.strip().upper(),
                "brokerId": broker_id,
                "emailVerified": req.auto_verify_email,
            },
        )
    except Exception as e:
        try:
            fb_auth.delete_user(uid)
        except Exception:
            pass
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Failed to initialize Driver profile in Firestore: {str(e)}",
        )

    return AdminAccountCreatedResponse(
        success=True,
        uid=uid,
        role="Driver",
        email=req.email,
        email_verified=req.auto_verify_email,
        temporary_password=chosen_password,
        message=f"Driver account '{req.name.strip()}' created with Firebase Authentication and Firestore profile.",
    )


@router.patch("/drivers/{driver_id}", response_model=AdminActionResponse)
def update_driver_account(
    driver_id: str,
    req: UpdateDriverRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    driver_ref = db.collection("Driver").document(driver_id)
    snap = driver_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Driver document not found.")

    existing = snap.to_dict() or {}
    old_broker_id = existing.get("broker_id") or existing.get("brokerId")

    update_payload: Dict[str, Any] = {
        "updatedAt": fb_firestore.SERVER_TIMESTAMP,
        "updated_at": fb_firestore.SERVER_TIMESTAMP,
    }

    if req.name is not None:
        update_payload["name"] = req.name.strip()
        update_payload["driver_name"] = req.name.strip()
    if req.phone is not None:
        update_payload["phone"] = req.phone.strip()
    if req.cnic is not None:
        update_payload["cnic"] = req.cnic.strip()
    if req.license_number is not None:
        update_payload["licenseNumber"] = req.license_number.strip()
    if req.vehicle_type is not None:
        update_payload["vehicle_type"] = req.vehicle_type
        update_payload["vehicleType"] = req.vehicle_type
    if req.vehicle_number is not None:
        vn = req.vehicle_number.strip().upper()
        update_payload["vehicle_number"] = vn
        update_payload["vehicleNumber"] = vn
        update_payload["truck_details_completed"] = True
        update_payload["onboarding_completed"] = True

    auth_disabled: Optional[bool] = None
    if req.status is not None:
        if req.status == "blocked":
            update_payload["status"] = "blocked"
            update_payload["availability_status"] = "offline"
            update_payload["vehicle_available"] = False
            update_payload["is_available"] = False
            auth_disabled = True
        elif req.status == "offline":
            update_payload["status"] = "offline"
            update_payload["availability_status"] = "offline"
            update_payload["vehicle_available"] = False
            update_payload["is_available"] = False
            auth_disabled = False
        else:
            update_payload["status"] = "active"
            update_payload["availability_status"] = "online"
            update_payload["vehicle_available"] = True if req.vehicle_available is None else req.vehicle_available
            update_payload["is_available"] = update_payload["vehicle_available"]
            auth_disabled = False
    elif req.vehicle_available is not None:
        update_payload["vehicle_available"] = req.vehicle_available
        update_payload["is_available"] = req.vehicle_available
        update_payload["availability_status"] = "online" if req.vehicle_available else "offline"

    new_broker_id = old_broker_id
    if req.clear_broker:
        new_broker_id = None
        update_payload["broker_id"] = None
        update_payload["brokerId"] = None
        update_payload["broker_name"] = None
        update_payload["request_status"] = None
    elif req.broker_id is not None and req.broker_id.strip():
        target_b = req.broker_id.strip()
        broker_snap = db.collection("Broker").document(target_b).get()
        if not broker_snap.exists:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail=f"Target Broker '{target_b}' does not exist.",
            )
        b_data = broker_snap.to_dict() or {}
        new_broker_id = target_b
        update_payload["broker_id"] = target_b
        update_payload["brokerId"] = target_b
        update_payload["broker_name"] = b_data.get("companyName") or b_data.get("name") or "Assigned Broker"
        update_payload["request_status"] = "accepted"

    # Update Auth state
    try:
        auth_kwargs: Dict[str, Any] = {}
        if auth_disabled is not None:
            auth_kwargs["disabled"] = auth_disabled
        if "name" in update_payload:
            auth_kwargs["display_name"] = update_payload["name"]
        if auth_kwargs:
            fb_auth.update_user(driver_id, **auth_kwargs)
    except Exception as e:
        logger.warning(f"Auth update notice for driver {driver_id}: {e}")

    driver_ref.set(update_payload, merge=True)

    # Sync Broker DriverNetwork subcollection(s)
    if old_broker_id and old_broker_id != new_broker_id:
        try:
            db.collection("Broker").document(old_broker_id).collection("DriverNetwork").document(driver_id).delete()
            _recompute_broker_vehicle_types(db, old_broker_id)
        except Exception as e:
            logger.warning(f"Old DriverNetwork cleanup notice: {e}")

    if new_broker_id:
        merged_driver = {**existing, **update_payload}
        merged_driver.pop("updatedAt", None)
        merged_driver.pop("updated_at", None)
        db.collection("Broker").document(new_broker_id).collection("DriverNetwork").document(driver_id).set(
            {
                **merged_driver,
                "updatedAt": fb_firestore.SERVER_TIMESTAMP,
                "updated_at": fb_firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
        _recompute_broker_vehicle_types(db, new_broker_id)

    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_UPDATED_DRIVER",
        "Driver",
        driver_id,
        {k: v for k, v in update_payload.items() if k not in ("updatedAt", "updated_at")},
    )

    return AdminActionResponse(
        success=True,
        uid=driver_id,
        disabled=auth_disabled,
        message="Driver profile and broker fleet assignment updated successfully.",
    )


@router.post("/drivers/{driver_id}/reset-password", response_model=AdminActionResponse)
def reset_driver_password(
    driver_id: str,
    req: ResetPasswordRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    driver_ref = db.collection("Driver").document(driver_id)
    snap = driver_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Driver not found.")

    temp_pwd: Optional[str] = None
    reset_link: Optional[str] = None

    try:
        user_record = fb_auth.get_user(driver_id)
        if req.new_password or req.generate_password:
            temp_pwd = req.new_password or _generate_secure_password()
            fb_auth.update_user(driver_id, password=temp_pwd)

        if req.generate_reset_link and user_record.email:
            reset_link = fb_auth.generate_password_reset_link(user_record.email)
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to reset driver password: {str(e)}",
        )

    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_RESET_DRIVER_PASSWORD",
        "Driver",
        driver_id,
        {"method": "temporary_password" if temp_pwd else "reset_link"},
    )

    return AdminActionResponse(
        success=True,
        uid=driver_id,
        temporary_password=temp_pwd,
        reset_link=reset_link,
        message="Driver password updated securely. Never stored in database.",
    )


@router.delete("/drivers/{driver_id}", response_model=AdminActionResponse)
def delete_driver_account(
    driver_id: str,
    force: bool = Query(False, description="Allow deletion even if active trip exists"),
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    db = _get_db()
    driver_ref = db.collection("Driver").document(driver_id)
    snap = driver_ref.get()
    if not snap.exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Driver not found.")

    existing = snap.to_dict() or {}
    broker_id = existing.get("broker_id") or existing.get("brokerId")

    active_orders = _count_active_orders(db, ["assigned_driver_id", "assignedDriverId", "driver_id"], driver_id)
    if active_orders > 0 and not force:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"Driver has {active_orders} active trip(s). Complete trip or deactivate driver first.",
        )

    if broker_id:
        try:
            db.collection("Broker").document(broker_id).collection("DriverNetwork").document(driver_id).delete()
            _recompute_broker_vehicle_types(db, broker_id)
        except Exception as e:
            logger.warning(f"DriverNetwork delete notice for {driver_id}: {e}")

    _delete_subcollections(
        driver_ref,
        ["ReceivedOffers", "DriverTrips", "Reviews", "Notifications", "fcmTokens"],
    )
    driver_ref.delete()

    try:
        fb_auth.delete_user(driver_id)
    except Exception as e:
        logger.warning(f"Auth deletion notice for driver {driver_id}: {e}")

    _write_audit_log(
        db,
        admin_ctx,
        "ADMIN_DELETED_DRIVER",
        "Driver",
        driver_id,
        {"brokerId": broker_id, "activeOrdersAtDeletion": active_orders, "ordersPreserved": True},
    )

    return AdminActionResponse(
        success=True,
        uid=driver_id,
        message="Driver account deleted. Historical trip and review records preserved.",
    )


@router.post("/shippers", response_model=AdminAccountCreatedResponse, status_code=status.HTTP_201_CREATED)
def create_shipper_account(
    req: CreateShipperRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Creates an Admin-managed User (Shipper) account with emailVerified=True."""
    db = _get_db()

    if req.generate_password or not req.password:
        chosen_password = _generate_secure_password()
        temp_pwd: Optional[str] = chosen_password
    else:
        chosen_password = req.password
        temp_pwd = None

    try:
        fb_auth.get_user_by_email(req.email)
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=f"An account with email '{req.email}' already exists in Firebase Authentication.",
        )
    except HTTPException:
        raise
    except Exception:
        pass

    try:
        user_record = fb_auth.create_user(
            email=req.email,
            password=chosen_password,
            display_name=req.name.strip(),
            email_verified=req.auto_verify_email,
            disabled=False,
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=f"Failed to create Firebase Auth user: {str(e)}",
        )

    uid = user_record.uid
    user_doc = {
        "uid": uid,
        "user_id": uid,
        "name": req.name.strip(),
        "email": req.email,
        "phone": req.phone.strip(),
        "role": "User",
        "status": "active",
        "email_verified": bool(req.auto_verify_email),
        "admin_created": True,
        "created_by": admin_ctx.get("uid", ""),
        "created_at": fb_firestore.SERVER_TIMESTAMP,
        "updated_at": fb_firestore.SERVER_TIMESTAMP,
    }

    try:
        db.collection("User").document(uid).set(user_doc, merge=True)
    except Exception as e:
        try:
            fb_auth.delete_user(uid)
        except Exception:
            pass
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Failed to write Firestore User document: {str(e)}",
        )

    _write_audit_log(
        db,
        admin_ctx,
        "CREATE_USER",
        "User",
        uid,
        {"name": req.name.strip(), "email": req.email, "admin_created": True},
    )

    return AdminAccountCreatedResponse(
        success=True,
        uid=uid,
        role="User",
        email=req.email,
        email_verified=bool(req.auto_verify_email),
        temporary_password=temp_pwd,
        message=f"User account created for {req.name.strip()} ({req.email}).",
    )


@router.get("/users/{uid}/auth-status", response_model=AdminActionResponse)
def get_account_auth_status(
    uid: str,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Safely returns non-sensitive Auth flags (emailVerified, disabled). Never returns passwords."""
    _get_db()
    try:
        user_record = fb_auth.get_user(uid)
        return AdminActionResponse(
            success=True,
            uid=user_record.uid,
            email_verified=bool(user_record.email_verified),
            disabled=bool(user_record.disabled),
            message="Auth metadata retrieved.",
        )
    except Exception as e:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Firebase Auth record not found for {uid}: {str(e)}",
        )


# ─────────────────────────────────────────────────────────────────────────────
# Endpoints that replace the never-deployed Cloud Functions (audit APP-09).
# Cloud Functions need the Blaze plan; these run on the existing free Render
# service with the same checks as admin_panel/functions/index.js.
# ─────────────────────────────────────────────────────────────────────────────

@router.post("/admins/claim", response_model=AdminActionResponse)
def set_admin_claim(
    payload: SetAdminClaimRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Grants admin custom claims + Admins doc. Superadmin callers only."""
    if str(admin_ctx.get("role", "")).lower() != "superadmin":
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Only a superadmin can grant admin privileges.",
        )
    db = _get_db()
    target_uid = payload.target_uid.strip()
    try:
        fb_auth.get_user(target_uid)
    except Exception:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="No Firebase Auth account exists for that UID.",
        )

    fb_auth.set_custom_user_claims(target_uid, {"admin": True, "role": payload.role})
    db.collection("Admins").document(target_uid).set(
        {
            "uid": target_uid,
            "email": (payload.email or "").strip(),
            "displayName": (payload.display_name or "").strip() or "Admin User",
            "role": payload.role,
            "status": "active",
            "updatedAt": fb_firestore.SERVER_TIMESTAMP,
        },
        merge=True,
    )
    _write_audit_log(db, admin_ctx, "SET_ADMIN_CLAIM", "Admins", target_uid,
                     {"role": payload.role, "email": payload.email or ""})
    return AdminActionResponse(
        success=True,
        uid=target_uid,
        message=f"Admin privileges ({payload.role}) granted. The user must sign out and in again.",
    )


@router.post("/notifications/broadcast", response_model=BroadcastNotificationResponse)
def send_broadcast_notification(
    payload: BroadcastNotificationRequest,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Records a SystemNotifications entry and fans it out to recipients' inboxes."""
    db = _get_db()
    title = payload.title.strip()
    message = payload.message.strip()
    _, notif_ref = db.collection("SystemNotifications").add({
        "title": title,
        "message": message,
        "targetAudience": payload.target_audience,
        "sentBy": admin_ctx.get("email", ""),
        "sentByUid": admin_ctx.get("uid", ""),
        "sentAt": fb_firestore.SERVER_TIMESTAMP,
        "status": "sent",
    })

    roles = {
        "all": ["User", "Broker", "Driver"],
        "users": ["User"],
        "brokers": ["Broker"],
        "drivers": ["Driver"],
    }[payload.target_audience]

    total_sent = 0
    for role in roles:
        recipient_ids = [d.id for d in db.collection(role).select([]).stream()]
        for i in range(0, len(recipient_ids), 400):
            batch = db.batch()
            for rid in recipient_ids[i:i + 400]:
                notif_id = f"broadcast_{notif_ref.id}_{rid}"
                batch.set(
                    db.collection(role).document(rid).collection("Notifications").document(notif_id),
                    {
                        "id": notif_id,
                        "title": title,
                        "body": message,
                        "subtitle": message,
                        "type": "admin_broadcast",
                        "order_id": "",
                        "order_no": "",
                        "chat_id": "",
                        "sender_id": admin_ctx.get("uid", ""),
                        "sender_name": "TruckLink AI Admin",
                        "recipient_id": rid,
                        "recipient_role": role,
                        "is_read": False,
                        "timestamp": fb_firestore.SERVER_TIMESTAMP,
                        "created_at": fb_firestore.SERVER_TIMESTAMP,
                    },
                    merge=True,
                )
                total_sent += 1
            batch.commit()

    _write_audit_log(db, admin_ctx, "BROADCAST_NOTIFICATION_SENT", "SystemNotifications",
                     notif_ref.id, {"title": title, "targetAudience": payload.target_audience,
                                    "totalSent": total_sent})
    return BroadcastNotificationResponse(success=True, notification_id=notif_ref.id, total_sent=total_sent)


@router.delete("/shippers/{uid}", response_model=AdminActionResponse)
def delete_shipper_account(
    uid: str,
    admin_ctx: Dict[str, Any] = Depends(verify_admin_token),
):
    """Deletes a Shipper profile, its private subcollections and Auth account.
    Root Orders and Reviews are preserved as business history."""
    db = _get_db()
    user_ref = db.collection("User").document(uid)
    if not user_ref.get().exists:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Shipper not found.")

    _delete_subcollections(user_ref, ["Requests", "Notifications", "fcmTokens", "SavedAddresses"])
    user_ref.delete()
    try:
        fb_auth.delete_user(uid)
    except Exception as e:
        logger.warning(f"Auth deletion notice for shipper {uid}: {e}")

    _write_audit_log(db, admin_ctx, "ADMIN_DELETED_SHIPPER", "User", uid, {"ordersPreserved": True})
    return AdminActionResponse(
        success=True,
        uid=uid,
        message="Shipper account and credentials deleted. Order history preserved.",
    )
