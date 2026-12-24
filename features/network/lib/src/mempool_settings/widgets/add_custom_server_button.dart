import '../presentation/mempool_settings_cubit.dart';
import 'set_custom_server_bottom_sheet.dart';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:network_pages/network_pages.dart';
import 'package:material_ui/material_ui.dart';

class AddCustomServerButton extends StatelessWidget {
  const AddCustomServerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final processing = context.select(
      (MempoolSettingsCubit cubit) => cubit.state.isProcessing,
    );
    void add() => SetCustomServerBottomSheet.show(context);
    return NetworkAddServerButton(
      family: NetworkServerFamily.mempool,
      enabled: !processing,
      onPressed: processing ? null : add,
    );
  }
}
