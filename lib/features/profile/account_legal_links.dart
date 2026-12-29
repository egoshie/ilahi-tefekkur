import 'package:flutter/material.dart';
import '../../l10n/language.dart';
import '../paywall/legal_document.dart';

class AccountLegalLinks extends StatelessWidget {
  const AccountLegalLinks({super.key});
  @override
  Widget build(BuildContext context) => Wrap(
        alignment: WrapAlignment.center,
        children: [
          for (final privacy in [true, false])
            TextButton(
              onPressed: () {
                FocusScope.of(context).unfocus();
                Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => LegalDocument(privacy: privacy)));
              },
              child: Text(privacy
                  ? context.l10n.privacyPolicy
                  : context.l10n.termsOfUse),
            ),
        ],
      );
}
