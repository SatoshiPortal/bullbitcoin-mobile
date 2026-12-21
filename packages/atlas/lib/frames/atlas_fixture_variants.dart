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
    'move-autoswap': {
      'sats': 'Sats',
      'btc': 'BTC',
      'target-too-low': 'Target below minimum',
      'trigger-too-low': 'Maximum below 2x target',
      'fee-too-high': 'Fee above maximum',
      'fee-5': 'Fee at 5%',
      'wallet-reserve': 'Reserve recipient',
      'fee-input': 'Fee, unrecognized input',
      'trigger-too-low-fee-5': 'Maximum below 2x target, Fee at 5%',
      'trigger-too-low-fee-too-high':
          'Maximum below 2x target, Fee above maximum',
      'trigger-too-low-fee-input':
          'Maximum below 2x target, Fee, unrecognized input',
      'trigger-input': 'Maximum, unrecognized input',
      'trigger-input-fee-5': 'Maximum, unrecognized input, Fee at 5%',
      'trigger-input-fee-too-high':
          'Maximum, unrecognized input, Fee above maximum',
      'trigger-input-fee-input':
          'Maximum, unrecognized input, Fee, unrecognized input',
      'target-too-low-fee-5': 'Target below minimum, Fee at 5%',
      'target-too-low-fee-too-high': 'Target below minimum, Fee above maximum',
      'target-too-low-fee-input':
          'Target below minimum, Fee, unrecognized input',
      'target-too-low-trigger-too-low':
          'Target below minimum, Maximum below 2x target',
      'target-too-low-trigger-too-low-fee-5':
          'Target below minimum, Maximum below 2x target, Fee at 5%',
      'target-too-low-trigger-too-low-fee-too-high':
          'Target below minimum, Maximum below 2x target, Fee above maximum',
      'target-too-low-trigger-too-low-fee-input': 'Target below minimum, Maximum below 2x target, Fee, unrecognized input',
      'target-too-low-trigger-input':
          'Target below minimum, Maximum, unrecognized input',
      'target-too-low-trigger-input-fee-5':
          'Target below minimum, Maximum, unrecognized input, Fee at 5%',
      'target-too-low-trigger-input-fee-too-high': 'Target below minimum, Maximum, unrecognized input, Fee above maximum',
      'target-too-low-trigger-input-fee-input': 'Target below minimum, Maximum, unrecognized input, Fee, unrecognized input',
      'target-input': 'Target, unrecognized input',
      'target-input-fee-5': 'Target, unrecognized input, Fee at 5%',
      'target-input-fee-too-high':
          'Target, unrecognized input, Fee above maximum',
      'target-input-fee-input':
          'Target, unrecognized input, Fee, unrecognized input',
      'target-input-trigger-too-low':
          'Target, unrecognized input, Maximum below 2x target',
      'target-input-trigger-too-low-fee-5':
          'Target, unrecognized input, Maximum below 2x target, Fee at 5%',
      'target-input-trigger-too-low-fee-too-high': 'Target, unrecognized input, Maximum below 2x target, Fee above maximum',
      'target-input-trigger-too-low-fee-input': 'Target, unrecognized input, Maximum below 2x target, Fee, unrecognized input',
      'target-input-trigger-input':
          'Target, unrecognized input, Maximum, unrecognized input',
      'target-input-trigger-input-fee-5':
          'Target, unrecognized input, Maximum, unrecognized input, Fee at 5%',
      'target-input-trigger-input-fee-too-high': 'Target, unrecognized input, Maximum, unrecognized input, Fee above maximum',
      'target-input-trigger-input-fee-input': 'Target, unrecognized input, Maximum, unrecognized input, Fee, unrecognized input',
      'wallet-reserve-fee-5': 'Reserve recipient, Fee at 5%',
      'wallet-reserve-fee-too-high': 'Reserve recipient, Fee above maximum',
      'wallet-reserve-fee-input': 'Reserve recipient, Fee, unrecognized input',
      'wallet-reserve-trigger-too-low':
          'Reserve recipient, Maximum below 2x target',
      'wallet-reserve-trigger-too-low-fee-5':
          'Reserve recipient, Maximum below 2x target, Fee at 5%',
      'wallet-reserve-trigger-too-low-fee-too-high':
          'Reserve recipient, Maximum below 2x target, Fee above maximum',
      'wallet-reserve-trigger-too-low-fee-input':
          'Reserve recipient, Maximum below 2x target, Fee, unrecognized input',
      'wallet-reserve-trigger-input':
          'Reserve recipient, Maximum, unrecognized input',
      'wallet-reserve-trigger-input-fee-5':
          'Reserve recipient, Maximum, unrecognized input, Fee at 5%',
      'wallet-reserve-trigger-input-fee-too-high':
          'Reserve recipient, Maximum, unrecognized input, Fee above maximum',
      'wallet-reserve-trigger-input-fee-input': 'Reserve recipient, Maximum, unrecognized input, Fee, unrecognized input',
      'wallet-reserve-target-too-low':
          'Reserve recipient, Target below minimum',
      'wallet-reserve-target-too-low-fee-5':
          'Reserve recipient, Target below minimum, Fee at 5%',
      'wallet-reserve-target-too-low-fee-too-high':
          'Reserve recipient, Target below minimum, Fee above maximum',
      'wallet-reserve-target-too-low-fee-input':
          'Reserve recipient, Target below minimum, Fee, unrecognized input',
      'wallet-reserve-target-too-low-trigger-too-low':
          'Reserve recipient, Target below minimum, Maximum below 2x target',
      'wallet-reserve-target-too-low-trigger-too-low-fee-5': 'Reserve recipient, Target below minimum, Maximum below 2x target, Fee at 5%',
      'wallet-reserve-target-too-low-trigger-too-low-fee-too-high': 'Reserve recipient, Target below minimum, Maximum below 2x target, Fee above maximum',
      'wallet-reserve-target-too-low-trigger-too-low-fee-input': 'Reserve recipient, Target below minimum, Maximum below 2x target, Fee, unrecognized input',
      'wallet-reserve-target-too-low-trigger-input': 'Reserve recipient, Target below minimum, Maximum, unrecognized input',
      'wallet-reserve-target-too-low-trigger-input-fee-5': 'Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee at 5%',
      'wallet-reserve-target-too-low-trigger-input-fee-too-high': 'Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee above maximum',
      'wallet-reserve-target-too-low-trigger-input-fee-input': 'Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee, unrecognized input',
      'wallet-reserve-target-input':
          'Reserve recipient, Target, unrecognized input',
      'wallet-reserve-target-input-fee-5':
          'Reserve recipient, Target, unrecognized input, Fee at 5%',
      'wallet-reserve-target-input-fee-too-high':
          'Reserve recipient, Target, unrecognized input, Fee above maximum',
      'wallet-reserve-target-input-fee-input': 'Reserve recipient, Target, unrecognized input, Fee, unrecognized input',
      'wallet-reserve-target-input-trigger-too-low': 'Reserve recipient, Target, unrecognized input, Maximum below 2x target',
      'wallet-reserve-target-input-trigger-too-low-fee-5': 'Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee at 5%',
      'wallet-reserve-target-input-trigger-too-low-fee-too-high': 'Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee above maximum',
      'wallet-reserve-target-input-trigger-too-low-fee-input': 'Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee, unrecognized input',
      'wallet-reserve-target-input-trigger-input': 'Reserve recipient, Target, unrecognized input, Maximum, unrecognized input',
      'wallet-reserve-target-input-trigger-input-fee-5': 'Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee at 5%',
      'wallet-reserve-target-input-trigger-input-fee-too-high': 'Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee above maximum',
      'wallet-reserve-target-input-trigger-input-fee-input': 'Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-fee-5': 'BTC, Fee at 5%',
      'btc-fee-too-high': 'BTC, Fee above maximum',
      'btc-fee-input': 'BTC, Fee, unrecognized input',
      'btc-trigger-too-low': 'BTC, Maximum below 2x target',
      'btc-trigger-too-low-fee-5': 'BTC, Maximum below 2x target, Fee at 5%',
      'btc-trigger-too-low-fee-too-high':
          'BTC, Maximum below 2x target, Fee above maximum',
      'btc-trigger-too-low-fee-input':
          'BTC, Maximum below 2x target, Fee, unrecognized input',
      'btc-trigger-input': 'BTC, Maximum, unrecognized input',
      'btc-trigger-input-fee-5': 'BTC, Maximum, unrecognized input, Fee at 5%',
      'btc-trigger-input-fee-too-high':
          'BTC, Maximum, unrecognized input, Fee above maximum',
      'btc-trigger-input-fee-input':
          'BTC, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-target-too-low': 'BTC, Target below minimum',
      'btc-target-too-low-fee-5': 'BTC, Target below minimum, Fee at 5%',
      'btc-target-too-low-fee-too-high':
          'BTC, Target below minimum, Fee above maximum',
      'btc-target-too-low-fee-input':
          'BTC, Target below minimum, Fee, unrecognized input',
      'btc-target-too-low-trigger-too-low':
          'BTC, Target below minimum, Maximum below 2x target',
      'btc-target-too-low-trigger-too-low-fee-5':
          'BTC, Target below minimum, Maximum below 2x target, Fee at 5%',
      'btc-target-too-low-trigger-too-low-fee-too-high': 'BTC, Target below minimum, Maximum below 2x target, Fee above maximum',
      'btc-target-too-low-trigger-too-low-fee-input': 'BTC, Target below minimum, Maximum below 2x target, Fee, unrecognized input',
      'btc-target-too-low-trigger-input':
          'BTC, Target below minimum, Maximum, unrecognized input',
      'btc-target-too-low-trigger-input-fee-5':
          'BTC, Target below minimum, Maximum, unrecognized input, Fee at 5%',
      'btc-target-too-low-trigger-input-fee-too-high': 'BTC, Target below minimum, Maximum, unrecognized input, Fee above maximum',
      'btc-target-too-low-trigger-input-fee-input': 'BTC, Target below minimum, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-target-input': 'BTC, Target, unrecognized input',
      'btc-target-input-fee-5': 'BTC, Target, unrecognized input, Fee at 5%',
      'btc-target-input-fee-too-high':
          'BTC, Target, unrecognized input, Fee above maximum',
      'btc-target-input-fee-input':
          'BTC, Target, unrecognized input, Fee, unrecognized input',
      'btc-target-input-trigger-too-low':
          'BTC, Target, unrecognized input, Maximum below 2x target',
      'btc-target-input-trigger-too-low-fee-5':
          'BTC, Target, unrecognized input, Maximum below 2x target, Fee at 5%',
      'btc-target-input-trigger-too-low-fee-too-high': 'BTC, Target, unrecognized input, Maximum below 2x target, Fee above maximum',
      'btc-target-input-trigger-too-low-fee-input': 'BTC, Target, unrecognized input, Maximum below 2x target, Fee, unrecognized input',
      'btc-target-input-trigger-input':
          'BTC, Target, unrecognized input, Maximum, unrecognized input',
      'btc-target-input-trigger-input-fee-5': 'BTC, Target, unrecognized input, Maximum, unrecognized input, Fee at 5%',
      'btc-target-input-trigger-input-fee-too-high': 'BTC, Target, unrecognized input, Maximum, unrecognized input, Fee above maximum',
      'btc-target-input-trigger-input-fee-input': 'BTC, Target, unrecognized input, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-wallet-reserve': 'BTC, Reserve recipient',
      'btc-wallet-reserve-fee-5': 'BTC, Reserve recipient, Fee at 5%',
      'btc-wallet-reserve-fee-too-high':
          'BTC, Reserve recipient, Fee above maximum',
      'btc-wallet-reserve-fee-input':
          'BTC, Reserve recipient, Fee, unrecognized input',
      'btc-wallet-reserve-trigger-too-low':
          'BTC, Reserve recipient, Maximum below 2x target',
      'btc-wallet-reserve-trigger-too-low-fee-5':
          'BTC, Reserve recipient, Maximum below 2x target, Fee at 5%',
      'btc-wallet-reserve-trigger-too-low-fee-too-high':
          'BTC, Reserve recipient, Maximum below 2x target, Fee above maximum',
      'btc-wallet-reserve-trigger-too-low-fee-input': 'BTC, Reserve recipient, Maximum below 2x target, Fee, unrecognized input',
      'btc-wallet-reserve-trigger-input':
          'BTC, Reserve recipient, Maximum, unrecognized input',
      'btc-wallet-reserve-trigger-input-fee-5':
          'BTC, Reserve recipient, Maximum, unrecognized input, Fee at 5%',
      'btc-wallet-reserve-trigger-input-fee-too-high': 'BTC, Reserve recipient, Maximum, unrecognized input, Fee above maximum',
      'btc-wallet-reserve-trigger-input-fee-input': 'BTC, Reserve recipient, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-wallet-reserve-target-too-low':
          'BTC, Reserve recipient, Target below minimum',
      'btc-wallet-reserve-target-too-low-fee-5':
          'BTC, Reserve recipient, Target below minimum, Fee at 5%',
      'btc-wallet-reserve-target-too-low-fee-too-high':
          'BTC, Reserve recipient, Target below minimum, Fee above maximum',
      'btc-wallet-reserve-target-too-low-fee-input': 'BTC, Reserve recipient, Target below minimum, Fee, unrecognized input',
      'btc-wallet-reserve-target-too-low-trigger-too-low': 'BTC, Reserve recipient, Target below minimum, Maximum below 2x target',
      'btc-wallet-reserve-target-too-low-trigger-too-low-fee-5': 'BTC, Reserve recipient, Target below minimum, Maximum below 2x target, Fee at 5%',
      'btc-wallet-reserve-target-too-low-trigger-too-low-fee-too-high': 'BTC, Reserve recipient, Target below minimum, Maximum below 2x target, Fee above maximum',
      'btc-wallet-reserve-target-too-low-trigger-too-low-fee-input': 'BTC, Reserve recipient, Target below minimum, Maximum below 2x target, Fee, unrecognized input',
      'btc-wallet-reserve-target-too-low-trigger-input': 'BTC, Reserve recipient, Target below minimum, Maximum, unrecognized input',
      'btc-wallet-reserve-target-too-low-trigger-input-fee-5': 'BTC, Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee at 5%',
      'btc-wallet-reserve-target-too-low-trigger-input-fee-too-high': 'BTC, Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee above maximum',
      'btc-wallet-reserve-target-too-low-trigger-input-fee-input': 'BTC, Reserve recipient, Target below minimum, Maximum, unrecognized input, Fee, unrecognized input',
      'btc-wallet-reserve-target-input':
          'BTC, Reserve recipient, Target, unrecognized input',
      'btc-wallet-reserve-target-input-fee-5':
          'BTC, Reserve recipient, Target, unrecognized input, Fee at 5%',
      'btc-wallet-reserve-target-input-fee-too-high': 'BTC, Reserve recipient, Target, unrecognized input, Fee above maximum',
      'btc-wallet-reserve-target-input-fee-input': 'BTC, Reserve recipient, Target, unrecognized input, Fee, unrecognized input',
      'btc-wallet-reserve-target-input-trigger-too-low': 'BTC, Reserve recipient, Target, unrecognized input, Maximum below 2x target',
      'btc-wallet-reserve-target-input-trigger-too-low-fee-5': 'BTC, Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee at 5%',
      'btc-wallet-reserve-target-input-trigger-too-low-fee-too-high': 'BTC, Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee above maximum',
      'btc-wallet-reserve-target-input-trigger-too-low-fee-input': 'BTC, Reserve recipient, Target, unrecognized input, Maximum below 2x target, Fee, unrecognized input',
      'btc-wallet-reserve-target-input-trigger-input': 'BTC, Reserve recipient, Target, unrecognized input, Maximum, unrecognized input',
      'btc-wallet-reserve-target-input-trigger-input-fee-5': 'BTC, Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee at 5%',
      'btc-wallet-reserve-target-input-trigger-input-fee-too-high': 'BTC, Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee above maximum',
      'btc-wallet-reserve-target-input-trigger-input-fee-input': 'BTC, Reserve recipient, Target, unrecognized input, Maximum, unrecognized input, Fee, unrecognized input',
    },
    'move-swap-settings': {'default': 'Default', 'dev-mode': 'Developer mode'},
    'move-swap-rescue': {
      'unverified': 'Amount unverified',
      'short-lockup': 'Amount lower than expected',
    },
    'activity-list': {'ready': 'Activity', 'loading': 'Loading'},
    'activity-swap': {
      'pending': 'Sending lockup',
      'funded': 'Lockup sent',
      'completed': 'Confirmed',
      'completed-adjusted': 'Confirmed with adjusted fees',
      'failed': 'Failed',
    },
    'receive-lightning-qr': {
      'standard': 'Standard fees',
      'high-fees': 'High provider fee',
    },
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

  static const _exchangeSettings = {
    'signed-in': 'Signed in',
    'signed-out': 'Signed out',
    'website-only': 'Website-only account',
    'disabled': 'Disabled',
    'unreadable': 'Unreadable',
    'sign-out-incomplete': 'Sign-out incomplete',
  };

  static String of(BuildContext context, String entryId, {String? fallback}) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AtlasFixtureSelection>();
    final reportFallback = scope?.onFallback;
    if (fallback != null && reportFallback != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) reportFallback(entryId, fallback);
      });
    }
    return scope?.values[entryId] ??
        fallback ??
        labels[entryId]?.keys.first ??
        '';
  }

  static void select(BuildContext context, String entryId, String value) {
    if (labels[entryId]?.containsKey(value) != true) return;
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

  const AtlasFixtureSelection({
    required this.values,
    required this.onSelected,
    this.onFallback,
    required super.child,
    super.key,
  });

  @override
  bool updateShouldNotify(AtlasFixtureSelection oldWidget) =>
      oldWidget.values != values;
}
