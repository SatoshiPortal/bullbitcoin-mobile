import 'package:bull_ui/bull_ui.dart' show BullInfoTone;
import 'package:exchange_pages/exchange_pages.dart' show ExchangeSettingsPage;
import 'package:exchange/exchange.dart';
import 'package:file_system/file_system.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart';

import '../default_wallets/default_wallets_payout_fields.dart';
import '../default_wallets/default_wallets_router.dart';
import '../exchange_failure_l10n.dart';
import '../exchange_landing_navigation.dart';
import '../exchange_l10n.dart';
import '../session/exchange_session_scope.dart';
import 'domain/manage_exchange_access_usecase.dart';
import 'exchange_settings_route.dart';
import 'domain/usecases/get_account_info_usecase.dart';
import 'domain/usecases/get_exchange_preferences_usecase.dart';
import 'domain/usecases/get_exchange_statistics_usecase.dart';
import 'domain/usecases/get_secure_file_upload_status_usecase.dart';
import 'domain/usecases/update_exchange_preferences_usecase.dart';
import 'domain/usecases/upload_exchange_document_usecase.dart';
import 'presentation/account_info_cubit.dart';
import 'presentation/exchange_access_settings_bloc.dart';
import 'presentation/exchange_preferences_bloc.dart';
import 'presentation/secure_file_upload_bloc.dart';
import 'presentation/statistics_cubit.dart';
import 'views/account_info_view.dart';
import 'views/exchange_preferences_view.dart';
import 'views/exchange_settings_view.dart';
import 'views/referrals_view.dart';
import 'views/secure_file_upload_view.dart';
import 'views/security_view.dart';
import 'views/statistics_view.dart';
import 'widgets/exchange_account_actions.dart';

final class ExchangeSettingsHost {
  final NetworkEnv? Function(BuildContext) networkOf;
  final bool Function(BuildContext) isSuperuser;
  final Future<void> Function(BuildContext) onOpenRecipients;
  final Future<void> Function(BuildContext) onOpenTransactions;

  final bool includeDefaultWallets;

  const ExchangeSettingsHost({
    required this.networkOf,
    required this.isSuperuser,
    required this.onOpenRecipients,
    required this.onOpenTransactions,
    this.includeDefaultWallets = false,
  });

  bool _websiteOnly(BuildContext context) =>
      ExchangePlatform.current.websiteOnly(isSuperuser: isSuperuser(context));
}

class ExchangeSettingsRouter {
  static List<RouteBase> routes(
    ExchangeSettingsHost config, {
    required Exchange Function() exchange,
    required Preferences Function() preferences,
    required String homePath,
    required DefaultWalletsPayoutFields payoutFields,
  }) => [
    if (config.includeDefaultWallets)
      defaultWalletsRoute(exchange, (
        isAvailable: () async => switch (await preferences().fetch()) {
          Ok(:final value) => _supportsExchange(value.environment.networkEnv),
          Err() => false,
        },
        unavailableRedirectPath: homePath,
      ), payoutFields),
    // All published locations build the same open screen without redirects.
    GoRoute(
      name: ExchangeAccessSettingsNavigation.name,
      path: ExchangeAccessSettingsNavigation.path,
      builder: (context, state) =>
          _buildSettings(context, state, config, exchange, homePath),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.home.name,
      path: ExchangeSettingsRoute.home.path,
      builder: (context, state) =>
          _buildSettings(context, state, config, exchange, homePath),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.account.name,
      path: ExchangeSettingsRoute.account.path,
      builder: (context, state) =>
          _buildSettings(context, state, config, exchange, homePath),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.security.name,
      path: ExchangeSettingsRoute.security.path,
      builder: (context, state) => Builder(
        builder: (context) => ExchangeSecurityView(
          securityUrl: switch (config.networkOf(context)) {
            NetworkEnv.mainnet => Uri.parse(
              ExchangeDefaults.bbAccountSecurityUrl,
            ),
            NetworkEnv.testnet => Uri.parse(
              ExchangeDefaults.bbAccountSecurityTestUrl,
            ),
            NetworkEnv.regtest =>
              RegtestProfile.fromBuildEnvironment()?.exchange?.accounts.resolve(
                'settings',
              ),
            null || NetworkEnv.signet => null,
          },
          readRegtestLogin: config.networkOf(context) == NetworkEnv.regtest
              ? () => exchange().readRegtestBasicAuth()
              : null,
        ),
      ),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.referrals.name,
      path: ExchangeSettingsRoute.referrals.path,
      builder: (context, state) => const ExchangeReferralsView(),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.accountInfo.name,
      path: ExchangeSettingsRoute.accountInfo.path,
      builder: (context, state) => BlocProvider(
        create: (_) => AccountInfoCubit(
          getAccountInfoUsecase: GetAccountInfoUsecase(exchange: exchange()),
        ),
        child: const AccountInfoView(),
      ),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.preferences.name,
      path: ExchangeSettingsRoute.preferences.path,
      builder: (context, state) => BlocProvider(
        create: (_) {
          final owner = exchange();
          return ExchangePreferencesBloc(
            getExchangePreferencesUsecase: GetExchangePreferencesUsecase(
              exchange: owner,
            ),
            updateExchangePreferencesUsecase: UpdateExchangePreferencesUsecase(
              save: (patch) => exchange().updateCurrentPreferences(patch),
            ),
            writeGate: owner.writeGate,
            session: owner.currentSession,
          );
        },
        child: ExchangePreferencesView(
          refreshSession: ExchangeSessionScope.refresh,
        ),
      ),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.secureFileUpload.name,
      path: ExchangeSettingsRoute.secureFileUpload.path,
      builder: (context, state) => BlocProvider(
        create: (_) => SecureUploadBloc(
          getUploadStatusUsecase: GetSecureFileUploadStatusUsecase(
            exchange: exchange(),
          ),
          uploadDocumentUsecase: UploadExchangeDocumentUsecase(
            fileSystem: const FileSystem.open(),
            exchange: exchange(),
          ),
        ),
        child: const SecureFileUploadView(),
      ),
    ),
    GoRoute(
      name: ExchangeSettingsRoute.statistics.name,
      path: ExchangeSettingsRoute.statistics.path,
      builder: (context, state) => BlocProvider(
        create: (_) => StatisticsCubit(
          getStatisticsUsecase: GetExchangeStatisticsUsecase(
            exchange: exchange(),
          ),
        ),
        child: const StatisticsView(),
      ),
    ),
  ];

