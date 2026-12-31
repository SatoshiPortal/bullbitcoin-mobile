import 'package:announcements/src/domain/announcement_dismissals.dart';
import 'package:announcements/src/domain/announcements_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// Records that the user dismissed a service message.
class DismissMessageUsecase {
  final AnnouncementDismissals _dismissals;

  const DismissMessageUsecase(this._dismissals);

  @useResult
  Future<Result<void, AnnouncementsFailure>> execute(String id) =>
      _dismissals.dismiss(id, DateTime.now().toUtc());
}
