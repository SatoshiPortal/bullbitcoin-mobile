import 'dart:io';

import 'package:bull_ui/bull_ui.dart' show BullContactSupport;
import 'package:flutter/widgets.dart';
import 'package:secrets/secrets.dart' show LegacySeedView;
import 'package:startup/src/data/legacy_labels_adapter.dart';
import 'package:startup/src/data/legacy_rescue_adapter.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';
import 'package:startup/src/l10n.dart';
import 'package:startup/src/ui/screens/legacy_rescue_screen.dart';

/// The terminal rescue, wired to the real storage adapters.
///
/// Composition supplies only the application directories the previous install
/// saved into, the app's support action and any extra localization delegates a
/// pre-router mount needs. The feature builds its own file transport, its own
/// native rescue opener, its own labels capture and its own sealed viewer, so
/// the screen cannot be handed a stub by accident.
final class LegacyRescueFeature {
  final Widget _screen;

  const LegacyRescueFeature._(this._screen);

  /// Builds the rescue screen over this device's legacy storage paths.
  ///
  /// The paths match the background admission: the legacy database under the
  /// documents directory, and the coordination directory and labels database
  /// under application support.
  static LegacyRescueFeature mount({
    required Directory documents,
    required Directory support,
    required BullContactSupport onContactSupport,
    List<LocalizationsDelegate<dynamic>> extraLocalizations = const [],
  }) {
    final rescue = LegacyRescueAdapter();
    final labels = LegacyLabelsAdapter(documents: documents, support: support);
    return LegacyRescueFeature._(
      LegacyRescueScreen(
        rescue: rescue,
        labelsSnapshot: labels,
        labelsSave: labels,
        labelsVerify: labels,
        secretViewer: legacyRescueSecretViewer,
        onContactSupport: onContactSupport,
        extraLocalizations: extraLocalizations,
      ),
    );
  }

  Widget screen() => _screen;

  /// Builds the rescue's terminal screen when a directory it needs cannot be
  /// resolved.
  ///
  /// The branch must stay inside the rescue: the generic init error screen
  /// advises a reinstall, which this cohort's data cannot survive. Nothing is
  /// read here, because there is no resolved path to read from; the retry
  /// asks the composition to resolve the directories again.
  static LegacyRescueFeature unavailable({
    required VoidCallback onRetry,
    required BullContactSupport onContactSupport,
    List<LocalizationsDelegate<dynamic>> extraLocalizations = const [],
  }) => LegacyRescueFeature._(
    LegacyRescueUnavailableScreen(
      onRetry: onRetry,
      onContactSupport: onContactSupport,
      extraLocalizations: extraLocalizations,
    ),
  );
}

/// Paints one legacy seed only when it is this feature's own sealed handle.
///
/// A handle of any other type renders nothing, so the screen cannot be talked
/// into showing foreign material and no cast is unchecked. The seed's words,
/// passphrase and raw hex are painted by the package's sealed widget and never
/// reach the host's state, its semantics tree or a log line. The card's live
/// capture-protection permission is handed on unchanged, so the passphrase copy
/// action rechecks it when it is delivered.
Widget legacyRescueSecretViewer(
  BuildContext context,
  LegacyRescueSecret secret,
  bool Function() canCopyPassphrase,
) {
  if (secret is! LegacyRescuedSeedSecret) return const SizedBox.shrink();
  return LegacySeedView(
    seed: secret.seed,
    passphraseLabel: context.loc.rescuePassphrase,
    passphraseCopyLabel: context.loc.rescuePassphraseCopy,
    passphraseCopiedMessage: context.loc.rescuePassphraseCopied,
    canCopyPassphrase: canCopyPassphrase,
    showPassphrase: true,
    bytesLabel: context.loc.rescueRecoverySeedHex,
  );
}
