import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/widgets.dart' show AlignmentDirectional, Image;

/// The create-or-recover screen (`o-start`) as a pure page: the brand launch
/// layout with its two ways in, and the provisioning scene over the whole
/// screen while a wallet is being set up.
///
/// The owning feature resolves the bloc state (`loading`, `creating`,
/// `provisioning`), the copy and the callbacks, and passes its own setup scene
/// as [setupScene]. Nothing here reads the onboarding bloc, so the same widget
/// renders in the app and in the dev atlas.
class OnboardingSplashPage extends StatelessWidget {
  const OnboardingSplashPage({
    super.key,
    required this.loading,
    required this.headline,
    required this.createLabel,
    required this.recoverLabel,
    required this.onCreate,
    required this.onRecover,
    this.creating = false,
    this.provisioning = false,
    this.setupScene,
    this.actionsEnabled = true,
    this.connectivityFooter,
    this.logoActivation,
  }) : assert(
         !provisioning || setupScene != null,
         'A provisioning screen has the scene that reports its progress',
       );

  /// Whether the app is still resolving whether a wallet exists: the two ways
  /// in are replaced by a progress line.
  final bool loading;

  /// Whether a wallet is being created: the same progress line, without the
  /// buttons that could start a second attempt.
  final bool creating;

  /// Whether a wallet is being provisioned: the setup scene covers the
  /// screen, whose controls no longer answer.
  final bool provisioning;

  /// The setup scene shown while [provisioning].
  final Widget? setupScene;

  /// Brand wordmark above the actions.
  final String headline;

  /// Optional host behavior for the seven-tap brand gesture.
  final ({String label, VoidCallback onActivated})? logoActivation;

  /// Label of the create-wallet action.
  final String createLabel;

  /// Label of the recover-wallet action.
  final String recoverLabel;

  final VoidCallback onCreate;
  final VoidCallback onRecover;
  final bool actionsEnabled;
  final Widget? connectivityFooter;

  @override
  Widget build(BuildContext context) {
    final scene = setupScene;
    final busy = creating || loading;
    const logo = SizedBox.square(
      dimension: BullSpacing.xxl,
      child: Align(
        alignment: AlignmentDirectional.topStart,
        child: Image(image: BullBrandAssets.lightLogo, width: 48),
      ),
    );
    final activation = logoActivation;
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: provisioning,
          child: BullLaunchShell(
            logo: activation == null
                ? logo
                : BullSevenTapAction(
                    label: activation.label,
                    onActivated: activation.onActivated,
                    child: logo,
                  ),
            headline: headline,
            footer: busy
                ? const _BusyLine()
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      BullButton.primary(
                        label: createLabel,
                        uppercase: true,
                        onPressed: actionsEnabled ? onCreate : null,
                      ),
                      const Gap(BullSpacing.sm),
                      BullButton.onDark(
                        label: recoverLabel,
                        uppercase: true,
                        onPressed: actionsEnabled ? onRecover : null,
                      ),
                      ?connectivityFooter,
                    ],
                  ),
          ),
        ),
        if (provisioning && scene != null) Positioned.fill(child: scene),
      ],
    );
  }
}

/// One progress line while either way in is starting, in the place of the
/// buttons so a second attempt cannot start.
class _BusyLine extends StatelessWidget {
  const _BusyLine();

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    return SizedBox(
      // Keeps the wordmark where the two buttons left it.
      height: BullSizes.button * 2 + BullSpacing.sm,
      child: Center(
        child: BullFadingLinearProgress(
          trigger: true,
          height: 3,
          backgroundColor: colors.onPrimaryFixed.withValues(alpha: 0.2),
          foregroundColor: colors.onPrimaryFixed,
        ),
      ),
    );
  }
}
