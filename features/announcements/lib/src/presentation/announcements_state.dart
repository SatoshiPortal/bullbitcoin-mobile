part of 'announcements_cubit.dart';

@freezed
sealed class AnnouncementsState with _$AnnouncementsState {
  const AnnouncementsState._();

  const factory AnnouncementsState({
    @Default([]) List<Announcement> announcements,
    AnnouncementsFailure? failure,
  }) = _AnnouncementsState;
}
