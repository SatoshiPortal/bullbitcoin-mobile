import 'package:bb_mobile/generated/novlang/novlang_settings_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:novlang/novlang.dart';

void main() {
  test('wallet deletion uses the Settings page vocabulary', () async {
    const en = Locale('en');
    final apple = await NovlangSettingsLocalizationsDelegate(
      NovlangPolicy.apple,
    ).load(en);
    final normal = await NovlangSettingsLocalizationsDelegate(
      NovlangPolicy.none,
    ).load(en);
    expect(
      apple.walletDeletionErrorOngoingSwaps,
      'You cannot delete a wallet with ongoing transfers.',
    );
    expect(
      normal.walletDeletionErrorOngoingSwaps,
      'You cannot delete a wallet with ongoing swaps.',
    );
  });
}
