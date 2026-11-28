/// A wallet the user already has, by its inventory ID.
final class ExistingWallet {
  final String id;
  final String? label;

  const ExistingWallet({required this.id, this.label});
}
