import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/settings_server_fixture.dart';
import 'package:atlas/frames/pages/settings_tor_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

class SettingsElectrumFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsElectrumFrame({required this.entry, super.key});

  ElectrumServerState _state(BuildContext context) =>
      ElectrumServerState.fromId(AtlasFixtureVariants.of(context, entry.id));

  void _select(BuildContext context, ElectrumServerState next) =>
      AtlasFixtureVariants.select(context, entry.id, next.id);

  /// Shows [sheet] over the state it names, and closes that state however the
  /// sheet is dismissed.
  Future<void> _show(
    BuildContext context,
    ElectrumServerState opened,
    Widget Function(BuildContext sheet, ElectrumServerState state) build,
  ) async {
    _select(context, opened);
    await showNetworkServerSheet<void>(
      context,
      AtlasFixtureVariants.following(
        context,
        entry.id,
        (sheet, id) => build(sheet, ElectrumServerState.fromId(id)),
      ),
    );
    await WidgetsBinding.instance.endOfFrame;
    final latest = context.mounted
        ? AtlasFixtureVariants.latest(context, entry.id)
        : null;
    if (context.mounted && latest != null) {
      _select(context, ElectrumServerState.fromId(latest).close());
    }
  }

  Future<void> _add(BuildContext context) =>
      _show(context, _state(context).openAdd(), (sheet, state) {
        return ElectrumAddServerSheet(
          isLiquid: state.chain == NetworkChain.liquid,
          value: state.input.text,
          onChanged: (text) => _select(context, state.type(text)),
          error: state.error,
          onSubmit: (ssl) {
            final next = state.submit(ssl: ssl);
            _select(context, next);
            if (next.sheet == ElectrumSheet.add) return;
            Navigator.pop(sheet);
            if (context.mounted) showAtlasServerChangeNotice(context);
          },
          onClose: () => Navigator.pop(sheet),
          onOpenTor: () => showAtlasTorSettingsSheet(sheet),
        );
      });

  Future<void> _advanced(BuildContext context) =>
      _show(context, _state(context).openAdvanced(), (sheet, state) {
        return ElectrumAdvancedSheet(
          saved: state.advanced,
          stopGapMax: 5000,
          timeoutMax: 300,
          saving: false,
          error: null,
          onTor: state.hasOnion ? () => showAtlasTorSettingsSheet(sheet) : null,
          onSave: (draft) {
            final next = state.saveAdvanced(draft);
            _select(context, next);
            if (next.sheet == ElectrumSheet.advancedKept) return;
            Navigator.pop(sheet);
            if (context.mounted) showAtlasServerChangeNotice(context);
          },
        );
      });

  Future<void> _delete(
    BuildContext context,
    ElectrumServerState state,
    int index,
  ) async {
    final confirmed = await confirmElectrumServerDeletion(
      context,
      url: state.custom[index].row.confirmUrl,
      isLast: state.custom.length == 1,
    );
    if (confirmed && context.mounted) _select(context, state.remove(index));
  }

  Widget _tile(
    ServerRow server, {
    required bool isDefault,
    required bool disabled,
    required VoidCallback? onDelete,
  }) => NetworkServerTile(
    key: ValueKey(server.host),
    server: (
      host: server.host,
      family: NetworkServerFamily.electrum,
      status: NetworkServerStatus.online,
      encrypted: server.encrypted,
      isDefault: isDefault,
      showDragHandle: !isDefault,
      disabled: disabled,
      onDelete: onDelete,
    ),
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final state = _state(context);
      return NetworkSettingsPage.electrum(
        busy: false,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        bottom: NetworkServerBottomBar(
          button: NetworkAddServerButton(
            family: NetworkServerFamily.electrum,
            onPressed: () => _add(context),
            enabled: state.canAdd,
          ),
        ),
        body: NetworkServerBody(
          onRefresh: simulateAtlasRefresh,
          selectedChain: state.chain,
          onChainSelected: (chain) =>
              _select(context, state.selectChain(chain)),
          onAdvanced: () => _advanced(context),
          children: [
            ElectrumServerListContent(
              defaults: [
                for (final server in state.defaults)
                  _tile(
                    server,
                    isDefault: true,
                    disabled: state.custom.isNotEmpty,
                    onDelete: null,
                  ),
              ],
              custom: [
                for (final (index, server) in state.custom.indexed)
                  _tile(
                    server.row,
                    isDefault: false,
                    disabled: false,
                    onDelete: () => _delete(context, state, index),
                  ),
              ],
              onReorder: (from, to) =>
                  _select(context, state.reorder(from, to)),
            ),
          ],
        ),
      );
    },
  );
}
