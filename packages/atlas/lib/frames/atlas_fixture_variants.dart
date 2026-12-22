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
    'signers-bitbox-import': {
      'initial': 'Initial',
      'initial-nested-segwit': 'Nested Segwit selected',
      ..._bitBoxProgress,
      ..._bitBoxEnd,
    },
    'signers-bitbox-sign': {
      'initial': 'Initial',
      ..._bitBoxProgress,
      ..._bitBoxEnd,
    },
    'signers-bitbox-verify': {
      'initial': 'Initial',
      ..._bitBoxProgress,
      'address-verification': 'Address verification',
      ..._bitBoxEnd,
    },
    'signers-ledger-import': {
      'initial': 'Initial',
      'initial-nested-segwit': 'Nested Segwit selected',
      'initial-legacy': 'Legacy selected',
      ..._ledgerProgress,
      ..._ledgerEnd,
    },
    'signers-ledger-sign': {
      'initial': 'Initial',
      ..._ledgerProgress,
      ..._ledgerEnd,
    },
    'signers-ledger-verify': {
      'initial': 'Initial',
      ..._ledgerProgress,
      ..._ledgerEnd,
    },
    'signers-show-psbt': {
      'coldcard-q': 'Coldcard Q (QR and NFC)',
      'jade': 'Jade (QR)',
      'no-device': 'No QR signer',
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

  static const _bitBoxProgress = {
    'scanning': 'Scanning',
    'connecting': 'Connecting',
    'processing': 'Processing',
    'password': 'Waiting for password',
    'pairing': 'Pairing code',
  };

  static const _bitBoxEnd = {
    'success': 'Success',
    'error': 'No device found',
    'error-permission-denied': 'Permission denied',
  };

  static const _ledgerProgress = {
    'scanning': 'Scanning',
    'connecting': 'Connecting',
    'processing': 'Processing',
  };

  static const _ledgerEnd = {
    'success': 'Success',
    'error': 'No device found',
    'error-permission-denied': 'Permission denied',
    'error-bluetooth-off': 'Bluetooth off',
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
