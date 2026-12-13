import 'package:bull_tor/tor.dart';

final class StartEmbeddedTorUsecase {
  final EmbeddedTor _embedded;

  const StartEmbeddedTorUsecase(this._embedded);

  Future<void> execute({required bool retry}) async {
    if (retry) {
      await _embedded.retry();
    } else {
      await _embedded.ensureReady();
    }
  }
}
