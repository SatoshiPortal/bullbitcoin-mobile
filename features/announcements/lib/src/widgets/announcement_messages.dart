import 'package:announcements/src/domain/entities/announcement.dart';
import 'package:announcements/src/domain/entities/announcement_message.dart';
import 'package:announcements/src/presentation/announcement_messages_cubit.dart';
import 'package:announcements/src/presentation/announcements_failure_l10n.dart';
import 'package:announcements/src/widgets/announcement_card.dart';
import 'package:announcements/src/widgets/announcement_dismiss_dialog.dart';
import 'package:announcements/src/widgets/announcement_section.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The service messages the user has not dismissed, in the same section as the
/// wallet home's announcements. A long text is cut and expands on tap.
class AnnouncementMessages extends StatefulWidget {
  const AnnouncementMessages({super.key, required this.messages});

  final List<AnnouncementMessage> messages;

  @override
  State<AnnouncementMessages> createState() => _AnnouncementMessagesState();
}

class _AnnouncementMessagesState extends State<AnnouncementMessages> {
  /// The one message shown in full. The carousel is as tall as its tallest
  /// card, so moving to another card collapses it.
  String? _expanded;

  void _expand(String? id) {
    if (_expanded != id) setState(() => _expanded = id);
  }

  Future<void> _onDismiss(String id, {required bool canRead}) async {
    final cubit = context.read<AnnouncementMessagesCubit>();
    final choice = await AnnouncementDismissDialog.show(
      context,
      canRead: canRead,
    );
    switch (choice) {
      case AnnouncementDismissChoice.read:
        if (mounted) _expand(id);
      case AnnouncementDismissChoice.dismiss:
        await cubit.dismiss(id);
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) =>
      BlocConsumer<AnnouncementMessagesCubit, AnnouncementMessagesState>(
        listenWhen: (previous, current) =>
            current.failure != null && previous.failure != current.failure,
        listener: (context, state) {
          if (state.failure case final failure?) {
            BullSnackBar.show(context, message: failure.toTranslated(context));
          }
        },
        builder: (context, state) => LayoutBuilder(
          builder: (context, constraints) => AnnouncementSection(
            onPageChanged: () => _expand(null),
            cards: [
              if (state.dismissed case final dismissed?)
                for (final message in widget.messages)
                  if (!dismissed.contains(message.id))
                    _card(context, message, constraints.maxWidth),
            ],
          ),
        ),
      );

  Widget _card(
    BuildContext context,
    AnnouncementMessage message,
    double width,
  ) {
    final expands = BullInfoCard.overflowsCollapsed(
      context,
      title: message.title,
      titleEndInset: AnnouncementCard.titleEndInset,
      tile: true,
      description: message.description,
      width: width - 2 * AnnouncementSection.sideInset,
    );
    final expanded = _expanded == message.id;
    return AnnouncementCard(
      title: message.title,
      description: message.description,
      tone: AnnouncementTone.info,
      expanded: expands ? expanded : null,
      onTap: expands ? () => _expand(expanded ? null : message.id) : null,
      onDismiss: () => _onDismiss(message.id, canRead: expands && !expanded),
    );
  }
}
