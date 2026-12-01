import 'package:bull_ui/bull_ui.dart' show BullContactSupport;
import 'package:flutter/widgets.dart';
import 'package:secrets/secrets.dart' show LegacySeedView;
import 'package:startup/src/data/legacy_rescue_adapter.dart';
import 'package:startup/src/domain/legacy_rescue_ports.dart';
import 'package:startup/src/ui/screens/legacy_rescue_screen.dart';

/// The terminal rescue, wired to the real storage adapter.
///
/// Composition supplies only the app's support action and any extra
/// localization delegates a pre-router mount needs. The feature builds its own
/// native rescue opener and its own sealed viewer, so the screen cannot be
/// handed a stub by accident.
final class LegacyRescueFeature {
  final Widget _screen;

  const LegacyRescueFeature._(this._screen);

  /// Builds the rescue screen.
  ///
  /// Nothing here takes a path: the native reader resolves the previous
  /// install's storage itself, and the screen never reads a file.
  static LegacyRescueFeature mount({
    required BullContactSupport onContactSupport,
    List<LocalizationsDelegate<dynamic>> extraLocalizations = const [],
  }) {
    return LegacyRescueFeature._(
      LegacyRescueScreen(
        rescue: LegacyRescueAdapter(),
        phraseViewer: legacyRescuePhraseViewer,
        onContactSupport: onContactSupport,
        extraLocalizations: extraLocalizations,
      ),
    );
  }

  Widget screen() => _screen;
}

/// Paints one revealed recovery phrase of this feature's own sealed handle.
///
/// A handle of any other type renders nothing, so the screen cannot be talked
/// into showing foreign material and no cast is unchecked. The words are
/// painted by the package's sealed widget and never reach the host's state, its
/// semantics tree or a log line. There is no passphrase value and no copy
/// action here: the phrase is the whole value this rescue serves.
Widget legacyRescuePhraseViewer(
  BuildContext context,
  LegacyRescuePhrase phrase,
) {
  if (phrase is! LegacyRescuedPhrase) return const SizedBox.shrink();
  return LegacySeedView(seed: phrase.seed);
}
