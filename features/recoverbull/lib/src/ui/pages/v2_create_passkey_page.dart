import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/context_localizations.dart';
import '../widgets/recoverbull_widgets.dart';
import 'vault_provider_selection_page.dart';

/// Starts a passkey-protected (version 2) backup: there is no PIN or password
/// stage, and the provider is chosen before the operating-system ceremony.
class V2CreatePasskeyPage extends StatelessWidget {
  /// Forwarded so the OS ceremony only starts after the same passphrase
  /// acknowledgement the v1 form required.
  final bool passphraseWarningAccepted;

  const V2CreatePasskeyPage({
    super.key,
    this.passphraseWarningAccepted = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: RecoverBullAppBar(title: context.loc.recoverbullSecureBackup),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 50,
              child: Center(
                child: BullText(
                  context.loc.recoverbullPasskeyBackupIntro,
                  textAlign: TextAlign.center,
                  style: context.bullType.caption.copyWith(
                    color: context.bull.textMuted,
                  ),
                  maxLines: 3,
                ),
              ),
            ),
            const Gap(12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                border: Border.all(color: context.bull.onSurface),
                borderRadius: BorderRadius.circular(context.bullShapes.card),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BullOptionsTag(text: context.loc.recoverbullPasskeyBackupTag),
                  const Gap(16),
                  BullText(
                    context.loc.recoverbullPasskeyBackupBody,
                    style: context.bullType.body,
                    maxLines: 6,
                  ),
                ],
              ),
            ),
            const Spacer(),
            Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).size.height * 0.05,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  BullButton.primary(
                    label: context.loc.recoverbullCreatePasskeyBackup,
                    textStyle: context.bullType.subtitle.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    onPressed: () => unawaited(
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => VaultProviderSelectionPage(
                            usePasskey: true,
                            passphraseWarningAccepted:
                                passphraseWarningAccepted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const Gap(8),
                  BullButton.secondary(
                    label: context.loc.recoverbullUsePinInstead,
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const Gap(16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
