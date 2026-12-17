import 'package:settings/testing.dart';
import 'package:settings/generated/l10n/settings_localizations_en.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'search_registry.dart';

void main() {
  for (final network in NetworkEnv.values) {
    test('Ark wallet settings obey canonical network policy on $network', () {
      final items = buildSettingsItems(
        localization: SettingsLocalizationsEn(),
        environment: network,
      );
      final ark = items.where((item) => item.id == SettingsItemId.ark);
      expect(ark.isNotEmpty, network == NetworkEnv.regtest);
      if (ark.isNotEmpty) {
        expect(ark.single.section, SettingsItemSection.payments);
        expect(ark.single.path, ['Settings', 'Wallet', 'Payments', 'Ark']);
        expect(searchRegistry(items, 'ark').first.id, SettingsItemId.ark);
      }
    });
  }
  testWidgets('Ark search result opens the same explicit module entry', (
    tester,
  ) async {
    final item = buildSettingsItems(
      localization: SettingsLocalizationsEn(),
      environment: NetworkEnv.regtest,
    ).byId(SettingsItemId.ark);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(body: item.buildTile(context)),
        ),
        GoRoute(
          path: '/ark',
          builder: (_, state) => const Scaffold(body: Text('Ark module entry')),
        ),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        theme: ThemeData(extensions: testBullExtensions),
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ark'));
    await tester.pumpAndSettle();
    expect(find.text('Ark module entry'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    router.dispose();
  });
}
