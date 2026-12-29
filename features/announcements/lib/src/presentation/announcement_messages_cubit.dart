import 'package:announcements/src/domain/announcements_failure.dart';
import 'package:announcements/src/domain/usecases/dismiss_message_usecase.dart';
import 'package:announcements/src/domain/usecases/get_dismissed_message_ids_usecase.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// The dismissed message ids, null until they are read.
final class AnnouncementMessagesState {
  final Set<String>? dismissed;
  final AnnouncementsFailure? failure;

  const AnnouncementMessagesState({this.dismissed, this.failure});
}

/// Reads and records which service messages the user dismissed.
final class AnnouncementMessagesCubit extends Cubit<AnnouncementMessagesState> {
  final GetDismissedMessageIdsUsecase _getDismissedMessageIdsUsecase;
  final DismissMessageUsecase _dismissMessageUsecase;

  AnnouncementMessagesCubit({
    required this._getDismissedMessageIdsUsecase,
    required this._dismissMessageUsecase,
  }) : super(const AnnouncementMessagesState());

  Future<void> load() async {
    final result = await _getDismissedMessageIdsUsecase.execute();
    if (isClosed) return;
    result.fold(
      (ids) => emit(AnnouncementMessagesState(dismissed: ids)),
      // A service message is worth showing again rather than losing.
      (failure) => emit(
        AnnouncementMessagesState(dismissed: const {}, failure: failure),
      ),
    );
  }

  Future<void> dismiss(String id) async {
    // A second identical failure must be reported too.
    emit(AnnouncementMessagesState(dismissed: state.dismissed));
    final result = await _dismissMessageUsecase.execute(id);
    if (isClosed) return;
    result.fold(
      (_) =>
          emit(AnnouncementMessagesState(dismissed: {...?state.dismissed, id})),
      (failure) => emit(
        AnnouncementMessagesState(dismissed: state.dismissed, failure: failure),
      ),
    );
  }
}
