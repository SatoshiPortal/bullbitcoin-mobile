import 'dart:async';

Future<void> awaitFinale(
  Future<void> done, {
  required Duration cap,
  required bool reduced,
}) {
  final result = Completer<void>();
  Timer? hold;
  late final Timer deadline;
  void finish() {
    if (result.isCompleted) return;
    deadline.cancel();
    hold?.cancel();
    result.complete();
  }

  deadline = Timer(cap, finish);
  done.then((_) {
    if (result.isCompleted) return;
    if (reduced) {
      hold = Timer(const Duration(milliseconds: 500), finish);
    } else {
      finish();
    }
  }, onError: (Object _, StackTrace _) => finish());
  return result.future;
}
