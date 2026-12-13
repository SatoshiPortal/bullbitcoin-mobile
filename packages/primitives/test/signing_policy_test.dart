import 'package:primitives/primitives.dart';
import 'package:test/test.dart';

void main() {
  test('UnrestrictedSigningPolicy allows every request', () async {
    const policy = UnrestrictedSigningPolicy();
    expect(
      await policy.allows(
        walletId: 'a',
        network: BitcoinNetwork.regtest,
        outputAddresses: const ['addr'],
      ),
      isTrue,
    );
    expect(
      await policy.allows(
        walletId: 'b',
        network: LiquidNetwork.regtest,
        outputAddresses: const [],
      ),
      isTrue,
    );
  });
}
