import 'package:material_ui/material_ui.dart';

/// Fixture controls belong to the viewer, outside the simulated phone.
abstract final class AtlasFixtureVariants {
  static const labels = {
    'exchange-auth': {
      'unavailable': 'Unavailable',
      'loading': 'Loading',
      'failure': 'Failure',
      'browsing': 'Sign-in WebView',
    },
    'exchange-kyc': {
      'failure': 'Failure',
      'loading': 'Loading',
      'ready': 'Verification WebView',
    },
    'exchange-default-wallets': {
      'empty': 'No saved wallets',
      'saved': 'Saved wallet',
      'loading': 'Loading',
      'failure': 'Load failure',
      'saving': 'Saving an address',
      'unverified': 'Unknown save outcome',
    },
    'exchange-dashboard': {
      'ready': 'Account overview',
      'limited': 'Limited verification',
      'announcement': 'Announcement',
      'loading': 'Loading',
      'failure': 'Load failure',
    },
    'exchange-settings': {
      'signed-in': 'Signed in',
      'website-only': 'Website-only account',
    },
  };

  static String of(BuildContext context, String entryId) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AtlasFixtureSelection>();
    return scope?.values[entryId] ?? labels[entryId]?.keys.first ?? '';
  }

  static void select(BuildContext context, String entryId, String value) {
    if (labels[entryId]?.containsKey(value) != true) return;
    context.getInheritedWidgetOfExactType<AtlasFixtureSelection>()?.onSelected(
      entryId,
      value,
    );
  }
}

final class AtlasFixtureSelection extends InheritedWidget {
  final Map<String, String> values;
  final void Function(String entryId, String value) onSelected;

  const AtlasFixtureSelection({
    required this.values,
    required this.onSelected,
    required super.child,
    super.key,
  });

  @override
  bool updateShouldNotify(AtlasFixtureSelection oldWidget) =>
      oldWidget.values != values;
}
