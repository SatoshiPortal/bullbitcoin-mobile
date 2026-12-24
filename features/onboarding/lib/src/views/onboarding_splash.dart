import 'package:onboarding/src/onboarding_l10n.dart';
import 'package:onboarding/src/onboarding_navigation.dart';
import 'package:onboarding/src/presentation/bloc/onboarding_bloc.dart';
import 'package:onboarding/src/onboarding_setup_scene.dart';
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingSplashPage;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

typedef OnboardingNetworkState = ({bool allowsWalletActions, bool hasOnion});

typedef OnboardingLogoActivation =
    ({String label, VoidCallback onActivated}) Function(BuildContext);

/// A host-supplied admission signal and the network owner's status action.
typedef OnboardingConnectivity = ({
  OnboardingNetworkState Function() current,
  Stream<OnboardingNetworkState> changes,
  Widget statusLink,
});

/// The splash route.
///
/// Resolves the onboarding state and the callbacks it triggers, and renders the
/// presentational [OnboardingSplashPage].
class OnboardingSplash extends StatelessWidget {
  const OnboardingSplash({
    super.key,
    required this.loading,
    this.logoActivation,
    this.onLogoRemainingTaps,
    this.connectivity,
  });

  final bool loading;
  final OnboardingLogoActivation? logoActivation;
  final void Function(BuildContext, int remaining)? onLogoRemainingTaps;
  final OnboardingConnectivity? connectivity;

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

    Widget page({required bool enabled, Widget? footer}) =>
        OnboardingSplashPage(
          loading: loading,
          creating: creating,
          provisioning: provisioning,
          setupScene: const OnboardingSetupScene(),
          headline: context.loc.onboardingOwnYourMoney,
          logoActivation: logoActivation?.call(context),
          onLogoRemainingTaps: onLogoRemainingTaps == null
              ? null
              : (remaining) => onLogoRemainingTaps?.call(context, remaining),
          createLabel: context.loc.onboardingStartCreateWallet,
          recoverLabel: footer == null
              ? context.loc.onboardingStartImportWallet
              : context.loc.onboardingRecoverWallet,
          onCreate: () => context.read<OnboardingBloc>().add(
            const OnboardingCreateNewWallet(),
          ),
          onRecover: () => context.goNamed(OnboardingRoute.recoverOptions.name),
          actionsEnabled: enabled,
          connectivityFooter: footer,
        );
    final status = connectivity;
    if (loading || status == null) return page(enabled: true);
    return StreamBuilder(
      stream: status.changes,
      initialData: status.current(),
      builder: (_, snapshot) {
        final state = snapshot.data ?? status.current();
        return page(
          enabled: state.allowsWalletActions,
          footer: state.hasOnion ? status.statusLink : null,
        );
      },
    );
  }
}
