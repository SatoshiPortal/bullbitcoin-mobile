import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullButtonSize, BullFadingLinearProgress;

import 'dart:async';

import 'package:screen_privacy/screen_privacy.dart';
import 'package:primitives/primitives.dart';
import 'package:onboarding/src/domain/onboarding_failure.dart';
import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:mnemonic_entry/mnemonic_entry.dart';
import 'package:onboarding/src/presentation/bloc/onboarding_bloc.dart';
import 'package:onboarding/src/ui/widgets/app_bar.dart';
import 'package:onboarding/src/ui/widgets/onboarding_setup_scene.dart';
import 'package:bip39_mnemonic/bip39_mnemonic.dart' as bip39;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class OnboardingPhysicalRecovery extends StatefulWidget {
  const OnboardingPhysicalRecovery({super.key});

  @override
  State<OnboardingPhysicalRecovery> createState() =>
      _OnboardingPhysicalRecoveryState();
}

class _OnboardingPhysicalRecoveryState extends State<OnboardingPhysicalRecovery>
    with PrivacyScreen, WidgetsBindingObserver {
  late final Future<void> _privacyFuture = enableScreenPrivacy();
  bool _scanning = false;
  bool _dialogOpen = false;
  bool _startingSetup = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _attempt++;
      if (_scanning) setState(() => _scanning = false);
      if (_dialogOpen) {
        _dialogOpen = false;
        Navigator.of(context, rootNavigator: true).pop(false);
      }
    }
  }

  Future<void> _submit(Mnemonic mnemonic) async {
    if (_scanning) return;
    if (mnemonic.passphrase.isEmpty) {
      setState(() => _startingSetup = true);
      context.read<OnboardingBloc>().add(
        OnboardingRecoverWalletClicked(mnemonic: mnemonic),
      );
      return;
    }
    final attempt = ++_attempt;
    while (true) {
      setState(() => _scanning = true);
      final scan = await context.read<OnboardingBloc>().scanWallet(
        words: mnemonic.words,
        language: mnemonic.language,
        passphrase: mnemonic.passphrase,
      );
      if (!mounted || attempt != _attempt) return;
      setState(() => _scanning = false);
      if (scan is Err) {
        _dialogOpen = true;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.loc.onboardingScanUnavailableTitle),
            content: Text(context.loc.onboardingScanUnavailableMessage),
            actions: [
              BullButton.secondary(
                label: context.loc.retry,
                onPressed: () => Navigator.pop(context, false),
                size: BullButtonSize.small,
                compact: true,
              ),
              BullButton.secondary(
                label: context.loc.onboardingContinueWithoutChecking,
                onPressed: () => Navigator.pop(context, true),
                size: BullButtonSize.small,
                compact: true,
              ),
            ],
          ),
        );
        _dialogOpen = false;
        if (!mounted || attempt != _attempt || proceed == null) return;
        if (proceed) break;
        continue;
      }
      final hasHistory = (scan as Ok<bool, OnboardingFailure>).value;
      if (!hasHistory) {
        _dialogOpen = true;
        final proceed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(context.loc.emptyWalletTitle),
            content: Text(
              '${context.loc.emptyWalletMessage}\n\n${context.loc.emptyWalletBitcoinOnly}',
            ),
            actions: [
              BullButton.secondary(
                label: context.loc.correct,
                onPressed: () => Navigator.pop(context, false),
                size: BullButtonSize.small,
                compact: true,
              ),
              BullButton.primary(
                label: context.loc.continueButton,
                onPressed: () => Navigator.pop(context, true),
                size: BullButtonSize.small,
                compact: true,
              ),
            ],
          ),
        );
        _dialogOpen = false;
        if (!mounted || attempt != _attempt || proceed != true) return;
      }
      break;
    }
    setState(() => _startingSetup = true);
    context.read<OnboardingBloc>().add(
      OnboardingRecoverWalletClicked(mnemonic: mnemonic),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(disableScreenPrivacy());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _privacyFuture,
      builder: (context, snapshot) {
        return BlocConsumer<OnboardingBloc, OnboardingState>(
          listenWhen: (previous, current) =>
              previous.onboardingStepStatus != OnboardingStepStatus.loading &&
              current.onboardingStepStatus == OnboardingStepStatus.loading,
          listener: (context, state) {
            _startingSetup = false;
            FocusScope.of(context).unfocus();
          },
          builder: (context, state) {
            final provisioning =
                _startingSetup ||
                state.onboardingStepStatus == OnboardingStepStatus.loading ||
                state.onboardingStepStatus == OnboardingStepStatus.success ||
                state.onboardingStepStatus == OnboardingStepStatus.failed;
            return Stack(
              children: [
                ExcludeSemantics(
                  excluding: provisioning,
                  child: Scaffold(
                    appBar: const OnboardingAppBar(),
                    body: Column(
                      children: [
                        BullFadingLinearProgress(
                          trigger:
                              _scanning ||
                              state.onboardingStepStatus ==
                                  OnboardingStepStatus.loading,
                          backgroundColor: Theme.of(context)
                              .colorScheme
                              .surface,
                          foregroundColor: Theme.of(context)
                              .colorScheme
                              .primary,
                          height: 2.0,
                        ),
                        Expanded(
                          child: SafeArea(
                            // MnemonicWidget owns its own scroll and docks the
                            // in-app keyboard at the bottom, so it fills the space.
                            child: IgnorePointer(
                              ignoring:
                                  _scanning ||
                                  state.onboardingStepStatus ==
                                      OnboardingStepStatus.loading,
                              child: Opacity(
                                opacity:
                                    _scanning ||
                                        state.onboardingStepStatus ==
                                            OnboardingStepStatus.loading
                                    ? 0.5
                                    : 1.0,
                                child: MnemonicWidget(
                                  initialLength: bip39.MnemonicLength.words12,
                                  allowMultipleMnemonicLength: true,
                                  allowLabel: false,
                                  allowPassphrase: true,
                                  submitLabel: context.loc.onboardingRecover,
                                  onSubmit: (mnemonic) =>
                                      unawaited(_submit(mnemonic)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (provisioning)
                  const Positioned.fill(child: OnboardingSetupScene()),
              ],
            );
          },
        );
      },
    );
  }
}
