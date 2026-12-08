import 'package:flutter/widgets.dart';
import 'package:transactions/routes.dart';

/// Replaces a finished exchange payment's flow with its order's transaction
/// details, where the app's Status | Details bar follows the payment to its
/// end.
void openOrderDetails(BuildContext context, String orderId) =>
    TransactionsNavigation.replaceWithDetails(
      context,
      TransactionDetailsTarget.order(orderId),
    );
