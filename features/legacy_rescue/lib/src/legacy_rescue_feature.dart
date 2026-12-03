import 'dart:async';
import 'dart:io' show Platform;

import 'package:bull_ui/bull_ui.dart' show BullContactSupport;
import 'package:flutter/widgets.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_channel.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_repository_impl.dart';
import 'package:legacy_rescue/src/data/legacy_rescue_transport.dart';
import 'package:legacy_rescue/src/data/legacy_store_claim.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_presence.dart';
import 'package:legacy_rescue/src/public/legacy_rescue.dart';
import 'package:legacy_rescue/src/ui/screens/legacy_rescue_screen.dart';
import 'package:legacy_rescue/src/ui/widgets/legacy_seed_view.dart';

/// The terminal rescue, wired to the real storage adapter.
///
/// Composition supplies only the app's support action and any extra
/// localization delegates a pre-router mount needs. The feature builds its own
/// native rescue opener and its own sealed viewer, so the screen cannot be
/// handed a stub by accident.
final class LegacyRescueFeature {
  final Widget _screen;

  const LegacyRescueFeature._(this._screen);

  /// The rescue screen when this device must be rescued, or null when the
  /// ordinary startup owns it.
  ///
  /// Only an [admitLegacyStore] answering
  /// [LegacyRescuePresence.normal] lets the ordinary startup continue, and a
  /// `legacyCandidate` or a `blocked` store mounts the rescue. An inspection
  /// that fails decides nothing: [present] shows a retry screen and the
  /// inspection runs again when the user asks, so a store this build owns is
  /// never locked out by one failed read and an unreadable previous install is
  /// never silently replaced by a fresh one. A non-Android platform does not
  /// probe at all: the native inspection is unavailable there, which is not
  /// evidence about the user's seeds.
  ///
  /// Nothing else is opened here: the wizard, the app databases and the
  /// reporter all stay behind this decision, which the caller takes before it
  /// prepares the ordinary startup.
  static Future<Widget?> admit({
    required BullContactSupport onContactSupport,
    required void Function(Widget screen) present,
    List<LocalizationsDelegate<dynamic>> extraLocalizations = const [],
  }) => admitWith(
    onContactSupport: onContactSupport,
    present: present,
    extraLocalizations: extraLocalizations,
    isAndroid: Platform.isAndroid,
  );

  /// The admission with its platform and inspection seams.
  ///
  /// Not part of the capability: composition calls [admit]. The package's own
  /// tests script the platform and the inspection here instead of installing a
  /// MethodChannel or running on a device. Without [inspect], the admission is
  /// [admitLegacyStore] over [transport] and [claim], which default to the
  /// device's own.
  @internal
  static Future<Widget?> admitWith({
    required BullContactSupport onContactSupport,
    required void Function(Widget screen) present,
    List<LocalizationsDelegate<dynamic>> extraLocalizations = const [],
    LegacyRescueInspect? inspect,
    LegacyRescueTransport transport =
        const MethodChannelLegacyRescueTransport(),
    LegacyStoreClaim claim = const SharedPreferencesLegacyStoreClaim(),
    required bool isAndroid,
  }) async {
    if (!isAndroid) return null;
    final admission =
        inspect ?? () => admitLegacyStore(transport: transport, claim: claim);

    for (var attempt = 0; ; attempt++) {
      LegacyRescuePresence? presence;
      try {
        final inspection = await admission();
        presence = switch (inspection) {
          Ok(:final value) => value,
          Err() => null,
        };
      } on Exception {
        presence = null;
      }
      switch (presence) {
        case LegacyRescuePresence.normal:
          return null;
        case LegacyRescuePresence.legacyCandidate ||
            LegacyRescuePresence.blocked:
          return mount(
            onContactSupport: onContactSupport,
            extraLocalizations: extraLocalizations,
          ).screen();
        case null:
          final retry = Completer<void>();
          present(
            LegacyRescueRetryScreen(
              key: ValueKey('legacy-rescue-retry-$attempt'),
              onRetry: () {
                if (!retry.isCompleted) retry.complete();
              },
              onContactSupport: onContactSupport,
              extraLocalizations: extraLocalizations,
            ),
          );
          await retry.future;
      }
    }
  }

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
        rescue: LegacyRescueRepositoryImpl(),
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
