import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, MaterialApp, MaterialLocalizations, Size, Switch, ThemeData;

void _settingsTest(String description, WidgetTesterCallback body) {
  testWidgets(description, (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await body(tester);
    } finally {
      semantics.dispose();
    }
  });
}

Future<void> _pump(WidgetTester tester, Widget view) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: bullUiLocalizationsDelegates,
      theme: ThemeData(
        extensions: testBullExtensions,
        textTheme: testBullTypography.toTextTheme(),
      ),
      home: view,
    ),
  );
}

Future<void> _checkTargets(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
}

void main() {
  _settingsTest('settings lists retain row semantics and delegate Back', (
    tester,
  ) async {
    var backed = false;
    var opened = false;
    await _pump(
      tester,
      SettingsListView(
        title: 'App Settings',
        onBack: () => backed = true,
        rows: [
          BullSettingsEntryItem(
            title: 'Permissions',
            icon: Icons.verified_user_outlined,
            onTap: () => opened = true,
          ),
        ],
      ),
    );
    final row = find.bySemanticsLabel('Permissions');
    expect(
      tester.getSemantics(row),
      isSemantics(label: 'Permissions', isButton: true, hasTapAction: true),
    );
    await _checkTargets(tester);
    await tester.tap(row);
    await tester.tap(find.byTooltip('Back'));
    expect(opened && backed, isTrue);
  });

  _settingsTest('search renders resolved results and clears or opens them', (
    tester,
  ) async {
    var opened = false;
    await _pump(
      tester,
      SettingsSearchPageView(
        hint: 'Search settings',
        startTyping: 'Start typing',
        noResults: 'No settings found',
        search: (query) => [
          if (query == 'logs')
            (
              id: 'logs',
              icon: Icons.article,
              title: 'Logs',
              breadcrumbs: ['Settings', 'Logs'],
              onOpen: () => opened = true,
              isSuperuser: false,
            ),
        ],
      ),
    );
    final field = find.byKey(const Key('settings-search-field'));
    expect(find.text('Start typing'), findsOneWidget);
    await tester.enterText(field, 'xyz');
    await tester.pump();
    expect(find.text('No settings found'), findsOneWidget);
    final clear = MaterialLocalizations.of(tester.element(field))
        .clearButtonTooltip;
    await tester.tap(find.byTooltip(clear));
    await tester.pump();
    expect(find.text('Start typing'), findsOneWidget);
    await tester.enterText(field, 'logs');
    await tester.pump();
    await tester.tap(find.text('Logs'));
    expect(opened, isTrue);
  });

  _settingsTest('permissions expose background and notification controls', (
    tester,
  ) async {
    bool? background;
    bool? notification;
    var opened = false;
    await _pump(
      tester,
      PermissionsView(
        title: 'Permissions',
        consents: const [],
        backgroundTasks: BackgroundPermissionsView(
          backgroundTitle: 'Background Tasks',
          notificationsTitle: 'Notifications',
          enabled: true,
          allowed: false,
          blockedMessage: 'Notifications are blocked in system settings.',
          openSettingsLabel: 'Open system settings',
          onBackgroundChanged: (value) => background = value,
          onNotificationsChanged: (value) => notification = value,
          onOpenSettings: () => opened = true,
        ),
      ),
    );
    final bg = find.bySemanticsLabel('Background Tasks');
    final alerts = find.bySemanticsLabel('Notifications');
    expect(bg, findsOneWidget);
    expect(alerts, findsOneWidget);
    final switches = find.byType(BullSwitch);
    expect(switches, findsNWidgets(2));
    await tester.tap(switches.first);
    await tester.tap(switches.last);
    await tester.tap(find.bySemanticsLabel('Open system settings'));
    expect((background, notification, opened), (false, true, true));
    await _checkTargets(tester);
  });

  _settingsTest('Payjoin names switches and dispatches the advanced link', (
    tester,
  ) async {
    var advanced = false;
    bool? next;
    await _pump(
      tester,
      PayjoinSettingsView(
        title: 'Payjoin',
        usersTitle: 'With other users',
        exchangeTitle: 'With the exchange',
        users: [
          (label: 'Send', enabled: true, onChanged: (value) => next = value),
        ],
        exchange: const [],
        disclaimerLabel: 'Payjoin disclaimer',
        onDisclaimer: () {},
        advancedLabel: 'Advanced Payjoin Settings',
        onAdvanced: () => advanced = true,
      ),
    );
    expect(find.bySemanticsLabel('Send'), findsOneWidget);
    await tester.tap(find.byType(BullSwitch));
    await tester.tap(find.text('Advanced Payjoin Settings'));
    expect((next, advanced), (false, true));
  });

  _settingsTest('advanced Payjoin keeps both named fields and caller errors', (
    tester,
  ) async {
    PayjoinThreshold threshold(String name, String? error) => (
      title: name,
      description: '$name description',
      error: error,
      field: BullInputText(value: '10', semanticLabel: name, onChanged: (_) {}),
    );
    await _pump(
      tester,
      PayjoinAdvancedView(
        title: 'Advanced Payjoin Settings',
        doneLabel: 'Done',
        minimum: threshold('Minimum amount', null),
        expiry: threshold('Session expiry', 'Must be between 1 and 60 minutes'),
        serversTitle: 'Servers',
        servers: const ['https://relay.example'],
      ),
    );
    expect(find.bySemanticsLabel('Minimum amount'), findsOneWidget);
    expect(find.bySemanticsLabel('Session expiry'), findsOneWidget);
    expect(find.text('Must be between 1 and 60 minutes'), findsOneWidget);
    expect(find.text('https://relay.example'), findsOneWidget);
  });

  _settingsTest('network settings announce refresh and render service state', (
    tester,
  ) async {
    var refreshed = false;
    await _pump(
      tester,
      NetworkSettingsView(
        title: 'Service Status',
        refreshLabel: 'Refresh service status',
        onRefresh: () => refreshed = true,
        body: const ServiceStatusRow(
          label: 'Bitcoin Electrum',
          status: 'Offline',
          indicator: ServiceIndicator.offline,
        ),
      ),
    );
    final refresh = find.byTooltip('Refresh service status');
    expect(
      tester.getSemantics(refresh),
      isSemantics(
        tooltip: 'Refresh service status',
        isButton: true,
        hasTapAction: true,
      ),
    );
    expect(find.bySemanticsLabel('Offline'), findsOneWidget);
    await _checkTargets(tester);
    await tester.tap(refresh);
    expect(refreshed, isTrue);
  });

  _settingsTest('Tor shows a named switch and the selected connection branch', (
    tester,
  ) async {
    bool? next;
    await _pump(
      tester,
      TorSettingsView(
        title: 'Tor Settings',
        panel: TorProxyView(
          proxyTitle: 'Local SOCKS5 proxy (advanced)',
          proxyDescription: 'Use a local proxy',
          learnLabel: 'Learn about Orbot',
          portTitle: 'Tor Proxy Port',
          port: 'Port: 9050',
          useProxy: false,
          onProxyChanged: (value) => next = value,
          onLearn: () {},
          onPort: () {},
          embeddedTitle: 'Embedded Tor',
          embeddedDescription: 'Built-in routing',
          embeddedTransport: const Text('Connection method'),
          embeddedStatus: const Text('Ready'),
        ),
      ),
    );
    expect(find.bySemanticsLabel('Ready'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Local SOCKS5 proxy (advanced)'),
      findsWidgets,
    );
    await tester.tap(find.byType(Switch));
    expect(next, isTrue);
  });

  _settingsTest('logs exposes the toolbar and delegates wrapping', (
    tester,
  ) async {
    var wraps = 0;
    await _pump(
      tester,
      LogSettingsView(
        title: 'Logs',
        progress: const SizedBox(height: 3),
        deleteLabel: 'Delete',
        shareLabel: 'Share',
        filter: LogsFilterButton(
          label: 'Filter logs',
          active: false,
          onPressed: () {},
        ),
        viewer: LogsListView(
          count: 'Showing 1 of 1 logs',
          expandAll: false,
          wrapLabel: 'Wrap all',
          collapseLabel: 'Collapse all',
          onToggleWrap: () => wraps++,
          list: const Text('FINE · logs/demo.tsv'),
        ),
        onDelete: () {},
        onShare: () {},
      ),
    );
    for (final label in ['Delete', 'Filter logs', 'Share']) {
      expect(find.byTooltip(label), findsOneWidget);
    }
    final wrap = find.bySemanticsLabel('Wrap all');
    expect(wrap, findsOneWidget);
    await tester.tap(wrap);
    expect(wraps, 1);
  });

  _settingsTest('quick actions disables reset while the feature is saving', (
    tester,
  ) async {
    var reset = false;
    Future<void> pump({required bool saving}) async => _pump(
      tester,
      QuickActionsSettingsView(
        title: 'Quick actions',
        loadingLabel: 'Loading',
        savingLabel: 'Saving…',
        resetLabel: 'Restore defaults',
        saving: saving,
        editor: const Text('On Home'),
        onBack: () {},
        onReset: () => reset = true,
      ),
    );
    await pump(saving: true);
    final button = find.bySemanticsLabel('Restore defaults');
    expect(
      tester.getSemantics(button),
      matchesSemantics(
        label: 'Restore defaults',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
    expect(find.bySemanticsLabel('Saving…'), findsOneWidget);
    await pump(saving: false);
    await _checkTargets(tester);
    await tester.tap(button);
    expect(reset, isTrue);
  });
}
