import 'entities/tor_transport.dart';
import 'tor_connect_budget.dart';

/// A previous successful transport, possibly from before we recorded its age.
final class TorTransportMemory {
  final TorTransport transport;
  final DateTime? recordedAt;

  const TorTransportMemory(this.transport, this.recordedAt);

  static TorTransportMemory? restore(
    TorTransport? transport,
    DateTime? recordedAt,
  ) => transport == null ? null : TorTransportMemory(transport, recordedAt);

  bool isExpiredAt(DateTime now) {
    final at = recordedAt;
    return at == null || now.difference(at) >= torTransportMemoryLifetime;
  }
}