  static bool _supportsExchange(NetworkEnv? network) =>
      network != null &&
      NetworkCapabilities.supports(
        BitcoinNetwork.fromName(network.name),
        NetworkCapability.exchange,
      );

  static Widget _buildSettings(
    BuildContext context,
    GoRouterState state,
    ExchangeSettingsHost config,
    Exchange Function() exchange,
    String homePath,
  ) {
    void back() {
      if (context.canPop()) {
        context.pop();
      } else {
        context.go(homePath);
      }
    }

    // Deep links bypass the hub's capability gate. Do not observe access or
    // offer global sign-out when this network cannot use Exchange.
    if (!_supportsExchange(config.networkOf(context))) {
      final loc = context.loc;
      return ExchangeSettingsPage(
        enabled: false,
        onChanged: null,
        onBack: back,
        notices: [
          (
            message: loc.exchangeTradingUnavailable,
            tone: BullInfoTone.info,
            primary: null,
            secondary: null,
          ),
        ],
      );
    }

    return BlocProvider(
      create: (_) => _accessBloc(exchange),
      child: ExchangeSettingsView(
        websiteOnly: config._websiteOnly(context),
        initialGroup: ExchangeSettingsGroup.values
            .where(
              (group) => group.name == state.uri.queryParameters['section'],
            )
            .firstOrNull,
        onBack: back,
        onAuthenticate: () => context.pushNamed<void>(
          BullExchangeNavigation.authName,
          queryParameters: {'from': 'settings'},
        ),
        onSessionLostUnderAccountRoute: () =>
            context.goNamed(ExchangeAccessSettingsNavigation.name),
        onSessionLostOnPage: () {
          final router = GoRouter.of(context);
          final configuration = router.routerDelegate.currentConfiguration;
          final page = configuration.lastOrNull;
          if (state.name != ExchangeSettingsRoute.account.name ||
              page is! ImperativeRouteMatch ||
              page.route.name != state.name) {
            return;
          }
          final dashboard = _dashboardMatch(configuration.matches);
          if (dashboard == null) return;
          if (dashboard is ImperativeRouteMatch) {
            // Keep the previous live stack and the very same settings page.
            router.restore(configuration.remove(dashboard).push(page));
            return;
          }
          // A directly opened dashboard has no live previous stack.
          router.goNamed(
            ExchangeSettingsRoute.account.name,
            queryParameters: state.uri.queryParameters,
          );
        },
        createAccountInfo: () => AccountInfoCubit(
          getAccountInfoUsecase: GetAccountInfoUsecase(exchange: exchange()),
        ),
        accountDeletion: ExchangeAccountActions(
          exchange: exchange,
          failureMessage: (context, failure) => failure.toTranslated(context),
        ),
        onOpenRecipients: () => config.onOpenRecipients(context),
        onOpenTransactions: () => config.onOpenTransactions(context),
        onOpenDefaultWallets: () => DefaultWalletsNavigation.open(context),
      ),
    );
  }

  static RouteMatch? _dashboardMatch(List<RouteMatchBase> matches) {
    for (final match in matches) {
      if (match is RouteMatch &&
          match.route.name == BullExchangeNavigation.dashboardName) {
        return match;
      }
      if (match is ShellRouteMatch) {
        if (_dashboardMatch(match.matches) case final dashboard?) {
          return dashboard;
        }
      }
    }
    return null;
  }

  static ExchangeAccessSettingsBloc _accessBloc(Exchange Function() exchange) {
    final actions = (
      current: () => exchange().currentAccess,
      watch: () => exchange().watchAccess(),
      enable: () => exchange().enableAccess(),
      signOut: () => exchange().signOut(),
      disable: () => exchange().disableAccess(),
      resolve: () => exchange().resolveAccess(),
    );
    return ExchangeAccessSettingsBloc(
      WatchExchangeAccessUsecase(actions),
      ManageExchangeAccessUsecase(actions),
    );
  }
}
