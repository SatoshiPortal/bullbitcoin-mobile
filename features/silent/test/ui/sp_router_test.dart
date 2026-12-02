import 'package:primitives/primitives.dart';
import 'package:silent/src/domain/entities/sp_payment.dart';
import 'package:silent/src/ui/sp_router.dart';
import 'package:flutter_test/flutter_test.dart';

// Unit tests for the PURE `spRedirect` gate. No widget tree,
// no hand-copied redirect closure: the router's real decision is exercised
// directly, so a widget test cannot drift from the shipped gate.
void main() {
  final walletHome = '/home';
  final spSetup = SpSetupRoute.spSetup.path;

  String? redirect(
    String path, {
    NetworkEnv? environment = NetworkEnv.mainnet,
    bool isSpWalletSetup = true,
  }) => spRedirect(
    path,
    environment: environment,
    isSpWalletSetup: isSpWalletSetup,
    gateClosedRedirectPath: walletHome,
  );

  test(
    'regtest gates established and setup routes without deleting the account',
    () {
      for (final path in [
        ...SpRoute.values.map((r) => r.path),
        SpSetupRoute.spSetup.path,
      ]) {
        expect(redirect(path, environment: NetworkEnv.regtest), walletHome);
      }
    },
  );

  group('non-SP paths are always allowed', () {
    test('a wallet-home path is never redirected, even on regtest', () {
      expect(redirect(walletHome, environment: NetworkEnv.regtest), isNull);
      expect(redirect('/some/other/path'), isNull);
    });
  });

  group('an unknown network redirects every SP route to wallet home', () {
    for (final route in SpRoute.values) {
      test('${route.path}: no network -> wallet home', () {
        expect(redirect(route.path, environment: null), walletHome);
      });
    }

    test('a nested SP sub-path is gated too', () {
      expect(
        redirect('${SpRoute.spWalletDetail.path}/extra', environment: null),
        walletHome,
      );
    });
  });

  group('not set up redirects to SP setup', () {
    for (final route in SpRoute.values) {
      test('${route.path}: not set up -> SP setup', () {
        expect(redirect(route.path, isSpWalletSetup: false), spSetup);
      });
    }
  });

  group('set up on a supported network is allowed', () {
    for (final route in SpRoute.values) {
      test('${route.path}: mainnet + setup -> allow', () {
        expect(redirect(route.path), isNull);
      });
    }
  });

  group('spTransactionDetailsRedirect guards the unchecked extra cast', () {
    test('redirects to SP coins when extra is not an SpPayment', () {
      expect(spTransactionDetailsRedirect(null), SpRoute.spCoins.path);
      expect(
        spTransactionDetailsRedirect('not a payment'),
        SpRoute.spCoins.path,
      );
    });

    test('allows the navigation when extra is a valid SpPayment', () {
      final payment = SpPayment(
        txid: 'aabbcc',
        direction: SpPaymentDirection.receive,
        status: SpPaymentStatus.unconfirmed,
        amountSat: Sats.fromInt(1000),
      );
      expect(spTransactionDetailsRedirect(payment), isNull);
    });
  });
}
