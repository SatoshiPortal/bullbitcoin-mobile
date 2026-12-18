import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/entities/encrypted_vault.dart';
import '../l10n/context_localizations.dart';
import '../presentation/vault_flow_cubit.dart';

class FolderVaultSummary extends StatelessWidget {
  final VoidCallback? onChanged;

  const FolderVaultSummary({super.key, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<VaultFlowCubit>();
    final vault = cubit.state.vault;
    if (!cubit.hasReadFolder || vault == null) return const SizedBox.shrink();
    final loc = context.loc;
    final folder = cubit.selectedFolderName ?? loc.recoverbullOtherLocation;
    String date(EncryptedVault value) =>
        DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
            .add_jm()
            .format(value.createdAt.toLocal());
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        BullListRow(
          title: '${loc.recoverbullFolderVaultFound} · $folder',
          subtitle: '${date(vault)} · ${vault.id}',
        ),
        if (cubit.folderVaults.length > 1)
          BullButton.ghost(
            label: loc.recoverbullChangeFolderVault,
            onPressed: cubit.state.busy
                ? null
                : () async {
                    final selected = await BullBottomSheet.show<EncryptedVault>(
                      context: context,
                      child: Builder(
                        builder: (context) => BullSheetContent(
                          title: folder,
                          body: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final item in cubit.folderVaults)
                                Semantics(
                                  selected: identical(item, vault),
                                  child: BullListRow(
                                    title: date(item),
                                    subtitle: item.id,
                                    onTap: () =>
                                        Navigator.of(context).pop(item),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (context.mounted &&
                        ModalRoute.of(context)?.isCurrent == true &&
                        selected != null &&
                        cubit.chooseFolderVault(selected)) {
                      onChanged?.call();
                    }
                  },
          ),
      ],
    );
  }
}
