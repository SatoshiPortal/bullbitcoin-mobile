import 'package:exchange/exchange.dart' show LimitOrder;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

abstract final class LimitOrdersNavigation {
  static const root = '/limit-orders';
  static const createName = 'create';
  static const createPath = '$root/create';
  static const detailsName = 'details';
  static const detailsPath = '$root/:orderId';

  /// `from` value of details opened from the placed screen.
  static const fromPlaced = 'placed';

  /// The details of [order], shown at once and refreshed there; answers
  /// true when the order changed there (it was cancelled). [fromPlaced]
  /// when the create flow closes for them: they then appear without a
  /// transition, so the screen under the flow never flashes.
  static Future<bool?> openDetails(
    BuildContext context,
    LimitOrder order, {
    bool fromPlaced = false,
  }) => context.pushNamed<bool>(
    detailsName,
    pathParameters: {'orderId': order.id},
    queryParameters: fromPlaced
        ? const {'from': LimitOrdersNavigation.fromPlaced}
        : const {},
    extra: order,
  );

  /// The create flow; answers the order it created, if any.
  static Future<LimitOrderCreated?> openCreate(BuildContext context) =>
      context.pushNamed<LimitOrderCreated>(createName);
}

/// What the create flow answers when it created an order: the order, and
/// whether the user asked to see it.
@immutable
final class LimitOrderCreated {
  final LimitOrder order;
  final bool openDetails;

  const LimitOrderCreated(this.order, {required this.openDetails});
}
