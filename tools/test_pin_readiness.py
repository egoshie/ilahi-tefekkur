import unittest
from pathlib import Path
from check_pin_readiness import ready, pilot_allowed


class Readiness(unittest.TestCase):
    def test_pilot_only_for_explicit_commit_and_manual_dispatch(self):
        sha = 'a' * 40
        meta = dict(GITHUB_EVENT_NAME="workflow_dispatch",
                    GITHUB_REPOSITORY="egoshie/ilahi-tefekkur",
                    GITHUB_REF="refs/heads/feature/crystal-99.99.99-adaptive",
                    GITHUB_SHA=sha)
        self.assertTrue(pilot_allowed(sha, meta))
        self.assertFalse(pilot_allowed(sha, {**meta, "GITHUB_REF": "refs/heads/feature/crystal-200.0-final"}))
        for k in meta:
            self.assertFalse(pilot_allowed(sha, {**meta, k: "wrong"}))
        for wrong in ("", "a", sha + "1", "b" * 40):
            self.assertFalse(pilot_allowed(wrong, meta))

    def test_require_live_provider_pair(self):
        verified = dict(build="199.99.99", phase="live", verified_pair=True,
                        capability="s2s-v2", game_id="800527360",
                        placement="BP_Rewarded_iOS")
        self.assertTrue(ready(verified))
        for key in verified:
            self.assertFalse(ready({**verified, key: None}))
        for delta in (dict(phase="pilot"), dict(verified_pair="true"),
                      dict(placement="other"), dict(build="100.0.3"), dict(build="201"), dict(build="202"), dict(build="203"), dict(build="204"), dict(build="200.0")):
            self.assertFalse(ready({**verified, **delta}))

    def test_release_gate_is_before_signing_and_not_in_read_only_job(self):
        workflow = (Path(__file__).resolve().parents[1] /
                    '.github/workflows/build_ios_ipa.yml').read_text()
        check = workflow.index("tools/check_pin_readiness.py")
        self.assertLess(workflow.index("Require validation and unsigned"), check)
        self.assertLess(check, workflow.index("security create-keychain"))
        self.assertNotIn('HUZUR_PIN_PILOT', workflow)
