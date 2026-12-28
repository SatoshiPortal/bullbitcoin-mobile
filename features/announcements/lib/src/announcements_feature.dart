import 'package:announcements/src/domain/usecases/dismiss_announcement_usecase.dart';
import 'package:announcements/src/domain/usecases/dismiss_message_usecase.dart';
import 'package:announcements/src/domain/usecases/get_dismissed_message_ids_usecase.dart';
import 'package:announcements/src/domain/usecases/get_visible_announcements_usecase.dart';
import 'package:announcements/src/domain/usecases/watch_app_update_announcement_usecase.dart';
import 'package:announcements/src/presentation/announcement_messages_cubit.dart';
import 'package:announcements/src/presentation/announcements_cubit.dart';
import 'package:announcements/src/widgets/announcement_carousel.dart';
import 'package:announcements/src/widgets/announcement_messages.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'domain/announcement_dismissals.dart';
import 'domain/entities/announcement_message.dart';

final class AnnouncementsFeature {
  final AnnouncementDismissals _dismissals;
  final DismissAnnouncementUsecase _dismiss;
  final GetVisibleAnnouncementsUsecase _visible;
  final WatchAppUpdateAnnouncementUsecase _watchUpdate;
  final void Function(BuildContext) _openPayjoinSettings;

  const AnnouncementsFeature._(
    this._dismissals,
    this._dismiss,
    this._visible,
    this._watchUpdate,
    this._openPayjoinSettings,
  );

  factory AnnouncementsFeature.mount({
    required AnnouncementDismissals dismissals,
    required bool Function() isAppUpdateRequired,
    required Stream<bool> Function() watchAppUpdateRequired,
    required void Function(BuildContext) openPayjoinSettings,
  }) => AnnouncementsFeature._(
    dismissals,
    DismissAnnouncementUsecase(dismissals: dismissals),
    GetVisibleAnnouncementsUsecase(dismissals, isAppUpdateRequired),
    WatchAppUpdateAnnouncementUsecase(watchAppUpdateRequired),
    openPayjoinSettings,
  );

  /// The [messages] a service sent, less those the user dismissed.
  Widget messages(List<AnnouncementMessage> messages) => BlocProvider(
    create: (_) => AnnouncementMessagesCubit(
      getDismissedMessageIdsUsecase: GetDismissedMessageIdsUsecase(_dismissals),
      dismissMessageUsecase: DismissMessageUsecase(_dismissals),
    )..load(),
    child: AnnouncementMessages(messages: messages),
  );

  Widget carousel() => BlocProvider(
    create: (_) => AnnouncementsCubit(
      getVisibleAnnouncementsUsecase: _visible,
      dismissAnnouncementUsecase: _dismiss,
      watchAppUpdateAnnouncementUsecase: _watchUpdate,
    )..refresh(),
    child: Builder(
      builder: (context) => AnnouncementCarousel(
        onOpenPayjoinSettings: () => _openPayjoinSettings(context),
      ),
    ),
  );
}
