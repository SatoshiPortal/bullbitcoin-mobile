import 'package:bull_ui/pages.dart';
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fees_feature/fees_feature.dart' show FeesNavigation;
import 'package:primitives/primitives.dart' show NetworkEnv;

class WalletSettingsView extends StatefulWidget {
  final Future<String?> Function(String localeName)? readFeeSourceLabel;

  const WalletSettingsView({super.key, this.readFeeSourceLabel});

  @override
  State<WalletSettingsView> createState() => _WalletSettingsViewState();
}

class _WalletSettingsViewState extends State<WalletSettingsView> {
  (String, NetworkEnv?)? _feeSourceContext;
  Future<String?>? _feeSource;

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
    final loc = context.loc;
    final network = context.select(
      (SettingsCubit cubit) => cubit.state.storedSettings?.activeNetwork,
    );
    final feeSourceContext = (loc.localeName, network);
    final showsFeeSource = items.any(
      (item) => item.id == SettingsItemId.feeSource,
    );
    if (feeSourceContext != _feeSourceContext) {
      _feeSourceContext = feeSourceContext;
      _feeSource = showsFeeSource
          ? widget.readFeeSourceLabel?.call(loc.localeName)
          : null;
    }

    return SettingsListPage(
      onBack: ModalRoute.of(context)?.impliesAppBarDismissal == true
          ? () => Navigator.maybePop(context)
          : null,
      title: loc.settingsWalletTitle,
      rows: [
        SettingsListGroup(
          rows: [
            for (final item in items.inOrder(SettingsItemSection.wallet, const [
              SettingsItemId.importWallet,
              SettingsItemId.broadcastTransaction,
            ]))
              item.buildTile(context),
          ],
        ),
        SettingsListSection(
          title: loc.settingsPaymentsSection,
          rows: [
            for (final item in items.inOrder(
              SettingsItemSection.payments,
              const [
                SettingsItemId.feeSource,
                SettingsItemId.payjoin,
                SettingsItemId.ark,
                SettingsItemId.sp,
              ],
            ))
              if (item.id == SettingsItemId.feeSource)
                FutureBuilder<String?>(
                  future: _feeSource,
                  builder: (context, snapshot) => SettingsListRow(
                    icon: item.icon,
                    title: item.title,
                    subtitle: snapshot.data,
                    onTap: () async {
                      await FeesNavigation.openSettings(context);
                      if (!mounted || _feeSourceContext != feeSourceContext) {
                        return;
                      }
                      setState(
                        () => _feeSource = widget.readFeeSourceLabel?.call(
                          loc.localeName,
                        ),
                      );
                    },
                  ),
                )
              else
                item.buildTile(context),
          ],
        ),
        SettingsListGroup(
          rows: [items.byId(SettingsItemId.swaps).buildTile(context)],
        ),
        SettingsListSection(
          title: loc.settingsServersSection,
          rows: [
            for (final item in items.inSection(SettingsItemSection.servers))
              item.buildTile(context),
          ],
        ),
      ],
    );
  }
}
