import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:network_pages/network_pages.dart' show TorSettingsSheet;
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../network_l10n.dart';
import '../presentation/tor_settings_cubit.dart';
import 'tor_settings_panel.dart';

final class TorSettingsBottomSheet extends StatelessWidget {
  const TorSettingsBottomSheet({super.key});

  static Future<void> show(BuildContext context, {TorSettingsCubit? cubit}) {
    final settings = cubit ?? context.read<TorSettingsCubit>();
    unawaited(settings.refreshSettings());
    return BullBottomSheet.show<void>(
      context: context,
      child: BlocProvider.value(
        value: settings,
        child: const TorSettingsBottomSheet(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => TorSettingsSheet(
    title: context.loc.torSettingsTitle,
    panel: const TorSettingsPanel(),
  );
}
