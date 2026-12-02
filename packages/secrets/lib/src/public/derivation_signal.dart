part of 'secrets_inventory.dart';

/// Read-only invalidation signal for the BIP85 registry. An event means a
/// derivation row committed in this inventory: a reservation, a merge or a
/// user edit. It carries no path, parent, alias or grant, and a rolled-back
/// transaction publishes none. Capture again after an event.
final class _DerivationSignal {
  final _changes = StreamController<void>.broadcast();
  var _closed = false;

  _DerivationSignal();

  Stream<void> get changes => _changes.stream;

  void _committed() {
    if (_closed) return;
    _changes.add(null);
  }

  Future<void> _close() async {
    _closed = true;
    // A paused observer cannot hold the inventory database open.
    unawaited(_changes.close());
  }
}
