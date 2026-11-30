import 'package:material_ui/material_ui.dart';

import '../../domain/entities/recoverbull_flow.dart';
import '../../domain/entities/vault_provider.dart';
import '../../presentation/vault_flow_cubit.dart';
import 'connecting_page.dart';
import 'password_input_page.dart';
import 'settings_page.dart';
import 'vault_provider_selection_page.dart';
import 'vault_selected_page.dart';

/// The first page of [flow] once consent is granted.
///
/// Only creating a new backup probes the key server before anything else.
/// Every other flow selects a vault offline and only then asserts a passkey or
/// submits a password, so no route is opened before that step. A vault supplied
/// by the caller goes straight to its appropriate unlock screen.
Widget recoverBullEntryPage({
  required RecoverBullFlow flow,
  required VaultFlowState state,
}) {
  if (flow == RecoverBullFlow.settings) return const SettingsPage();
  if (flow == RecoverBullFlow.secureVault) return const ConnectingPage();
  final vault = state.vault;
  if (vault == null) return const VaultProviderSelectionPage();
  if (vault.isPasskey) {
    // Version 2 never offers the provider-specific vault list.
    return const VaultSelectedPage(provider: VaultProvider.customLocation);
  }
  return const PasswordInputPage();
}
