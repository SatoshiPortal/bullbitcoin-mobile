import 'package:access/src/access_l10n.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:access_pages/access_pages.dart'
    show PinEntryLoadingPage, PinSettingProgressPage;
import 'package:access/src/views/pin_code_unlock_view.dart';
import 'package:access/src/presentation/bloc/pin_code_setting_bloc.dart';
import 'package:access/src/presentation/access_failure_l10n.dart';
import 'package:access/src/views/choose_pin_code_view.dart';
import 'package:access/src/views/confirm_pin_code_view.dart';
import 'package:access/src/views/pin_settings_view.dart';
import 'package:access/src/locator.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:bull_ui/bull_ui.dart';

class PinCodeSettingFlow extends StatelessWidget {
  final Future<void> Function(BuildContext) onBackUp;

  const PinCodeSettingFlow({super.key, required this.onBackUp});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => accessLocator<PinCodeSettingBloc>(),
      child: BlocListener<PinCodeSettingBloc, PinCodeSettingState>(
        listenWhen: (previous, current) => previous.status != current.status,
        listener: (context, state) {
          switch (state.status) {
            case PinCodeSettingStatus.success:
              log.info('Pin Code Set Successfully');
              context.pop();
            case PinCodeSettingStatus.failure:
              log.info('Pin Code Set Failed');
              if (state.failure case final failure?) {
                BullSnackBar.show(
                  context,
                  message: failure.toTranslated(context),
                );
              }
              context.pop();
            case PinCodeSettingStatus.deleted:
              log.info('Pin Code Deleted');
              context.pop();
            case PinCodeSettingStatus.backupRequired:
              // The settings screen explains the requirement in place and
              // offers the backup; redirecting here left Create PIN dead on
              // return, as this listener only fires on a status change.
              log.warning('Backup required before setting PIN');
            default:
              break;
          }
        },
        child:
            BlocSelector<
              PinCodeSettingBloc,
              PinCodeSettingState,
              PinCodeSettingStatus
            >(
              selector: (state) => state.status,
              builder: (context, status) {
                switch (status) {
                  case PinCodeSettingStatus.initializing:
                    return PinEntryLoadingPage(
                      title: context.loc.pinCodeSecurityPinTitle,
                      onBack: () => context.pop(),
                    );
                  case PinCodeSettingStatus.unlock:
                    return PinCodeUnlockView(
                      onSuccess: () => context.read<PinCodeSettingBloc>().add(
                        const PinCodeSettingStarted(),
                      ),
                      canPop: true,
                    );
                  case PinCodeSettingStatus.settings:
                  case PinCodeSettingStatus.backupRequired:
                    return PinSettingsView(
                      onBackUp: () async {
                        final bloc = context.read<PinCodeSettingBloc>();
                        await onBackUp(context);
                        // Re-check once the user comes back from the backup.
                        if (!bloc.isClosed) {
                          bloc.add(const PinCodeSettingInitialized());
                        }
                      },
                    );
                  case PinCodeSettingStatus.choose:
                    return const ChoosePinCodeView();
                  case PinCodeSettingStatus.confirm:
                    return const ConfirmPinCodeView();
                  case PinCodeSettingStatus.success:
                  case PinCodeSettingStatus.deleted:
                  case PinCodeSettingStatus.failure:
                    return PinSettingProgressPage(
                      title: context.loc.pinCodeProcessing,
                      description: context.loc.pinCodeSettingUp,
                    );
                }
              },
            ),
      ),
    );
  }
}
