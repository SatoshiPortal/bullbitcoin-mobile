import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<BullDockAction> _actions({List<String>? taps}) {
  return [
    BullDockAction(
      label: 'Receive',
      icon: BullIcons.arrowDownward,
      onPressed: () => taps?.add('receive'),
    ),
    BullDockAction(
      label: 'Scan',
      icon: BullIcons.qrCodeScanner,
      onPressed: () => taps?.add('scan'),
    ),
    BullDockAction(
      label: 'Send',
      icon: BullIcons.arrowUpward,
      onPressed: () => taps?.add('send'),
    ),
  ];
}

Widget _body() {
  return const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      BullWalletRow(
        title: 'Bitcoin',
        iconData: BullIcons.currencyBitcoin,
        value: '49,999,984',
      ),
      BullWalletRow(
        title: 'Instant',
        subtitle: 'Fast and cheap',
        iconData: BullIcons.callMerge,
        value: '949,262',
        showDivider: false,
      ),
      BullSectionHeader(label: 'Recent'),
      BullWalletRow(
        title: 'Received',
        subtitle: '9 min ago',
        trailing: Text('+49,825'),
        showDivider: false,
      ),
    ],
  );
}

Widget _screen({
  Widget? child,
  Widget? logo = const BullIcon(
    BullIcons.currencyBitcoin,
    key: ValueKey('logo'),
  ),
  String? networkLabel = 'REGTEST',
  List<Widget> topActions = const <Widget>[
    BullIcon(BullIcons.moreHoriz, key: ValueKey('top-action')),
  ],
  Widget? status,
  List<BullDockAction>? actions,
  int? featuredIndex = 1,
  double textScale = 1,
}) {
  return wrapWithTheme(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: BullHomeScreen(
          amount: '50,949,246',
          unit: 'SATS',
          fiat: r'$30,759.07',
          status: status,
          networkLabel: networkLabel,
          logo: logo,
          topActions: topActions,
          featuredDockIndex: featuredIndex,
          dockActions: actions ?? _actions(),
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    ),
  );
}

void _setPhoneSize(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets('renders the amount, fiat, network, slots and body', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(
      _screen(
        child: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('Body content'),
        ),
      ),
    );

    expect(find.text('50,949,246'), findsOneWidget);
    expect(find.text('SATS'), findsOneWidget);
    expect(find.text(r'$30,759.07'), findsOneWidget);
    expect(find.text('REGTEST'), findsOneWidget);
    expect(find.byKey(const ValueKey('logo')), findsOneWidget);
    expect(find.byKey(const ValueKey('top-action')), findsOneWidget);
    expect(find.text('Body content'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the dock fires each action callback', (tester) async {
    _setPhoneSize(tester);
    final taps = <String>[];
    await tester.pumpWidget(_screen(actions: _actions(taps: taps)));
    await tester.pumpAndSettle();

    await tester.tap(find.text('RECEIVE'));
    await tester.tap(find.text('SCAN'));
    await tester.tap(find.text('SEND'));

    expect(taps, ['receive', 'scan', 'send']);
  });

  testWidgets('the body scrolls to its last row', (tester) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(
      _screen(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var index = 0; index < 30; index++)
              SizedBox(height: 40, child: Text('Row $index')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Row 29').hitTestable(), findsNothing);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1500),
    );
    await tester.pumpAndSettle();

    expect(find.text('Row 29').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lays out realistic content at 390x844 without exceptions', (
    tester,
  ) async {
    _setPhoneSize(tester);
    await tester.pumpWidget(
      _screen(
        child: _body(),
        status: const BullStatusLine(
          message: 'Reconnecting',
          detail: 'last update 9:32',
          tone: BullStatusTone.warning,
          surface: BullSurfaceTone.ink,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bitcoin'), findsOneWidget);
    expect(find.text('Instant'), findsOneWidget);
    expect(find.text('RECENT'), findsOneWidget);
    expect(find.textContaining('Reconnecting'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('grows the header instead of overflowing at 3x text scale', (
    tester,
  ) async {
    _setPhoneSize(tester);
    const rowCount = 30;
    await tester.pumpWidget(
      _screen(
        textScale: 3,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _body(),
            for (var index = 0; index < rowCount; index++)
              SizedBox(height: 40, child: Text('Row $index')),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byType(BullPatternHeader)).height,
      greaterThan(BullHomeScreen.topLineHeight),
    );
    expect(find.text('Row 29').hitTestable(), findsNothing);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -4000),
    );
    await tester.pumpAndSettle();

    expect(find.text('Row 29').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
