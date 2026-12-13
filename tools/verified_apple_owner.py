"""Ownership check for integration inside the existing FastAPI ledger transaction.

The caller supplies an Apple SignedDataVerifier configured for this app and
environment, and locked database lookups. This function does not grant Premium,
create a binding, or replace fresh Apple status and moderation checks at posting.
"""
from uuid import UUID

BUNDLE = "com.ilahi.tefekkur.ilahiTefekkur"
PRODUCTS = {
    "com.ilahi.tefekkur.monthly": "Auto-Renewable Subscription",
    "com.ilahi.tefekkur.annual": "Auto-Renewable Subscription",
    "com.ilahi.tefekkur.lifetime_access": "Non-Consumable",
}


class OwnerError(ValueError):
    pass


def _value(value):
    return getattr(value, "value", value)


def _uuid(value):
    try:
        token = UUID(str(value))
    except ValueError:
        raise OwnerError("purchase_account_mismatch") from None
    if token.int == 0 or str(token) != str(value).lower():
        raise OwnerError("purchase_account_mismatch")
    return token


def verify_owner(*, verifier, signed_transaction, uid, environment, owner_for, token_for):
    """Return the Apple transaction for subsequent verification, or raise.

    uid comes from verified Firebase Auth. Never use an HTTP field to select
    the verifier, trusted environment, owner, account token, or claim policy.
    owner_for(environment, original_id) must distinguish unbound (None) from
    deleted/reserved/invalid owners, and propagate DB errors.
    """
    if not isinstance(uid, str) or not uid.strip() or environment not in ("Production", "Sandbox"):
        raise OwnerError("invalid_session")
    if not isinstance(signed_transaction, str) or not 0 < len(signed_transaction) <= 32768:
        raise OwnerError("invalid_signed_transaction")
    tx = verifier.verify_and_decode_signed_transaction(signed_transaction)
    original = tx.originalTransactionId
    if (tx.bundleId != BUNDLE or _value(tx.environment) != environment
            or not isinstance(original, str) or not original.isascii() or not original.isdecimal()
            or not 0 < len(original) <= 32 or original.startswith("0")
            or tx.productId not in PRODUCTS or _value(tx.type) != PRODUCTS[tx.productId]
            or _value(tx.inAppOwnershipType) != "PURCHASED"
            or tx.revocationDate is not None or tx.isUpgraded not in (None, False)):
        raise OwnerError("invalid_transaction_claims")
    owner = owner_for(environment, original)
    if owner is not None and owner != uid:
        raise OwnerError("purchase_already_bound")
    if tx.appAccountToken is None:
        if owner != uid:
            raise OwnerError("legacy_claim_requires_review")
    elif _uuid(tx.appAccountToken) != _uuid(token_for(uid)):
        raise OwnerError("purchase_account_mismatch")
    return tx
