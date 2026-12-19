import unittest
from pathlib import Path
from check_pin_readiness import ready


class Readiness(unittest.TestCase):
    def test_require_live_provider_pair(self):
        verified = dict(build="199.99.99", phase="live", verified_pair=True,
                        capability="s2s-v2", game_id="800527360",
                        placement="BP_Rewarded_iOS")
        self.assertTrue(ready(verified))
        for key in verified:
            self.assertFalse(ready({**verified, key: None}))
        for delta in (dict(phase="pilot"), dict(verified_pair="true"),
                      dict(placement="other"), dict(build="100.0.3")):
            self.assertFalse(ready({**verified, **delta}))

    def test_release_gate_is_before_signing_and_not_in_read_only_job(self):
        workflow = (Path(__file__).resolve().parents[1] /
                    '.github/workflows/build_ios_ipa.yml').read_text()
        check = workflow.index("tools/check_pin_readiness.py")
        self.assertLess(workflow.index("Require validation and unsigned"), check)
        self.assertLess(check, workflow.index("security create-keychain"))
        self.assertNotIn('HUZUR_PIN_PILOT', workflow)
