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
              showDivider: true,
            ),
          ),
        );
        expect(find.text('HELP IMPROVE BULL'), findsOneWidget);
        final heading = find.bySemanticsLabel('Help improve Bull');
        expect(
          tester.getSemantics(heading),
          matchesSemantics(label: 'Help improve Bull', isHeader: true),
        );
        final section = find.byType(BullSectionHeader);
        final context = tester.element(section);
        final divider = tester.widget<DecoratedBox>(
          find
              .descendant(of: section, matching: find.byType(DecoratedBox))
              .first,
        );
        expect(
          divider.decoration,
          BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: context.bull.outlineVariant,
                width: BullSizes.borderHairline,
              ),
            ),
          ),
        );
        final actionStyle = DefaultTextStyle.of(
          tester.element(find.text('Why we ask')),
        ).style;
        expect(actionStyle.color, context.bull.primaryText);
        expect(actionStyle.decoration, TextDecoration.underline);
        expect(actionStyle.decorationColor, context.bull.primaryText);
        await tester.tap(find.bySemanticsLabel('Why we ask'));
        expect(actionTaps, 1);
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        handle.dispose();
      },
    );
  });

  testWidgets('BullMoreOptionsLink centres its label, not label and chevron', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrapWithTheme(
        SizedBox(
          width: 360,
          child: BullMoreOptionsLink(label: 'More', onPressed: () {}),
        ),
      ),
    );
    final link = tester.getCenter(find.byType(BullMoreOptionsLink)).dx;
    final label = tester.getCenter(find.text('MORE')).dx;
    expect(label, moreOrLessEquals(link, epsilon: 0.5));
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
      final context = tester.element(find.byType(BullListGroup));
      for (final divider in tester.widgetList<Divider>(find.byType(Divider))) {
        expect(divider.color, context.bull.outlineVariant);
        expect(divider.thickness, BullSizes.borderHairline);
      }
      expect(find.byType(BullGlyph), findsNWidgets(3));
      for (final glyph in tester.widgetList<BullGlyph>(
        find.byType(BullGlyph),
      )) {
        expect(glyph.shape, BullGlyphShape.chevronRight);
        expect(glyph.color, context.bull.textMuted);
        expect(glyph.size, 20);
      }
      expect(
        tester.widget<Text>(find.text('First')).style,
        context.bullType.body.copyWith(
          color: context.bull.text,
          fontWeight: FontWeight.w600,
        ),
      );
    });

    testWidgets('draws its dividers in a given colour', (tester) async {
      await tester.pumpWidget(
        wrapWithTheme(
          Builder(
            builder: (context) => BullListGroup(
              dividerColor: context.bull.border,
              children: [
                BullListRow(title: 'First', onTap: () {}),
                BullListRow(title: 'Second', onTap: () {}),
              ],
            ),
          ),
        ),
      );
      final context = tester.element(find.byType(BullListGroup));
      expect(
        tester.widget<Divider>(find.byType(Divider)).color,
        context.bull.border,
      );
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
                  semanticLabel: 'Enable notifications',
                ),
              ),
            ),
          ),
        );
        expect(find.byType(BullGlyph), findsNothing);
        await tester.tap(find.bySemanticsLabel('Enable notifications'));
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
    testWidgets('semantic tones use a bare accent or an inverted ink block', (
      tester,
    ) async {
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
      final colors = tester.element(find.byType(BullNotice).first).bull;
      for (final tone in BullNoticeTone.values) {
        final title = find.text('Title ${tone.name}');
        final notice = find.widgetWithText(BullNotice, 'Title ${tone.name}');
        final container = tester.widget<Container>(
          find.descendant(of: notice, matching: find.byType(Container)),
        );
        final titleStyle = tester.widget<Text>(title).style;
        final bodyStyle = tester
            .widget<Text>(find.text('Body for ${tone.name}'))
            .style;
        if (tone == BullNoticeTone.ink) {
          expect(
            container.decoration,
            BoxDecoration(
              color: colors.text,
              borderRadius: BorderRadius.circular(BullShapes.standard.card),
            ),
          );
          expect(titleStyle?.color, colors.background);
          expect(bodyStyle?.color, colors.background.withValues(alpha: 0.82));
        } else {
          expect(
            container.decoration,
            BoxDecoration(
              border: BorderDirectional(
                start: BorderSide(
                  color: switch (tone) {
                    BullNoticeTone.neutral => colors.outline,
                    BullNoticeTone.info => colors.info,
                    BullNoticeTone.warning => colors.warning,
                    BullNoticeTone.error => colors.primaryText,
                    BullNoticeTone.success => colors.success,
                    BullNoticeTone.ink => throw StateError('No ink accent'),
                  },
                  width: BullSizes.noticeAccent,
                ),
              ),
            ),
          );
          expect(titleStyle?.color, colors.text);
          expect(bodyStyle?.color, colors.text);
        }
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
      await tester.tap(find.text('RETRY'));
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
