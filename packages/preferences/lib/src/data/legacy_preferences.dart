part of '../preferences.dart';

final class RecoverBullPreferences {
  final PreferencesDao _dao;
  const RecoverBullPreferences._(this._dao);

  @useResult
  Future<Result<bool?, PreferencesFailure>> read({
    required Uri server,
    required bool inheritsHistoricalConsent,
  }) async {
    return (await readState(
      server: server,
      inheritsHistoricalConsent: inheritsHistoricalConsent,
    )).map((value) => value?.granted);
  }

  /// Consent for [server], or the historical projection when
  /// [inheritsHistoricalConsent] and no decision exists for that URL yet.
  @useResult
  Future<Result<({bool granted, int revision})?, PreferencesFailure>>
  readState({
    required Uri server,
    required bool inheritsHistoricalConsent,
  }) async {
    try {
      return Ok(
        await _dao.readRecoverBullPermission(
          serverUrl: server.toString(),
          inheritsHistoricalConsent: inheritsHistoricalConsent,
        ),
      );
    } on Exception catch (error) {
      return Err(PreferencesReadFailure(error.runtimeType.toString()));
    }
  }

  /// Records consent for [server] only while [environment] is still active.
  /// One row per server URL, so a later network never reuses another server's
  /// decision.
  @useResult
  Future<Result<void, PreferencesFailure>> setPermission(
    bool permission, {
    required Uri server,
    required Environment environment,
  }) async {
    try {
      final written = await _dao.setRecoverBullPermission(
        permission,
        serverUrl: server.toString(),
        environment: environment,
      );
      return written
          ? const Ok(null)
          : const Err(PreferencesContextChangedFailure());
    } on Exception catch (error) {
      return Err(PreferencesWriteFailure(error.runtimeType.toString()));
    }
  }
}
