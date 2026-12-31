import 'package:silent/src/domain/entities/sp_address.dart';
import 'package:silent/src/domain/entities/sp_address_kind.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SilentAddress constructor', () {
    test('an sp1 address is a mainnet silent payment', () {
      expect(
        SilentAddress('sp1qexample').kind,
        SilentAddressKind.silentPaymentMainnet,
      );
    });

    test('a tsp1 address is a testnet silent payment', () {
      expect(
        SilentAddress('tsp1qexample').kind,
        SilentAddressKind.silentPaymentTestnet,
      );
    });

    test('an sprt1 address is a regtest silent payment', () {
      expect(
        SilentAddress('sprt1qexample').kind,
        SilentAddressKind.silentPaymentRegtest,
      );
    });

    test('a bech32 prefix carries its network', () {
      expect(
        SilentAddress('bc1qexample').kind,
        SilentAddressKind.bitcoinMainnet,
      );
      expect(
        SilentAddress('tb1qexample').kind,
        SilentAddressKind.bitcoinTestnet,
      );
      expect(
        SilentAddress('bcrt1qexample').kind,
        SilentAddressKind.bitcoinRegtest,
      );
    });

    test('a legacy prefix is mainnet or the shared non-mainnet kind', () {
      for (final input in ['1abc', '3abc']) {
        expect(SilentAddress(input).kind, SilentAddressKind.bitcoinMainnet);
      }
      for (final input in ['2abc', 'mabc', 'nabc']) {
        expect(
          SilentAddress(input).kind,
          SilentAddressKind.bitcoinLegacyNonMainnet,
        );
      }
    });

    test('case and surrounding spaces are ignored', () {
      final address = SilentAddress('  SPRT1QEXAMPLE ');
      expect(address.kind, SilentAddressKind.silentPaymentRegtest);
      expect(address.value, 'SPRT1QEXAMPLE');
    });

    test('the dust limit follows the output type', () {
      for (final (input, limit) in [
        ('sprt1qexample', 330),
        ('bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4', 294),
        ('bcrt1q2dycj8ql540pvcsc5wcs43867cy065kqk20w8t', 294),
        ('bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3', 330),
        ('bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0', 330),
        ('3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy', 540),
        ('1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2', 546),
      ]) {
        expect(SilentAddress(input).dustLimitSat, limit, reason: input);
      }
    });

    test('throws on an unrecognized address', () {
      expect(() => SilentAddress('zzz'), throwsArgumentError);
    });
  });
}
