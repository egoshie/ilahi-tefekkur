import '../../core/theme/crystal_ink.dart';
import '../../l10n/language.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AiPrivacyConsent {
  static const guest = 'guest:local';

  static const String freeQuestionQuotaKey =
      'huzur_dini_asistan_free_questions_v1';

  static String _consentKey(String uid) => 'huzur_ai_gemini_consent_v3_$uid';

  static String _acceptedAtKey(String uid) =>
      'huzur_ai_gemini_consent_accepted_at_v3_$uid';

  static Future<bool> hasConsent(String uid) async {
    final preferences = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 8));
    return preferences.getBool(_consentKey(uid)) ?? false;
  }

  static Future<bool> ensureConsent(
    BuildContext context,
    String uid,
  ) async {
    if (await hasConsent(uid)) return true;
    if (!context.mounted) return false;

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _AiGeminiConsentDialog(),
    );

    if (accepted != true) return false;

    await setConsent(uid, true).timeout(const Duration(seconds: 10));
    return true;
  }

  static Future<void> setConsent(String uid, bool enabled) async {
    final preferences = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 8));

    if (!await preferences.setBool(_consentKey(uid), enabled)) {
      throw StateError('Consent write failed');
    }
    await preferences.remove('huzur_ai_gemini_consent_v2_$uid');
    await preferences.remove('huzur_ai_gemini_consent_accepted_at_v2_$uid');
    await preferences.remove('huzur_ai_gemini_consent_v1_$uid');
    await preferences.remove('huzur_ai_gemini_consent_accepted_at_v1_$uid');

    if (enabled) {
      await preferences.setString(
        _acceptedAtKey(uid),
        DateTime.now().toUtc().toIso8601String(),
      );
    } else {
      await preferences.remove(_acceptedAtKey(uid));
    }
  }

  static Future<void> clearForAccount(String uid) async {
    final preferences = await SharedPreferences.getInstance()
        .timeout(const Duration(seconds: 8));
    await preferences.remove(_consentKey(uid));
    await preferences.remove(_acceptedAtKey(uid));
    await preferences.remove('huzur_ai_gemini_consent_v2_$uid');
    await preferences.remove('huzur_ai_gemini_consent_accepted_at_v2_$uid');
    await preferences.remove('huzur_ai_gemini_consent_v1_$uid');
    await preferences.remove('huzur_ai_gemini_consent_accepted_at_v1_$uid');
    await preferences.remove(freeQuestionQuotaKey);
  }
}

class _AiGeminiConsentDialog extends StatefulWidget {
  const _AiGeminiConsentDialog();

  @override
  State<_AiGeminiConsentDialog> createState() => _AiGeminiConsentDialogState();
}

class _AiGeminiConsentDialogState extends State<_AiGeminiConsentDialog> {
  bool _checked = false;

  @override
  Widget build(BuildContext context) {
    const amber = CrystalInk.champagne;

    return Dialog(
      backgroundColor: CrystalInk.slate,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(26),
        side: BorderSide(color: amber.withValues(alpha: 0.30)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.privacy_tip_outlined,
                color: amber,
                size: 30,
              ),
              const SizedBox(height: 14),
              Text(
                context.l10n.aiDataSharingConsent,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.toGenerateAnAnswerHuzurSends,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                context.l10n.providersMayProcessTechnicalDataSuch,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                context.l10n.doNotSendPasswordsIdNumbers,
                style: const TextStyle(
                  color: Color(0xFFFFDCA0),
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                value: _checked,
                onChanged: (value) {
                  setState(() => _checked = value ?? false);
                },
                activeColor: amber,
                checkColor: Colors.black,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  context.l10n.iUnderstandAndExplicitlyConsentTo,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  context.l10n.iCanWithdrawConsentLaterIn,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: Text(
                        context.l10n.notNow,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: _checked
                          ? () => Navigator.of(context).pop(true)
                          : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: amber,
                        foregroundColor: Colors.black,
                        disabledBackgroundColor: Colors.white12,
                        disabledForegroundColor: Colors.white38,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      child: Text(
                        context.l10n.accept,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
