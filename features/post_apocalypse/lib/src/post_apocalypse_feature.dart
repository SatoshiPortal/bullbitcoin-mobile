import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:secrets/secrets.dart';
import 'package:swap_feature/swap_feature.dart' show TransferDestination;

import 'activate_view.dart';
import 'data/post_apocalypse_storage.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_backup_source.dart';
import 'post_apocalypse_l10n.dart';
import 'post_apocalypse_scaffold.dart';
import 'post_apocalypse_stateful_signing.dart';
import 'receive_view.dart';
import 'send_view.dart';
import 'wallet_view.dart';

/// Navigation helpers and settings label for `post_apocalypse`.
abstract final class PostApocalypseNavigation {
  static const activateName = 'post_apocalypse_activate';
  static const activatePath = '/post-apocalypse-activate';
  static const walletName = 'post_apocalypse_wallet';
  static const walletPath = '/post-apocalypse';
  static const receiveName = 'post_apocalypse_receive';
  static const receivePath = '/post-apocalypse/receive';
  static const settingsName = 'post_apocalypse_settings';
  static const settingsPath = '/post-apocalypse/settings';
  static const sendName = 'post_apocalypse_send';
  static const sendPath = '/post-apocalypse-send';

  static Future<void> open(BuildContext c) => c.pushNamed<void>(activateName);
  static Future<void> openWallet(BuildContext c) =>
      c.pushNamed<void>(walletName);
  static Future<void> openReceive(BuildContext c) =>
      c.pushNamed<void>(receiveName);
  static Future<void> openSettings(BuildContext c) =>
      c.pushNamed<void>(settingsName);
  static Future<void> openSend(BuildContext c) => c.pushNamed<void>(sendName);
  static String settingsTitle(String locale) =>
      postApocalypseLocalizationsForLanguage(locale).settingsTitle;
}

/// Builds the GoRouter routes for `post_apocalypse`.
List<GoRoute> postApocalypseRoutes({
  required PostApocalypse facade,
  required Apocalypse apocalypse,
  required Future<void> Function() refreshActivated,
  required String homePath,
  bool? Function()? dataBackupEnabled,
  Future<void> Function(BuildContext context)? openDataBackup,
  PostApocalypseBackupSource? backupSource,
  ActiveEnvironmentReader? activeEnvironment,
}) {
  Widget localize(BuildContext context, Widget child) => Localizations.override(
    context: context,
    delegates: const [postApocalypseLocalizationsDelegate],
    child: child,
  );

  Future<String?> requireActive(BuildContext _, GoRouterState _) async {
    await refreshActivated();
    if (!facade.activated.value) return PostApocalypseNavigation.activatePath;
    return null;
  }

  return [
    GoRoute(
      name: PostApocalypseNavigation.activateName,
      path: PostApocalypseNavigation.activatePath,
      redirect: (_, _) async {
        await refreshActivated();
        if (facade.activated.value) return PostApocalypseNavigation.walletPath;
        return null;
      },
      builder: (context, _) => localize(
        context,
        ActivateView(
          facade,
          homePath,
          dataBackupEnabled: dataBackupEnabled,
          openDataBackup: openDataBackup,
        ),
      ),
    ),
    GoRoute(
      name: PostApocalypseNavigation.walletName,
      path: PostApocalypseNavigation.walletPath,
      redirect: requireActive,
      builder: (context, _) => localize(
        context,
        PostApocalypseWalletView(
          facade: facade,
          onSend: () => PostApocalypseNavigation.openSend(context),
        ),
      ),
    ),
    GoRoute(
      name: PostApocalypseNavigation.receiveName,
      path: PostApocalypseNavigation.receivePath,
      redirect: requireActive,
      builder: (context, _) =>
          localize(context, PostApocalypseReceiveView(facade: facade)),
    ),
    GoRoute(
      name: PostApocalypseNavigation.settingsName,
      path: PostApocalypseNavigation.settingsPath,
      redirect: requireActive,
      builder: (context, _) => localize(
        context,
        PostApocalypseScaffold(
          title: context.paLoc.walletSettingsTitle,
          body: PostApocalypseSettingsBody(
            apocalypse: apocalypse,
            facade: facade,
            backupSource: backupSource,
            activeEnvironment: activeEnvironment,
          ),
        ),
      ),
    ),
  ];
}

/// Builds the send GoRouter route for `post_apocalypse`.
GoRoute postApocalypseSendRoute({
  required PostApocalypse facade,
  required Apocalypse apocalypse,
  required Secrets secrets,
  required Future<String?> Function() electrumUrl,
  required ActiveEnvironmentReader activeEnvironment,
  required String homePath,
  Fees? fees,
  PostApocalypseStatefulSigning Function()? statefulSigning,
}) => GoRoute(
  name: PostApocalypseNavigation.sendName,
  path: PostApocalypseNavigation.sendPath,
  builder: (context, _) => Localizations.override(
    context: context,
    delegates: const [postApocalypseLocalizationsDelegate],
    child: SendView(
      facade: facade,
      apocalypse: apocalypse,
      secrets: secrets,
      electrumUrl: electrumUrl,
      activeEnvironment: activeEnvironment,
      homePath: homePath,
      fees: fees,
      statefulSigning: statefulSigning,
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
    required Future<String?> Function() electrumUrl,
    required Apocalypse apocalypse,
    Fees? fees,
    bool? Function()? dataBackupEnabled,
    Future<void> Function(BuildContext context)? openDataBackup,
    PostApocalypseStatefulSigning Function()? statefulSigning,
  }) {
    final wallets = HashcoverWalletRepository(secrets: secrets);
    final prefs = PostApocalypsePreferencesRepository();
    final cap = PostApocalypseCapability(
      env: activeEnvironment,
      inv: inventory,
      wallets: wallets,
      prefs: prefs,
      electrumUrl: electrumUrl,
    );
    final backup = PostApocalypseBackupSource(prefs: prefs, wallets: wallets);
    return PostApocalypseFeature._(
      cap,
      backup,
      List.unmodifiable([
        ...postApocalypseRoutes(
          facade: cap,
          apocalypse: apocalypse,
          refreshActivated: cap.refresh,
          homePath: homePath,
          dataBackupEnabled: dataBackupEnabled,
          openDataBackup: openDataBackup,
          backupSource: backup,
          activeEnvironment: activeEnvironment,
        ),
        postApocalypseSendRoute(
          facade: cap,
          apocalypse: apocalypse,
          secrets: secrets,
          electrumUrl: electrumUrl,
          activeEnvironment: activeEnvironment,
          homePath: homePath,
          fees: fees,
          statefulSigning: statefulSigning,
        ),
      ]),
    );
  }

  /// Transfer destination targeting the active Post-Apocalypse wallet.
  TransferDestination destination(BitcoinNetwork network) =>
      _cap.destination(network);

  Future<void> refresh() => _cap.refresh();
  void dispose() {
    _cap.dispose();
    _backup.dispose();
  }
}
