import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:bull_ui/pages.dart';
import 'package:material_ui/material_ui.dart';

enum _KycPreview {
  loading('Loading'),
  failure('Failure'),
  webview('Host webview slot');

  final String label;

  const _KycPreview(this.label);
}

class ExchangeKycFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeKycFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) => const _KycPreviewPage(),
  );
}

class _KycPreviewPage extends StatefulWidget {
  const _KycPreviewPage();

  @override
  State<_KycPreviewPage> createState() => _KycPreviewPageState();
}

class _KycPreviewPageState extends State<_KycPreviewPage> {
  _KycPreview _preview = _KycPreview.failure;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          DropdownButton<_KycPreview>(
            value: _preview,
            itemHeight: 48,
            items: [
              for (final preview in _KycPreview.values)
                DropdownMenuItem(value: preview, child: Text(preview.label)),
            ],
            onChanged: (preview) {
              if (preview != null) setState(() => _preview = preview);
            },
          ),
          Expanded(
            child: switch (_preview) {
              _KycPreview.loading => const ExchangeKycPage.loading(),
              _KycPreview.failure => ExchangeKycPage.failure(
                message: 'Could not load verification. Tap to retry.',
                onClose: () => AtlasLink.back(
                  context,
                  fallbackEntryId: 'exchange-dashboard',
                ),
                onRetry: () => setState(() => _preview = _KycPreview.loading),
              ),
              _KycPreview.webview => const ExchangeKycPage.ready(
                body: Center(
                  child: Text('Host webview slot: external page not rendered'),
                ),
              ),
            },
          ),
        ],
      ),
    ),
  );
}
