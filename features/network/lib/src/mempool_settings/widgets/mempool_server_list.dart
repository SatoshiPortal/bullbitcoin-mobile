import '../presentation/mempool_settings_cubit.dart';
import 'mempool_server_item.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_pages/network_pages.dart';

class MempoolServerList extends StatelessWidget {
  const MempoolServerList({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<MempoolSettingsCubit, MempoolSettingsState>(
      builder: (context, state) {
        final defaultServer = state.defaultServer;
        final customServer = state.customServer;
        return MempoolServerListContent(
          defaultServer: defaultServer == null
              ? null
              : MempoolServerItem(
                  row: defaultServer,
                  isDefault: true,
                  disabled: customServer != null,
                ),
          customServer: customServer == null
              ? null
              : MempoolServerItem(
                  row: customServer,
                  onDelete: state.isProcessing
                      ? null
                      : () => _showDeleteConfirmation(context),
                ),
        );
      },
    );
  }

  Future<void> _showDeleteConfirmation(BuildContext context) async {
    final confirmed = await confirmMempoolServerDeletion(context);
    if (confirmed && context.mounted) {
      await context.read<MempoolSettingsCubit>().deleteCustomServer();
    }
  }
}
