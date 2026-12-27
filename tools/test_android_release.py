import unittest
from pathlib import Path
import xml.etree.ElementTree as ET

from android_release import check_signers, check_config, digest, PACKAGE


class IdentityTests(unittest.TestCase):
    def test_two_builds_require_exact_same_certificate(self):
        pins = {"SHA-1": "AB"*20, "SHA-256": "CD"*32}
        report = "\n".join(f"Signer #1 certificate {alg} digest: {value.lower()}" for alg, value in pins.items())
        check_signers(report, pins)
        check_signers(report + '\nVerified using v3 scheme: true', pins)
        for other in (report.replace('cd','00'), report.replace('ab','01'),
                      report+"\n"+report, report+"\nAndroid Debug", ''):
            with self.assertRaises(ValueError):
                check_signers(other, pins)

    def test_oauth_match(self):
        pin = digest(':'.join(['aa']*20),40)
        info = dict(android_client_info=dict(package_name=PACKAGE), mobilesdk_app_id="test")
        config = dict(project_info=dict(project_id="fixture",project_number="100"),
                      client=[dict(client_info=info, oauth_client=[])])
        for kind in [3,1]:
            with self.assertRaises(ValueError):
                check_config(config, config, pin)
            config["client"][0]["oauth_client"].append(
                dict(client_id="stub.apps.googleusercontent.com",client_type=kind,
                     android_info=dict(package_name=PACKAGE,certificate_hash=pin)))
        check_config(config, config, pin)
        with self.assertRaises(ValueError):
            check_config(config, config, 'B'*40)


    def test_release_compares_two_independent_builds(self):
        root = Path(__file__).resolve().parents[1]
        flow = (root / '.github/workflows/android_apk.yml').read_text()
        builds = flow.split('flutter build apk --release')
        self.assertEqual(len(builds), 3)
        self.assertIn("flutter clean", builds[1])
        self.assertIn('cmp "$RUNNER_TEMP/first-signers" "$RUNNER_TEMP/final-signers"', flow)
        self.assertLess(flow.index('cmp "$RUNNER_TEMP/first-signers"'), flow.index('actions/upload-artifact'))

    def test_verified_certificate_comes_from_each_signed_apk(self):
        root = Path(__file__).resolve().parents[1]
        flow = (root / '.github/workflows/android_apk.yml').read_text()
        check = (root / 'tools/VerifiedApkSigner.java').read_text()
        self.assertIn('tools/VerifiedApkSigner.java "$output" "$dir/cert"', flow)
        self.assertIn('apksigner verify --verbose --print-certs "$output"',flow)
        self.assertIn('new ApkVerifier.Builder(new File(args[0])).build().verify()',check)
        self.assertIn('MessageDigest.isEqual(der, Files.readAllBytes(Path.of(args[1])))',check)
        self.assertIn('getSignerCertificates().size() != 1',check)
        self.assertIn('isVerifiedUsingV3Scheme()',check)
        self.assertIn('isVerifiedUsingV2Scheme()',check)
        self.assertIn('android debug',check)

    def test_widget_update_and_lock_screen_contract(self):
        root = Path(__file__).resolve().parents[1]
        android = root / 'android/app/src/main'
        name = '{http://schemas.android.com/apk/res/android}name'
        xml = ET.parse(android / 'AndroidManifest.xml')
        hourly = next(r for r in xml.findall('application/receiver')
                      if r.get(name) == '.HourlyVerseReceiver')
        events = [item.get(name) for item in hourly.findall('intent-filter/action')]
        for event in ('BOOT_COMPLETED', 'MY_PACKAGE_REPLACED'):
            self.assertIn('android.intent.action.' + event, events)
        receiver = (android / 'kotlin/com/ilahi/tefekkur/HourlyVerseReceiver.kt').read_text()
        self.assertLess(receiver.index('prefs.getBoolean("pinned"'), receiver.index('schedule(context, true)'))
        self.assertIn("pushUpdateAll",receiver)
        self.assertIn("cancel(777)",receiver)
        for old in ("POST_NOTIFICATIONS", ".notify(", "cancelAll", "NotificationCompat"):
            self.assertNotIn(old,receiver)
        swift = (root / 'ios/HuzurWidget/HuzurWidget.swift').read_text()
        for family in ['.accessoryRectangular','.accessoryInline','.systemSmall','.systemMedium']:
            self.assertIn(family, swift)
        bridge = (root / 'ios/Runner/AppDelegate.swift').read_text()
        for item in ['hourly_language', 'hourly_manual_offset', 'hourly_order', 'group.com.ilahi.tefekkur']:
            self.assertIn(item, swift)
            self.assertIn(item, bridge)
        self.assertIn('WidgetCenter.shared.reloadAllTimelines()',bridge)
