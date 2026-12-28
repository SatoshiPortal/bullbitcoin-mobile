import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBrandAssets, BullSuccessAnimation;
import 'package:backups_pages/backups_pages.dart'
    show BackupsLocalizations, BackupOptionsPage;
import 'package:onboarding_pages/onboarding_pages.dart'
    show OnboardingLocalizations, OnboardingSplashPage;
import 'package:overview_pages/overview_pages.dart' show WalletHomeAppBar;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

const _lightLogo = 'assets/logos/bb-logo-white.png';
const _mark = 'assets/logos/bb-logo-small.png';
const _encrypted = 'assets/misc/encrypted_vault.png';
const _physical = 'assets/misc/physical_backup.png';
const _success = 'assets/animations/success_tick.gif';

void _noop() {}

void main() {
  setUpAll(() async {
    await (FontLoader(
      'Golos Text',
    )..addFont(rootBundle.load('assets/fonts/GolosText.ttf'))).load();
  });

  for (final theme in AppThemeType.values) {
    for (final (name, build, renderedAssets, packagedAssets) in [
      ('onboarding splash', _splash, [_lightLogo], [_lightLogo]),
      ('wallet app bar', _wallet, [_mark], [_mark]),
      ('backup options', _backup, const <String>[], [_encrypted, _physical]),
    ]) {
      testWidgets('$name owns and loads its brand in $theme', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              BackupsLocalizations.delegate,
              OnboardingLocalizations.delegate,
            ],
            theme: AppTheme.themeData(theme),
            home: build(),
          ),
        );
        for (final asset in renderedAssets) {
          final images = tester.widgetList<Image>(find.byType(Image));
          final provider = images
              .map((image) => image.image)
              .whereType<AssetImage>();
          expect(
            provider.where(
              (image) => image.assetName == asset && image.package == 'bull_ui',
            ),
            hasLength(1),
            reason: '$name must render $asset from bull_ui',
          );
        }
        for (final asset in packagedAssets) {
          await tester.runAsync(() async {
            final bytes = await rootBundle.load('packages/bull_ui/$asset');
            expect(bytes.lengthInBytes, greaterThan(0));
          });
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('the success illustration plays the packaged GIF', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: BullSuccessAnimation(image: BullBrandAssets.success),
      ),
    );
    final animation = tester.widget<Gif>(find.byType(Gif));
    expect(animation.image, const AssetImage(_success, package: 'bull_ui'));
    expect(animation.autostart, Autostart.once);
    await tester.runAsync(() async {
      final bytes = await rootBundle.load('packages/bull_ui/$_success');
      expect(bytes.lengthInBytes, greaterThan(0));
    });
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

Widget _splash() => const OnboardingSplashPage(
  loading: false,
  onCreate: _noop,
  onRecover: _noop,
);

Widget _wallet() => const Scaffold(
  appBar: WalletHomeAppBar(
    settingsTooltip: 'Settings',
    supportTooltip: 'Support',
    onOpenSettings: _noop,
  ),
);

Widget _backup() => const BackupOptionsPage(
  onEncrypted: _noop,
  onPhysical: _noop,
  onBack: _noop,
);
