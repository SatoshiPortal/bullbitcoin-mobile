import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

/// Reads what the exchange has for [ExchangeSession]'s account after a save
/// whose outcome was unknown.
class VerifyDefaultWalletsUsecase {
  final Exchange _exchange;

  const VerifyDefaultWalletsUsecase(this._exchange);

  Future<Result<DefaultWallets, ExchangeReadFailure>> execute(
    ExchangeSession session,
  ) => _exchange.readDefaultWallets(session);
}
