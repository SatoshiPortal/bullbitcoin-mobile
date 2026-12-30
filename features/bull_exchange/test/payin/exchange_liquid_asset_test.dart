import 'package:bull_exchange/src/payin/exchange_liquid_asset.dart';
import 'package:exchange/exchange.dart' show ExchangeEnvironment;
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart' show AssetConstants;

void main() {
  test('each network has its own L-BTC asset id', () {
    expect(
      ExchangeLiquidAsset.idFor(environment: ExchangeEnvironment.mainnet),
      AssetConstants.lbtcMainnet,
    );
    expect(
      ExchangeLiquidAsset.idFor(environment: ExchangeEnvironment.testnet),
      AssetConstants.lbtcTestnet,
    );
  });

  group('paymentUri', () {
    test('is the address alone on regtest', () {
      expect(
        ExchangeLiquidAsset.paymentUri(
          address: 'el1qqexample',
          amountBtc: 0.001,
          environment: ExchangeEnvironment.regtest,
        ),
        'el1qqexample',
      );
    });

    for (final environment in [
      ExchangeEnvironment.mainnet,
      ExchangeEnvironment.testnet,
    ]) {
      test('carries the ${environment.name} asset id', () {
        final uri = Uri.parse(
          ExchangeLiquidAsset.paymentUri(
            address: 'tlq1qqexample',
            amountBtc: 0.001,
            environment: environment,
          ),
        );

        expect(uri.scheme, 'liquidnetwork');
        expect(uri.path, 'tlq1qqexample');
        expect(
          uri.queryParameters['assetid'],
          ExchangeLiquidAsset.idFor(environment: environment),
        );
        expect(uri.queryParameters['amount'], isNotNull);
      });
    }
  });
}
