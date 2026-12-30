final class WaitForPayjoinStorageUsecase {
  final Future<void> Function() _untilReopened;

  const WaitForPayjoinStorageUsecase(this._untilReopened);

  Future<void> execute() => _untilReopened();
}
