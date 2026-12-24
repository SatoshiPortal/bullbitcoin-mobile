import 'dart:io';

import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:logs_pages/logs_pages.dart'
    show LogLine, LogSettingsPage, LogsFilterButton, LogsList, LogsLoadProgress;
import 'package:network_pages/network_pages.dart'
    show
        ElectrumServerListContent,
        MempoolServerListContent,
        NetworkAddServerButton,
        NetworkServerBody,
        NetworkServerBottomBar,
        NetworkServerStatus,
        NetworkServerTile,
        NetworkSettingsPage,
        ServiceIndicator,
        ServiceStatusBody,
        ServiceStatusRow,
        TorProxySheet,
        TorSettingsContent,
        TorSettingsPage;
import 'package:settings_pages/settings_pages.dart'
    show
        BackgroundPermissionsSection,
        PayjoinAdvancedPage,
        PayjoinDisclaimerContent,
        PayjoinSettingsPage,
        PayjoinThreshold,
        PermissionsPage,
        SettingsSearchPage;
import 'package:shortcuts_pages/shortcuts_pages.dart'
    show ShortcutsSettingsPage;
import 'package:bull_ui/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Builder,
        Icons,
        MaterialApp,
        MaterialLocalizations,
        Size,
        TextField,
        TextScaler,
        ThemeData;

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
  setUpAll(() async {
    final font = [
      File('assets/fonts/GolosText.ttf'),
      File('../../assets/fonts/GolosText.ttf'),
    ].firstWhere((file) => file.existsSync());
    await (FontLoader(
      'Golos Text',
    )..addFont(font.readAsBytes().then(ByteData.sublistView))).load();
  });

  _settingsTest('settings lists retain row semantics and delegate Back', (
    tester,
  ) async {
    var backed = false;
    var opened = false;
    await _pump(
      tester,
      SettingsListPage(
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
      SettingsSearchPage(
        title: 'Settings',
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
      PermissionsPage(
        title: 'Permissions',
        consents: const [],
        backgroundTasks: BackgroundPermissionsSection(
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
    expect((notification, background, opened), (true, false, true));
    await _checkTargets(tester);
  });

  _settingsTest('Payjoin names switches and dispatches the advanced link', (
    tester,
  ) async {
    var advanced = false;
    bool? next;
    await _pump(
      tester,
      PayjoinSettingsPage(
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
    expect(
      tester.getSemantics(find.byType(BullSwitch)),
      isSemantics(
        label: 'Send',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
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
      value: '10',
      suffix: 'sats',
      error: error,
      onChanged: (_) {},
    );
    await _pump(
      tester,
      PayjoinAdvancedPage(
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
    // Field Manual chrome: the shared top bar, and each threshold as one row
    // with its field beside the title.
    expect(find.byType(BullTopBar), findsOneWidget);
    final field = tester.getRect(find.byType(TextField).first);
    final caption = tester.getRect(find.text('Minimum amount description'));
    expect(field.left, greaterThan(caption.right));
    expect(field.center.dy, inInclusiveRange(caption.top - 40, caption.bottom));
  });

  _settingsTest('Payjoin disclaimer heads the sheet with Cancel and OK', (
    tester,
  ) async {
    var accepted = false;
    var cancelled = false;
    await _pump(
      tester,
      PayjoinDisclaimerContent(
        title: 'Payjoin disclaimer',
        privacyGainExplanation: 'Gain',
        directoryLeakExplanation: 'Leak',
        cancelLabel: 'Cancel',
        okLabel: 'OK',
        onCancel: () => cancelled = true,
        onAccept: () => accepted = true,
      ),
    );
    expect(
      tester.getSemantics(find.text('Payjoin disclaimer')),
      isSemantics(label: 'Payjoin disclaimer', isHeader: true),
    );
    final buttons = find.byType(BullButton);
    expect(buttons, findsNWidgets(2));
    expect(tester.getSize(buttons.first).height, BullSizes.button);
    await tester.tap(find.text('CANCEL'));
    expect(cancelled, isTrue);
    expect(accepted, isFalse);
    await tester.tap(find.text('OK'));
    expect(accepted, isTrue);
  });

  _settingsTest(
    'network settings refresh via pull-to-refresh and render service state',
    (tester) async {
      var refreshed = false;
      await _pump(
        tester,
        NetworkSettingsPage(
          title: 'Service Status',
          body: ServiceStatusBody(
            onRefresh: () async => refreshed = true,
            items: const [
              (
                label: 'Bitcoin',
                status: 'Offline',
                indicator: ServiceIndicator.offline,
              ),
            ],
          ),
        ),
      );
      expect(find.bySemanticsLabel(RegExp('Offline')), findsOneWidget);
      await _checkTargets(tester);
      await tester.drag(find.byType(ServiceStatusBody), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(refreshed, isTrue);
    },
  );

  _settingsTest('Tor opens proxy configuration from a named row', (
    tester,
  ) async {
    var opened = false;
    await _pump(
      tester,
      TorSettingsPage(
        title: 'Tor Settings',
        onBack: () {},
        panel: TorSettingsContent(
          connectionTitle: 'Connection',
          status: const Text('Ready'),
          settingsTitle: 'Settings',
          proxy: (
            title: 'External proxy (Orbot)',
            subtitle: null,
            onTap: () => opened = true,
          ),
          routingNote: 'Built-in routing',
        ),
      ),
    );
    expect(find.bySemanticsLabel('Ready'), findsOneWidget);
    expect(find.bySemanticsLabel('External proxy (Orbot)'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('External proxy (Orbot)'));
    expect(opened, isTrue);
  });

  _settingsTest('logs exposes the toolbar and delegates wrapping', (
    tester,
  ) async {
    var wraps = 0;
    await _pump(
      tester,
      LogSettingsPage(
        title: 'Logs',
        progress: const SizedBox(height: 3),
        deleteLabel: 'Delete',
        shareLabel: 'Share',
        filter: LogsFilterButton(
          label: 'Filter logs',
          active: false,
          onPressed: () {},
        ),
        viewer: LogsList(
          count: 'Showing 1 of 1 logs',
          expandAll: false,
          wrapLabel: 'Wrap all',
          collapseLabel: 'Collapse all',
          onToggleWrap: () => wraps++,
          lineCount: 0,
          lineAt: (_) => throw StateError('No log lines'),
          emptyMessage: 'No logs',
          onRefresh: () async {},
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

  _settingsTest('shortcuts disables reset while the feature is saving', (
    tester,
  ) async {
    var reset = false;
    var closed = false;
    Future<void> pump({required bool saving}) async => _pump(
      tester,
      ShortcutsSettingsPage(
        title: 'Shortcuts',
        loadingLabel: 'Loading',
        savingLabel: 'Saving…',
        resetLabel: 'Restore defaults',
        closeLabel: 'Close',
        saving: saving,
        editor: const Text('On Home'),
        onClose: () => closed = true,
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
    expect(find.byType(BullSheetContent), findsOneWidget);
    expect(find.byType(BullTopBar), findsNothing);
    await pump(saving: false);
    await _checkTargets(tester);
    await tester.tap(button);
    expect(reset, isTrue);
    await tester.tap(find.byTooltip('Close'));
    expect(closed, isTrue);
  });

  _settingsTest('shortcuts opens as a modal bottom sheet via show', (
    tester,
  ) async {
    await _pump(
      tester,
      BullScaffold(
        body: Builder(
          builder: (context) => BullButton.primary(
            label: 'Open',
            onPressed: () => ShortcutsSettingsPage.show<void>(
              context: context,
              child: ShortcutsSettingsPage(
                title: 'Shortcuts',
                loadingLabel: 'Loading',
                savingLabel: 'Saving…',
                resetLabel: 'Restore defaults',
                closeLabel: 'Close',
                saving: false,
                editor: const Text('On Home'),
                onClose: () => Navigator.pop(context),
                onReset: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(BullBottomSheet), findsOneWidget);
    expect(find.byType(BullSheetContent), findsOneWidget);
    expect(find.text('On Home'), findsOneWidget);
    await _checkTargets(tester);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(BullBottomSheet), findsNothing);
  });

  for (final themeType in AppThemeType.values) {
    _settingsTest(
      'service status, server body, tor proxy sheet and logs lines render in $themeType',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        Future<void> pumpThemed(Widget view) => tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: bullUiLocalizationsDelegates,
            theme: AppTheme.themeData(themeType),
            home: view,
          ),
        );

        await pumpThemed(
          NetworkSettingsPage(
            title: 'Service Status',
            body: ServiceStatusBody(
              onRefresh: () async {},
              items: const [
                (
                  label: 'Bitcoin Electrum',
                  status: 'Online',
                  indicator: ServiceIndicator.online,
                ),
                (
                  label: 'Tor',
                  status: 'Offline',
                  indicator: ServiceIndicator.offline,
                ),
              ],
              lastChecked: 'Last checked: 09:43',
              outdatedMessage: 'Results may be outdated',
            ),
          ),
        );
        expect(find.text('Bitcoin Electrum'), findsOneWidget);
        expect(find.text('Last checked: 09:43'), findsOneWidget);
        expect(find.text('Results may be outdated'), findsOneWidget);

        var added = false;
        var advanced = false;
        await pumpThemed(
          NetworkSettingsPage(
            title: 'Electrum Server',
            busy: false,
            bottom: NetworkServerBottomBar(
              button: NetworkAddServerButton(
                label: 'Add Custom Server',
                semanticLabel: 'Add Custom Server',
                onPressed: () => added = true,
              ),
            ),
            body: NetworkServerBody(
              onRefresh: () async {},
              chains: const {'Bitcoin', 'Liquid'},
              selectedChain: 'Bitcoin',
              onChainSelected: (_) {},
              advancedLabel: 'Advanced Options',
              onAdvanced: () => advanced = true,
              children: [
                ElectrumServerListContent(
                  inUseTitle: 'In use',
                  intro: 'Your wallet syncs through these servers.',
                  defaultsTitle: 'Default Servers',
                  customTitle: 'Custom Servers',
                  defaultsNotice: 'Custom servers override defaults',
                  reorderLabel: 'Drag to reorder',
                  onReorder: (_, _) {},
                  custom: const [],
                  defaults: const [
                    NetworkServerTile(
                      server: (
                        title: 'ssl://electrum.example:50002',
                        status: NetworkServerStatus.online,
                        statusLabel: 'Online',
                        encrypted: true,
                        badgeLabel: 'Encrypted',
                        originLabel: 'Default',
                        showDragHandle: false,
                        disabled: false,
                        disabledLabel: 'Not used',
                        onDelete: null,
                        deleteTooltip: null,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
        expect(find.text('IN USE'), findsOneWidget);
        expect(find.text('Default Servers'), findsNothing);
        expect(
          find.text('Your wallet syncs through these servers.'),
          findsOneWidget,
        );
        await tester.tap(find.bySemanticsLabel('Add Custom Server'));
        await tester.tap(find.text('Advanced Options'));
        expect((added, advanced), (true, true));

        await pumpThemed(
          BullScaffold(
            body: TorProxySheet(
              title: 'External proxy (Orbot)',
              embeddedLabel: 'Embedded Tor',
              externalLabel: 'Orbot',
              portTitle: 'SOCKS5 port',
              portSubtitle: '9050',
              onEditPort: () {},
              helpTitle: 'Help',
              learnAboutOrbotLabel: 'Learn about Orbot',
              onLearnAboutOrbot: () {},
              orbotVpnNote: 'Orbot VPN mode is not required.',
              saveLabel: 'Save',
              initialExternal: false,
              onSave: (_) {},
            ),
          ),
        );
        expect(find.text('Embedded Tor'), findsOneWidget);
        expect(find.text('Orbot'), findsOneWidget);
        expect(find.text('Learn about Orbot'), findsOneWidget);
        expect(find.text('Orbot VPN mode is not required.'), findsOneWidget);

        await pumpThemed(
          LogSettingsPage(
            title: 'Logs',
            progress: const LogsLoadProgress(loading: false),
            deleteLabel: 'Delete',
            shareLabel: 'Share',
            filter: LogsFilterButton(
              label: 'Filter logs',
              active: false,
              onPressed: () {},
            ),
            viewer: LogsList(
              count: 'Showing 1 of 1 logs',
              expandAll: false,
              wrapLabel: 'Wrap all',
              collapseLabel: 'Collapse all',
              onToggleWrap: () {},
              onRefresh: () async {},
              emptyMessage: 'No logs',
              lineCount: 1,
              lineAt: (_) => (
                key: const ValueKey('09:42:14'),
                text: '09:42:14 [FINE] Sync completed',
                query: '',
                severityColor: const Color(0xFF00AA00),
                expandHint: 'Expand',
                collapseHint: 'Collapse',
                onCopy: () {},
              ),
            ),
            onDelete: () {},
            onShare: () {},
          ),
        );
        expect(find.text('Showing 1 of 1 logs'), findsOneWidget);
        expect(find.byType(LogLine), findsOneWidget);
        expect(find.byType(BullRefreshIndicator), findsOneWidget);
      },
    );
  }

  _settingsTest(
    'service status rows retain their order and fit at 2× text scale',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: bullUiLocalizationsDelegates,
          theme: AppTheme.themeData(AppThemeType.light),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2.0)),
              child: NetworkSettingsPage(
                title: 'Service Status',
                body: ServiceStatusBody(
                  onRefresh: () async {},
                  items: const [
                    (
                      label: 'Bitcoin Electrum',
                      status: 'Online',
                      indicator: ServiceIndicator.online,
                    ),
                    (
                      label: 'Tor',
                      status: 'Offline',
                      indicator: ServiceIndicator.offline,
                    ),
                  ],
                  lastChecked: 'Last checked: 09:43',
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final rows = find.byType(ServiceStatusRow);
      expect(
        tester.widgetList<ServiceStatusRow>(rows).map((row) => row.label),
        ['Bitcoin Electrum', 'Tor'],
      );
      expect(
        tester.getTopLeft(rows.first).dy,
        lessThan(tester.getTopLeft(rows.last).dy),
      );
      expect(find.text('Last checked: 09:43'), findsOneWidget);
    },
  );

  _settingsTest('server headings and unavailable add action are announced', (
    tester,
  ) async {
    await _pump(
      tester,
      const NetworkSettingsPage(
        title: 'Mempool Server',
        body: MempoolServerListContent(
          inUseTitle: 'In use',
          intro: 'Used for fee estimates.',
          defaultTitle: 'Default Server',
          defaultServer: null,
          customTitle: 'Custom Server',
          customServer: null,
        ),
        bottom: NetworkServerBottomBar(
          button: NetworkAddServerButton(
            label: 'Add Custom Server',
            semanticLabel: 'Add Custom Server',
            enabled: false,
            onPressed: null,
          ),
        ),
      ),
    );
    expect(
      tester.getSemantics(find.text('IN USE')),
      matchesSemantics(label: 'In use', isHeader: true),
    );
    expect(
      tester.getSemantics(find.bySemanticsLabel('Add Custom Server')),
      matchesSemantics(
        label: 'Add Custom Server',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
      ),
    );
  });

  _settingsTest(
    'settings segmented row aligns inline at 100% and stacks at 200%',
    (tester) async {
      String selected = 'sats';
      Widget buildRow({required double textScale}) => MaterialApp(
        localizationsDelegates: bullUiLocalizationsDelegates,
        theme: AppTheme.themeData(AppThemeType.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: SettingsListPage(
          title: 'App',
          rows: [
            SettingsListSection(
              title: 'General',
              rows: [
                SettingsSegmentedRow<String>(
                  icon: Icons.currency_bitcoin,
                  title: 'Bitcoin unit',
                  value: selected,
                  options: const [
                    (value: 'BTC', label: 'BTC'),
                    (value: 'sats', label: 'sats'),
                  ],
                  onChanged: (value) => selected = value,
                ),
              ],
            ),
          ],
        ),
      );

      tester.view.physicalSize = const Size(402, 874);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildRow(textScale: 1.0));
      await tester.pumpAndSettle();
      expect(tester.getSize(find.byType(BullSegmented)), const Size(120, 48));
      expect(find.bySemanticsLabel('Bitcoin unit, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('Bitcoin unit, sats'), findsOneWidget);
      expect(find.bySemanticsLabel('BTC'), findsNothing);
      await _checkTargets(tester);

      await tester.tap(find.text('BTC'));
      await tester.pumpAndSettle();
      expect(selected, 'BTC');
      // Controlled selection remains on the bound value until the parent rebuilds.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Bitcoin unit, sats')),
        isSemantics(hasSelectedState: true, isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Bitcoin unit, BTC')),
        isSemantics(hasSelectedState: true, isSelected: false),
      );

      await tester.pumpWidget(buildRow(textScale: 1.0));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.bySemanticsLabel('Bitcoin unit, BTC')),
        isSemantics(hasSelectedState: true, isSelected: true),
      );
      expect(
        tester.getSemantics(find.bySemanticsLabel('Bitcoin unit, sats')),
        isSemantics(hasSelectedState: true, isSelected: false),
      );

      await tester.pumpWidget(buildRow(textScale: 2.0));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(BullSegmented)).width,
        greaterThan(300),
      );
      expect(find.bySemanticsLabel('Bitcoin unit, BTC'), findsOneWidget);
      expect(find.bySemanticsLabel('Bitcoin unit, sats'), findsOneWidget);
      expect(find.bySemanticsLabel('BTC'), findsNothing);
      await _checkTargets(tester);
    },
  );

  _settingsTest(
    'showSettingsPickerSheet presents options and returns selection',
    (tester) async {
      String? picked;
      await _pump(
        tester,
        BullScaffold(
          body: Builder(
            builder: (context) => Center(
              child: BullButton.primary(
                label: 'Pick currency',
                onPressed: () async {
                  picked = await showSettingsPickerSheet<String>(
                    context: context,
                    title: 'Default fiat currency',
                    selected: 'CAD',
                    options: const [
                      (value: 'CAD', label: 'CAD'),
                      (value: 'EUR', label: 'EUR'),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Pick currency'));
      await tester.pumpAndSettle();
      expect(
        find.byType(BullPickerSheet<PickerChoice<String>>),
        findsOneWidget,
      );
      await _checkTargets(tester);
      await tester.tap(find.text('EUR'));
      await tester.pumpAndSettle();
      expect(picked, 'EUR');
    },
  );

  _settingsTest(
    'settings list row wires status through BullListRow.value flush right',
    (tester) async {
      await _pump(
        tester,
        SettingsListPage(
          title: 'App',
          rows: [
            SettingsListGroup(
              rows: [
                SettingsListRow(
                  icon: BullIcons.language,
                  title: 'Language',
                  status: 'English',
                  onTap: () {},
                ),
                SettingsListRow(
                  icon: BullIcons.payments,
                  title: 'Currency',
                  status: 'USD',
                  onTap: () {},
                ),
              ],
            ),
          ],
        ),
      );

      final rows = tester.widgetList<BullListRow>(find.byType(BullListRow));
      expect(rows.map((r) => r.value), orderedEquals(['English', 'USD']));
      expect(rows.every((r) => r.trailing == null), isTrue);
      expect(
        tester.getTopRight(find.text('English')).dx,
        tester.getTopRight(find.text('USD')).dx,
      );
      expect(
        tester.getTopLeft(find.text('English')).dx,
        greaterThan(tester.getTopRight(find.text('Language')).dx),
      );
      await _checkTargets(tester);
    },
  );
}
