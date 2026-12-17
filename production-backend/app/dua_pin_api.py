"""Staged FastAPI adapter. Disabled by default; never trusts SDK completion."""
import ipaddress
import logging
import os
import re
import secrets
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import PlainTextResponse
from sqlalchemy import text
from sqlalchemy.exc import DBAPIError, SQLAlchemyError

from app.database import engine
from app.security import require_firebase_identity
from app.pin_signature import verify_callback

router = APIRouter(prefix="/v1", tags=["huzur-dua-pins"])
logger = logging.getLogger("huzur.pins")


def _networks():
    try:
        return tuple(ipaddress.ip_network(value.strip(), strict=True)
                     for value in os.environ.get("HUZUR_PIN_UNITY_CIDRS", "").split(",")
                     if value.strip())
    except ValueError:
        return ()


def configured():
    networks = _networks()
    return (os.environ.get("HUZUR_DUA_PIN_ENABLED") == "1"
            and len(os.environ.get("HUZUR_PIN_UNITY_SECRET", "")) >= 16
            and bool(networks) and all(net.prefixlen > 0 for net in networks))


def pin_ready(connection):
    if not configured():
        return False
    return bool(connection.execute(text("""
        SELECT to_regclass('huzur_active_pins') IS NOT NULL
          AND to_regprocedure('huzur_pin_begin(text,uuid,text)') IS NOT NULL
          AND to_regprocedure('huzur_pin_issue(text,text,text)') IS NOT NULL
          AND to_regprocedure('huzur_pin_status(text,text)') IS NOT NULL
          AND to_regprocedure('huzur_pin_accept_verified(text,text)') IS NOT NULL
    """)).scalar_one())


ERRORS = {
    "post_unavailable": 404, "not_found": 404, "intent_unavailable": 409,
    "already_pinned": 409, "pending_intent": 409, "daily_limit": 429,
    "community_restricted": 403, "duplicate_order": 409,
}


def _run(statement, parameters):
    try:
        with engine.begin() as connection:
            if not pin_ready(connection):
                raise HTTPException(503, "Pin service unavailable")
            return connection.execute(text(statement), parameters).scalar_one()
    except DBAPIError as exc:
        original = exc.orig
        code = getattr(original, "sqlstate", None) or getattr(original, "pgcode", None)
        diag = getattr(original, "diag", None)
        message = getattr(diag, "message_primary", None)
        if code == "P0001" and message in ERRORS:
            raise HTTPException(ERRORS[message], message) from None
        logger.warning("Pin database operation failed")
        raise HTTPException(503, "Pin service unavailable") from None
    except SQLAlchemyError:
        logger.warning("Pin database operation failed")
        raise HTTPException(503, "Pin service unavailable") from None


def _intent(value):
    if not re.fullmatch(r"[a-f0-9]{48}", value):
        raise HTTPException(404, "not_found")
    return value


@router.post("/dua/posts/{post_id}/pin")
def begin_pin(post_id: UUID, identity: dict = Depends(require_firebase_identity)):
    return _run("SELECT huzur_pin_begin(:uid, CAST(:post AS uuid), :id)",
                {"uid": identity["uid"], "post": str(post_id), "id": secrets.token_hex(24)})


@router.post("/dua/pins/{intent}/status")
def pin_status(intent: str, identity: dict = Depends(require_firebase_identity)):
    return _run("SELECT huzur_pin_status(:uid, :id)",
                {"uid": identity["uid"], "id": _intent(intent)})


@router.post("/dua/pins/{intent}/ad")
def issue_pin_ad(intent: str, identity: dict = Depends(require_firebase_identity)):
    return {"sid": _run("SELECT huzur_pin_issue(:uid, :id, :sid)",
                       {"uid": identity["uid"], "id": _intent(intent),
                        "sid": secrets.token_hex(24)})}


@router.get("/dua/pins/unity/redeem", include_in_schema=False)
def unity_redeem(request: Request):
    if not configured():
        return PlainTextResponse("Unavailable", status_code=503)
    # Trust only the server's peer address (or a correctly configured trusted
    # reverse proxy). Never parse arbitrary X-Forwarded-For headers here.
    try:
        peer = ipaddress.ip_address(request.client.host if request.client else "")
    except ValueError:
        return PlainTextResponse("Forbidden", status_code=403)
    if not any(peer in net for net in _networks()):
        return PlainTextResponse("Forbidden", status_code=403)
    if len(request.scope.get("query_string", b"")) > 1024:
        return PlainTextResponse("Invalid callback", status_code=400)
    try:
        sid, digest = verify_callback(request.query_params.multi_items(),
                                      os.environ["HUZUR_PIN_UNITY_SECRET"])
    except ValueError:
        return PlainTextResponse("Invalid callback", status_code=403)
    try:
        _run("SELECT huzur_pin_accept_verified(:sid, :digest)", {"sid": sid, "digest": digest})
    except HTTPException as exc:
        return PlainTextResponse(str(exc.detail), status_code=exc.status_code)
    return PlainTextResponse("1")
