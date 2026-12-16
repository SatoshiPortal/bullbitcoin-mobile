/// A value the engine publishes. [now] reads the last published value
/// synchronously, with no IO, native call or mapping.
/// [stream] replays the current value at listen time, then emits changes. Each access provides a single-subscription stream; subscribing does not load the wallet.
abstract interface class Observed<T> {
  T get now;
  Stream<T> get stream;
}
