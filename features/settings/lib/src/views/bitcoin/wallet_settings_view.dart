import 'package:bull_ui/pages.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class WalletSettingsView extends StatefulWidget {
  const WalletSettingsView({super.key});

  @override
  State<WalletSettingsView> createState() => _WalletSettingsViewState();
}

class _WalletSettingsViewState extends State<WalletSettingsView> {
  @override
  void initState() {
    super.initState();
    // Refresh the SP setup flag on entry so the SP entry reflects a setup that
    // happened elsewhere (the settings cubit is a singleton).
    context.read<SettingsCubit>().checkSpWalletSetup();
  }

  @override
  Widget build(BuildContext context) {
    final items = settingsItemsOf(context);

    return SettingsListPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: context.loc.settingsWalletSettingsTitle,
      rows: [
        for (final id in walletSettingsItemOrder)
          for (final item in items.where((item) => item.id == id))
            item.buildTile(context),
        for (final item in items.inSection(SettingsItemSection.wallet))
          if (!walletSettingsItemOrder.contains(item.id))
            item.buildTile(context),
      ],
    );
  }
}
