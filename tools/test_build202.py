import unittest, pathlib, json, re

ROOT = pathlib.Path(__file__).resolve().parents[1]
def read(p):
    return (ROOT / p).read_text()

class Release206(unittest.TestCase):
    def test_targets(self):
        self.assertIn('version: 1.0.0+206', read('pubspec.yaml'))
        for name in ['build_ios_ipa','crystal_ios_compile_check','huzur_validation','android_apk']:
            self.assertIn('feature/crystal-204-dua-rewarded' if name == 'android_apk' else 'feature/crystal-206-ios-community', read('.github/workflows/'+name+'.yml'))
        for name in ['build_ios_ipa','crystal_ios_compile_check','android_apk']:
            self.assertIn('--dart-define=HUZUR_API_BASE_URL=https://185.246.113.16.nip.io', read('.github/workflows/'+name+'.yml'))
        self.assertIn("BACKEND_RELEASE = '199.99.99'", read('tools/check_pin_readiness.py'))
        self.assertIn("IOS_BUILD = '206'", read('tools/check_pin_readiness.py'))
    def test_android_release(self):
        package = 'com.ilahi.tefekkur'
        self.assertIn('applicationId "'+package+'"', read('android/app/build.gradle'))
        self.assertNotIn('signingConfigs.debug',read('android/app/build.gradle'))
        config=json.loads(read('android/app/google-services.json'))
        self.assertIn(package,[c['client_info']['android_client_info']['package_name'] for c in config['client']])
        self.assertIn(config['project_info']['project_id'], read('lib/firebase_options.dart'))
        self.assertIn('com.google.gms.google-services',read('android/app/build.gradle'))
        self.assertIn('AndroidPlayIntegrityProvider()',read('lib/core/services/app_startup_service.dart'))
        workflow=read('.github/workflows/android_apk.yml')
        self.assertIn('apksigner verify',workflow)
        self.assertNotIn('keytool -genkeypair',workflow)
        self.assertIn('ANDROID_KEYSTORE_BASE64',workflow)
        self.assertIn('Huzur-v204.apk',workflow)
        self.assertIn('steps.upload.outputs.artifact-url',workflow)
        profile=read('lib/features/profile/profile_screen.dart')
        self.assertNotIn('signInWithProvider(GoogleAuthProvider())',profile)
        self.assertIn('signInWithCredential(await _googleCredential(null))',profile)
        self.assertIn('GoogleAuthProvider.credential(idToken:',profile)
        bridge=read('android/app/src/main/kotlin/com/ilahi/tefekkur/GoogleCredentialBridge.kt')
        self.assertIn('GetSignInWithGoogleOption.Builder', bridge)
        self.assertIn('default_web_client_id',bridge)
        self.assertIn('linkWithCredential',profile)
        self.assertIn('tools/android_release.py cert',workflow)
        self.assertIn('tools/android_release.py apk',workflow)
        self.assertIn('reauthenticateWithCredential',profile)
        self.assertNotIn('googleIdToken',profile)
        self.assertNotIn('usesCleartextTraffic="true"',read('android/app/src/main/AndroidManifest.xml'))

