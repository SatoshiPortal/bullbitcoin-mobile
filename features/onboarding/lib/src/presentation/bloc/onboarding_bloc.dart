import 'dart:async';

import 'package:primitives/primitives.dart';

import '../../domain/onboarding_failure.dart';
import '../../domain/onboarding_operations.dart';
import '../../domain/onboarding_setup_progress.dart';
import '../../domain/usecases/scan_onboarding_wallet_usecase.dart';

import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'onboarding_bloc.freezed.dart';
part 'onboarding_event.dart';
part 'onboarding_state.dart';

class OnboardingBloc extends Bloc<OnboardingEvent, OnboardingState> {
  OnboardingBloc({
    required this._createWallet,
    required this._recoverWallet,
    required this._scanOnboardingWalletUsecase,
  }) : super(const OnboardingState()) {
    on<OnboardingCreateNewWallet>(_onCreateNewWallet);
    on<OnboardingRecoverWalletClicked>(_onRecoverWalletClicked);

    on<OnboardingGoBack>((event, emit) {
      emit(
        state.copyWith(
          step: OnboardingStep.splash,
          onboardingStepStatus: OnboardingStepStatus.none,
        ),
      );
    });
  }

  final CreateOnboardingWallet _createWallet;
  final RecoverOnboardingWallet _recoverWallet;
  final ScanOnboardingWalletUsecase _scanOnboardingWalletUsecase;
  Completer<void>? _animationFinished;

  Future<void> waitForSetupAnimation() {
    if (isClosed) return Future.value();
    final completion = _animationFinished ??= Completer<void>();
    return completion.future;
  }

  void setupAnimationDone() {
    final completion = _animationFinished;
    if (isClosed || completion == null || completion.isCompleted) return;
    completion.complete();
  }

  @override
  Future<void> close() {
    final completion = _animationFinished;
    if (completion != null && !completion.isCompleted) completion.complete();
    return super.close();
  }

  /// Forwards transient recovery input without putting it in bloc state.
  Future<Result<bool, OnboardingFailure>> scanWallet({
    required List<String> words,
    required bip39.Language language,
    required String passphrase,
  }) {
    return _scanOnboardingWalletUsecase.execute(
      words: words,
      language: language,
      passphrase: passphrase,
    );
  }

  Future<void> _onCreateNewWallet(
    OnboardingCreateNewWallet event,
    Emitter<OnboardingState> emit,
  ) async {
    // Bloc events are processed serially. By the time a 2nd queued event
    // dequeues, the 1st emit has already flipped the status to loading,
    // so this guard drops the duplicate (#2015).
    if (state.onboardingStepStatus == OnboardingStepStatus.loading) return;
    emit(
      state.copyWith(
        onboardingStepStatus: OnboardingStepStatus.loading,
        step: OnboardingStep.create,
        failure: null,
        setupProgress: const OnboardingSetupProgress(),
      ),
    );
    switch (await _createWallet(
      observer: (progress) {
        if (!emit.isDone && !isClosed) {
          emit(
            state.copyWith(
              setupProgress: state.setupProgress.observe(progress),
            ),
          );
        }
      },
    )) {
      case Ok():
        emit(
          state.copyWith(onboardingStepStatus: OnboardingStepStatus.success),
        );
      case Err(:final failure):
        final attributed =
            failure is OnboardingWalletSetupFailure && failure.stage != null;
        emit(
          state.copyWith(
            onboardingStepStatus: attributed
                ? OnboardingStepStatus.failed
                : OnboardingStepStatus.none,
            step: attributed ? OnboardingStep.create : OnboardingStep.splash,
            failure: failure,
          ),
        );
    }
  }

  Future<void> _onRecoverWalletClicked(
    OnboardingRecoverWalletClicked event,
    Emitter<OnboardingState> emit,
  ) async {
    // Same serialized-event guard as `_onCreateNewWallet` (#2015).
    if (state.onboardingStepStatus == OnboardingStepStatus.loading) return;
    emit(
      state.copyWith(
        onboardingStepStatus: OnboardingStepStatus.loading,
        step: OnboardingStep.recover,
        failure: null,
        setupProgress: const OnboardingSetupProgress(),
      ),
    );
    switch (await _recoverWallet(
      mnemonicWords: event.mnemonic.words,
      language: event.mnemonic.language,
      passphrase: event.mnemonic.passphrase,
      observer: (progress) {
        if (!emit.isDone && !isClosed) {
          emit(
            state.copyWith(
              setupProgress: state.setupProgress.observe(progress),
            ),
          );
        }
      },
      onBackup: (backup) {
        if (!emit.isDone && !isClosed) {
          emit(
            state.copyWith(
              setupProgress: state.setupProgress.copy(backup: backup),
            ),
          );
        }
      },
    )) {
      case Ok():
        emit(
          state.copyWith(onboardingStepStatus: OnboardingStepStatus.success),
        );
      case Err(:final failure):
        final attributed =
            failure is OnboardingBackupVerificationFailure ||
            failure is OnboardingWalletSetupFailure && failure.stage != null;
        emit(
          state.copyWith(
            onboardingStepStatus: attributed
                ? OnboardingStepStatus.failed
                : OnboardingStepStatus.none,
            step: attributed ? OnboardingStep.recover : OnboardingStep.splash,
            failure: failure,
          ),
        );
    }
  }
}
