from types import SimpleNamespace
from unittest import TestCase
from unittest.mock import Mock
from uuid import uuid4

from verified_apple_owner import BUNDLE, PRODUCTS, OwnerError, verify_owner


class AppleOwnerTests(TestCase):
    def setUp(self):
        self.token = str(uuid4())
        self.verifier = Mock()
        self.owner = Mock(return_value='account')
        self.tokens = Mock(return_value=self.token)

    def check(self, **changes):
        fields = dict(bundleId=BUNDLE, environment='Sandbox', originalTransactionId='123',
                      productId='com.ilahi.tefekkur.monthly', type='Auto-Renewable Subscription',
                      inAppOwnershipType='PURCHASED', revocationDate=None, isUpgraded=False,
                      appAccountToken=None)
        tx = SimpleNamespace(**{**fields, **changes})
        self.verifier.verify_and_decode_signed_transaction.return_value = tx
        self.assertIs(verify_owner(verifier=self.verifier, signed_transaction='mock-signed',
                                   uid='account', environment='Sandbox',
                                   owner_for=self.owner, token_for=self.tokens), tx)

    def test_tokenless_only_for_existing_same_owner(self):
        for product, product_type in PRODUCTS.items():
            self.check(productId=product, type=product_type)
        self.owner.assert_called_with('Sandbox', '123')
        self.tokens.assert_not_called()
        self.owner.return_value = None
        with self.assertRaisesRegex(OwnerError, 'legacy_claim_requires_review'):
            self.check()
        self.check(appAccountToken=self.token)
        self.owner.return_value = 'other'
        for token in [None, self.token]:
            with self.assertRaisesRegex(OwnerError, 'purchase_already_bound'):
                self.check(appAccountToken=token)

    def test_bad_token_cannot_fall_back_to_absence(self):
        for token in ['', 'invalid', str(uuid4())]:
            with self.assertRaisesRegex(OwnerError, 'purchase_account_mismatch'):
                self.check(appAccountToken=token)

    def test_no_owner_lookup_for_unverified_or_ineligible_claims(self):
        for key, value in [('environment', 'Production'), ('bundleId', 'other'),
                           ('productId', 'other'), ('type', 'Non-Consumable'),
                           ('isUpgraded', True), ('revocationDate', 123),
                           ('originalTransactionId', ''), ('inAppOwnershipType', 'FAMILY_SHARED')]:
            with self.assertRaisesRegex(OwnerError, 'invalid_transaction_claims'):
                self.check(**{key: value})
        self.verifier.verify_and_decode_signed_transaction.side_effect = ValueError('bad signature')
        with self.assertRaisesRegex(ValueError, 'bad signature'):
            self.check()
        self.owner.assert_not_called()

    def test_failure_is_not_an_unowned_record(self):
        self.owner.side_effect = ConnectionError('offline')
        with self.assertRaises(ConnectionError):
            self.check(appAccountToken=self.token)
