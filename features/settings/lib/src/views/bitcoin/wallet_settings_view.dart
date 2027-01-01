import 'package:ark_pages/ark_pages.dart' show arkLocalizationsForLanguage;
import 'package:bull_ark/ark_ui.dart' show ArkNavigation;
import 'package:bull_ui/bull_ui.dart'
    show
        BullIcons,
        SettingsListGroup,
        SettingsListPage,
        SettingsListRow,
        SettingsListSection;
import 'package:settings/src/l10n.dart';
import 'package:settings/src/presentation/bloc/settings_cubit.dart';
import 'package:settings/src/settings_item.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:fees_feature/fees_feature.dart' show FeesNavigation;
import 'package:primitives/primitives.dart' show NetworkEnv;

class WalletSettingsView extends StatefulWidget {
  final Future<String?> Function(String localeName)? readFeeSourceLabel;

  /// The Lightning address of the Ark wallet: null when there is no row to show, a null address until one is set up.
  final Future<({String? address})?> Function()? readLightningAddress;

  const WalletSettingsView({
    super.key,
    this.readFeeSourceLabel,
    this.readLightningAddress,
  });

  @override
  State<WalletSettingsView> createState() => _WalletSettingsViewState();
}

class _WalletSettingsViewState extends State<WalletSettingsView> {
  (String, NetworkEnv?)? _feeSourceContext;
  Future<String?>? _feeSource;
  late Future<({String? address})?>? _lightningAddress = widget
      .readLightningAddress
      ?.call();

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
                SettingsItemId.swaps,
              ],
            ))
              if (item.id == SettingsItemId.feeSource)
                FutureBuilder<String?>(
                  key: ValueKey(feeSourceContext),
                  future: _feeSource,
                  builder: (context, snapshot) => SettingsListRow(
                    icon: item.icon,
                    title: item.title,
                    status: snapshot.data,
                    onTap: () async {
                      await FeesNavigation.openSettings(context);
                      if (!mounted || _feeSourceContext != feeSourceContext) {
                        return;
                      }
                      final next = widget.readFeeSourceLabel?.call(
                        loc.localeName,
                      );
                      setState(() {
                        _feeSource = next;
                      });
                    },
                  ),
                )
              else
                item.buildTile(context),
            FutureBuilder(
              future: _lightningAddress,
              builder: (context, snapshot) {
                final entry = snapshot.data;
                if (entry == null) return const SizedBox.shrink();
                final ark = arkLocalizationsForLanguage(loc.localeName);
                return SettingsListRow(
                  icon: BullIcons.boltOutlined,
                  title: entry.address == null
                      ? ark.arkLightningAddressSetUpTitle
                      : ark.arkLightningAddressTitle,
                  status: entry.address,
                  onTap: () async {
                    await ArkNavigation.lightningAddress(context);
                    if (!mounted) return;
                    final next = widget.readLightningAddress?.call();
                    setState(() {
                      _lightningAddress = next;
                    });
                  },
                );
              },
            ),
          ],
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
