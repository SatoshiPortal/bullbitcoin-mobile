import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The Exchange screen is open even without an account.
abstract final class ExchangeAccessSettingsNavigation {
  static const name = 'exchangeAccess';
  static const path = 'exchange-access';

  static Future<void> open(
    BuildContext context, {
    ExchangeSettingsGroup? group,
  }) => context.pushNamed<void>(
    name,
    queryParameters: {if (group != null) 'section': group.name},
  );
}

enum ExchangeSettingsGroup { account, payments, accountSettings }

/// Navigation names for the Exchange destinations inside app settings.
enum ExchangeSettingsRoute {
  // Keep the existing route name and location for external links.
  home('exchange-settings'),
  account('exchange-account'),
  security('exchange-security'),
  referrals('exchange-referrals'),
  accountInfo('exchange-account-info'),
  preferences('exchange-app-settings'),
  secureFileUpload('secure-file-upload'),
  statistics('exchange-statistics');

  final String path;

  const ExchangeSettingsRoute(this.path);

  Future<void> open(BuildContext context) => context.pushNamed<void>(name);
}
