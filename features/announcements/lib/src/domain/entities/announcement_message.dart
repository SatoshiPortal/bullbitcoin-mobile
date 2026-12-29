/// An announcement written by a service rather than defined in the app: its
/// text arrives ready to show. Dismissing it is permanent.
final class AnnouncementMessage {
  /// Persistence key of the dismissal. The host derives it from the content,
  /// so a revised message shows again.
  final String id;
  final String title;
  final String description;

  const AnnouncementMessage({
    required this.id,
    required this.title,
    required this.description,
  });
}
