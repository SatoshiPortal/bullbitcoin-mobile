import 'package:bull_payjoin/bull_payjoin.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/steps.dart' show Destination;
import 'package:fees/fees.dart';
import 'package:flutter/widgets.dart';
import 'package:preferences/preferences.dart';
import 'package:primitives/primitives.dart' show Failure, Result;
import 'package:secrets/secrets.dart';
import 'package:sync/sync.dart' show WalletLifecycleCapability;

import 'exchange_payout_field.dart';

typedef ExchangePurchaseHost = ({
  Exchange Function() exchange,
  Preferences Function() preferences,
  AmountDisplayPreferencesReader Function() displayPreferences,
  WalletInventory Function() inventory,
  WalletLifecycleCapability Function() native,
  Fees Function() fees,
  PayjoinSessions Function() payjoinSessions,
  PayjoinReceiver Function() payjoinReceiver,
  PayjoinPolicyAccess Function() payjoinPolicy,
  Future<void> Function(String) pollWallet,
  Future<void> Function(List<Order>) labelOrders,
  Future<Result<Destination, Failure>> Function(
    String raw, {
    required bool isTestnet,
  })
  validateDestination,
  ExchangePayoutField payoutField,
  String bitcoinAsset,
  void Function(BuildContext) onClose,
  void Function(BuildContext, Order) openOrder,
});
