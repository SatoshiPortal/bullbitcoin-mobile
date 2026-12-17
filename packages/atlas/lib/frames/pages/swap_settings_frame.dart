import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/atlas_refresh_delay.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart' show StatefulBuilder;

class SwapSettingsFrame extends StatefulWidget {
  final AtlasEntry entry;

  const SwapSettingsFrame({required this.entry, super.key});

  @override
  State<SwapSettingsFrame> createState() => _SwapSettingsFrameState();
}

class _SwapSettingsFrameState extends State<SwapSettingsFrame> {
  static const _host = 'api.boltz.exchange/v2';
  var _fallback = false;
  var _tested = false;
  var _testing = false;

  Future<void> _test(
    BuildContext context,
    void Function(VoidCallback) refresh,
  ) async {
    if (_testing) return;
    refresh(() {
      _testing = true;
      _tested = false;
    });
    await simulateAtlasRefresh();
    if (!context.mounted || !mounted) {
      _testing = false;
      return;
    }
    refresh(() {
      _testing = false;
      _tested = true;
    });
  }

  Future<void> _edit(BuildContext context) {
    var address = '';
    var username = '';
    var password = '';
    return SwapServerEditorContent.show(
      context,
      (context) => StatefulBuilder(
        builder: (context, refresh) => SwapServerEditorContent(
          title: 'Swap server',
          subtitle: 'The Boltz server used for trustless swaps on this network. Leave empty for the default.',
          address: (
            value: address,
            hint: _host,
            onChanged: (value) => refresh(() => address = value),
          ),
          error: null,
          authSubtitle: 'If the server asks for HTTP basic authentication, enter it here. Leave both empty otherwise.',
          username: (
            value: username,
            hint: 'Username',
            onChanged: (value) => refresh(() => username = value),
          ),
          password: (
            value: password,
            hint: 'Password',
            onChanged: (value) => refresh(() => password = value),
          ),
          saveLabel: 'Save',
          onSave: () => Navigator.pop(context),
          resetLabel: 'Reset to default',
          onReset: () => Navigator.pop(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: widget.entry,
    builder: (context) => StatefulBuilder(
      builder: (context, refresh) => SwapSettingsPage(
        title: 'Swaps',
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'settings-wallet'),
        fallbackLabel: 'Fallback swap provider',
        fallbackDescription: 'Swaps go through Boltz. When Boltz cannot be reached or does not accept the amount, a trusted provider handles the swap instead and holds the funds until it completes.',
        fallbackEnabled: _fallback,
        onFallbackChanged: (value) => refresh(() => _fallback = value),
        server: (
          title: 'Swap server',
          host: 'Default',
          onEdit: () => _edit(context),
          test: SwapServerTestContent(
            label: _testing ? 'Testing…' : 'Test connection',
            host: _host,
            testing: _testing,
            onTest: _testing ? null : () => _test(context, refresh),
            outcome: _tested
                ? (
                    answered: true,
                    title: 'Connected',
                    detail: 'The swap server accepted the request. Swaps can use it.',
                  )
                : null,
          ),
        ),
      ),
    ),
  );
}
