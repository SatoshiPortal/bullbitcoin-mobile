import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The route that confirms or pays an order that exists already.
abstract final class ReopenOrderNavigation {
  static const name = 'reopenOrder';
  static const root = '/reopen-order';
  static const path = '$root/:orderId';

  /// Completes once the user is back.
  static Future<void> open(BuildContext context, String orderId) =>
      context.pushNamed<void>(name, pathParameters: {'orderId': orderId});
}
