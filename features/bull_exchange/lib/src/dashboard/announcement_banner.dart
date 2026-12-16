import 'package:bull_ui/bull_ui.dart' show BullBottomSheet;
import 'package:bull_ui/pages.dart';
import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';

class AnnouncementBanner extends StatelessWidget {
  final List<Announcement> announcements;

  const AnnouncementBanner({required this.announcements, super.key});

  @override
  Widget build(BuildContext context) => ExchangeDashboardAnnouncements(
    announcements: [
      for (final announcement in announcements)
        (
          title: announcement.title,
          description: announcement.description,
          onTap: () => BullBottomSheet.show<void>(
            context: context,
            child: Builder(
              builder: (sheetContext) => ExchangeDashboardAnnouncementSheet(
                title: announcement.title,
                description: announcement.description,
                closeTooltip: MaterialLocalizations.of(sheetContext)
                    .closeButtonTooltip,
                onClose: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ),
        ),
    ],
  );
}
