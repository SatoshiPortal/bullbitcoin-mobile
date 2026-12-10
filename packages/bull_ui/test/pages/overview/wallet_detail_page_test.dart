import 'dart:ui' show SemanticsAction, SemanticsRole;

import 'package:bull_ui/pages.dart';
import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    bool watchOnly = false,
    bool loading = false,
    VoidCallback? onBack,
    VoidCallback? onSettings,
    VoidCallback? onReceive,
    VoidCallback? onSend,
    Future<void> Function()? onRefresh,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeData(AppThemeType.light),
        localizationsDelegates: bullUiLocalizationsDelegates,
        supportedLocales: BullUiLocalizations.supportedLocales,
        home: BullAmountScope(
          snapshot: const BullAmountSnapshot(
            unit: .sats,
            hideAmounts: false,
            isReady: true,
          ),
          writeUnit: (_) async => true,
          child: WalletDetailPage(
            wallet: (
              name: 'Savings',
              balanceSat: loading ? null : 21000,
              isLoading: loading,
              isLiquid: false,
              watchOnly: watchOnly,
            ),
            settings: IconButton(
              tooltip: 'Wallet settings',
              onPressed: onSettings ?? () {},
              icon: const Icon(Icons.settings_outlined),
            ),
            unavailableMessage: 'Balance unavailable',
            onRefresh: (_) async => await onRefresh?.call(),
            balanceCard: (_) => Row(
              mainAxisAlignment: .center,
              children: [
                const WalletDetailBalanceAmount(balanceSat: 21000),
                EyeToggle(
                  hideAmounts: false,
                  showLabel: 'Show amounts',
                  hideLabel: 'Hide amounts',
                  onChanged: (_) {},
                ),
              ],
            ),
            consolidation: (_) => const SizedBox.shrink(),
            coinsEntry: (_) => const SizedBox.shrink(),
            liquidDisclosure: (_) => const SizedBox.shrink(),
            history: (_) => const SliverToBoxAdapter(),
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: onReceive ?? () {},
            onSend: onSend ?? () {},
            onBack: onBack ?? () {},
          ),
        ),
      ),
    );
    if (!loading) await tester.pumpAndSettle();
  }

  for (final watchOnly in [false, true]) {
    testWidgets('detail names its controls and exposes watch-only send '
        'state ($watchOnly)', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        final calls = <String>[];
        await mount(
          tester,
          watchOnly: watchOnly,
          onBack: () => calls.add('back'),
          onSettings: () => calls.add('settings'),
          onReceive: () => calls.add('receive'),
          onSend: () => calls.add('send'),
        );

        final title = find.bySemanticsLabel('Savings');
        expect(title, findsOneWidget);
        expect(
          tester
              .getSemantics(title)
              .getSemanticsData()
              .flagsCollection
              .isHeader,
          isTrue,
        );
        final back = find.byTooltip('Back');
        final settings = find.byTooltip('Wallet settings');
        final receive = find.bySemanticsLabel('Receive');
        final send = find.bySemanticsLabel('Send');
        for (final control in [back, settings, receive, send]) {
          expect(control, findsOneWidget);
        }
        expect(find.byTooltip('Hide amounts'), findsOneWidget);
        final amount = find.bySemanticsLabel('Show this amount in BTC');
        expect(amount, findsOneWidget);
        expect(
          tester
              .getSemantics(amount)
              .getSemanticsData()
              .customSemanticsActionIds,
          contains(
            CustomSemanticsAction.getIdentifier(
              const CustomSemanticsAction(
                label: 'Change the default unit everywhere',
              ),
            ),
          ),
        );
        expect(
          tester.getSemantics(send),
          matchesSemantics(
            label: 'Send',
            isButton: true,
            hasEnabledState: true,
            isEnabled: !watchOnly,
            hasTapAction: !watchOnly,
            isFocusable: !watchOnly,
            hasFocusAction: !watchOnly,
            textDirection: TextDirection.ltr,
          ),
        );
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

        await tester.tap(back);
        await tester.tap(settings);
        await tester.tap(receive);
        await tester.tap(send, warnIfMissed: !watchOnly);
        expect(calls, ['back', 'settings', 'receive', if (!watchOnly) 'send']);
      } finally {
        semantics.dispose();
      }
    });
  }

  testWidgets('a wallet still loading exposes a busy indicator', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await mount(tester, loading: true);

      final shimmer = find.byType(BullShimmerBox);
      expect(shimmer, findsOneWidget);
      expect(
        tester.getSemantics(shimmer),
        matchesSemantics(
          role: SemanticsRole.loadingSpinner,
          isLiveRegion: true,
        ),
      );
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the named Refresh action refreshes without a drag', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var refreshes = 0;
      await mount(tester, onRefresh: () async => refreshes++);

      final refresh = CustomSemanticsAction.getIdentifier(
        const CustomSemanticsAction(label: 'Refresh'),
      );
      final control = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.customSemanticsActions?.keys.any(
                  (action) =>
                      CustomSemanticsAction.getIdentifier(action) == refresh,
                ) ==
                true,
      );
      expect(control, findsOneWidget);
      final node = tester.getSemantics(control);
      expect(
        node.getSemanticsData().customSemanticsActionIds,
        contains(refresh),
      );
      node.owner?.performAction(node.id, SemanticsAction.customAction, refresh);
      await tester.pumpAndSettle();
      expect(refreshes, 1);

      final body = tester.widget<BullPullableBody>(
        find.byType(BullPullableBody),
      );
      expect(body.showProgress, isTrue);
      await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(refreshes, 2);
    } finally {
      semantics.dispose();
    }
  });
}
