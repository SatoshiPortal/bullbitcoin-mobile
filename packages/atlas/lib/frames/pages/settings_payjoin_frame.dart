import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_payjoin_demo.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_state_fixture.dart';
import 'package:settings_pages/settings_pages.dart'
    show SettingsLocalizations, PayjoinSettingsPage, PayjoinSwitchData;
import 'package:material_ui/material_ui.dart';

class SettingsPayjoinFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsPayjoinFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final copy = SettingsLocalizations.of(context);
      final state = SettingsStateFixture.read(context, entry.id);
      PayjoinSwitchData row(String id, String label) => (
        label: label,
        enabled: state[id] == 'on',
        onChanged: (value) => SettingsStateFixture.select(
          context,
          entry.id,
          state,
          {id: SettingsStateFixture.flag(value)},
        ),
      );
      final payjoin = AtlasPayjoinScope.of(context);
      return PayjoinSettingsPage(
        title: copy.settingsPayjoinTitle,
        usersTitle: copy.settingsPayjoinUsersSection,
        exchangeTitle: copy.settingsPayjoinExchangeSection,
        users: [
          row('send', copy.settingsPayjoinSendLabel),
          (
            label: copy.settingsPayjoinReceiveLabel,
            enabled: payjoin.receiveEnabled,
            onChanged: (value) => payjoin.setReceiveEnabled(context, value),
          ),
        ],
        exchange: [
          row('buy', copy.settingsPayjoinBuyLabel),
          row('sell', copy.settingsPayjoinSellLabel),
        ],
        disclaimerLabel: copy.settingsPayjoinDisclaimerTitle,
        onDisclaimer: () => AtlasPayjoinDemo.showDisclaimer(context),
        advancedLabel: copy.settingsPayjoinAdvancedTitle,
        onAdvanced: payjoin.receiveEnabled || state.values.contains('on')
            ? () => AtlasLink.open(context, 'settings-payjoin-advanced')
            : null,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      );
    },
  );
}
