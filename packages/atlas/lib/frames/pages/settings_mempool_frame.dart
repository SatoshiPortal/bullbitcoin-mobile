import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/atlas_notice.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:atlas/frames/pages/settings_server_fixture.dart';
import 'package:network_pages/network_pages.dart';
import 'package:material_ui/material_ui.dart';

class SettingsMempoolFrame extends StatelessWidget {
  final AtlasEntry entry;

  const SettingsMempoolFrame({required this.entry, super.key});

  MempoolServerState _state(BuildContext context) =>
      MempoolServerState.fromId(AtlasFixtureVariants.of(context, entry.id));

  void _select(BuildContext context, MempoolServerState next) =>
      AtlasFixtureVariants.select(context, entry.id, next.id);

  MempoolServerState? _latest(BuildContext context) {
    final latest = AtlasFixtureVariants.latest(context, entry.id);
    return latest == null ? null : MempoolServerState.fromId(latest);
  }

  Future<void> _add(BuildContext context) async {
    _select(context, _state(context).openAdd());
    await showNetworkServerSheet<void>(
      context,
      AtlasFixtureVariants.following(context, entry.id, (sheet, id) {
        final state = MempoolServerState.fromId(id);
        return MempoolAddServerSheet(
          value: state.input.text,
          onChanged: (text) => _select(context, state.type(text)),
          error: state.error,
          suggestSsl: MempoolInput.suggestSsl,
          failure: null,
          validating: false,
          onSubmit: (ssl) {
            final next = state.submit(ssl: ssl);
            _select(context, next);
            if (next.adding) return;
            Navigator.pop(sheet);
            if (context.mounted) showAtlasServerChangeNotice(context);
          },
          onClose: () => Navigator.pop(sheet),
        );
      }),
    );
    await WidgetsBinding.instance.endOfFrame;
    final latest = context.mounted ? _latest(context) : null;
    if (context.mounted && latest != null) _select(context, latest.close());
  }

  Future<void> _refresh(BuildContext context) async {
    final started = _latest(context);
    if (started == null) return simulateAtlasRefresh();
    _select(context, started.startRefresh());
    await simulateAtlasRefresh();
    final finished = _latest(context);
    if (context.mounted && finished != null) {
      _select(context, finished.finishRefresh());
    }
  }

  Future<void> _delete(BuildContext context, MempoolServerState state) async {
    final confirmed = await confirmMempoolServerDeletion(context);
    if (confirmed && context.mounted) _select(context, state.remove());
  }

  Widget _tile(
    String host, {
    required bool encrypted,
    required bool isDefault,
    required bool disabled,
    required VoidCallback? onDelete,
  }) => NetworkServerTile(
    key: ValueKey(host),
    server: (
      host: host,
      family: NetworkServerFamily.mempool,
      status: NetworkServerStatus.online,
      encrypted: encrypted,
      isDefault: isDefault,
      showDragHandle: false,
      disabled: disabled,
      onDelete: onDelete,
    ),
  );

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final state = _state(context);
      return NetworkSettingsPage.mempool(
        busy: state.refreshing,
        onBack: () => AtlasLink.back(context, fallbackEntryId: 'settings-hub'),
        bottom: state.hasCustom
            ? null
            : NetworkServerBottomBar(
                button: NetworkAddServerButton(
                  family: NetworkServerFamily.mempool,
                  onPressed: () => _add(context),
                  enabled: !state.refreshing,
                ),
              ),
        body: NetworkServerBody(
          onRefresh: () => _refresh(context),
          selectedChain: state.chain,
          onChainSelected: (chain) =>
              _select(context, state.selectChain(chain)),
          onAdvanced: null,
          children: [
            MempoolServerListContent(
              defaultServer: _tile(
                state.defaultHost,
                encrypted: true,
                isDefault: true,
                disabled: state.hasCustom,
                onDelete: null,
              ),
              customServer: switch (state.custom) {
                final ssl? => _tile(
                  mempoolCustomHost,
                  encrypted: ssl,
                  isDefault: false,
                  disabled: false,
                  onDelete: () => _delete(context, state),
                ),
                null => null,
              },
            ),
          ],
        ),
      );
    },
  );
}
