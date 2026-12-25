import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart';
import 'package:electrum/electrum.dart';

import '../presentation/electrum_server_view_model.dart';

class ServerListItem extends StatelessWidget {
  const ServerListItem({
    super.key,
    required this.server,
    this.isDraggable = false,
    this.isDefault = false,
    this.disabled = false,
    this.onDelete,
  });

  final ElectrumServerViewModel server;
  final bool isDraggable;
  final bool isDefault;
  final bool disabled;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final status = switch (server.status) {
      ElectrumServerStatus.online => NetworkServerStatus.online,
      ElectrumServerStatus.offline => NetworkServerStatus.offline,
      ElectrumServerStatus.unknown => NetworkServerStatus.unknown,
    };

    return NetworkServerTile(
      server: (
        host: server.displayName,
        family: NetworkServerFamily.electrum,
        status: status,
        encrypted: server.isEncrypted,
        isDefault: isDefault,
        showDragHandle: isDraggable,
        disabled: disabled,
        onDelete: onDelete,
      ),
    );
  }
}
