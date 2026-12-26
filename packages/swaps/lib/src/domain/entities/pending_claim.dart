/// A signed claim kept until its txid is recorded on the swap: it is
/// broadcast as is and never signed again.
final class PendingClaim {
  /// Broadcasts the engine makes on its own before the claim waits for the
  /// user's retry.
  static const automaticBroadcasts = 2;

  final String txHex;
  final String txid;
  final int feeSat;
  final String address;

  /// Broadcasts a node answered with a refusal.
  final int failedBroadcasts;

  const PendingClaim({
    required this.txHex,
    required this.txid,
    required this.feeSat,
    required this.address,
    this.failedBroadcasts = 0,
  });

  bool get waitsForUser => failedBroadcasts >= automaticBroadcasts;

  PendingClaim refused() => PendingClaim(
    txHex: txHex,
    txid: txid,
    feeSat: feeSat,
    address: address,
    failedBroadcasts: failedBroadcasts + 1,
  );

  @override
  bool operator ==(Object other) =>
      other is PendingClaim &&
      other.txHex == txHex &&
      other.txid == txid &&
      other.feeSat == feeSat &&
      other.address == address &&
      other.failedBroadcasts == failedBroadcasts;

  @override
  int get hashCode =>
      Object.hash(txHex, txid, feeSat, address, failedBroadcasts);
}
