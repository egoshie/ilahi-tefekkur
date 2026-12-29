"""Check the files used by the shipping iOS workflow before signing."""
import json
import plistlib
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def plist(relative):
    return plistlib.loads((ROOT / relative).read_bytes())


class ReleaseTests(unittest.TestCase):
    def test_runner_widget_and_release_files_agree(self):
        source = (ROOT / "pubspec.yaml").read_text()
        version = re.search(r"(?m)^version: (\S+)$", source)[1]
        marketing, build = version.split("+")
        workflow = (ROOT / ".github/workflows/build_ios_ipa.yml").read_text()
        for token in (version, f"Huzur-{marketing}-{build}.ipa",
                      f"huzur-symbols/{build}", f"Huzur-{build}-Dart-Symbols"):
            self.assertIn(token, workflow)
        for target in ("Runner", "HuzurWidget"):
            info = plist(f"ios/{target}/Info.plist")
            self.assertEqual(info["CFBundleVersion"], "$(FLUTTER_BUILD_NUMBER)")
            self.assertEqual(info["CFBundleShortVersionString"], "$(FLUTTER_BUILD_NAME)")
        settings = (ROOT / "ios/Runner.xcodeproj/project.pbxproj").read_text()
        for number in re.findall(r'CURRENT_PROJECT_VERSION = "?([^";]+)', settings):
            self.assertIn(number, (build, "$(FLUTTER_BUILD_NUMBER)"))
        for doc in ("docs/privacy.html", "docs/eula.html"):
            self.assertIn(version, (ROOT / doc).read_text())
            self.assertIn(doc, source)
        self.assertIn(version, (ROOT / "lib/features/paywall/liquid_glass_paywall.dart").read_text())

    def test_permissions_entitlements_and_privacy(self):
        info = plist("ios/Runner/Info.plist")
        runner = plist("ios/Runner/Runner.entitlements")
        widget = plist("ios/HuzurWidget/HuzurWidget.entitlements")
        groups = "com.apple.security.application-groups"
        self.assertEqual(runner[groups], widget[groups])
        self.assertIn("Default", runner["com.apple.developer.applesignin"])
        self.assertEqual(runner["aps-environment"], "production")
        self.assertIn("audio", info["UIBackgroundModes"])
        permissions = {k for k in info if k.endswith("UsageDescription")}
        self.assertTrue({"NSLocationWhenInUseUsageDescription",
                         "NSUserTrackingUsageDescription",
                         "NSPhotoLibraryUsageDescription",
                         "NSPhotoLibraryAddUsageDescription"} <= permissions)
        for locale in ("tr", "en", "ar"):
            strings = (ROOT / f"ios/Runner/{locale}.lproj/InfoPlist.strings").read_text()
            for key in permissions:
                self.assertIn(f'"{key}"', strings)
        for target in ("Runner", "HuzurWidget"):
            manifest = plist(f"ios/{target}/PrivacyInfo.xcprivacy")
            self.assertTrue(manifest["NSPrivacyAccessedAPITypes"])
        types = plist("ios/Runner/PrivacyInfo.xcprivacy")["NSPrivacyCollectedDataTypes"]
        self.assertTrue(all(row["NSPrivacyCollectedDataTypePurposes"] for row in types))
        keys = {row["NSPrivacyCollectedDataType"] for row in types}
        for name in ("UserID", "PurchaseHistory", "OtherUserContent"):
            self.assertIn("NSPrivacyCollectedDataType" + name, keys)

    def test_translations_and_arguments(self):
        def messages(code):
            data = json.loads((ROOT / f"lib/l10n/app_{code}.arb").read_text())
            return {k: v for k, v in data.items() if not k.startswith("@")}

        baseline = messages("tr")
        for code in ("en", "ar"):
            translated = messages(code)
            self.assertEqual(baseline.keys(), translated.keys())
            for key, value in translated.items():
                self.assertTrue(value.strip(), (code, key))
                args = r"\{(\w+)\}"
                self.assertEqual(set(re.findall(args, baseline[key])),
                                 set(re.findall(args, value)), (code, key))

    def test_native_storekit_purchase_and_restore(self):
        source = (ROOT / "lib/core/services/pricing_and_premium_service.dart").read_text()
        native = (ROOT / "ios/Runner/AppDelegate.swift").read_text()
        for method in ("purchasePremiumProduct", "managePremiumSubscriptions",
                       "verifiedPremiumEntitlements", "syncPremiumPurchases"):
            self.assertIn(method, source)
            self.assertIn(method, native)
        self.assertIn("product.purchase(options: [.appAccountToken(token)])", native)
        self.assertNotIn("product.purchase()", native)
        self.assertIn("AppStore.showManageSubscriptions", native)
        self.assertIn("StoreKit.Transaction.currentEntitlements", native)
        self.assertIn("case .verified", native)
        self.assertNotIn("_api.verifyPremiumTransaction", source)
        self.assertNotIn("_api.getPremiumAccountToken", source)
        self.assertNotIn("_iap.buyNonConsumable", source)

    def test_native_transaction_lifecycle_and_community_proof(self):
        swift = (ROOT / "ios/Runner/AppDelegate.swift").read_text()
        service = (ROOT / "lib/core/services/pricing_and_premium_service.dart").read_text()
        api = (ROOT / "lib/core/services/huzur_api_service.dart").read_text()
        self.assertEqual(swift.count("StoreKit.Transaction.updates"), 1)
        self.assertNotIn("_iap.purchaseStream", service)
        for guard in ("StoreKit.Transaction.unfinished", "tx.productID == id",
                      "tx.revocationDate == nil", "!tx.isUpgraded", ".inGracePeriod",
                      "status.renewalInfo", "renewal.gracePeriodExpirationDate",
                      "current.id == tx.id", "verification.jwsRepresentation",
                      "worker.cancel()", "reply = nil", "premiumEntitlementsChanged"):
            self.assertIn(guard, swift)
        for identifier in ("monthly", "annual", "lifetime_access"):
            self.assertIn("com.ilahi.tefekkur." + identifier, swift)
            self.assertIn("com.ilahi.tefekkur." + identifier, service)
        sync = api.split("syncPurchases(", 1)[1].split("duaAuthorPreview(", 1)[0]
        self.assertLess(sync.index("communityProof("), sync.index("verifyPremiumTransaction("))
        self.assertIn("await publishWithCommunityProof(", sync)
        self.assertIn("allowLegacyClaim: false", sync)
        self.assertNotIn("/v1/dua/posts",sync)
        proof = api.split("static Future<Map<String, dynamic>> publishWithCommunityProof(",1)[1]
        self.assertLess(proof.index("matchesCommunityEntitlement("), proof.index("return publish()"))
        self.assertEqual(proof.count("publish()"), 1)
        post = api.split("postingHeaders(String uid)", 1)[1].split("// Only a refusal",1)[0]
        self.assertIn("_accountHeaders(expectedUid: uid)",post)
        for forbidden in ("playStatus(", "localPostingAccess", "PremiumService", "isPremium"):
            self.assertNotIn(forbidden,post)
        self.assertIn("creditId: creditId",post)
        self.assertIn("X-Huzur-Share-Credit",api)
        self.assertIn("await postingHeaders(expectedUid!)",api)
        self.assertEqual(post.count("_duaAuthenticatedPost("), 3)
        self.assertEqual(post.count("$_share/posts"), 1)
        for call in ["syncPurchases(", "communityProof(", "verifyPremiumTransaction(", "publishWithCommunityProof("]:
            self.assertNotIn(call,post)
        self.assertEqual(swift.count("try await AppStore.sync()"), 1)
        self.assertIn('row[\'verified\'] != true',service)
        self.assertIn('"verified": true',swift)
        self.assertNotIn('"is_premium":', post)

    def test_current_release_legal_and_validation_gates(self):
        for name in ("privacy", "eula"):
            doc = (ROOT / f"docs/{name}.html").read_text()
            self.assertIn("AI Dini Asistan için Apple ile veya doğrulanmış e-posta hesabıyla giriş gerekir", doc)
            self.assertNotIn("AI Dini Asistan için Apple ile giriş zorunludur", doc)
            if name == "privacy":
                for phrase in ("huzurappsupport@gmail.com", "Face ID", "10 dakika", "şifreyi kaydetmez"):
                    self.assertIn(phrase, doc)
            for phrase in ("misafir asistanı", "misafir sorusu", "Misafir geçmişi"):
                self.assertNotIn(phrase, doc)
        build = (ROOT / ".github/workflows/build_ios_ipa.yml").read_text()
        for required in ("huzur_validation.yml", "crystal_ios_compile_check.yml",
                         'head_sha="$GITHUB_SHA"', 'test "$state" = success'):
            self.assertIn(required, build)

    def test_ai_project_region_and_calls(self):
        options = (ROOT / "lib/firebase_options.dart").read_text()
        project = json.loads((ROOT / ".firebaserc").read_text())["projects"]["default"]
        self.assertIn(f"projectId: '{project}'", options)
        service = (ROOT / "lib/features/ai_huzur/assistant_service.dart").read_text()
        screen = (ROOT / "lib/features/ai_huzur/ai_huzur_screen.dart").read_text()
        server = (ROOT / "functions/index.js").read_text()
        self.assertIn('AccountQuestionRewards.reserve', screen)
        self.assertIn('if (uid == null) throw AssistantFailure.session', service)
        region = re.search(r"const REGION = '([^']+)';", server)[1]
        self.assertIn(f"region: '{region}'", service)
        for call in ("getFreeAiQuestionUsage", "reserveFreeAiQuestion",
                     "completeFreeAiQuestion", "releaseFreeAiQuestion"):
            self.assertNotIn(f"'{call}'", screen)
            self.assertIn(f"exports.{call} =", server)


class NativeCatalogTests(unittest.TestCase):
    def test_catalog_is_read_only_and_uses_apple_display_strings(self):
        native = (ROOT / "ios/Runner/AppDelegate.swift").read_text()
        service = (ROOT / "lib/core/services/pricing_and_premium_service.dart").read_text()
        catalog = native.split("private func catalog()", 1)[1].split("private func perform(", 1)[0]
        for required in ("StoreKit.Product.products(for:", "item.displayPrice", "format.currencyCode",
                         "matches(item.id, item.type)", "Storefront.current"):
            self.assertIn(required, catalog)
        self.assertNotIn("purchase(", catalog)
        self.assertIn('call.method == "premiumProductCatalog"', native)
        self.assertIn("'premiumProductCatalog'", service)
        self.assertNotIn("queryProductDetails(", service)
        self.assertNotIn("_iap.isAvailable", service)
        self.assertNotIn("Platform.localeName", service)
