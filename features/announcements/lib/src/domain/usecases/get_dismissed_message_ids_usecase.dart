import 'package:announcements/src/domain/announcement_dismissals.dart';
import 'package:announcements/src/domain/announcements_failure.dart';
import 'package:meta/meta.dart';
import 'package:primitives/primitives.dart';

/// The service messages the user dismissed, for good.
class GetDismissedMessageIdsUsecase {
  final AnnouncementDismissals _dismissals;

  const GetDismissedMessageIdsUsecase(this._dismissals);

  @useResult
  Future<Result<Set<String>, AnnouncementsFailure>> execute() async =>
      (await _dismissals.read()).map(
        (rows) => {for (final row in rows) row.id},
      );
}
