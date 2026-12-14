"""Cross-language invariants for the Unity bridge in the shipping target."""
from pathlib import Path
import json
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class RewardReleaseTests(unittest.TestCase):
    def test_placement_privacy_and_one_shot_native_completion(self):
        swift = read("ios/Runner/AppDelegate.swift")
        service = read("lib/core/services/quran_rewarded_ad_service.dart")
        self.assertIn("gameId = '800527360'", service)
        self.assertIn("placementId = 'BP_Rewarded_iOS'", service)
        request = swift.split("private final class RewardRequest:", 1)[1].split("@main", 1)[0]
        self.assertIn('placement = "BP_Rewarded_iOS"', request)
        for api in ("setUserConsent(false)", "setUserOptOut(true)", "setNonBehavioral(true)"):
            self.assertIn("UnityAds." + api, swift)
        self.assertIn('guard !loading, id == placement', request)
        self.assertIn('.showCompletionStateCompleted ? "earned" : "skipped"', request)
        self.assertLess(request.index("self.reply = nil"), request.index("send(code)"))
        self.assertIn("self.timeout?.cancel()", request)
        self.assertIn("self.rewardRequest == nil", swift)
        for method in ("loadRewarded", "showRewarded"):
            self.assertIn(f"invokeMethod<String>('{method}', placementId)", service)
        for forbidden in ("serverId", "setServerId", "currentUid", "coordinate"):
            self.assertNotIn(forbidden, service + request)

    def test_no_launch_or_widget_ads_and_ad_reporting_in_all_locales(self):
        for source in (read("lib/main.dart"), read("lib/core/services/app_startup_service.dart"),
                       read("lib/core/services/quran_background_audio_service.dart")):
            for method in ("UnityAds.", "QuranRewardedAdService.prepare(", ".showReward("):
                self.assertNotIn(method, source)
        for widget in (ROOT / "ios/HuzurWidget").rglob("*.swift"):
            self.assertNotIn("UnityAds", widget.read_text())
        for screen in ("ai_huzur/ai_huzur_screen", "sacred_texts/sacred_texts_screen",
                       "rewards/huzur_rewards"):
            self.assertIn("AdInformationButton()", read(f"lib/features/{screen}.dart"))
        for code in ("tr", "en", "ar"):
            t = json.loads(read(f"lib/l10n/app_{code}.arb"))
            self.assertIn("Unity", t["adTargeting"])
            self.assertTrue(t["reportAd"] and t["rewardPrompt"])
        for name in ("privacy", "eula", "support"):
            self.assertIn("Huzur Ödülleri", read(f"docs/{name}.html"))

    def test_read_only_build_queries_cannot_archive_or_upload(self):
        source = read(".github/workflows/build_ios_ipa.yml")
        metadata, signed = source.split("\n  build-ios:", 1)
        self.assertIn('before "$key" 1.0.0 "$CANDIDATE"', metadata)
        self.assertNotIn("xcodebuild", metadata)
        self.assertNotIn("altool", metadata)
        guard = signed.split("runs-on:", 1)[0]
        for condition in ("!inputs.check_apple_catalog", "!inputs.check_apple_status",
                          "inputs.check_unused_build == ''"):
            self.assertIn(condition, guard)
