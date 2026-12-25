import 'package:settings_pages/settings_pages.dart'
    show BackgroundPermissionsSection, PermissionsPage;
import 'package:settings/src/domain/usecases/background_preferences_usecase.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/background_preferences_cubit.dart';
import 'package:settings/src/presentation/settings_failure_l10n.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

/// The privacy [consents], then background tasks and the notifications they
/// send where the platform runs them. Every background state shown here is
/// read again from the system when the user comes back to the app.
class PermissionsView extends StatefulWidget {
  const PermissionsView({
    super.key,
    this.consents = const [],
    this.backgroundTasksAvailable = true,
  });

  final List<Widget> consents;
  final bool backgroundTasksAvailable;

  @override
  State<PermissionsView> createState() => _PermissionsViewState();
}

class _PermissionsViewState extends State<PermissionsView> {
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    if (!widget.backgroundTasksAvailable) return;
    // The user may have changed a permission in the system settings.
    _lifecycle = AppLifecycleListener(
      onResume: () => context.read<BackgroundPreferencesCubit>().load(),
    );
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PermissionsPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: context.loc.permissionsTitle,
      consents: widget.consents,
      backgroundTasks: widget.backgroundTasksAvailable
          ? _backgroundTasks(context)
          : null,
    );
  }

  Widget _backgroundTasks(BuildContext context) {
    final cubit = context.read<BackgroundPreferencesCubit>();
    return BlocBuilder<BackgroundPreferencesCubit, BackgroundPreferencesState>(
      builder: (context, state) {
        final failure = state.failure;
        return BackgroundPermissionsSection(
          backgroundTitle: context.loc.backgroundTasksTitle,
          notificationsTitle: context.loc.notificationsTitle,
          enabled: state.enabled ?? false,
          allowed: state.allowed,
          blockedMessage: state.refused
              ? context.loc.notificationsBlockedMessage
              : null,
          openSettingsLabel: context.loc.openSystemSettings,
          error: failure?.toTranslated(context),
          onBackgroundChanged: state.enabled == null
              ? null
              : (value) => cubit.load(enabled: value),
          // Only the system can take the permission back.
          onNotificationsChanged: (value) => value
              ? cubit.load(requestPermission: true)
              : cubit.load(openSettings: true),
          onOpenSettings: () => cubit.load(openSettings: true),
        );
      },
    );
  }
}
