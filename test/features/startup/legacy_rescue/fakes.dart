import 'package:primitives/primitives.dart';
import 'package:startup/testing.dart';

typedef RescueInspectHandler =
    Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> Function();
typedef RescueAuthorizeHandler =
    Future<Result<void, LegacyRescueFailure>> Function(String pin);
typedef RescueReadHandler =
    Future<Result<LegacyRescueSecret, LegacyRescueFailure>> Function(
      LegacyRescueWalletRef wallet,
    );

final class FakeLegacyRescueSecret implements LegacyRescueSecret {
  final String walletId;

  @override
  final LegacyRescueRecoveryKind recovery;

  const FakeLegacyRescueSecret(
    this.walletId, {
    this.recovery = LegacyRescueRecoveryKind.mnemonic,
  });

  @override
  bool get isCurrent => true;
}

final class FakeRescuePort implements LegacyRescuePort {
  FakeRescuePort({
    RescueInspectHandler? onInspect,
    RescueAuthorizeHandler? onAuthorize,
    RescueReadHandler? onRead,
    bool pinRequired = false,
  }) : onInspect =
           onInspect ??
           (() async => Ok(legacyRescueReady(pinRequired: pinRequired))),
       onAuthorize = onAuthorize ?? ((_) async => const Ok(null)),
       onRead =
           onRead ?? ((wallet) async => Ok(FakeLegacyRescueSecret(wallet.id)));

  RescueInspectHandler onInspect;
  RescueAuthorizeHandler onAuthorize;
  RescueReadHandler onRead;

  int inspectCalls = 0;
  int authorizeCalls = 0;
  int readCalls = 0;
  int revokeCalls = 0;
  String? lastPin;
  Future<Result<void, LegacyRescueFailure>> Function()? onRevoke;

  @override
  Future<Result<LegacyRescueAdmission, LegacyRescueFailure>> inspect() {
    inspectCalls++;
    return onInspect();
  }

  @override
  Future<Result<void, LegacyRescueFailure>> authorize(String pin) {
    authorizeCalls++;
    lastPin = pin;
    return onAuthorize(pin);
  }

  @override
  Future<Result<LegacyRescueSecret, LegacyRescueFailure>> readSecret(
    LegacyRescueWalletRef wallet,
  ) {
    readCalls++;
    return onRead(wallet);
  }

  @override
  Future<Result<void, LegacyRescueFailure>> revoke() {
    revokeCalls++;
    return onRevoke?.call() ?? Future.value(const Ok(null));
  }
}

final class FakeLabelsSnapshotPort implements LegacyLabelsSnapshotPort {
  FakeLabelsSnapshotPort({
    Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>>? capture,
    int count = 3,
    int revision = 1,
  }) : onCapture =
           capture ??
           Future.value(
             Ok(LegacyLabelsSnapshotStatus(count: count, revision: revision)),
           );

  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>> onCapture;
  int calls = 0;

  @override
  Future<Result<LegacyLabelsSnapshotStatus, LegacyRescueFailure>> capture() {
    calls++;
    return onCapture;
  }
}

final class FakeLabelsSavePort implements LegacyLabelsSavePort {
  FakeLabelsSavePort({Future<Result<void, LegacyRescueFailure>>? save})
    : onSave = save ?? Future.value(const Ok(null));

  Future<Result<void, LegacyRescueFailure>> onSave;
  int calls = 0;

  @override
  Future<Result<void, LegacyRescueFailure>> save() {
    calls++;
    return onSave;
  }
}

final class FakeLabelsVerifyPort implements LegacyLabelsVerifyPort {
  FakeLabelsVerifyPort({Future<Result<void, LegacyRescueFailure>>? verify})
    : onVerify = verify ?? Future.value(const Ok(null));

  Future<Result<void, LegacyRescueFailure>> onVerify;
  int calls = 0;

  @override
  Future<Result<void, LegacyRescueFailure>> verify() {
    calls++;
    return onVerify;
  }
}

LegacyRescueReady legacyRescueReady({
  bool pinRequired = false,
  List<String> wallets = const ['w1', 'w2'],
  Set<String> unreadable = const {},
  Set<String> bytesOnly = const {},
  Duration pinLockout = Duration.zero,
}) {
  return LegacyRescueReady(
    pinRequired: pinRequired,
    wallets: [
      for (final id in wallets)
        LegacyRescueWallet(
          ref: LegacyRescueWalletRef(id),
          isReadable: !unreadable.contains(id),
          recovery: bytesOnly.contains(id)
              ? LegacyRescueRecoveryKind.bytesOnly
              : null,
        ),
    ],
    pinLockout: pinLockout,
  );
}

LegacyRescueCubit buildLegacyRescueCubit({
  FakeRescuePort? rescue,
  FakeLabelsSnapshotPort? labelsSnapshot,
  FakeLabelsSavePort? labelsSave,
  FakeLabelsVerifyPort? labelsVerify,
}) {
  final port = rescue ?? FakeRescuePort();
  return LegacyRescueCubit(
    inspect: InspectLegacyRescueUsecase(port),
    authorizePin: AuthorizeLegacyRescuePinUsecase(port),
    readSecret: ReadLegacyRescueSecretUsecase(port),
    release: ReleaseLegacyRescueUsecase(port),
    readLabelsSnapshot: ReadLegacyLabelsSnapshotUsecase(
      labelsSnapshot ?? FakeLabelsSnapshotPort(),
    ),
    saveLabels: SaveLegacyLabelsUsecase(labelsSave ?? FakeLabelsSavePort()),
    verifyLabels: VerifyLegacyLabelsUsecase(
      labelsVerify ?? FakeLabelsVerifyPort(),
    ),
  );
}
