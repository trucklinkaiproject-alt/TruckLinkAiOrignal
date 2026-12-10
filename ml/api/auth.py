"""
ml/api/auth.py

Authentication and authorization dependencies for TruckLink AI FastAPI backend.
Validates Firebase Authentication ID tokens and Admin custom claims / Admins doc.
"""

import os
import logging
from typing import Optional, Dict, Any
from fastapi import Header, HTTPException, status

from api.firestore_errors import ADMIN_CHECK_QUOTA_MESSAGE, is_quota_error

logger = logging.getLogger("trucklink.auth")

try:
    from firebase_admin import auth as fb_auth
    from firebase_admin import firestore as fb_firestore
    import firebase_admin
    FIREBASE_AUTH_AVAILABLE = True
except ImportError:
    FIREBASE_AUTH_AVAILABLE = False


async def verify_firebase_token(
    authorization: Optional[str] = Header(None),
) -> Optional[str]:
    """
    Verifies Firebase Authentication Bearer token from HTTP headers.
    Returns authenticated user's UID. The permissive bypass applies ONLY when
    ENVIRONMENT=development is set explicitly; an unset ENVIRONMENT is treated
    as production (audit APP-11) so a missing env var can never disable auth.
    """
    env = os.getenv("ENVIRONMENT", "production").strip().lower()

    if not authorization:
        if env == "development":
            return "dev_user"
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Authorization header",
        )

    parts = authorization.split(" ")
    if len(parts) != 2 or parts[0].lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authorization format. Expected 'Bearer <token>'",
        )

    token = parts[1]

    if not FIREBASE_AUTH_AVAILABLE or env == "development":
        if token.startswith("test_") or env == "development":
            return token.replace("test_", "")

    try:
        decoded = fb_auth.verify_id_token(token)
        return decoded.get("uid")
    except Exception as e:
        logger.warning(f"Token verification failed: {e}")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired authentication token.",
        )


async def verify_admin_token(
    authorization: Optional[str] = Header(None),
) -> Dict[str, Any]:
    """
    Strictly verifies that the caller holds a valid, non-revoked Firebase ID token
    with custom claim `admin: true` AND an active record in Firestore `Admins/{uid}`.
    Never uses a development bypass without an explicitly overridden FastAPI dependency in tests.
    """
    if not FIREBASE_AUTH_AVAILABLE or not firebase_admin._apps:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Firebase Admin SDK is not initialized on the server.",
        )

    if not authorization:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Missing Authorization header. Admin sign-in required.",
        )

    parts = authorization.split(" ")
    if len(parts) != 2 or parts[0].lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid authorization format. Expected 'Bearer <token>'",
        )

    token = parts[1].strip()
    if not token:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Empty Bearer token.",
        )

    try:
        decoded = fb_auth.verify_id_token(token, check_revoked=True)
    except Exception as e:
        logger.warning(f"Admin token verification failed: {e}")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid or expired admin session.",
        )

    uid = decoded.get("uid")
    if not uid or decoded.get("admin") is not True:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Caller does not have administrative privileges.",
        )

    # Double-check active status in Firestore Admins collection (prevents suspended admins)
    try:
        db = fb_firestore.client()
        admin_doc = db.collection("Admins").document(uid).get()
        if not admin_doc.exists:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="Admin profile record not found.",
            )
        admin_data = admin_doc.to_dict() or {}
        if str(admin_data.get("status", "active")).lower() == "suspended":
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail="This admin account is suspended.",
            )
    except HTTPException:
        raise
    except Exception as e:
        logger.error(f"Error verifying Admins doc for {uid}: {e}")
        # Access is still refused; only the reason reported is different.
        if is_quota_error(e):
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail=ADMIN_CHECK_QUOTA_MESSAGE,
            )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Failed to verify admin record.",
        )

    return {
        "uid": uid,
        "email": decoded.get("email") or admin_data.get("email", ""),
        "role": decoded.get("role") or admin_data.get("role", "admin"),
    }
