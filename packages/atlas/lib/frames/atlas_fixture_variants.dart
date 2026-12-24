import 'package:atlas/frames/pages/activity_filter_fixture.dart';
import 'package:atlas/frames/pages/coins_frame.dart'
    show coinsVariantLabel, coinsVariantOf;
import 'package:material_ui/material_ui.dart';

/// Fixture controls belong to the viewer, outside the simulated phone.
abstract final class AtlasFixtureVariants {
  static final labels = {
    'start-pin-settings': {
      'unset': 'No PIN set',
      'configured': 'PIN set',
      'backup-required': 'Backup required',
      'choose': 'Choose PIN',
      'confirm': 'Confirm PIN',
      'mismatch': 'PIN mismatch',
    },
    'start-app-unlock': {
      'empty': 'Empty',
      'ready': 'Ready to unlock',
      'revealed': 'PIN reveal preview',
      'incorrect': 'Incorrect PIN',
      'cooldown': 'Cooldown',
    },
    'backup-recoverbull': {
      'monitoring-on': 'Monitoring on',
      'monitoring-off': 'Monitoring off',
    },
    'import-home': {
      'with-hardware': 'With hardware',
      'no-hardware': 'Without hardware',
    },
    'import-hardware': {'ios': 'iOS', 'android': 'Android'},
    'import-watch-only': {
      'empty': 'Empty',
      'invalid-format': 'Invalid format error',
    },
    'import-script-type': {
      'segwit': 'Segwit selected',
      'nested-segwit': 'Nested Segwit selected',
      'legacy': 'Legacy selected',
    },
    'send-payment': {
      'address': 'Recipient',
      'address-recognized': 'Recognized recipient',
      'address-recognized-liquid': 'Recognized Liquid recipient',
      'address-recognized-consolidation':
          'Recognized recipient (consolidation)',
      'address-recognized-invoice': 'Recognized invoice',
      'address-invalid': 'Invalid recipient',
      'amount': 'Amount',
      'amount-liquid': 'Liquid wallet amount',
      'amount-consolidation': 'Consolidation required',
      'invoice-amount': 'Invoice amount',
      'confirm': 'Confirm',
      'confirm-liquid': 'Confirm Liquid payment',
      'confirm-invoice': 'Confirm invoice payment',
    },
    'send-broadcast': {
      'input': 'Transaction input',
      'invalid': 'Invalid transaction',
      'review': 'Review',
      'success': 'Success',
    },
    'send-consolidation': {'review': 'Review', 'success': 'Success'},
    'send-replace-by-fee': {
      'custom': 'Custom fee',
      'fastest': 'Fastest',
      'below-floor': 'Below the relay floor',
    },
    'move-swap': {
      'internal': 'Internal transfer',
      'external-valid': 'Recognized external address',
      'external-invalid': 'Invalid external address',
    },
    'activity-list': {
      'ready': 'Activity',
      'loading': 'Loading',
      'empty': 'No activity yet',
      ..._activityWalletFilters,
    },
    // The history behind the export sheet, reached once the sheet is closed.
    // No entry carries this id: only the filter sheet selects its variants.
    'activity-export-list': {'ready': 'Activity', ..._activityWalletFilters},
    'activity-export': {
      'ready': 'Any dates',
      'start': 'Start date chosen',
      'end': 'End date chosen',
      'range': 'Date range chosen',
      'loading': 'Exporting',
    },
    'activity-exchange': {
      'ready': 'Orders',
      'sell': 'Sell filter',
      'buy': 'Buy filter',
      'sell-buy': 'Sell and Buy filters',
      'no-match': 'No match',
    },
    'activity-pending': _activityPendingDetails,
    'activity-transaction': _activityDetails,
    // The funding order every entry opens on: its hero is in a currency, so
    // only the note changes it.
    'activity-order': {'details': 'Details', 'details-note': 'With a note'},
    // The Bitcoin orders the exchange history opens. No entry carries this id:
    // the order details select it once the order is a purchase or a sale.
    'activity-order-bitcoin': _activityOrderDetails,
    'activity-order-swap': _activityOrderDetails,
    'activity-payjoin': _activityDetails,
    'activity-payjoin-tx': _activityDetails,
    'activity-swap': {
      'pending': 'Sending lockup',
      'funded': 'Lockup sent',
      'completed': 'Confirmed',
      'completed-adjusted': 'Confirmed with adjusted fees',
      'failed': 'Failed',
      'pending-btc': 'Sending lockup, in BTC',
      'funded-btc': 'Lockup sent, in BTC',
      'completed-btc': 'Confirmed, in BTC',
      'completed-adjusted-btc': 'Confirmed with adjusted fees, in BTC',
      'failed-btc': 'Failed, in BTC',
    },
    'receive-lightning': {
      'ready': 'Amount ready',
      'empty': 'No amount',
      'below-min': 'Below the minimum',
      'above-max': 'Above the maximum',
    },
    'receive-lightning-qr': {
      'standard': 'Standard fees',
      'high-fees': 'High provider fee',
      'minimum': 'Minimum amount',
    },
    // The coins ticked, then the sort and the filters: each combination is a
    // variant, spelled as `coinsVariantId` does. The menu lists the common
    // ones; any other combination is reached from the page itself.
    'accounts-coins': {
      'ready': 'Coins',
      'coins:pick=sample-savings': 'Savings coin selected',
      'coins:pick=sample-change': 'Change coin selected',
      'coins:pick=sample-reserve': 'Reserve coin selected',
      'coins:pick=sample-change+sample-savings': 'Savings and change selected',
      'coins:pick=sample-reserve+sample-savings':
          'Savings and reserve selected',
      'coins:pick=sample-change+sample-reserve+sample-savings':
          'All coins selected',
      'coins:pick=sample-cold': 'Cold storage coin selected',
      'coins:pick=sample-liquid': 'Liquid coin selected',
      'coins:pick=sample-imported': 'Imported coin selected',
      'coins:sort=1': 'Smallest first',
      'coins:sort=2': 'Newest first',
      'coins:sort=3': 'Oldest first',
      'coins:keychain=1': 'Receive coins',
      'coins:keychain=2': 'Change coins',
      'coins:frozen=1': 'Unfrozen coins',
      'coins:frozen=2': 'Frozen coins',
      'coins:keychain=1;frozen=1': 'Receive and unfrozen',
      'coins:keychain=1;frozen=2': 'Receive and frozen',
      'coins:keychain=2;frozen=1': 'Change and unfrozen',
      'coins:keychain=2;frozen=2': 'Change and frozen',
      'coins:sort=1;keychain=1': 'Smallest first, receive',
      'coins:labels=Savings': 'Savings label',
      'coins:labels=Change': 'Change label',
      'coins:labels=Reserve': 'Reserve label',
      'coins:labels=Reserve+Savings': 'Reserve and savings labels',
      'coins:keychain=2;labels=Savings': 'Change and savings label',
      'empty': 'No coins',
      'loading': 'Loading',
      'error': 'Error',
    },
    'receive-bitcoin': _receiveOnchain,
    'receive-liquid': _receiveOnchain,
    'tools-views': {'personal': 'Personal in use', 'work': 'Work in use'},
    'settings-hub': {
      'signed-out': 'Signed out',
      'signed-in': 'Signed in',
      'disabled': 'Exchange Off',
      'unreadable': 'Exchange unavailable',
    },
    'settings-danger-zone': {
      'silent-unconfigured': 'Silent Payments not set up',
      'silent-configured': 'Silent Payments set up',
    },
    'exchange-auth': {
      'unavailable': 'Unavailable',
      'loading': 'Loading',
      'failure': 'Failure',
      'browsing': 'Sign-in WebView',
      'login-failure': 'Login failure dialog',
    },
    'exchange-kyc': {
      'failure': 'Failure',
      'loading': 'Loading',
      'ready': 'Verification WebView',
    },
    'exchange-settings': _exchangeSettings,
    'exchange-security': {
      'available': 'Available',
      'unavailable': 'Unavailable',
    },
    'exchange-access': _exchangeSettings,
    'tools-sp-header-validation': {
      'syncing': 'Syncing headers',
      'failed': 'Header verification failed',
      'invalid-chain': 'Wrong chain',
    },
    'tools-sp-receive': {
      'empty': 'Empty Taproot',
      'first': 'First Taproot address',
      'second': 'Second Taproot address',
    },
    'tools-sp-setup': {
      'new-wallet': 'New wallet',
      'import-existing': 'Import existing wallet',
    },
    'ark-board': {
      'amount': 'Amount',
      'minimum': 'Below the minimum',
      'large': 'Large amount',
      'available': 'All the available funds',
      'refused': 'Refused for the fees',
      'insufficient': 'Insufficient funds',
      'empty': 'Amount empty',
      'review': 'Review',
      'review-large': 'Review of the large amount',
    },
    'ark-receive': {
      'ark': 'Ark address',
      'lightning-amount': 'Lightning amount',
      'lightning-large': 'Lightning large amount',
      'lightning-empty': 'Lightning amount empty',
      'lightning-minimum': 'Lightning amount below the minimum',
      'lightning-low': 'Lightning amount at the minimum',
      'lightning-invoice-low': 'Lightning invoice at the minimum',
      'lightning-rejected': 'Lightning amount refused',
      'lightning-invoice': 'Lightning invoice',
      'lightning-invoice-large': 'Lightning large invoice',
    },
    'ark-account': {
      'overview': 'Account',
      'movement-details': 'Transaction details',
    },
    'ark-vtxos': {
      'all': 'All',
      'active': 'Active',
      'expiring': 'Expiring',
      'expired': 'Expired',
      'locked': 'Locked',
      'known': 'Known total',
      'details': 'Details',
      'details-unknown': 'Unknown state details',
    },
    'ark-exit-request': {
      'all': 'All eligible VTXOs',
      'selected-empty': 'Selected (none)',
      'selected': 'Selected VTXO',
    },
    'ark-exits': {'list': 'Emergency exits', 'details': 'Exit details'},
    'ark-pay': {
      'address': 'Recipient',
      'address-filled': 'Recipient filled',
      'address-invoice': 'Invoice filled',
      'address-invalid': 'Recipient refused',
      'amount': 'Amount',
      'amount-ready': 'Amount ready',
      'amount-large': 'Large amount',
      'amount-rejected': 'Amount rejected',
      'amount-minimum': 'Amount at the minimum',
      'review': 'Review',
      'review-large': 'Review of the large amount',
      'review-minimum': 'Review of the minimum',
      'review-invoice': 'Review invoice',
    },
  };

