import 'package:flutter/widgets.dart';
import 'package:transactions/routes.dart';

/// Opens an order's transaction details, where the app's Status | Details bar
/// follows the payment to its end.
void openOrderDetails(BuildContext context, String orderId) =>
    TransactionsNavigation.openDetails(
      context,
      TransactionDetailsTarget.order(orderId),
    );
