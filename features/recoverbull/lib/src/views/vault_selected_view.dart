import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/entities/drive_file_metadata.dart';
import '../domain/entities/vault_provider.dart';
import '../domain/recoverbull_failure.dart';
import '../l10n/context_localizations.dart';
import '../presentation/recoverbull_failure_l10n.dart';
import '../presentation/vault_flow_cubit.dart';
import '../widgets/recoverbull_widgets.dart';
import '../widgets/folder_vault_summary.dart';
import 'password_input_view.dart';

/// The vault about to be decrypted, with access to the other Drive vaults.
class VaultSelectedView extends StatelessWidget {
  final VaultProvider provider;
  final bool vaultKeyOnly;

  const VaultSelectedView({
    super.key,
    required this.provider,
    this.vaultKeyOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: RecoverBullAppBar(title: context.loc.recoverbullVaultSelected),
      body: BlocBuilder<VaultFlowCubit, VaultFlowState>(
        builder: (context, state) {
          final vault = state.vault;
          final folder = context.read<VaultFlowCubit>().hasReadFolder;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                if (folder)
                  const Flexible(
                    child: SingleChildScrollView(child: FolderVaultSummary()),
                  )
                else
                  BullText(
                    context.loc.recoverbullVaultImportedSuccess,
                    textAlign: .left,
                    style: context.bullType.label.copyWith(
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                const Gap(16),
                if (vault != null && !folder)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: context.bull.onSurface),
                      borderRadius: BorderRadius.circular(
                        context.bullShapes.card,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        BullTextLink(
                          text: vault.id,
                          copyValue: vault.id,
                          copiedMessage: BullUiLocalizations.of(context)
                              .copiedToClipboard,
                          onLongPressHint: MaterialLocalizations.of(context)
                              .copyButtonLabel,
                          onTap: () => unawaited(
                            BullBottomSheet.show<void>(
                              context: context,
                              child: BullIdentifierSheet(
                                title: context.loc.recoverbullVaultSelected,
                                value: vault.id,
                                copyLabel: MaterialLocalizations.of(context)
                                    .copyButtonLabel,
                                copiedMessage: BullUiLocalizations.of(context)
                                    .copiedToClipboard,
                              ),
                            ),
                          ),
                        ),
                        const Gap(16),
                        BullText(
                          DateFormat('yyyy-MMM-dd, HH:mm:ss')
                              .format(vault.createdAt.toLocal()),
                          style: context.bullType.subtitle.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                const Spacer(),
                if (provider == VaultProvider.googleDrive) ...[
                  BullButton.secondary(
                    label: context.loc.recoverbullSeeMoreVaults,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const DriveVaultsListView(),
                      ),
                    ),
                  ),
                  const Gap(16),
                ],
                Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).size.height * 0.05,
                  ),
                  child: BullButton.primary(
                    label: context.loc.recoverbullDecryptVault,
                    uppercase: true,
                    onPressed: (vault == null || state.busy)
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  PasswordInputView(vaultKeyOnly: vaultKeyOnly),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Every vault found on Google Drive; tap to choose, or open the menu to export or delete.
class DriveVaultsListView extends StatefulWidget {
  const DriveVaultsListView({super.key});

  @override
  State<DriveVaultsListView> createState() => _DriveVaultsListViewState();
}

class _DriveVaultsListViewState extends State<DriveVaultsListView> {
  List<DriveFileMetadata> _files = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final cubit = context.read<VaultFlowCubit>();
    await cubit.list();
    if (!mounted) return;
    final files = cubit.state.files;
    // A list skipped while another operation ran says nothing about Drive.
    if (files == null) return;
    setState(() {
      _files = [...files]
        ..sort((a, b) => b.createdTime.compareTo(a.createdTime));
      _loaded = true;
    });
  }

  Future<void> _select(DriveFileMetadata file) async {
    final cubit = context.read<VaultFlowCubit>();
    final before = cubit.state.vault;
    await cubit.select(file);
    if (!mounted) return;
    if (cubit.state.vault != null && cubit.state.vault != before) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _delete(DriveFileMetadata file) async {
    await context.read<VaultFlowCubit>().delete(file);
    if (mounted) await _refresh();
  }

  void _showActions(DriveFileMetadata file) {
    final cubit = context.read<VaultFlowCubit>();
    unawaited(
      BullBottomSheet.show<void>(
        context: context,
        child: Builder(
          builder: (sheet) => BullSheetContent(
            title: file.name,
            body: Row(
              mainAxisAlignment: .spaceEvenly,
              children: [
                BullButton.secondary(
                  size: BullButtonSize.small,
                  uppercase: true,
                  label: sheet.loc.recoverbullGoogleDriveExportButton,
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    unawaited(cubit.export(file));
                  },
                ),
                BullButton.primary(
                  size: BullButtonSize.small,
                  uppercase: true,
                  label: sheet.loc.recoverbullGoogleDriveDeleteButton,
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    unawaited(_confirmDelete(file));
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(DriveFileMetadata file) async {
    final loc = context.loc;
    final confirmed = await BullConfirmSheet.show(
      context: context,
      title: loc.recoverbullGoogleDriveDeleteVaultTitle,
      message: loc.recoverbullGoogleDriveDeleteConfirmation,
      cancelLabel: loc.recoverbullGoogleDriveCancelButton,
      confirmLabel: loc.recoverbullGoogleDriveDeleteButton,
    );
    if (confirmed && mounted) {
      await _delete(file);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<VaultFlowCubit, VaultFlowState>(
      listenWhen: (previous, current) =>
          current.failure != null && previous.failure != current.failure,
      listener: (context, state) {
        if (ModalRoute.of(context)?.isCurrent != true) return;
        final failure = state.failure;
        if (failure == null) return;
        if (failure is! VaultCancelledFailure) {
          BullSnackBar.show(context, message: failure.toTranslated(context));
        }
        context.read<VaultFlowCubit>().clearFailure();
      },
      builder: (context, state) => Scaffold(
        appBar: RecoverBullAppBar(
          title: context.loc.recoverbullGoogleDriveScreenTitle,
          showKeyServer: false,
        ),
        body: Column(
          children: [
            BullFadingLinearProgress(trigger: state.busy),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      if (_loaded && !state.busy && _files.isEmpty)
                        Center(
                          child: BullText(
                            context.loc.recoverbullGoogleDriveNoBackupsFound,
                            style: context.bullType.body,
                          ),
                        ),
                      if (_files.isNotEmpty)
                        BullListGroup(
                          children: [
                            for (final file in _files) ...[
                              Builder(
                                builder: (context) {
                                  final createdAt = DateFormat(
                                    'MMM dd, yyyy · HH:mm',
                                  ).format(file.createdTime.toLocal());
                                  return BullListRow(
                                    title: file.name,
                                    subtitle: createdAt,
                                    tapLabel: '${file.name}, $createdAt',
                                    onTap: state.busy
                                        ? null
                                        : () => _select(file),
                                    showChevron: false,
                                    trailing: IconButton(
                                      icon: const BullIcon(BullIcons.moreHoriz),
                                      tooltip:
                                          context.loc.recoverbullMoreActions,
                                      onPressed: state.busy
                                          ? null
                                          : () => _showActions(file),
                                      style: IconButton.styleFrom(
                                        minimumSize: const Size.square(
                                          BullSizes.touchTarget,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
