import 'package:primitives/primitives.dart';

import 'ark_failure.dart';

/// How often [waitWhileArkBusy] asks again, a second apart. Upkeep can hold the lock several times in a row: exits are checked, then a claim is quoted and sent. Shorter than a review stays valid.
const arkBusyRetries = 60;

/// Ark's writer lock is held by its own work, such as a quote still running when the user changes the selection, or a sync, longest when the server cannot be reached. A busy refusal comes before anything is done, so [action] is simply asked again.
Future<Result<T, ArkFailure>> waitWhileArkBusy<T>(
  Future<Result<T, ArkFailure>> Function() action, {
  Future<void> Function(Duration)? wait,
}) async {
  final waited = Stopwatch()..start();
  var result = await action();
  // The clock counts too: an action can take long before it finds Ark busy.
  for (
    var attempt = 0;
    attempt < arkBusyRetries && waited.elapsed.inSeconds < arkBusyRetries;
    attempt++
  ) {
    if (result case Err(failure: ArkOperationBusyFailure())) {
      await (wait ?? Future<void>.delayed)(const Duration(seconds: 1));
      result = await action();
    } else {
      break;
    }
  }
  return result;
}
