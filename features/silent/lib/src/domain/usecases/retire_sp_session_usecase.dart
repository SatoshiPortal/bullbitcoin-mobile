import 'package:primitives/primitives.dart';

import '../repositories/sp_account_repository.dart';
import '../silent_failure.dart';
import '../sp_session_guard.dart';

/// Closes live work after consent is lost without revoking wallet files.
final class RetireSpSessionUsecase {
  final SpSessionGuard _guard;
  final SpAccountRepository _account;
  final bool Function() _hasSessionOrOpening;

  const RetireSpSessionUsecase(
    this._guard,
    this._account,
    this._hasSessionOrOpening,
  );

  Future<Result<void, SilentFailure>> execute() => _guard.exclusive(() async {
    // Master-off revokes before writing consent. If revoke already closed
    // this session, don't dispose it again.
    if (!_hasSessionOrOpening()) return const Ok(null);
    _account.beginTeardown();
    try {
      return await _account.dispose();
    } finally {
      _account.endTeardown();
    }
  });
}