  /// The choices of [entryId], with [current] when it is a composition the
  /// listed starting points do not include.
  static Map<String, String>? options(String? entryId, String? current) {
    final listed = labels[entryId];
    if (listed == null || current == null || listed.containsKey(current)) {
      return listed;
    }
    if (entryId == null || !isRegistered(entryId, current)) return listed;
    return {current: labelOf(entryId, current), ...listed};
  }

  /// The selection of [entryId] as the scope of [scope] holds it now, without
  /// depending on it.
  static String? latest(BuildContext scope, String entryId) {
    final selection = scope
        .getElementForInheritedWidgetOfExactType<AtlasFixtureSelection>()
        ?.widget;
    return (selection is AtlasFixtureSelection
            ? selection.values[entryId]
            : null) ??
        labels[entryId]?.keys.first;
  }

  static const _filteredLists = {
    'activity-list',
    'activity-export-list',
    'activity-exchange',
  };

  static const _activityWalletFilters = {
    'send': 'Send filter',
    'receive': 'Receive filter',
    'send-receive': 'Send and Receive filters',
    'sell': 'Sell filter',
    'buy': 'Buy filter',
    'no-match': 'No match',
  };

  // The screen shown, the unit and the note are independent of each other.
  static const _activityDetails = {
    'details': 'Details',
    'details-btc': 'Details in the other unit',
    'details-note': 'Details with a note',
    'details-btc-note': 'Details in the other unit with a note',
    'status': 'Payment status',
    'status-btc': 'Payment status, other unit',
    'status-note': 'Payment status with a note',
    'status-btc-note': 'Payment status, other unit with a note',
  };

