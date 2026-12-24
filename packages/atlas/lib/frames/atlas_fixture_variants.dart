import 'package:atlas/frames/pages/activity_filter_fixture.dart';
import 'package:atlas/frames/pages/settings_server_variants.dart';
import 'package:atlas/frames/pages/settings_tor_variants.dart';
import 'package:atlas/frames/pages/settings_state_fixture.dart';
import 'package:atlas/frames/pages/settings_shortcuts_frame.dart';
import 'package:atlas/frames/pages/settings_logs_frame.dart';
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
      'internal-exact': 'Internal transfer, receive exact amount',
      'internal-max': 'Internal transfer, MAX',
      'external-empty-fee': 'External address, empty, subtract fees',
      'external-empty': 'External address, empty',
      'external-empty-max': 'External address, empty, MAX',
      'external-valid-fee': 'External address, recognized, subtract fees',
      'external-valid': 'External address, recognized',
      'external-valid-max': 'External address, recognized, MAX',
      'external-invalid-fee': 'External address, invalid, subtract fees',
      'external-invalid': 'External address, invalid',
      'external-invalid-max': 'External address, invalid, MAX',
      'internal-liquid': 'Internal transfer from Instant payments',
      'internal-liquid-exact':
          'Internal transfer from Instant payments, receive exact amount',
      'internal-liquid-max': 'Internal transfer from Instant payments, MAX',
      'internal-zero': 'Internal transfer, no amount',
      'internal-insufficient': 'Internal transfer, amount above the balance',
      'internal-minimum': 'Internal transfer, amount below the minimum',
      'internal-100k': 'Internal transfer, 100,000 sats',
      'internal-quoting': 'Internal transfer, quoting 100,000 sats',
      'internal-unrecognized': 'Internal transfer, unrecognized amount',
      'internal-exact-zero':
          'Internal transfer, receive exact amount, no amount',
      'internal-exact-insufficient':
          'Internal transfer, receive exact amount, amount above the balance',
      'internal-exact-minimum':
          'Internal transfer, receive exact amount, amount below the minimum',
      'internal-exact-100k':
          'Internal transfer, receive exact amount, 100,000 sats',
      'internal-exact-quoting':
          'Internal transfer, receive exact amount, quoting 100,000 sats',
      'internal-exact-unrecognized':
          'Internal transfer, receive exact amount, unrecognized amount',
      'internal-liquid-zero':
          'Internal transfer from Instant payments, no amount',
      'internal-liquid-insufficient':
          'Internal transfer from Instant payments, amount above the balance',
      'internal-liquid-minimum':
          'Internal transfer from Instant payments, amount below the minimum',
      'internal-liquid-100k':
          'Internal transfer from Instant payments, 100,000 sats',
      'internal-liquid-quoting':
          'Internal transfer from Instant payments, quoting 100,000 sats',
      'internal-liquid-unrecognized':
          'Internal transfer from Instant payments, unrecognized amount',
      'internal-liquid-exact-zero': 'Internal transfer from Instant payments, receive exact amount, no amount',
      'internal-liquid-exact-insufficient': 'Internal transfer from Instant payments, receive exact amount, amount above the balance',
      'internal-liquid-exact-minimum': 'Internal transfer from Instant payments, receive exact amount, amount below the minimum',
      'internal-liquid-exact-100k': 'Internal transfer from Instant payments, receive exact amount, 100,000 sats',
      'internal-liquid-exact-quoting': 'Internal transfer from Instant payments, receive exact amount, quoting 100,000 sats',
      'internal-liquid-exact-unrecognized': 'Internal transfer from Instant payments, receive exact amount, unrecognized amount',
      'external-liquid-empty-fee':
          'External address, empty from Instant payments, subtract fees',
      'external-liquid-empty': 'External address, empty from Instant payments',
      'external-liquid-empty-max':
          'External address, empty from Instant payments, MAX',
      'external-liquid-valid-fee':
          'External address, recognized from Instant payments, subtract fees',
      'external-liquid-valid':
          'External address, recognized from Instant payments',
      'external-liquid-valid-max':
          'External address, recognized from Instant payments, MAX',
      'external-liquid-invalid-fee':
          'External address, invalid from Instant payments, subtract fees',
      'external-liquid-invalid':
          'External address, invalid from Instant payments',
      'external-liquid-invalid-max':
          'External address, invalid from Instant payments, MAX',
      'internal-max-unrecognized':
          'Internal transfer, MAX, unrecognized amount',
      'external-empty-fee-zero':
          'External address, empty, subtract fees, no amount',
      'external-empty-fee-insufficient':
          'External address, empty, subtract fees, amount above the balance',
      'external-empty-fee-minimum':
          'External address, empty, subtract fees, amount below the minimum',
      'external-empty-fee-100k':
          'External address, empty, subtract fees, 100,000 sats',
      'external-empty-fee-quoting':
          'External address, empty, subtract fees, quoting 100,000 sats',
      'external-empty-fee-unrecognized':
          'External address, empty, subtract fees, unrecognized amount',
      'external-empty-zero': 'External address, empty, no amount',
      'external-empty-insufficient':
          'External address, empty, amount above the balance',
      'external-empty-minimum':
          'External address, empty, amount below the minimum',
      'external-empty-100k': 'External address, empty, 100,000 sats',
      'external-empty-quoting': 'External address, empty, quoting 100,000 sats',
      'external-empty-unrecognized':
          'External address, empty, unrecognized amount',
      'external-empty-max-unrecognized':
          'External address, empty, MAX, unrecognized amount',
      'external-valid-fee-zero':
          'External address, recognized, subtract fees, no amount',
      'external-valid-fee-insufficient': 'External address, recognized, subtract fees, amount above the balance',
      'external-valid-fee-minimum': 'External address, recognized, subtract fees, amount below the minimum',
      'external-valid-fee-100k':
          'External address, recognized, subtract fees, 100,000 sats',
      'external-valid-fee-quoting':
          'External address, recognized, subtract fees, quoting 100,000 sats',
      'external-valid-fee-unrecognized':
          'External address, recognized, subtract fees, unrecognized amount',
      'external-valid-zero': 'External address, recognized, no amount',
      'external-valid-insufficient':
          'External address, recognized, amount above the balance',
      'external-valid-minimum':
          'External address, recognized, amount below the minimum',
      'external-valid-100k': 'External address, recognized, 100,000 sats',
      'external-valid-quoting':
          'External address, recognized, quoting 100,000 sats',
      'external-valid-unrecognized':
          'External address, recognized, unrecognized amount',
      'external-valid-max-unrecognized':
          'External address, recognized, MAX, unrecognized amount',
      'external-invalid-fee-zero':
          'External address, invalid, subtract fees, no amount',
      'external-invalid-fee-insufficient':
          'External address, invalid, subtract fees, amount above the balance',
      'external-invalid-fee-minimum':
          'External address, invalid, subtract fees, amount below the minimum',
      'external-invalid-fee-100k':
          'External address, invalid, subtract fees, 100,000 sats',
      'external-invalid-fee-quoting':
          'External address, invalid, subtract fees, quoting 100,000 sats',
      'external-invalid-fee-unrecognized':
          'External address, invalid, subtract fees, unrecognized amount',
      'external-invalid-zero': 'External address, invalid, no amount',
      'external-invalid-insufficient':
          'External address, invalid, amount above the balance',
      'external-invalid-minimum':
          'External address, invalid, amount below the minimum',
      'external-invalid-100k': 'External address, invalid, 100,000 sats',
      'external-invalid-quoting':
          'External address, invalid, quoting 100,000 sats',
      'external-invalid-unrecognized':
          'External address, invalid, unrecognized amount',
      'external-invalid-max-unrecognized':
          'External address, invalid, MAX, unrecognized amount',
      'internal-liquid-max-unrecognized':
          'Internal transfer from Instant payments, MAX, unrecognized amount',
      'external-liquid-empty-fee-zero': 'External address, empty from Instant payments, subtract fees, no amount',
      'external-liquid-empty-fee-insufficient': 'External address, empty from Instant payments, subtract fees, amount above the balance',
      'external-liquid-empty-fee-minimum': 'External address, empty from Instant payments, subtract fees, amount below the minimum',
      'external-liquid-empty-fee-100k': 'External address, empty from Instant payments, subtract fees, 100,000 sats',
      'external-liquid-empty-fee-quoting': 'External address, empty from Instant payments, subtract fees, quoting 100,000 sats',
      'external-liquid-empty-fee-unrecognized': 'External address, empty from Instant payments, subtract fees, unrecognized amount',
      'external-liquid-empty-zero':
          'External address, empty from Instant payments, no amount',
      'external-liquid-empty-insufficient': 'External address, empty from Instant payments, amount above the balance',
      'external-liquid-empty-minimum': 'External address, empty from Instant payments, amount below the minimum',
      'external-liquid-empty-100k':
          'External address, empty from Instant payments, 100,000 sats',
      'external-liquid-empty-quoting':
          'External address, empty from Instant payments, quoting 100,000 sats',
      'external-liquid-empty-unrecognized':
          'External address, empty from Instant payments, unrecognized amount',
      'external-liquid-empty-max-unrecognized': 'External address, empty from Instant payments, MAX, unrecognized amount',
      'external-liquid-valid-fee-zero': 'External address, recognized from Instant payments, subtract fees, no amount',
      'external-liquid-valid-fee-insufficient': 'External address, recognized from Instant payments, subtract fees, amount above the balance',
      'external-liquid-valid-fee-minimum': 'External address, recognized from Instant payments, subtract fees, amount below the minimum',
      'external-liquid-valid-fee-100k': 'External address, recognized from Instant payments, subtract fees, 100,000 sats',
      'external-liquid-valid-fee-quoting': 'External address, recognized from Instant payments, subtract fees, quoting 100,000 sats',
      'external-liquid-valid-fee-unrecognized': 'External address, recognized from Instant payments, subtract fees, unrecognized amount',
      'external-liquid-valid-zero':
          'External address, recognized from Instant payments, no amount',
      'external-liquid-valid-insufficient': 'External address, recognized from Instant payments, amount above the balance',
      'external-liquid-valid-minimum': 'External address, recognized from Instant payments, amount below the minimum',
      'external-liquid-valid-100k':
          'External address, recognized from Instant payments, 100,000 sats',
      'external-liquid-valid-quoting': 'External address, recognized from Instant payments, quoting 100,000 sats',
      'external-liquid-valid-unrecognized': 'External address, recognized from Instant payments, unrecognized amount',
      'external-liquid-valid-max-unrecognized': 'External address, recognized from Instant payments, MAX, unrecognized amount',
      'external-liquid-invalid-fee-zero': 'External address, invalid from Instant payments, subtract fees, no amount',
      'external-liquid-invalid-fee-insufficient': 'External address, invalid from Instant payments, subtract fees, amount above the balance',
      'external-liquid-invalid-fee-minimum': 'External address, invalid from Instant payments, subtract fees, amount below the minimum',
      'external-liquid-invalid-fee-100k': 'External address, invalid from Instant payments, subtract fees, 100,000 sats',
      'external-liquid-invalid-fee-quoting': 'External address, invalid from Instant payments, subtract fees, quoting 100,000 sats',
      'external-liquid-invalid-fee-unrecognized': 'External address, invalid from Instant payments, subtract fees, unrecognized amount',
      'external-liquid-invalid-zero':
          'External address, invalid from Instant payments, no amount',
      'external-liquid-invalid-insufficient': 'External address, invalid from Instant payments, amount above the balance',
      'external-liquid-invalid-minimum': 'External address, invalid from Instant payments, amount below the minimum',
      'external-liquid-invalid-100k':
          'External address, invalid from Instant payments, 100,000 sats',
      'external-liquid-invalid-quoting': 'External address, invalid from Instant payments, quoting 100,000 sats',
      'external-liquid-invalid-unrecognized': 'External address, invalid from Instant payments, unrecognized amount',
      'external-liquid-invalid-max-unrecognized': 'External address, invalid from Instant payments, MAX, unrecognized amount',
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
    'receive-lightning': {
      'ready': 'Amount ready',
      'empty': 'No amount',
      'below-min': 'Below the minimum',
      'above-max': 'Above the maximum',
    },
    'receive-lightning-amount': {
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
    'settings-electrum': electrumVariantLabels,
    'settings-mempool': mempoolVariantLabels,
    'settings-tor': torVariantLabels,
    'settings-shortcuts': ShortcutsFrameState.labels,
    'settings-exchange-shortcuts': ShortcutsFrameState.labels,
    'settings-logs': LogsFrameState.labels,
    ...SettingsStateFixture.variantLabels,
    'settings-service-status': {
      'initial': 'Initial result',
      'refreshed': 'Refreshed result',
    },
    'accounts-addresses': {
      'receive': 'Receive addresses',
      'change': 'Change addresses',
    },
    'accounts-wallet': {'ready': 'Wallet detail', 'syncing': 'Syncing history'},
    'home-wallet': {
      'ready': 'Wallet home',
      'bitcoin-offline': 'Bitcoin server unavailable',
      'liquid-offline': 'Liquid server unavailable',
      'servers-offline': 'Both servers unavailable',
      'unavailable': 'Wallet load warning',
    },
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
    'exchange-account': {
      'ready': 'Signed in',
      'loading': 'Loading account',
      'logout-failed': 'Sign-out failed',
    },
    'exchange-auto-buy': {
      'intro': 'Introduction',
      'wallets': 'Default wallets',
      'review': 'Review',
      'restricted': 'Funding restricted',
    },
    'exchange-buy': {
      'entry': 'Amount',
      'review': 'Review',
      'no-balance': 'No funded balance',
      'error': 'Over balance',
    },
    'exchange-dca': {
      'entry': 'Amount',
      'review': 'Review',
      'no-balance': 'No funded balance',
      'error': 'Over balance',
    },
    'exchange-fund': {
      'canada': 'Canada',
      'europe': 'Europe',
      'interac': 'Interac instructions',
      'sepa': 'SEPA instructions',
      'loading': 'Loading',
      'restricted': 'Funding restricted',
    },
    'exchange-limit-create': {
      'intro': 'Introduction',
      'target': 'Target price',
      'no-balance': 'No funded balance',
    },
    'exchange-limit-details': {
      'active': 'Waiting for the price',
      'cancelled': 'Cancelled',
      'loading': 'Loading',
      'missing': 'Order not found',
    },
    'exchange-pay': {
      'recipients': 'Recipients',
      'empty': 'No recipients',
      'loading': 'Loading recipients',
      'details': 'Recipient details',
      'entry': 'Amount',
      'review': 'Review',
    },
    'exchange-secure-upload': {
      'ready': 'Ready to upload',
      'reviewing': 'In review',
      'accepted': 'Accepted',
      'rejected': 'Rejected',
      'loading': 'Loading',
      'error': 'Read failed',
    },
    'exchange-sell': {
      'entry': 'Amount',
      'review': 'Review',
      'error': 'Wallet maximum unavailable',
    },
    'exchange-support-chat': {
      'signed-out': 'Sign-in required',
      'thread': 'Conversation',
      'empty': 'Empty conversation',
    },
    'exchange-withdraw': {
      'entry': 'Amount',
      'review': 'Review',
      'error': 'Over balance',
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
        'settings-tor': (isValid: isTorVariant, label: torVariantLabel),
        for (final entryId in [
          'settings-app',
          'settings-danger-zone',
          'settings-payjoin',
          'settings-permissions',
        ])
          entryId: (
            isValid: (value) => SettingsStateFixture.isValid(entryId, value),
            label: SettingsStateFixture.label,
          ),
        for (final entryId in [
          'settings-shortcuts',
          'settings-exchange-shortcuts',
        ])
          entryId: (
            isValid: (value) => ShortcutsFrameState.accepts(
              value,
              exchange: entryId == 'settings-exchange-shortcuts',
            ),
            label: (_) => 'Customized shortcuts',
          ),
        'settings-logs': (
          isValid: LogsFrameState.accepts,
          label: (_) => 'Filtered logs',
        ),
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
      _composed[entryId]?.isValid(value) == true ||
      (entryId == _coins && coinsVariantOf(value) != null) ||
      (_filteredLists.contains(entryId) &&
          activityFilterSelection(value) != null);

  /// What the viewer calls [value] among the variants of [entryId].
  static String labelOf(String entryId, String value) {
    final fixed = labels[entryId]?[value];
    if (fixed != null) return fixed;
    final composed = _composed[entryId];
    if (composed != null && composed.isValid(value)) {
      return composed.label(value);
    }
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
