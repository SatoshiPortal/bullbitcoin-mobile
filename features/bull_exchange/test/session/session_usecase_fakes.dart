import 'package:bull_exchange/src/session/domain/usecases/get_announcements_usecase.dart';
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart';

final class FakeGetAnnouncementsUsecase implements GetAnnouncementsUsecase {
  final Future<Result<List<Announcement>, ExchangeFailure>> Function(
    ExchangeSession session,
  )
  answer;

  FakeGetAnnouncementsUsecase(this.answer);

  @override
  Future<Result<List<Announcement>, ExchangeFailure>> execute(
    ExchangeSession session,
  ) => answer(session);
}
