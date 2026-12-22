import 'package:atlas/frames/activity_filter_variant.dart';
import 'package:material_ui/material_ui.dart';

/// Fixture controls belong to the viewer, outside the simulated phone.
abstract final class AtlasFixtureVariants {
  static const labels = {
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
  };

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

  /// Whether [value] is a variant [entryId] registers: one of its fixed
  /// variants, or a filter selection on one of the filtered Activity lists.
  static bool isRegistered(String entryId, String value) =>
      labels[entryId]?.containsKey(value) == true ||
      (_filteredLists.contains(entryId) &&
          activityFilterSelection(value) != null);

  /// What the viewer calls [value] among the variants of [entryId].
  static String labelOf(String entryId, String value) {
    final fixed = labels[entryId]?[value];
    if (fixed != null) return fixed;
    final kinds = activityFilterSelection(value);
    return kinds == null || !_filteredLists.contains(entryId)
        ? value
        : 'Filters: ${kinds.map((kind) => kind.name).join(', ')}';
  }

  /// Selects a variant the entry registers; any other one is a mistake of the
  /// frame, in release as in debug, and never reaches the viewer.
  static void select(BuildContext context, String entryId, String value) {
    if (!isRegistered(entryId, value)) {
      throw StateError(
        'The variant "$value" is not registered for "$entryId".',
      );
    }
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

  /// Reports which variants the menu of an entry lists: (entry, variants id).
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
