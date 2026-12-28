/// Which chains' unconfirmed Boltz lockups the user accepts to claim. A
/// claim reveals the preimage, and an unconfirmed lockup can still be
/// replaced afterwards, so each chain is the user's own choice.
final class ZeroConfPolicy {
  /// The choice used when the stored one cannot be read: nothing unconfirmed
  /// is claimed.
  static const none = ZeroConfPolicy(bitcoin: false, liquid: false);

  final bool bitcoin;
  final bool liquid;

  const ZeroConfPolicy({this.bitcoin = false, this.liquid = true});

  bool accepts({required bool isLiquid}) => isLiquid ? liquid : bitcoin;

  ZeroConfPolicy copyWith({bool? bitcoin, bool? liquid}) => ZeroConfPolicy(
    bitcoin: bitcoin ?? this.bitcoin,
    liquid: liquid ?? this.liquid,
  );

  @override
  bool operator ==(Object other) =>
      other is ZeroConfPolicy &&
      other.bitcoin == bitcoin &&
      other.liquid == liquid;

  @override
  int get hashCode => Object.hash(bitcoin, liquid);
}
