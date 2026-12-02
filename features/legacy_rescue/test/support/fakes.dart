import 'package:primitives/primitives.dart';

import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_failure.dart';
import 'package:legacy_rescue/src/domain/repositories/legacy_rescue_repository.dart';
import 'package:legacy_rescue/src/domain/usecases/open_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/release_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/domain/usecases/reveal_legacy_rescue_usecase.dart';
import 'package:legacy_rescue/src/presentation/bloc/legacy_rescue_cubit.dart';

typedef RescueOpenHandler =
    Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> Function();
typedef RescueRevealHandler =
    Future<Result<List<LegacyRescuePhrase>, LegacyRescueFailure>> Function(
      String pin,
    );

/// One revealed phrase of a scripted rescue. It carries no words: the sealed
/// viewer of the package is what paints them, and this fake only stands in for
/// its handle.
final class FakeLegacyRescuePhrase implements LegacyRescuePhrase {
  @override
  final bool hasPassphrase;

  @override
  bool isCurrent;

  FakeLegacyRescuePhrase({this.hasPassphrase = false, this.isCurrent = true});
}

final class FakeLegacyRescueRepository implements LegacyRescueRepository {
  FakeLegacyRescueRepository({
    RescueOpenHandler? onOpen,
    RescueRevealHandler? onReveal,
    Future<Result<void, LegacyRescueFailure>> Function()? onClose,
  }) : onOpen = onOpen ?? (() async => Ok(legacyRescueReady())),
       onReveal =
           onReveal ??
           ((_) async => Ok(<LegacyRescuePhrase>[FakeLegacyRescuePhrase()])),
       onClose = onClose ?? (() async => const Ok(null));

  RescueOpenHandler onOpen;
  RescueRevealHandler onReveal;

  /// What the scripted reveal could not read, beside the phrases it returns.
  int unreadableWallets = 0;
  bool mayMissWallets = false;
  Future<Result<void, LegacyRescueFailure>> Function() onClose;

  int openCalls = 0;
  int revealCalls = 0;
  int closeCalls = 0;

  /// Every PIN submitted, in order. Test input only.
  final List<String> pins = [];

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> open() {
    openCalls++;
    return onOpen();
  }

  @override
  Future<Result<LegacyRescueBackup, LegacyRescueFailure>> reveal(
    String pin,
  ) async {
    revealCalls++;
    pins.add(pin);
    return (await onReveal(pin)).map(
      (phrases) => LegacyRescueBackup(
        phrases: phrases,
        unreadableWallets: unreadableWallets,
        mayMissWallets: mayMissWallets,
      ),
    );
  }

  @override
  Future<Result<void, LegacyRescueFailure>> close() {
    closeCalls++;
    return onClose();
  }
}

LegacyRescueReady legacyRescueReady({
  bool pinRequired = false,
  int seedCount = 2,
  Duration pinLockout = Duration.zero,
}) => LegacyRescueReady(
  pinRequired: pinRequired,
  seedCount: seedCount,
  pinLockout: pinLockout,
);

LegacyRescueCubit buildLegacyRescueCubit({LegacyRescueRepository? rescue}) {
  final port = rescue ?? FakeLegacyRescueRepository();
  return LegacyRescueCubit(
    open: OpenLegacyRescueUsecase(port),
    reveal: RevealLegacyRescueUsecase(port),
    release: ReleaseLegacyRescueUsecase(port),
  );
}
