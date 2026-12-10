"""
ml/api/firestore_errors.py

Recognises Firestore "daily quota used up" failures so every admin route reports
them the same way (HTTP 429 with a plain-language message).
"""
import re

QUOTA_MESSAGE = (
    "Firebase's free daily limit has been reached, so this can't be loaded right now. "
    "It resets around 12-1 PM Pakistan time."
)
ADMIN_CHECK_QUOTA_MESSAGE = (
    "Firebase's free daily limit has been reached, so your admin access can't be checked right now. "
    "Nothing is wrong with your account. The limit resets around 12-1 PM Pakistan time."
)


def is_quota_error(exc: BaseException) -> bool:
    """True for Firestore 'RESOURCE_EXHAUSTED' / HTTP 429 (daily quota used up)."""
    text = str(exc).lower()
    return (
        type(exc).__name__ in ("ResourceExhausted", "TooManyRequests")
        or "resource_exhausted" in text
        or "quota exceeded" in text
        or re.search(r"\b429\b", text) is not None
    )
