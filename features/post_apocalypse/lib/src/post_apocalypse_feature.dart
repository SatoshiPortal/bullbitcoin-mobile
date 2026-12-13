import 'package:bull_ui/bull_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:secrets/secrets.dart';

import 'activate_view.dart';
import 'data/post_apocalypse_storage.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_backup_source.dart';
import 'post_apocalypse_l10n.dart';

/// Navigation helpers and settings label for `post_apocalypse`.
abstract final class PostApocalypseNavigation {
  static const activateName = 'post_apocalypse_activate';
  static const activatePath = '/post-apocalypse-activate';
  static Future<void> open(BuildContext c) => c.pushNamed<void>(activateName);
  static String settingsTitle(String locale) =>
      postApocalypseLocalizationsForLanguage(locale).settingsTitle;
}

/// Builds the single GoRouter route for `post_apocalypse`.
GoRoute postApocalypseRoute({
  required PostApocalypse facade,
  required Future<void> Function() refreshActivated,
  required String homePath,
}) => GoRoute(
  name: PostApocalypseNavigation.activateName,
  path: PostApocalypseNavigation.activatePath,
  redirect: (_, state) async {
    await refreshActivated();
    final active = state.uri.queryParameters['mode'] == 'active';
    if (facade.activated.value && !active) {
      return '${PostApocalypseNavigation.activatePath}?mode=active';
    }
    if (!facade.activated.value && active) {
      return PostApocalypseNavigation.activatePath;
    }
    return null;
  },
  builder: (context, state) => Localizations.override(
    context: context,
    delegates: const [postApocalypseLocalizationsDelegate],
    child: ActivateView(
      facade,
      homePath,
      isActive: state.uri.queryParameters['mode'] == 'active',
    ),
  ),
);

/// Mounted composition of the Post-Apocalypse feature for the app shell.
final class PostApocalypseFeature {
  final PostApocalypseCapability _cap;
  final PostApocalypseBackupSource _backup;
  final List<RouteBase> routes;
  PostApocalypseFeature._(this._cap, this._backup, this.routes);
  PostApocalypse get postApocalypse => _cap;
  PostApocalypseBackupSource get backupSource => _backup;

  static PostApocalypseFeature mount({
    required WalletInventory inventory,
    required Secrets secrets,
    required ActiveEnvironmentReader activeEnvironment,
    required String homePath,
  }) {
    final wallets = HashcoverWalletRepository(secrets: secrets);
    final prefs = PostApocalypsePreferencesRepository();
    final cap = PostApocalypseCapability(
      env: activeEnvironment,
      inv: inventory,
      wallets: wallets,
      prefs: prefs,
    );
    final backup = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    return PostApocalypseFeature._(
      cap,
      backup,
      List.unmodifiable([
        postApocalypseRoute(
          facade: cap,
          refreshActivated: cap.refresh,
          homePath: homePath,
        ),
      ]),
    );
  }

  Future<void> refresh() => _cap.refresh();
  void dispose() {
    _cap.dispose();
    _backup.dispose();
  }
}
