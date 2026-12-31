"""No Apple or VDS writes. All HTTP results below are local fixtures."""
import subprocess
import unittest
from pathlib import Path
from unittest.mock import patch
import check_ios204_release as gate
from check_pin_readiness import ready

ROOT = Path(__file__).resolve().parents[1]
SHA = "a" * 40
VERSION = "version: 1.0.0+204\n"
META = dict(GITHUB_REPOSITORY="egoshie/ilahi-tefekkur", GITHUB_EVENT_NAME="workflow_dispatch",
            GITHUB_REF="refs/heads/feature/crystal-204-dua-rewarded", GITHUB_SHA=SHA,
            IOS204_DEFERRED_S2S_SHA=SHA)
PINS = dict(phase="live", build="199.99.99", verified_pair=True, game_id="800527360",
            capability="s2s-v2", placement="BP_Rewarded_iOS")
OFF = dict(purpose="share-v1", platform="ios", phase="off", ready=False)
OK = dict(status="ok", database="ok")


class Ios204(unittest.TestCase):
    def test_manual_exact_commit_only(self):
        self.assertTrue(gate.deferred(META, VERSION))
        self.assertFalse(gate.deferred({}, VERSION))
        for change in ({k: "wrong"} for k in [*META, "PILOT_SHA"]):
            with self.assertRaises(ValueError):
                gate.deferred({**META, **change}, VERSION)
        for sha in ["a"*39, "A"*40, SHA+" ", SHA+"0", "x"*40]:
            with self.assertRaises(ValueError):
                gate.deferred(dict(META, GITHUB_SHA=sha, IOS204_DEFERRED_S2S_SHA=sha), VERSION)
        for v in ("version: 1.0.0+205", VERSION+VERSION):
            with self.assertRaises(ValueError):
                gate.deferred(META, v)

    def passes(self, deferred, share, health=OK, pins=PINS):
        responses = {"/health": health, "/v1/dua/pins/readiness": pins, "/v1/dua/sharing/readiness": share}
        try:
            return ready(gate.check(deferred, responses.__getitem__))
        except ValueError:
            return False

    def test_mode_truth_table(self):
        self.assertTrue(self.passes(True, OFF))
        self.assertFalse(self.passes(False, OFF))
        for phase in ("live", "pilot"):
            on = dict(OFF, phase=phase, ready=True)
            self.assertTrue(self.passes(False, on))
            self.assertFalse(self.passes(True, on))
        for mode in [True, False]:
            for k in OFF:
                self.assertFalse(self.passes(mode, {n: v for n, v in OFF.items() if n != k}))
            for v in ("false", "true", 0, 1, None, [], {}):
                for phase in ("off", "live", "pilot"):
                    self.assertFalse(self.passes(mode, dict(OFF, phase=phase, ready=v)))
            for change in (dict(phase="live"), dict(phase="pending"), dict(ready=True),
                           dict(platform="unknown"), dict(purpose="other")):
                self.assertFalse(self.passes(mode, dict(OFF, **change)))
            target = OFF if mode else dict(OFF, phase="live", ready=True)
            for k in OK:
                self.assertFalse(self.passes(mode, target, dict(OK, **{k: "unhealthy"})))
            for k in PINS:
                self.assertFalse(self.passes(mode, target, pins=dict(PINS, **{k: None})))

    def test_http_is_strict(self):
        self.assertEqual(gate.parse(b'{}', "200", "application/json; charset=utf-8"), {})
        for status in ("201", "301", "302", "307", "404", "500"):
            with self.assertRaises(ValueError):
                gate.parse(b'{}', status, "application/json")
        for malformed in (b'[]', b'{', b'<html>', b'\xff', b'{"x":1,"x":2}', b'{"x":NaN}', b' '*2049+b'{}'):
            with self.assertRaises(ValueError):
                gate.parse(malformed, "200", "application/json")
        with self.assertRaises(ValueError):
            gate.parse(b'{}', "200", "text/plain")
        with patch.object(gate.subprocess, 'run', side_effect=subprocess.TimeoutExpired("curl",12)) as call:
            with self.assertRaises(subprocess.TimeoutExpired):
                gate.check(True)
            cmd = call.call_args.args[0]
            for flag in ["--insecure", "-k", "-L", "--location"]:
                self.assertNotIn(flag, cmd)
            self.assertEqual(cmd[cmd.index("--proto")+1], "=https")

    def test_ios205_scope_and_phase(self):
        fields = dict(GITHUB_REF="refs/heads/feature/crystal-205-ios-accounts",
                      GITHUB_REPOSITORY=gate.REPO, GITHUB_SHA=SHA,
                      GITHUB_EVENT_NAME="workflow_dispatch", IOS205_SHA=SHA)
        source = "version: 1.0.0+205"
        self.assertFalse(gate.ios205(fields, source))
        self.assertTrue(gate.ios205(dict(fields, IOS205_SHARING_OFF="true"), source))
        for key in [*fields, "IOS204_DEFERRED_S2S_SHA", "PILOT_SHA", "IOS205_SHARING_OFF"]:
            with self.assertRaises(ValueError):
                gate.ios205({**fields, key: "wrong"}, source)
        for bad in (VERSION, source+"\n"+source, "version: 1.0.0+206"):
            with self.assertRaises(ValueError):
                gate.ios205(fields, bad)
        for bad in ("", SHA[:-1], SHA.upper(), SHA + "1"):
            with self.assertRaises(ValueError):
                gate.ios205(dict(fields, IOS205_SHA=bad, GITHUB_SHA=bad), source)

    def test_ios206_scope_and_phase(self):
        fields = dict(GITHUB_REF="refs/heads/feature/crystal-206-ios-community",
                      GITHUB_REPOSITORY=gate.REPO, GITHUB_SHA=SHA,
                      GITHUB_EVENT_NAME="workflow_dispatch", IOS206_SHA=SHA)
        source = "version: 1.0.0+206"
        self.assertFalse(gate.ios206(fields, source))
        self.assertTrue(gate.ios206(dict(fields, IOS206_SHARING_OFF="true"), source))
        for key in [*fields, "IOS204_DEFERRED_S2S_SHA", "PILOT_SHA", "IOS206_SHARING_OFF"]:
            with self.assertRaises(ValueError):
                gate.ios206({**fields, key: "wrong"}, source)
        for bad in (VERSION, source+"\n"+source, "version: 1.0.0+205","version: 1.0.0+207"):
            with self.assertRaises(ValueError):
                gate.ios206(fields, bad)
        for bad in ("", SHA[:-1], SHA.upper(), SHA + "1"):
            with self.assertRaises(ValueError):
                gate.ios206(dict(fields, IOS206_SHA=bad, GITHUB_SHA=bad), source)

    def test_ios207_scope_and_phase(self):
        fields = dict(GITHUB_REF="refs/heads/feature/crystal-207-ios-community",
                      GITHUB_REPOSITORY=gate.REPO, GITHUB_SHA=SHA,
                      GITHUB_EVENT_NAME="workflow_dispatch", IOS207_SHA=SHA)
        source = "version: 1.0.0+207"
        self.assertFalse(gate.ios207(fields, source))
        with self.assertRaises(ValueError):
            gate.ios207(dict(fields, IOS207_SHARING_OFF="true"), source)
        for key in [*fields, "IOS204_DEFERRED_S2S_SHA", "PILOT_SHA", "IOS207_SHARING_OFF"]:
            with self.assertRaises(ValueError):
                gate.ios207({**fields, key: "wrong"}, source)
        for bad in (VERSION, source+"\n"+source, "version: 1.0.0+205","version: 1.0.0+208"):
            with self.assertRaises(ValueError):
                gate.ios207(fields, bad)
        for bad in ("", SHA[:-1], SHA.upper(), SHA + "1"):
            with self.assertRaises(ValueError):
                gate.ios207(dict(fields, IOS207_SHA=bad, GITHUB_SHA=bad), source)

    def test_ios208_scope_and_phase(self):
        fields = dict(GITHUB_REF="refs/heads/feature/crystal-208-ios-comments",
                      GITHUB_REPOSITORY=gate.REPO, GITHUB_SHA=SHA,
                      GITHUB_EVENT_NAME="workflow_dispatch", IOS208_SHA=SHA)
        source = "version: 1.0.0+208"
        self.assertFalse(gate.ios208(fields, source))
        with self.assertRaises(ValueError):
            gate.ios208(dict(fields, IOS208_SHARING_OFF="true"), source)
        for key in [*fields, "IOS204_DEFERRED_S2S_SHA", "PILOT_SHA", "IOS208_SHARING_OFF"]:
            with self.assertRaises(ValueError):
                gate.ios208({**fields, key: "wrong"}, source)
        for bad in (VERSION, source+"\n"+source, "version: 1.0.0+205","version: 1.0.0+209"):
            with self.assertRaises(ValueError):
                gate.ios208(fields, bad)
        for bad in ("", SHA[:-1], SHA.upper(), SHA + "1"):
            with self.assertRaises(ValueError):
                gate.ios208(dict(fields, IOS208_SHA=bad, GITHUB_SHA=bad), source)

    def test_207_requires_live_even_for_internal_checks(self):
        for phase in ("off", "pilot", "live"):
            snapshots = {"/health": OK, "/v1/dua/pins/readiness": PINS,
                         "/v1/dua/sharing/readiness": dict(OFF, phase=phase, ready=phase != "off")}
            if phase == "live":
                self.assertTrue(ready(gate.check(False, snapshots.__getitem__,live_only=True)))
            else:
                with self.assertRaises(ValueError):
                    gate.check(False,snapshots.__getitem__,live_only=True)

    def test_workflow_boundaries(self):
        base = ROOT / ".github/workflows"
        self.assertNotIn("\n  push:", (base/"android_apk.yml").read_text())
        wf = (base/"build_ios_ipa.yml").read_text()
        self.assertIn("default: ''", wf.split("ios208_sha:")[1].split("check_unused_build:")[0])
        self.assertIn("IOS208_SHA: ${{ inputs.ios208_sha }}", wf)
        check = "python3 -I tools/check_ios204_release.py --ios-build 208 | python3 -I tools/check_pin_readiness.py --ios-build 208"
        self.assertNotIn("ios204_deferred_s2s_sha", wf)
        self.assertEqual(wf.count("git/ref/heads/$GITHUB_REF_NAME"), 2)
        self.assertEqual(wf.count(check),2)
        self.assertLess(wf.index(check), wf.index("security create-keychain"))
        self.assertLess(wf.rindex(check), wf.index("xcrun altool"))
        self.assertEqual(wf.count("--upload-app"), 1)
        self.assertIn("<string>app-store-connect</string>", wf)
        self.assertNotIn("testFlightInternalTestingOnly", wf)
