import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/settings_tor_fixture.dart';
import 'package:network_pages/network_pages.dart';
import 'package:material_ui/material_ui.dart';

const _entryId = 'settings-tor';

class SettingsTorFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsTorFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => TorSettingsPage(
      onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
      panel: AtlasTorPanel(scope: context),
    ),
  );
}

/// Shows the Tor settings sheet over the Tor state that [scope], a context
/// under the atlas selection, holds.
Future<void> showAtlasTorSettingsSheet(BuildContext scope) =>
    showTorSettingsSheet<void>(
      scope,
      TorSettingsSheet(panel: AtlasTorPanel(scope: scope)),
    );

/// The Tor settings content, driven by the state the atlas selection holds.
class AtlasTorPanel extends StatelessWidget {
  final BuildContext scope;

  const AtlasTorPanel({required this.scope, super.key});

  void _select(TorSettingsState next) =>
      AtlasFixtureVariants.select(scope, _entryId, next.id);

  /// Shows [sheet] over the state [opened] names, and steps back from it
  /// however it is dismissed: a port sheet to the proxy sheet it came from,
  /// any other sheet to the closed page.
  Future<void> _show(
    TorSettingsState opened,
    Widget Function(BuildContext sheet, TorSettingsState state) build, {
    required bool nested,
  }) async {
    _select(opened);
    await showTorSettingsSheet<void>(
      scope,
      AtlasFixtureVariants.following(
        scope,
        _entryId,
        (sheet, id) => build(sheet, TorSettingsState.fromId(id)),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    final latest = scope.mounted
        ? AtlasFixtureVariants.latest(scope, _entryId)
        : null;
    if (!scope.mounted || latest == null) return;
    final state = TorSettingsState.fromId(latest);
    _select(nested ? state.backToProxy() : state.close());
  }

  Future<void> _editPort(TorSettingsState from) => _show(
    from.openPort(),
    (sheet, state) => TorPortInputSheet(
      currentPort: state.draft,
      onSave: (number) {
        _select(state.savePort(number));
        Navigator.pop(sheet);
      },
    ),
    nested: true,
  );

  Future<void> _chooseProxy(TorSettingsState from) => _show(
    from.openProxy(),
    (sheet, state) => TorProxySheet(
      port: state.draft,
      onEditPort: () => _editPort(state),
      onLearnAboutOrbot: () => showAtlasExternalLinkNotice(scope),
      initialExternal: state.external,
      onSave: (external) {
        _select(state.saveProxy(external: external));
        Navigator.pop(sheet);
      },
    ),
    nested: false,
  );

  Future<void> _chooseMode(TorSettingsState from) => _show(
    from.openTransport(),
    (sheet, state) => TorTransportSheet(
      selected: state.mode,
      onSelected: (choice) {
        _select(state.chooseMode(choice));
        Navigator.pop(sheet);
      },
      onClose: () => Navigator.pop(sheet),
    ),
    nested: false,
  );

  @override
  Widget build(BuildContext context) =>
      AtlasFixtureVariants.following(scope, _entryId, (context, id) {
        final state = TorSettingsState.fromId(id);
        return TorSettingsContent(
          status: TorConnectionStatus(
            data: state.status(onVerify: () => showAtlasTorCheckNotice(scope)),
          ),
          external: state.external,
          port: state.port,
          mode: state.mode,
          onEditProxy: () => _chooseProxy(state),
          onPickTransport: () => _chooseMode(state),
        );
      });
}
