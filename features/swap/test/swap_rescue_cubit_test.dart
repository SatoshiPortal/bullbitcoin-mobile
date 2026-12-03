import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart';
import 'package:secrets/testing.dart';
import 'package:swap_feature/src/domain/usecases/get_swap_rescue_wallets_usecase.dart';
import 'package:swap_feature/src/presentation/swap_rescue_cubit.dart';
import 'package:swaps/swaps.dart';

class _Rescue extends Mock implements RescueSwapUsecase {}

class _Wallets extends Mock implements GetSwapRescueWalletsUsecase {}

class _Lockup extends Mock implements GetRescueLockupAmountsUsecase {}

RestoredSwap _restored({
  RestoredSwapKind kind = RestoredSwapKind.crossChain,
  bool recoverable = true,
}) => RestoredSwap(
  id: 'swap-1',
  kind: kind,
  status: SwapStatus.claimable,
  recoverable: recoverable,
  amountSat: 1000,
  createdAt: DateTime.utc(2026),
  fromAsset: 'BTC',
  toAsset: 'L-BTC',
);

void main() {
  late _Rescue rescue;
  late _Wallets wallets;
  late _Lockup lockup;

  setUpAll(() => registerFallbackValue(_restored()));

  setUp(() {
    rescue = _Rescue();
    wallets = _Wallets();
    lockup = _Lockup();
    when(() => wallets.execute(actsOnLiquid: any(named: 'actsOnLiquid')))
        .thenAnswer(
          (_) async => Ok<List<WalletRegistration>, SwapsFailure>([
            walletRegistrationForTesting(
              id: 'destination',
              network: LiquidNetwork.mainnet,
            ),
          ]),
        );
  });

  SwapRescueCubit cubit(RestoredSwap restored) => SwapRescueCubit(
    rescueSwapUsecase: rescue,
    getRescueWalletsUsecase: wallets,
    getLockupAmountsUsecase: lockup,
    restored: restored,
  );

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('a lockup seen on chain is loaded and judged', () async {
    when(() => lockup.execute(any())).thenAnswer(
      (_) async => const Ok(
        RescueLockupAmounts(providerLockupSat: 400, ownLockupSat: 1000),
      ),
    );

    final rescueCubit = cubit(_restored());
    addTearDown(rescueCubit.close);
    await settle();

    expect(rescueCubit.state.lockupStatus, SwapRescueLockupStatus.loaded);
    expect(rescueCubit.state.lockup.providerLockupSat, 400);
    expect(rescueCubit.state.lockupCheck, RescueAmountCheck.short);
  });

  test('a lockup that cannot be read is unavailable and unverified', () async {
    when(() => lockup.execute(any()))
        .thenAnswer((_) async => const Err(SwapsBusyFailure()));

    final rescueCubit = cubit(_restored());
    addTearDown(rescueCubit.close);
    await settle();

    expect(rescueCubit.state.lockupStatus, SwapRescueLockupStatus.unavailable);
    expect(rescueCubit.state.lockupCheck, RescueAmountCheck.unverified);
  });

  test('a swap that claims nothing reads no lockup', () async {
    final rescueCubit = cubit(_restored(kind: RestoredSwapKind.lightningSend));
    addTearDown(rescueCubit.close);
    await settle();

    expect(rescueCubit.state.lockupStatus, SwapRescueLockupStatus.notNeeded);
    verifyNever(() => lockup.execute(any()));
  });

  test('the rescue carries the amount seen on chain', () async {
    when(() => lockup.execute(any())).thenAnswer(
      (_) async => const Ok(
        RescueLockupAmounts(providerLockupSat: 990, ownLockupSat: 1000),
      ),
    );
    when(
      () => rescue.execute(
        restored: any(named: 'restored'),
        selectedWalletId: any(named: 'selectedWalletId'),
        confirmedLockupSat: any(named: 'confirmedLockupSat'),
      ),
    ).thenAnswer((_) async => const Err(SwapsBusyFailure()));

    final rescueCubit = cubit(_restored());
    addTearDown(rescueCubit.close);
    await settle();
    await rescueCubit.rescue();

    verify(
      () => rescue.execute(
        restored: any(named: 'restored'),
        selectedWalletId: 'destination',
        confirmedLockupSat: 990,
      ),
    ).called(1);
  });

  test('the rescue carries no amount when none was seen', () async {
    when(() => lockup.execute(any()))
        .thenAnswer((_) async => const Err(SwapsBusyFailure()));
    when(
      () => rescue.execute(
        restored: any(named: 'restored'),
        selectedWalletId: any(named: 'selectedWalletId'),
        confirmedLockupSat: any(named: 'confirmedLockupSat'),
      ),
    ).thenAnswer((_) async => const Err(SwapsBusyFailure()));

    final rescueCubit = cubit(_restored());
    addTearDown(rescueCubit.close);
    await settle();
    await rescueCubit.rescue();

    verify(
      () => rescue.execute(
        restored: any(named: 'restored'),
        selectedWalletId: 'destination',
      ),
    ).called(1);
  });
}
