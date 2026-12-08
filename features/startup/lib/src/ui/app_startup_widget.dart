import 'package:startup/src/ui/screens/restore_default_secret_screen.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:startup/src/l10n.dart';
import 'package:bull_logs/bull_logs.dart';
import 'package:startup/src/domain/app_startup_failure.dart';
import 'package:startup/src/presentation/app_startup_failure_l10n.dart';
import 'package:startup/src/presentation/bloc/app_startup_bloc.dart';
import 'package:access/access.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullShapesX, BullSupportButton, Gap, BullTypographyX;

class AppStartupWidget extends StatefulWidget {
  const AppStartupWidget({
    super.key,
    required this.app,
    required this.onUnlocked,
    required this.splash,
    required this.openOnboarding,
    required this.logs,
  });

  final Widget app;
  final Widget splash;
  final LogsFacade Function() logs;
  final VoidCallback openOnboarding;
  final Future<void> Function() onUnlocked;

  @override
  State<AppStartupWidget> createState() => _AppStartupWidgetState();
}

class _AppStartupWidgetState extends State<AppStartupWidget> {
  @override
  Widget build(BuildContext context) {
    return AppStartupListener(
      openOnboarding: widget.openOnboarding,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: BlocBuilder<AppStartupBloc, AppStartupState>(
          builder: (context, state) {
            if (state is AppStartupInitial) {
              return widget.splash;
            } else if (state is AppStartupLoadingInProgress) {
              return widget.splash;
              // show status of migration
            } else if (state is AppStartupSuccess) {
              if (state.isPinCodeSet) {
                // The PIN may already be required when this widget mounts.
                return Overlay.wrap(
                  child: const Access().buildReauthenticationGate(
                    onSuccess: (_) async {
                      await widget.onUnlocked();
                      if (!context.mounted) return;
                      context.read<AppStartupBloc>().add(
                        const AppStartupUnlocked(),
                      );
                    },
                  ),
                );
              }
              return widget.app;
            } else if (state is AppStartupFailureState) {
              return AppStartupFailureScreen(
                failure: state.failure,
                logs: widget.logs,
              );
            }

            // TODO: remove this when all states are handled and return the
            //  appropriate widget
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  }
}

class AppStartupListener extends StatelessWidget {
  const AppStartupListener({
    super.key,
    required this.child,
    required this.openOnboarding,
  });

  final Widget child;
  final VoidCallback openOnboarding;

  static final _onboardingOpened = Expando<bool>('onboardingOpened');

  @override
  Widget build(BuildContext context) {
    // A prepared decision is already the state when this mounts: navigating
    // before the router below is mounted opens it on the onboarding directly,
    // without building the default route first.
    return StartupDecisionListener(
      decided: _onboardingOpened,
      when: (state) =>
          state is AppStartupSuccess &&
          !state.isPinCodeSet &&
          !state.hasDefaultWallets,
      onDecision: (_) => openOnboarding(),
      child: child,
    );
  }
}

/// Runs [onDecision] when the startup reaches a state matching [when],
/// including a state the bloc already holds when this mounts.
///
/// [decided] marks the bloc whose state was already handled, so a remount of
/// this subtree never repeats the action for the same startup decision.
/// [afterFrame] defers the mount-time action until after the first frame.
class StartupDecisionListener extends StatefulWidget {
  const StartupDecisionListener({
    super.key,
    required this.decided,
    required this.when,
    required this.onDecision,
    required this.child,
    this.afterFrame = false,
  });

  final Expando<bool> decided;
  final bool Function(AppStartupState state) when;
  final void Function(BuildContext context) onDecision;
  final bool afterFrame;
  final Widget child;

  @override
  State<StartupDecisionListener> createState() =>
      _StartupDecisionListenerState();
}

class _StartupDecisionListenerState extends State<StartupDecisionListener> {
  @override
  void initState() {
    super.initState();
    final bloc = context.read<AppStartupBloc>();
    if (widget.decided[bloc] == true || !widget.when(bloc.state)) return;
    widget.decided[bloc] = true;
    if (!widget.afterFrame) {
      widget.onDecision(context);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onDecision(context);
    });
  }

  @override
  Widget build(BuildContext context) =>
      BlocListener<AppStartupBloc, AppStartupState>(
        listenWhen: (previous, current) =>
            previous != current && widget.when(current),
        listener: (context, _) {
          widget.decided[context.read<AppStartupBloc>()] = true;
          widget.onDecision(context);
        },
        child: widget.child,
      );
}

class AppStartupFailureScreen extends StatefulWidget {
  const AppStartupFailureScreen({
    super.key,
    required this.failure,
    required this.logs,
  });

  final AppStartupFailure failure;
  final LogsFacade Function() logs;

  @override
  State<AppStartupFailureScreen> createState() =>
      _AppStartupFailureScreenState();
}

class _AppStartupFailureScreenState extends State<AppStartupFailureScreen> {
  bool _restoring = false;

  @override
  Widget build(BuildContext context) {
    final failure = widget.failure;
    if (_restoring && failure is AppStartupMissingDefaultSecretFailure) {
      return RestoreDefaultSecretScreen(
        onCancel: () => setState(() => _restoring = false),
      );
    }
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            mainAxisAlignment: .center,
            mainAxisSize: .min,
            children: [
              ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16.0,
                  vertical: 8.0,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(context.bullShapes.card),
                ),
                tileColor: context.appColors.error.withValues(alpha: 0.1),
                title: Row(
                  children: [
                    Icon(Icons.error_outline, color: context.appColors.error),
                    const Gap(8),
                    Text(
                      context.loc.appStartupErrorTitle,
                      style: context.bullType.subtitle
                          .copyWith(fontWeight: FontWeight.w700)
                          .copyWith(color: context.appColors.error),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Text(
                    failure.toTranslated(context),
                    style: context.bullType.body.copyWith(
                      color: context.appColors.secondary.withValues(alpha: 0.7),
                    ),
                  ),
                ),
              ),
              // The seed is gone but the wallets are not: the user's own
              // backup brings it back, checked against the missing wallet.
              if (failure is AppStartupMissingDefaultSecretFailure) ...[
                const SizedBox(height: 24),
                BullButton.secondary(
                  onPressed: () => setState(() => _restoring = true),
                  label: context.loc.appStartupRestoreSecretButton,
                ),
              ],
              const SizedBox(height: 24),
              Text(
                context.loc.appStartupContactSupportMessage,
                style: context.bullType.label
                    .copyWith(fontWeight: FontWeight.w400)
                    .copyWith(
                      color: context.appColors.secondary.withValues(alpha: 0.7),
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              BullSupportButton.big(
                label: context.loc.appStartupContactSupportButton,
                bgColor: context.appColors.primary,
                textColor: context.appColors.onPrimary,
              ),
              const SizedBox(height: 24),
              ShareLogsWidget(facade: widget.logs()),
            ],
          ),
        ),
      ),
    );
  }
}
