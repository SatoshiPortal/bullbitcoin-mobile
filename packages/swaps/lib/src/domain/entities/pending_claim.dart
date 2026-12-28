/// A signed claim kept until its txid is recorded on the swap. It is
/// broadcast as is; one a node refuses while the lockup is still unspent is
/// dropped, and the next attempt signs a new one.
final class PendingClaim {
  final String txHex;
  final String txid;
  final int feeSat;
  final String address;

  const PendingClaim({
    required this.txHex,
    required this.txid,
    required this.feeSat,
    required this.address,
  });

  @override
  bool operator ==(Object other) =>
      other is PendingClaim &&
      other.txHex == txHex &&
      other.txid == txid &&
      other.feeSat == feeSat &&
      other.address == address;

  @override
  int get hashCode => Object.hash(txHex, txid, feeSat, address);
}
