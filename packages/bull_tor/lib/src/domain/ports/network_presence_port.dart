/// Whether the device currently has a network, independent of Tor.
///
/// Arti reports "offline" when no relay answers; with a device network that
/// is the signature of a network blocking Tor, not of missing connectivity.
abstract interface class NetworkPresencePort {
  bool get hasNetwork;

  /// Emits the new [hasNetwork] value each time it changes.
  Stream<bool> get changes;
}
