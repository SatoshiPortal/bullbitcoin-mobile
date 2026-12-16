import 'dart:async';

import 'package:apocalypse/apocalypse.dart';
import 'package:bull_ui/pages.dart' show WalletDetailBalanceCard;
import 'package:fees/fees.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show BitcoinNetwork;
import 'package:secrets/secrets.dart';
import 'package:swap_feature/swap_feature.dart'
    show TransferDestination, TransferSource;

import 'activate_view.dart';
import 'data/post_apocalypse_storage.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_default_receive.dart';
import 'post_apocalypse_electrum.dart';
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

  static Future<String?> pay(
    BuildContext c, {
    required String address,
    required BigInt amountSat,
  }) => c.pushNamed<String?>(
    sendName,
    extra: (address: address, amountSat: amountSat),
  );
  static String settingsTitle(String locale) =>
      postApocalypseLocalizationsForLanguage(locale).settingsTitle;
}

/// Builds the GoRouter routes for `post_apocalypse`.
List<GoRoute> postApocalypseRoutes({
  required PostApocalypse facade,
  required PostApocalypseDefaultReceive defaultReceive,
  required Apocalypse apocalypse,
  required Future<void> Function() refreshActivated,
  required String homePath,
  VoidCallback? Function(BuildContext)? onMoveIn,
  Listenable? Function()? moveInListenable,
  void Function(BuildContext)? onOtherReceive,
  WalletDetailBalanceCard Function(
    BuildContext context,
    BigInt? balanceSat,
    bool isSyncing,
  )?
  balanceCard,
  Widget Function(BuildContext context)? settingsIcon,
}) {
  Widget localize(BuildContext context, Widget child) => Localizations.override(
    context: context,
    delegates: const [postApocalypseLocalizationsDelegate],
    child: child,
  );

  Widget walletPage(BuildContext context) => localize(
    context,
    PostApocalypseWalletView(
      facade: facade,
      defaultReceive: defaultReceive,
      apocalypse: apocalypse,
      onSend: () => PostApocalypseNavigation.openSend(context),
      onMoveIn: onMoveIn?.call(context),
      balanceCard: balanceCard,
      settingsIcon: settingsIcon,
    ),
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
      builder: (context, _) =>
          localize(context, ActivateView(facade, homePath)),
    ),
    GoRoute(
      name: PostApocalypseNavigation.walletName,
      path: PostApocalypseNavigation.walletPath,
      redirect: requireActive,
      builder: (context, _) {
        final listenable = moveInListenable?.call();
        if (listenable == null) return walletPage(context);
        return ListenableBuilder(
          listenable: listenable,
          builder: (ctx, _) => walletPage(ctx),
        );
      },
    ),
    GoRoute(
      name: PostApocalypseNavigation.receiveName,
      path: PostApocalypseNavigation.receivePath,
      redirect: requireActive,
      builder: (context, _) => localize(
        context,
        PostApocalypseReceiveView(
          facade: facade,
          defaultReceive: defaultReceive,
          homePath: homePath,
          onOtherReceive: onOtherReceive == null
              ? null
              : () => onOtherReceive(context),
        ),
      ),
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
            defaultReceive: defaultReceive,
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
  required PostApocalypseElectrum electrum,
  required ActiveEnvironmentReader activeEnvironment,
  required String homePath,
  Fees? fees,
  PostApocalypseStatefulSigning Function()? statefulSigning,
}) => GoRoute(
  name: PostApocalypseNavigation.sendName,
  path: PostApocalypseNavigation.sendPath,
  builder: (context, state) => Localizations.override(
    context: context,
    delegates: const [postApocalypseLocalizationsDelegate],
    child: SendView(
      facade: facade,
      apocalypse: apocalypse,
      secrets: secrets,
      electrum: electrum,
      activeEnvironment: activeEnvironment,
      homePath: homePath,
      fees: fees,
      statefulSigning: statefulSigning,
      locked: switch (state.extra) {
        (:final String address, :final BigInt amountSat) => (
          address: address,
          amountSat: amountSat,
        ),
        _ => null,
      },
    ),
  ),
);

/// Mounted composition of the Post-Apocalypse feature for the app shell.
final class PostApocalypseFeature {
  final PostApocalypseCapability _cap;
  final PostApocalypseDefaultReceive _defaultReceive;
  final List<RouteBase> routes;
  PostApocalypseFeature._(this._cap, this._defaultReceive, this.routes);
  PostApocalypse get postApocalypse => _cap;
  PostApocalypseDefaultReceive get defaultReceive => _defaultReceive;

  static PostApocalypseFeature mount({
    required WalletInventory inventory,
    required Secrets secrets,
    required ActiveEnvironmentReader activeEnvironment,
    required String homePath,
    required PostApocalypseElectrum electrum,
    required Apocalypse apocalypse,
    Fees? fees,
    PostApocalypseStatefulSigning Function()? statefulSigning,
    VoidCallback? Function(BuildContext)? onMoveIn,
    Listenable? Function()? moveInListenable,
    void Function(BuildContext)? onOtherReceive,
    WalletDetailBalanceCard Function(
      BuildContext context,
      BigInt? balanceSat,
      bool isSyncing,
    )?
    balanceCard,
    Widget Function(BuildContext context)? settingsIcon,
  }) {
    final wallets = HashcoverWalletRepository(secrets: secrets);
    final prefs = PostApocalypsePreferencesRepository();
    final cap = PostApocalypseCapability(
      env: activeEnvironment,
      inv: inventory,
      wallets: wallets,
      prefs: prefs,
      electrum: electrum,
      apocalypse: apocalypse,
      fees: fees,
      statefulSigning: statefulSigning,
    );
    final defaultReceive = PostApocalypseDefaultReceive(
      activeEnvironment: activeEnvironment,
    );
    return PostApocalypseFeature._(
      cap,
      defaultReceive,
      List.unmodifiable([
        ...postApocalypseRoutes(
          facade: cap,
          defaultReceive: defaultReceive,
          apocalypse: apocalypse,
          refreshActivated: () =>
              Future.wait([cap.refresh(), defaultReceive.refresh()]),
          homePath: homePath,
          onMoveIn: onMoveIn,
          moveInListenable: moveInListenable,
          onOtherReceive: onOtherReceive,
          balanceCard: balanceCard,
          settingsIcon: settingsIcon,
        ),
        postApocalypseSendRoute(
          facade: cap,
          apocalypse: apocalypse,
          secrets: secrets,
          electrum: electrum,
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

  TransferSource source(BitcoinNetwork network) => _cap.source(network);

  Future<void> refresh() =>
      Future.wait([_cap.refresh(), _defaultReceive.refresh()]);
  void dispose() {
    _cap.dispose();
    _defaultReceive.dispose();
  }
}
