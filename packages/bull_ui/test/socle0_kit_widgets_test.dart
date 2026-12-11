import 'package:bull_ui/bull_ui.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('BullSectionHeader', () {
    testWidgets(
      'renders visually uppercase while preserving original semantic header label and 48 dp action',
      (tester) async {
        final handle = tester.ensureSemantics();
        var actionTaps = 0;
        await tester.pumpWidget(
          wrapWithTheme(
            BullSectionHeader(
              title: 'Help improve Bull',
              actionLabel: 'Why we ask',
              onAction: () => actionTaps++,
            ),
          ),
        );
        expect(find.text('HELP IMPROVE BULL'), findsOneWidget);
        expect(find.bySemanticsLabel('Help improve Bull'), findsOneWidget);
        await tester.tap(find.text('Why we ask'));
        expect(actionTaps, 1);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        handle.dispose();
      },
    );
  });

  group('BullListGroup & BullListRow', () {
    testWidgets('places dividers only between rows, never above or below', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrapWithTheme(
          BullListGroup(
            children: [
              BullListRow(title: 'First', onTap: () {}),
              BullListRow(title: 'Second', onTap: () {}),
              BullListRow(title: 'Third', onTap: () {}),
            ],
          ),
        ),
      );
      expect(find.byType(Divider), findsNWidgets(2));
    });

    testWidgets(
      'keeps independent trailing switch semantics separate from row tap',
      (tester) async {
        final handle = tester.ensureSemantics();
        var switchVal = false;
        var rowTaps = 0;
        await tester.pumpWidget(
          wrapWithTheme(
            StatefulBuilder(
              builder: (context, setState) => BullListRow(
                icon: Icons.notifications_none,
                title: 'Notifications',
                subtitle: 'Know when a payment arrives',
                onTap: () => rowTaps++,
                trailing: BullSwitch(
                  value: switchVal,
                  onChanged: (v) => setState(() => switchVal = v),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.byType(BullSwitch));
        await tester.pump();
        expect(switchVal, isTrue);
        expect(rowTaps, 0);
        await tester.tap(find.text('Notifications'));
        expect(rowTaps, 1);
        handle.dispose();
      },
    );

    testWidgets(
      'grows cleanly under 200% text scale and RTL without overflow',
      (tester) async {
        await tester.pumpWidget(
          wrapWithTheme(
            MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: SingleChildScrollView(
                  child: SizedBox(
                    width: 320,
                    child: BullListGroup(
                      children: [
                        BullListRow(
                          icon: Icons.vpn_lock,
                          title: 'Network privacy and custom servers',
                          subtitle: 'Tor built-in and Electrum',
                          value: 'Enabled',
                          density: BullListRowDensity.compact,
                          onTap: () {},
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('BullNotice', () {
    testWidgets('renders all semantic tones without errors', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          SingleChildScrollView(
            child: Column(
              children: [
                for (final tone in BullNoticeTone.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: BullNotice(
                      tone: tone,
                      title: 'Title ${tone.name}',
                      body: 'Body for ${tone.name}',
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final tone in BullNoticeTone.values) {
        expect(find.text('Title ${tone.name}'), findsOneWidget);
      }
    });

    testWidgets('supports whole-card tap or embedded action independently', (
      tester,
    ) async {
      var cardTaps = 0;
      var actionTaps = 0;
      await tester.pumpWidget(
        wrapWithTheme(
          Column(
            children: [
              BullNotice(
                tone: BullNoticeTone.warning,
                title: 'Backup needed',
                body: 'Tap to back up.',
                onTap: () => cardTaps++,
              ),
              BullNotice(
                tone: BullNoticeTone.error,
                title: 'Sync paused',
                body: 'Check connection.',
                action: BullButton.secondary(
                  label: 'Retry',
                  compact: true,
                  onPressed: () => actionTaps++,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('Backup needed'));
      await tester.tap(find.text('Retry'));
      expect(cardTaps, 1);
      expect(actionTaps, 1);
    });
  });

  group('BullPatternBackground', () {
    testWidgets('paints all pattern tones and scrim presets cleanly', (
      tester,
    ) async {
      for (final tone in BullPatternTone.values) {
        for (final scrim in <BullPatternScrim?>[
          null,
          ...BullPatternScrim.values,
        ]) {
          await tester.pumpWidget(
            wrapWithTheme(
              SizedBox(
                width: 390,
                height: 200,
                child: BullPatternBackground(tone: tone, scrim: scrim),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
    });
  });
}
