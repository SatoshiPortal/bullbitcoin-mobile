import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLocalizations,
        ExchangeSecureFileUploadPage,
        ExchangeUploadStatus;
import 'package:material_ui/material_ui.dart';

final class ExchangeSecureUploadFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeSecureUploadFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final variant = AtlasFixtureVariants.of(context, entry.id);
      return ExchangeSecureFileUploadPage(
        status: switch (variant) {
          'reviewing' => ExchangeUploadStatus.inReview,
          'accepted' => ExchangeUploadStatus.accepted,
          'rejected' => ExchangeUploadStatus.rejected,
          'loading' || 'error' => null,
          _ => ExchangeUploadStatus.upload,
        },
        busy: variant == 'loading',
        failure: variant == 'error'
            ? ExchangeLocalizations.of(context).oopsSomethingWentWrong
            : null,
        onRetry: variant == 'error'
            ? () => AtlasFixtureVariants.select(context, entry.id, 'ready')
            : null,
        onUpload: () =>
            AtlasFixtureVariants.select(context, entry.id, 'reviewing'),
        onBack: () =>
            AtlasLink.back(context, fallbackEntryId: 'exchange-account'),
      );
    },
  );
}
