part of 'wizard_bloc.dart';

enum WizardCompletion { idle, saving, starting, saveFailed }

@freezed
sealed class WizardState with _$WizardState {
  const factory WizardState({
    @Default(WizardChoices()) WizardChoices choices,
    @Default(WizardCompletion.idle) WizardCompletion completion,
    // Read from the system, never staged: the system keeps the answer.
    @Default(false) bool notificationsAllowed,
    @Default(false) bool notificationsRefused,
  }) = _WizardState;
  const WizardState._();
}
