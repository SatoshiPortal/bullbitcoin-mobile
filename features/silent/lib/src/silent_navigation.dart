import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/sp_router.dart';

abstract final class SilentNavigation {
  static Future<void> openWallet(BuildContext context) async {
    await context.pushNamed<void>(SpRoute.spWalletDetail.name);
  }

  /// The Status | Details page of one Silent Payments payment: the page a send
  /// hands off to as soon as its broadcast names the transaction. It replaces
  /// the send flow, whose own status and success screens must not stay behind
  /// the back gesture.
  static void openTransactionDetails(BuildContext context, SpPayment payment) {
    context.pushReplacementNamed(
      SpRoute.spTransactionDetails.name,
      extra: payment,
    );
  }

  /// Opens the Silent Payments wallet setup flow directly.
  static Future<void> openSetup(BuildContext context) async {
    await context.pushNamed<void>(SpSetupRoute.spSetup.name);
  }

  /// The Settings entry: it offers to create the wallet until there is one,
  /// then opens the wallet, whose gear leads to its settings.
  static Future<void> openFromSettings(
    BuildContext context, {
    required bool isSetUp,
  }) async {
    await context.pushNamed<void>(
      isSetUp ? SpRoute.spWalletDetail.name : SpSetupRoute.spSetup.name,
    );
  }
}
