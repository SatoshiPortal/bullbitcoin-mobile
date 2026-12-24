import '../../network_l10n.dart';
import 'add_custom_server_bottom_sheet.dart';
import '../presentation/electrum_settings_bloc.dart';

import 'package:network_pages/network_pages.dart' show NetworkAddServerButton;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

class AddCustomServerButton extends StatelessWidget {
  const AddCustomServerButton({super.key});

  Future<void> _add(BuildContext context) async {
    final result = await AddCustomServerBottomSheet.show(context);
    if (result != null && context.mounted) {
      context.read<ElectrumSettingsBloc>().add(
        ElectrumCustomServerAdded(url: result.url, enableSsl: result.enableSsl),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return NetworkAddServerButton(
      label: context.loc.electrumAddCustomServer,
      semanticLabel: context.loc.electrumAddCustomServer,
      onPressed: () => _add(context),
    );
  }
}
