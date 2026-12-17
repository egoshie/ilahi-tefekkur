import hashlib
import hmac
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "app"))
from pin_signature import verify_callback


class SignatureTests(unittest.TestCase):
    secret = "synthetic-test-secret-not-production"

    def signed(self):
        values = {"sid": "a" * 48, "oid": "order-1", "productid": "dua_pin_v1"}
        canonical = ",".join(f"{k}={values[k]}" for k in sorted(values))
        values["hmac"] = hmac.new(self.secret.encode(), canonical.encode(), hashlib.md5).hexdigest()
        return list(values.items())

    def test_valid_and_order_independent(self):
        self.assertEqual(verify_callback(self.signed()[::-1], self.secret),
                         ("a" * 48, hashlib.sha256(b"unity:order-1").hexdigest()))

    def test_invalid_variants(self):
        original = self.signed()
        for bad in (original + [original[0]], original[:-1],
                    [(k, "other" if k == "productid" else v) for k, v in original],
                    [(k, "b" * 48 if k == "sid" else v) for k, v in original],
                    [(k, "0" * 32 if k == "hmac" else v) for k, v in original]):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                verify_callback(bad, self.secret)
        with self.assertRaises(ValueError):
            verify_callback(original, "")
