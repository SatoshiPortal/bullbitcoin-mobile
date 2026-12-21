import '../domain/electrum_settings_failure.dart';

import 'package:bull_ui/bull_ui.dart'
    show BullButton, BullButtonSize, BullNotice, BullNoticeTone;

import '../../network_l10n.dart';

import '../presentation/electrum_settings_failure_l10n.dart';
import '../../tor_settings/tor_settings_router.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

class ElectrumServersErrorCard extends StatelessWidget {
  const ElectrumServersErrorCard({required this.failure, super.key});

  final ElectrumServersFailure failure;

  @override
  Widget build(BuildContext context) => BullNotice(
    body: failure.toTranslated(context),
    tone: BullNoticeTone.error,
    tinted: true,
    action: failure is ElectrumServersExternalTorProxyUnavailableFailure
        ? BullButton.secondary(
            label: context.loc.electrumOpenTorSettings,
            onPressed: () =>
                context.pushNamed(TorSettingsRoute.torSettings.name),
            size: BullButtonSize.small,
            compact: true,
          )
        : null,
  );
}
