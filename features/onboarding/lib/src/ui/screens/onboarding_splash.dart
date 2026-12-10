import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:onboarding/src/onboarding_navigation.dart';
import 'package:onboarding/src/presentation/bloc/onboarding_bloc.dart';
import 'package:onboarding/src/ui/widgets/onboarding_setup_scene.dart';
import 'package:bull_pages/bull_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

/// The splash route.
///
/// Resolves the onboarding state and the callbacks it triggers, and renders the
/// presentational [OnboardingSplashView].
class OnboardingSplash extends StatelessWidget {
  const OnboardingSplash({
    super.key,
    required this.loading,
    required this.logo,
    required this.background,
    required this.advancedOptions,
  });

  final bool loading;
  final Widget logo;
  final ImageProvider background;
  final WidgetBuilder advancedOptions;

  @override
  Widget build(BuildContext context) {
    final provisioning =
        !loading &&
        context.select(
          (OnboardingBloc bloc) =>
              bloc.state.step == OnboardingStep.create &&
              (bloc.state.onboardingStepStatus ==
                      OnboardingStepStatus.loading ||
                  bloc.state.onboardingStepStatus ==
                      OnboardingStepStatus.success ||
                  bloc.state.onboardingStepStatus ==
                      OnboardingStepStatus.failed),
        );
    // `loadingCreate` covers the create step itself, so the create button
    // disables itself through the same flag the progress line is drawn from.
    final creating =
        !loading &&
        context.select((OnboardingBloc bloc) => bloc.state.loadingCreate);

    return OnboardingSplashView(
      loading: loading,
      creating: creating,
      provisioning: provisioning,
      setupScene: const OnboardingSetupScene(),
      brandName: context.loc.onboardingBullBitcoin,
      tagline: context.loc.onboardingOwnYourMoney,
      description: context.loc.onboardingSplashDescription,
      logo: logo,
      background: background,
      createLabel: context.loc.onboardingCreateNewWallet,
      recoverLabel: context.loc.onboardingRecoverWalletButton,
      advancedOptionsLabel: context.loc.onboardingAdvancedOptionsTitle,
      onCreate: () =>
          context.read<OnboardingBloc>().add(const OnboardingCreateNewWallet()),
      onRecover: () => context.goNamed(OnboardingRoute.recoverOptions.name),
      onAdvancedOptions: () =>
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: advancedOptions)),
    );
  }
}
