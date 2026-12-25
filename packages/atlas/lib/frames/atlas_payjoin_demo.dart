import 'package:settings_pages/settings_pages.dart'
    show PayjoinDisclaimerContent, SettingsLocalizations;
import 'package:material_ui/material_ui.dart';

/// Demo policy only: keep receiving and its consent separate, just as the app
/// remembers consent after receiving is turned off.
final class AtlasPayjoinDemo extends ChangeNotifier {
  bool _receiveEnabled = false;
  bool _receiveConsented = false;
  bool _askingConsent = false;

  bool get receiveEnabled => _receiveEnabled;

  Future<void> setReceiveEnabled(BuildContext context, bool value) async {
    if (value == _receiveEnabled || _askingConsent) return;
    if (value && !_receiveConsented) {
      _askingConsent = true;
      try {
        if (await showDisclaimer(context) != true || !context.mounted) return;
        _receiveConsented = true;
      } finally {
        _askingConsent = false;
      }
    }
    _receiveEnabled = value;
    notifyListeners();
  }

  static Future<bool?> showDisclaimer(BuildContext context) {
    final copy = SettingsLocalizations.of(context);
    return PayjoinDisclaimerContent.show(
      context: context,
      title: copy.settingsPayjoinDisclaimerTitle,
      privacyGainExplanation: copy.settingsPayjoinPrivacyGainExplanation,
      directoryLeakExplanation: copy.settingsPayjoinV1DirectoryLeakExplanation,
      okLabel: copy.okButton,
      onAccept: (context) => Navigator.of(context).pop(true),
    );
  }
}

final class AtlasPayjoinScope extends InheritedNotifier<AtlasPayjoinDemo> {
  const AtlasPayjoinScope({
    required AtlasPayjoinDemo demo,
    required super.child,
    super.key,
  }) : super(notifier: demo);

  static AtlasPayjoinDemo? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AtlasPayjoinScope>()?.notifier;

  static AtlasPayjoinDemo of(BuildContext context) =>
      maybeOf(context) ?? (throw StateError('Missing AtlasPayjoinScope'));
}
