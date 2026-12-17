"""Strict Unity S2S callback validation; no client reward authority."""
import hashlib
import hmac
import re

PRODUCT = "dua_pin_v1"


def verify_callback(pairs, secret):
    if not isinstance(secret, str) or len(secret) < 16:
        raise ValueError("Callback unavailable")
    if len(pairs) != 4 or len({k for k, _ in pairs}) != 4:
        raise ValueError("Invalid callback")
    values = dict(pairs)
    if set(values) != {"sid", "oid", "productid", "hmac"}:
        raise ValueError("Invalid callback")
    if (values["productid"] != PRODUCT
            or not re.fullmatch(r"[a-f0-9]{48}", values["sid"])
            or not re.fullmatch(r"[A-Za-z0-9_-]{1,160}", values["oid"])
            or not re.fullmatch(r"[a-fA-F0-9]{32}", values["hmac"])):
        raise ValueError("Invalid callback")
    canonical = ",".join(f"{k}={values[k]}" for k in ("oid", "productid", "sid"))
    expected = hmac.new(secret.encode(), canonical.encode(), hashlib.md5).hexdigest()
    if not hmac.compare_digest(expected, values["hmac"].lower()):
        raise ValueError("Invalid signature")
    digest = hashlib.sha256(("unity:" + values["oid"]).encode()).hexdigest()
    return values["sid"], digest
