import 'package:bull_ui/bull_ui.dart' show BullConfirmDialog;

import '../../network_l10n.dart';
import 'electrum_servers_error_card.dart';
import 'server_list_item.dart';
import '../presentation/electrum_settings_bloc.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_pages/network_pages.dart'
    show ElectrumServerListContent;

class DraggableServerList extends StatelessWidget {
  const DraggableServerList({super.key});

  @override
  Widget build(BuildContext context) {
    final defaultServers = context.select(
      (ElectrumSettingsBloc bloc) =>
          bloc.state.getServersSortedByPriority(isCustom: false),
    );
    final customServers = context.select(
      (ElectrumSettingsBloc bloc) =>
          bloc.state.getServersSortedByPriority(isCustom: true),
    );
    final electrumServersError = context.select(
      (ElectrumSettingsBloc bloc) => bloc.state.electrumServersError,
    );
    return ElectrumServerListContent(
      inUseTitle: context.loc.networkServersInUse,
      intro: context.loc.electrumServersIntro,
      defaultsTitle: context.loc.electrumDefaultServers,
      defaults: [
        for (final server in defaultServers)
          ServerListItem(
            server: server,
            isDefault: true,
            disabled: customServers.isNotEmpty,
          ),
      ],
      customTitle: context.loc.electrumCustomServers,
      defaultsNotice: context.loc.electrumDefaultServersInfo,
      reorderLabel: context.loc.electrumDragToReorder,
      onReorder: (oldIndex, newIndex) {
        context.read<ElectrumSettingsBloc>().add(
          ElectrumCustomServersPrioritized(
            movedFromListIndex: oldIndex,
            movedToListIndex: newIndex,
          ),
        );
      },
      custom: [
        for (final server in customServers)
          ServerListItem(
            key: ValueKey(server.url),
            server: server,
            isDraggable: true,
            onDelete: () async {
              final isConfirmed = await BullConfirmDialog.show(
                context,
                title: context.loc.electrumDeleteServerTitle,
                message: [
                  if (customServers.length == 1)
                    context.loc.electrumDeletePrivacyNotice,
                  context.loc.electrumDeleteConfirmation(server.url),
                ].join('\n\n'),
                confirmLabel: context.loc.electrumDelete,
                cancelLabel: context.loc.electrumCancel,
              );
              if (isConfirmed && context.mounted) {
                context.read<ElectrumSettingsBloc>().add(
                  ElectrumCustomServerDeleted(server: server),
                );
              }
            },
          ),
      ],
      error: electrumServersError == null
          ? null
          : ElectrumServersErrorCard(failure: electrumServersError),
    );
  }
}
