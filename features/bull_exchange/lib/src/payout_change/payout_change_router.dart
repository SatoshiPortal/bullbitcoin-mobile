import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The route that sends the bitcoin of a bought order somewhere else.
abstract final class PayoutChangeNavigation {
  static const name = 'payoutChange';
  static const root = '/payout-destination';
  static const path = '$root/:orderId';

  /// Completes once the user is back, with whether the destination changed.
  static Future<bool> open(BuildContext context, String orderId) async =>
      await context.pushNamed<bool>(
        name,
        pathParameters: {'orderId': orderId},
      ) ??
      false;
}
