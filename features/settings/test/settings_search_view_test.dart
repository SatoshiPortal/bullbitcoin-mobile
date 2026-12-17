import 'package:bull_ui/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:settings/settings.dart';
import 'package:settings/src/views/settings_search_view.dart';

const _labels = (
  title: 'Settings',
  searchHint: 'Search settings',
  searchStartTyping: 'Start typing to see results.',
  searchNoResults: 'No settings found.',
  appVersionLabel: 'App version ',
  copyVersionLabel: 'Copy app version',
  superuserTitle: 'Superuser',
  healthChecking: 'Checking',
  healthOperational: 'Operational',
  healthDegraded: 'Degraded',
);

void main() {
  testWidgets('stays empty until typing, then shows the item and its path', (
    tester,
  ) async {
    await tester.pumpWidget(
      _TestApp(
        home: SettingsSearchView(items: _items(), labels: _labels),
      ),
    );
    await tester.pump();

    expect(find.text('Start typing to see results.'), findsOneWidget);
    expect(find.text('Tor Settings'), findsNothing);
    expect(find.text('Mempool Server'), findsNothing);

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'tor',
    );
    await tester.pump();

    expect(find.text('Start typing to see results.'), findsNothing);
    expect(find.text('Tor Settings'), findsOneWidget);
    expect(find.text('Settings → App Settings → Tor Settings'), findsOneWidget);
    expect(find.text('Mempool Server'), findsNothing);
  });

  testWidgets('reports when nothing matches', (tester) async {
    await tester.pumpWidget(
      _TestApp(
        home: SettingsSearchView(items: _items(), labels: _labels),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'nothing here',
    );
    await tester.pump();

    expect(find.text('No settings found.'), findsOneWidget);
  });

  testWidgets('clearing the field returns to the empty state', (tester) async {
    await tester.pumpWidget(
      _TestApp(
        home: SettingsSearchView(items: _items(), labels: _labels),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'tor',
    );
    await tester.pump();
    expect(find.text('Tor Settings'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-search-clear')));
    await tester.pump();

    expect(find.text('Tor Settings'), findsNothing);
    expect(find.text('Start typing to see results.'), findsOneWidget);
  });

  testWidgets('the clear button only exists while there is a query', (
    tester,
  ) async {
    await tester.pumpWidget(
      _TestApp(
        home: SettingsSearchView(items: _items(), labels: _labels),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('settings-search-clear')), findsNothing);

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'tor',
    );
    await tester.pump();

    expect(find.byKey(const Key('settings-search-clear')), findsOneWidget);
  });

  testWidgets('a result opens over the search, which back returns to', (
    tester,
  ) async {
    await tester.pumpWidget(
      _TestApp(
        home: SettingsSearchView(
          labels: _labels,
          items: [
            SettingsEntry(
              id: 'tor',
              title: 'Tor Settings',
              breadcrumbs: const ['Settings', 'App Settings', 'Tor Settings'],
              icon: IconData(0),
              open: (context) => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Tor')),
                    body: const Text('Tor Settings screen'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'tor',
    );
    await tester.pump();
    await tester.tap(find.text('Tor Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Tor Settings screen'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    // The search survived the trip, query included: AOSP keeps the results
    // underneath the destination instead of dismissing them.
    expect(find.text('Tor Settings screen'), findsNothing);
    expect(find.text('Settings → App Settings → Tor Settings'), findsOneWidget);
  });

  testWidgets('uses a left-pointing breadcrumb in RTL locales', (tester) async {
    await tester.pumpWidget(
      _TestApp(
        locale: const Locale('ar'),
        home: SettingsSearchView(
          labels: _labels,
          items: [
            SettingsEntry(
              id: 'tor',
              title: 'إعدادات Tor',
              breadcrumbs: const [
                'الإعدادات',
                'إعدادات التطبيق',
                'إعدادات Tor',
              ],
              icon: IconData(0),
              open: (_) {},
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    await tester.enterText(
      find.byKey(const Key('settings-search-field')),
      'Tor',
    );
    await tester.pump();

    expect(
      find.text('الإعدادات ← إعدادات التطبيق ← إعدادات Tor'),
      findsOneWidget,
    );
  });
}

List<SettingsEntry> _items() => [
  SettingsEntry(
    id: 'tor',
    title: 'Tor Settings',
    breadcrumbs: const ['Settings', 'App Settings', 'Tor Settings'],
    icon: IconData(0),
    open: (_) {},
  ),
  SettingsEntry(
    id: 'mempool',
    title: 'Mempool Server',
    breadcrumbs: const ['Settings', 'Bitcoin Settings', 'Mempool Server'],
    icon: IconData(0),
    open: (_) {},
  ),
];

class _TestApp extends StatelessWidget {
  final Widget home;
  final Locale? locale;

  const _TestApp({required this.home, this.locale});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(extensions: testBullExtensions),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('ar')],
      locale: locale,
      home: home,
    );
  }
}
