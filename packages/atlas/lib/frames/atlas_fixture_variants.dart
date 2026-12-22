import 'package:atlas/frames/pages/settings_server_variants.dart';
import 'package:material_ui/material_ui.dart';

/// Fixture controls belong to the viewer, outside the simulated phone.
abstract final class AtlasFixtureVariants {
  static final labels = {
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
    'tools-views': {'personal': 'Personal in use', 'work': 'Work in use'},
    'settings-electrum': electrumVariantLabels,
    'settings-mempool': mempoolVariantLabels,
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

  /// Entries whose states are compositions of dimensions: the viewer lists the
  /// starting points in [labels], and every valid composition is also
  /// selectable. [label] names a composition, and fails on an invalid one.
  static final _composed =
      <
        String,
        ({bool Function(String) isValid, String Function(String) label})
      >{
        'settings-electrum': (
          isValid: isElectrumVariant,
          label: electrumVariantLabel,
        ),
        'settings-mempool': (
          isValid: isMempoolVariant,
          label: mempoolVariantLabel,
        ),
      };

  static bool _accepts(String entryId, String value) =>
      labels[entryId]?.containsKey(value) == true ||
      _composed[entryId]?.isValid(value) == true;

  /// The choices of [entryId], with [current] when it is a composition the
  /// listed starting points do not include.
  static Map<String, String>? options(String? entryId, String? current) {
    final listed = labels[entryId];
    if (listed == null || current == null || listed.containsKey(current)) {
      return listed;
    }
    final composed = _composed[entryId];
    if (composed == null || !composed.isValid(current)) return listed;
    return {current: composed.label(current), ...listed};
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

  static void select(BuildContext context, String entryId, String value) {
    if (!_accepts(entryId, value)) return;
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
