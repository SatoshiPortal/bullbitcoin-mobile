import 'dart:async';
import 'dart:convert';

import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mnemonic_entry/mnemonic_entry.dart';
import 'package:onboarding/onboarding.dart';
import 'package:onboarding/src/domain/onboarding_setup_progress.dart';
import 'package:onboarding/src/domain/usecases/scan_onboarding_wallet_usecase.dart';
import 'package:onboarding/src/presentation/bloc/onboarding_bloc.dart';
import 'package:onboarding/src/ui/screens/onboarding_physical_recovery.dart';
import 'package:onboarding/src/ui/screens/onboarding_splash.dart';
import 'package:primitives/primitives.dart';
import 'package:provisioning/provisioning.dart';

final class _Scan implements ScanOnboardingWalletUsecase {
  @override
  Future<Result<bool, OnboardingFailure>> execute({
    required List<String> words,
    required bip39.Language language,
    required String passphrase,
  }) async => const Ok(true);
}

void main() {
  const privacy = MethodChannel('com.flutterplaza.no_screenshot_methods');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacy, (_) async => true);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(privacy, null);
  });

  Widget host(OnboardingBloc bloc, Widget child) => MaterialApp(
    theme: AppTheme.themeData(AppThemeType.dark),
    localizationsDelegates: const [
      OnboardingLocalizations.delegate,
      MnemonicEntryLocalizations.delegate,
      ...bullUiLocalizationsDelegates,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: BlocProvider.value(value: bloc, child: child),
  );

  testWidgets('attributed creation failure stays on the scene until Back', (
    tester,
  ) async {
    final pending = Completer<Result<void, OnboardingFailure>>();
    final bloc = OnboardingBloc(
      createWallet: ({observer}) => pending.future,
      recoverWallet: ({
        required mnemonicWords,
        required language,
        required passphrase,
        observer,
        onBackup,
      }) async => const Ok(null),
      scanOnboardingWalletUsecase: _Scan(),
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      host(
        bloc,
        OnboardingSplash(
          loading: false,
          logo: const SizedBox(),
          background: MemoryImage(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
            ),
          ),
          advancedOptions: (_) => const SizedBox(),
        ),
      ),
    );
    bloc.add(const OnboardingCreateNewWallet());
    await tester.pump();
    pending.complete(
      const Err(
        OnboardingWalletSetupFailure(stage: OnboardingWalletSetupStage.secret),
      ),
    );
    await tester.pump();
    await tester.pump();
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(transition.phase, BullPaymentPhase.failed);
    expect(transition.status, 'Secret setup paused');
    expect(
      (transition.progress?.setup as BullWalletSetupScene).walletLabel,
      'Secret',
    );
    expect(
      (transition.progress?.setup as BullWalletSetupScene).secretState,
      BullSetupSecretState.failed,
    );
    final back = find.byWidgetPredicate(
      (widget) => widget is BullButton && widget.label == 'Back',
    );
    expect(back, findsOneWidget);
    expect(tester.getSize(back).shortestSide, greaterThanOrEqualTo(48));
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
    semantics.dispose();
    await tester.tap(back);
    await tester.pump();
    expect(bloc.state.step, OnboardingStep.splash);
    expect(find.byType(BullPaymentTransition), findsNothing);
  });

  test(
    'closing the bloc releases the wait without allowing navigation',
    () async {
      final bloc = OnboardingBloc(
        createWallet: ({observer}) async => const Ok(null),
        recoverWallet: ({
          required mnemonicWords,
          required language,
          required passphrase,
          observer,
          onBackup,
        }) async => const Ok(null),
        scanOnboardingWalletUsecase: _Scan(),
      );
      var navigated = false;
      final wait = bloc.waitForSetupAnimation().then((_) {
        if (!bloc.isClosed) navigated = true;
      });
      await bloc.close();
      await wait;
      bloc.setupAnimationDone();
      expect(navigated, isFalse);
    },
  );

  testWidgets('creation displays the observed chain until completion', (
    tester,
  ) async {
    final pending = Completer<Result<void, OnboardingFailure>>();
    DefaultWalletObserver? progressObserver;
    final bloc = OnboardingBloc(
      createWallet: ({observer}) {
        progressObserver = observer;
        observer?.call(const DefaultWalletSecretReady());
        observer?.call(const DefaultWalletCreating(DefaultWalletChain.bitcoin));
        return pending.future;
      },
      recoverWallet: ({
        required mnemonicWords,
        required language,
        required passphrase,
        observer,
        onBackup,
      }) async => const Ok(null),
      scanOnboardingWalletUsecase: _Scan(),
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(
      host(
        bloc,
        OnboardingSplash(
          loading: false,
          logo: const SizedBox(),
          background: MemoryImage(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=',
            ),
          ),
          advancedOptions: (_) => const SizedBox(),
        ),
      ),
    );
    bloc.add(const OnboardingCreateNewWallet());
    await tester.pump();
    await tester.pump();
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    final scene = transition.progress?.setup as BullWalletSetupScene;
    expect(scene.secretState, BullSetupSecretState.resolved);
    expect(scene.accounts.first.state, BullSetupAccountState.creating);
    expect(transition.status, 'Setting up wallet');
    expect(transition.statusTag, isNull);
    expect(transition.progress?.steps, ['Secret', 'Bitcoin', 'Liquid']);
    expect(transition.progress?.completed, 1);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is ExcludeSemantics && widget.excluding,
      ),
      findsWidgets,
    );
    if (progressObserver case final observer?) {
      observer(const DefaultWalletReady(DefaultWalletChain.bitcoin));
      observer(const DefaultWalletCreating(DefaultWalletChain.liquid));
    } else {
      fail('observer was not registered');
    }
    await tester.pump();
    final liquid = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(liquid.statusTag, isNull);
    expect(liquid.status, 'Setting up wallet');
    expect(liquid.progress?.completed, 2);
    pending.complete(const Ok(null));
    await tester.pump();
    expect(bloc.state.onboardingStepStatus, OnboardingStepStatus.success);
    expect(find.byType(BullPaymentTransition), findsOneWidget);
    expect(
      tester
          .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
          .phase,
      BullPaymentPhase.success,
    );
  });

  testWidgets(
    'recovery keeps mnemonic mounted below an opaque semantics-excluded overlay',
    (tester) async {
      final pending = Completer<Result<void, OnboardingFailure>>();
      final bloc = OnboardingBloc(
        createWallet: ({observer}) async => const Ok(null),
        recoverWallet:
            ({
              required mnemonicWords,
              required language,
              required passphrase,
              observer,
              onBackup,
            }) {
              observer?.call(
                const DefaultWalletExisting(DefaultWalletChain.liquid),
              );
              observer?.call(
                const DefaultWalletCreating(DefaultWalletChain.bitcoin),
              );
              return pending.future;
            },
        scanOnboardingWalletUsecase: _Scan(),
      );
      addTearDown(bloc.close);
      await tester.pumpWidget(host(bloc, const OnboardingPhysicalRecovery()));
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'abandon');
      await tester.pump();
      final focusNode = tester
          .widget<TextField>(find.byType(TextField).first)
          .focusNode;
      final entry = tester.widget<MnemonicWidget>(find.byType(MnemonicWidget));
      entry.onSubmit((
        words: const ['fixture-secret-word'],
        label: '',
        passphrase: '',
        language: bip39.Language.english,
      ));
      await tester.pump();
      await tester.pump();
      expect(focusNode?.hasFocus, isFalse);
      expect(find.byType(MnemonicWidget), findsOneWidget);
      final exclusion = tester.widget<ExcludeSemantics>(
        find
            .ancestor(
              of: find.byType(MnemonicWidget),
              matching: find.byWidgetPredicate(
                (widget) => widget is ExcludeSemantics && widget.excluding,
              ),
            )
            .first,
      );
      expect(exclusion.excluding, isTrue);
      expect(find.bySemanticsLabel('abandon'), findsNothing);
      final transition = tester.widget<BullPaymentTransition>(
        find.byType(BullPaymentTransition),
      );
      final scene = transition.progress?.setup as BullWalletSetupScene;
      expect(scene.accounts.last.state, BullSetupAccountState.ready);
      expect(scene.accounts.first.state, BullSetupAccountState.creating);
      expect(
        find.descendant(
          of: find.byType(BullPaymentTransition),
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.color?.a == 1,
          ),
        ),
        findsWidgets,
      );
      pending.complete(
        const Err(
          OnboardingWalletSetupFailure(
            stage: OnboardingWalletSetupStage.bitcoin,
          ),
        ),
      );
      await tester.pump();
      expect(bloc.state.failure, isA<OnboardingWalletSetupFailure>());
      expect(find.byType(BullPaymentTransition), findsOneWidget);
      expect(find.bySemanticsLabel('abandon'), findsNothing);
      expect(
        tester
            .widget<BullPaymentTransition>(find.byType(BullPaymentTransition))
            .phase,
        BullPaymentPhase.failed,
      );
    },
  );

  testWidgets('recovery success keeps the overlay until navigation', (
    tester,
  ) async {
    final pending = Completer<Result<void, OnboardingFailure>>();
    final bloc = OnboardingBloc(
      createWallet: ({observer}) async => const Ok(null),
      recoverWallet:
          ({
            required mnemonicWords,
            required language,
            required passphrase,
            observer,
            onBackup,
          }) {
            observer?.call(const DefaultWalletSecretReady());
            onBackup?.call(OnboardingBackupProgress.active);
            return pending.future;
          },
      scanOnboardingWalletUsecase: _Scan(),
    );
    addTearDown(bloc.close);
    await tester.pumpWidget(host(bloc, const OnboardingPhysicalRecovery()));
    await tester.pump();
    tester.widget<MnemonicWidget>(find.byType(MnemonicWidget)).onSubmit((
      words: const ['fixture'],
      label: '',
      passphrase: '',
      language: bip39.Language.english,
    ));
    await tester.pump();
    await tester.pump();
    final transition = tester.widget<BullPaymentTransition>(
      find.byType(BullPaymentTransition),
    );
    expect(transition.status, 'Setting up wallet');
    expect(transition.statusTag, isNull);
    expect(transition.progress?.steps, [
      'Secret',
      'Bitcoin',
      'Liquid',
      'Backup check',
    ]);
    pending.complete(const Ok(null));
    await tester.pump();
    expect(bloc.state.onboardingStepStatus, OnboardingStepStatus.success);
    expect(find.byType(BullPaymentTransition), findsOneWidget);
    expect(find.byType(MnemonicWidget), findsOneWidget);
  });

  test('late provisioning observer is ignored after bloc closure', () async {
    final pending = Completer<Result<void, OnboardingFailure>>();
    DefaultWalletObserver? saved;
    final bloc = OnboardingBloc(
      createWallet: ({observer}) {
        saved = observer;
        return pending.future;
      },
      recoverWallet: ({
        required mnemonicWords,
        required language,
        required passphrase,
        observer,
        onBackup,
      }) async => const Ok(null),
      scanOnboardingWalletUsecase: _Scan(),
    );
    bloc.add(const OnboardingCreateNewWallet());
    await Future<void>.delayed(Duration.zero);
    final closing = bloc.close();
    if (saved case final observer?) {
      observer(const DefaultWalletSecretReady());
    } else {
      fail('observer was not registered');
    }
    pending.complete(const Ok(null));
    await closing;
    expect(bloc.isClosed, isTrue);
  });
}
