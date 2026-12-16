import 'package:url_launcher/url_launcher.dart';

/// Opens the explorer URL supplied by the identifier sheet's caller.
///
/// The caller chooses the network, resolves the URL and handles failure.
abstract final class BullIdentifierExplorer {
  static Future<bool> open(Uri url) =>
      launchUrl(url, mode: LaunchMode.externalApplication);
}
