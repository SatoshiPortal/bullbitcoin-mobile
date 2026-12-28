import 'package:swaps/src/swap_diagnostic_category.dart';
import 'package:test/test.dart';

void main() {
  test('a refused broadcast is labelled by its reason, never by its text', () {
    expect(
      broadcastRefusalCategory(
        'Electrum(Protocol(String("min relay fee not met, 20 < 138")))',
      ),
      'fee_too_low',
    );
    expect(
      broadcastRefusalCategory('bad-txns-inputs-missingorspent'),
      'inputs_missing_or_spent',
    );
    expect(broadcastRefusalCategory('txn-mempool-conflict'), 'conflict');
    expect(broadcastRefusalCategory('non-final'), 'not_final');
    expect(
      broadcastRefusalCategory('mandatory-script-verify-flag-failed'),
      'script_invalid',
    );
    expect(broadcastRefusalCategory('something a node made up'), 'other');
  });
}
