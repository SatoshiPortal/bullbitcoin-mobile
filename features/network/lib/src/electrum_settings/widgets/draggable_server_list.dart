import 'electrum_servers_error_card.dart';
import 'server_list_item.dart';
import '../presentation/electrum_settings_bloc.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_pages/network_pages.dart';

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
      defaults: [
        for (final server in defaultServers)
          ServerListItem(
            server: server,
            isDefault: true,
            disabled: customServers.isNotEmpty,
          ),
      ],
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
              final isConfirmed = await confirmElectrumServerDeletion(
                context,
                url: server.url,
                isLast: customServers.length == 1,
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