  static const _activityPendingDetails = {
    'details': 'Details',
    'details-btc': 'Details in the other unit',
    'status': 'Payment status',
    'status-btc': 'Payment status, other unit',
  };

  static const _activityOrderDetails = {
    'details': 'Details',
    'details-btc': 'Details in the other unit',
    'details-note': 'Details with a note',
    'details-btc-note': 'Details in the other unit with a note',
  };

  static const _receiveOnchain = {
    'first': 'First address',
    'second': 'Next address',
    'pending-amount': 'Amount being typed',
    'pending-amount-second': 'Typed, 2nd address',
    'confirmed-amount': 'Amount confirmed',
    'confirmed-amount-second': 'Confirmed, 2nd address',
    'note': 'Note in request',
    'note-second': 'Note, 2nd address',
    'note-error': 'Note rejected',
    'note-error-second': 'Rejected, 2nd address',
  };

  static const _exchangeSettings = {
    'signed-in': 'Signed in',
    'signed-out': 'Signed out',
    'website-only': 'Website-only account',
    'disabled': 'Disabled',
    'unreadable': 'Unreadable',
    'sign-out-incomplete': 'Sign-out incomplete',
  };

  /// The variant of [entryId] in use. [menuOf] names the entry whose variant
  /// menu lists these variants when the frame is mounted for another entry's
  /// page, so the viewer's menu drives what the reviewer is looking at.
  static String of(
    BuildContext context,
    String entryId, {
    String? fallback,
    String? menuOf,
  }) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AtlasFixtureSelection>();
    final reportFallback = scope?.onFallback;
    if (fallback != null && reportFallback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) reportFallback(entryId, fallback);
      });
    }
    final reportMenu = scope?.onMenu;
    if (menuOf != null && reportMenu != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) reportMenu(menuOf, entryId);
      });
    }
    return scope?.values[entryId] ??
        fallback ??
        labels[entryId]?.keys.first ??
        '';
  }

  /// Builds overlay content that follows the selected variant of [entryId].
  ///
  /// A modal route can sit above the selection scope, where [of] finds no
  /// selection. This reads the scope from [scope], the frame's own context,
  /// and rebuilds the content whenever the selection changes.
  static Widget following(
    BuildContext scope,
    String entryId,
    Widget Function(BuildContext context, String variant) builder,
  ) {
    final element = scope
        .getElementForInheritedWidgetOfExactType<AtlasFixtureSelection>();
    return Builder(
      builder: (context) {
        if (element != null) context.dependOnInheritedElement(element);
        final selection = element?.widget;
        final value = selection is AtlasFixtureSelection
            ? selection.values[entryId]
            : null;
        return builder(context, value ?? labels[entryId]?.keys.first ?? '');
      },
    );
  }

  /// Whether [value] is a variant [entryId] registers: one of its fixed
  /// variants, a valid composition, or a filter selection on one of the
  /// filtered Activity lists.
  static bool isRegistered(String entryId, String value) =>
      labels[entryId]?.containsKey(value) == true ||
      (entryId == _coins && coinsVariantOf(value) != null) ||
      (_filteredLists.contains(entryId) &&
          activityFilterSelection(value) != null);

  /// What the viewer calls [value] among the variants of [entryId].
  static String labelOf(String entryId, String value) {
    final fixed = labels[entryId]?[value];
    if (fixed != null) return fixed;
    if (entryId == _coins && coinsVariantOf(value) != null) {
      return coinsVariantLabel(value);
    }
    final kinds = activityFilterSelection(value);
    return kinds == null || !_filteredLists.contains(entryId)
        ? value
        : 'Filters: ${kinds.map((kind) => kind.name).join(', ')}';
  }

  static const _coins = 'accounts-coins';

  static void select(BuildContext context, String entryId, String value) {
    if (!isRegistered(entryId, value)) return;
    context.getInheritedWidgetOfExactType<AtlasFixtureSelection>()?.onSelected(
      entryId,
      value,
    );
  }
}

final class AtlasFixtureSelection extends InheritedWidget {
  final Map<String, String> values;
  final void Function(String entryId, String value) onSelected;
  final void Function(String entryId, String value)? onFallback;

  final void Function(String entryId, String variantsId)? onMenu;

  const AtlasFixtureSelection({
    required this.values,
    required this.onSelected,
    this.onFallback,
    this.onMenu,
    required super.child,
    super.key,
  });

  @override
  bool updateShouldNotify(AtlasFixtureSelection oldWidget) =>
      oldWidget.values != values;
}
