import 'package:bb_mobile/generated/novlang/novlang_quick_actions_localizations.dart';
import 'package:shortcuts/shortcuts.dart';
import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:novlang/novlang.dart';
import 'package:settings/settings.dart' show SettingsLocalizations;

/// The delegate as the app composes it: novlang on top of the fallback.
NovlangShortcutsLocalizationsDelegate _delegate(NovlangPolicy policy) =>
    NovlangShortcutsLocalizationsDelegate(
      policy,
      const ShortcutsFallbackDelegate(),
    );

class _MemoryStorage implements ShortcutsStorage {
  String? value;
  @override
  Future<String?> read(String key) async => value;
  @override
  Future<void> write(String key, String value) async => this.value = value;
  @override
  Future<void> remove(String key) async => value = null;
}

void main() {
  group('shortcuts vocabulary per policy', () {
    for (final (locale, real, apple) in [
      (const Locale('en'), 'Swap', 'Transfer'),
      (const Locale('fr'), 'Échanger', 'Transférer'),
      // The German catalogue translates the title; the action still uses its existing fallback.
      (const Locale('de'), 'Swap', 'Transfer'),
    ]) {
      test('${locale.languageCode}: apple substitutes, others keep the '
          'real word', () async {
        for (final policy in [NovlangPolicy.none, NovlangPolicy.google]) {
          expect((await _delegate(policy).load(locale)).transfer, real);
        }
        expect(
          (await _delegate(NovlangPolicy.apple).load(locale)).transfer,
          apple,
        );
      });
    }

    test(
      'the editor and Settings use the same title in every locale',
      () async {
        final delegate = _delegate(NovlangPolicy.apple);
        expect(
          ShortcutsLocalizations.supportedLocales.toSet(),
          SettingsLocalizations.supportedLocales.toSet(),
        );
        for (final locale in SettingsLocalizations.supportedLocales) {
          final editor = await delegate.load(locale);
          final settings = await SettingsLocalizations.delegate.load(locale);
          expect(
            editor.title,
            settings.quickActionsSettingsTitle,
            reason: '$locale',
          );
        }
      },
    );

    test('keeps the fallback locale resolution and untouched keys', () async {
      final delegate = _delegate(NovlangPolicy.apple);
      expect(delegate.isSupported(const Locale('de')), isTrue);
      final de = await delegate.load(const Locale('de'));
      final none = await _delegate(NovlangPolicy.none).load(const Locale('de'));
      expect(de.localeName, 'de');
      expect(de.title, 'Schnellzugriffe');
      expect(de.quickActionTrade, none.quickActionTrade);
      expect(de.map, 'Map');
      expect((await delegate.load(const Locale('fr'))).map, 'Carte');
      final fallback = await const ShortcutsFallbackDelegate().load(
        const Locale('ja'),
      );
      expect(fallback.title, 'Shortcuts');
    });
  });

  for (final (policy, label, absent) in [
    (NovlangPolicy.apple, 'Transfer', 'Swap'),
    (NovlangPolicy.none, 'Swap', 'Transfer'),
    (NovlangPolicy.google, 'Swap', 'Transfer'),
  ]) {
    testWidgets('the transfer shortcut reads "$label" for $policy', (
      tester,
    ) async {
      final cubit = createShortcutsCubit(
        storage: _MemoryStorage(),
        warning: (_) {},
        exchangeVisible: Stream.value(false),
      );
      addTearDown(cubit.close);
      Shortcut? chosen;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: [_delegate(policy)],
          home: Scaffold(
            body: ShortcutsRow(
              cubit: cubit,
              onAction: (action) => chosen = action,
              onCustomize: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(absent), findsNothing);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(chosen, Shortcut.transfer);
    });
  }
}
