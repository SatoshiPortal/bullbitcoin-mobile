import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart'
    show BullBrandAssets, BullSuccessAnimation;
import 'package:bull_ui/pages.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gif/gif.dart';
import 'package:material_ui/material_ui.dart';

const _lightLogo = 'assets/logos/bb-logo-white.png';
const _mark = 'assets/logos/bb-logo-small.png';
const _settings = 'assets/icons/settings-line.png';
const _encrypted = 'assets/misc/encrypted_vault.png';
const _physical = 'assets/misc/physical_backup.png';
const _success = 'assets/animations/success_tick.gif';

void _noop() {}

void main() {
  for (final theme in AppThemeType.values) {
    for (final (name, build, assets) in [
      ('onboarding splash', _splash, [_lightLogo]),
      ('wallet app bar', _wallet, [_mark, _settings]),
      ('wallet detail', _walletDetail, [_settings]),
      ('Silent Payments wallet detail', _silentDetail, [_settings]),
      ('exchange landing', _landing, [_mark]),
      ('exchange dashboard', _dashboard, [_mark, _settings]),
      ('backup options', _backup, [_encrypted, _physical]),
    ]) {
      testWidgets('$name owns and loads its brand in $theme', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 844);
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.themeData(theme), home: build()),
        );
        for (final asset in assets) {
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

Widget _walletDetail() => WalletDetailPage(
  wallet: (
    name: 'Bitcoin wallet',
    balanceSat: 1000,
    isLoading: false,
    isLiquid: false,
    watchOnly: false,
  ),
  settingsTooltip: 'Wallet settings',
  onSettings: _noop,
  unavailableMessage: 'Balance unavailable',
  onRefresh: (_) async {},
  balanceCard: (_) => const SizedBox(),
  consolidation: (_) => const SizedBox(),
  coinsEntry: (_) => const SizedBox(),
  liquidDisclosure: (_) => const SizedBox(),
  history: (_) => const SliverToBoxAdapter(),
  receiveLabel: 'Receive',
  sendLabel: 'Send',
  onReceive: null,
  onSend: null,
);

Widget _silentDetail() => SpWalletDetailPage(
  copy: const (
    title: 'Silent Payments',
    settings: 'Wallet settings',
    receive: 'Receive',
    send: 'Send',
    empty: 'No activity',
    loading: 'Loading',
    pending: 'Pending',
    today: 'Today',
    yesterday: 'Yesterday',
  ),
  balance: const SizedBox(),
  isLoading: false,
  historyByDay: const {},
  onRefresh: () async {},
  onBack: _noop,
  onSettings: _noop,
  onScan: _noop,
  onReceive: _noop,
  onSend: _noop,
);

Widget _splash() => const OnboardingSplashPage(
  loading: false,
  headline: 'Own your money',
  createLabel: 'Create wallet',
  recoverLabel: 'Import wallet',
  onCreate: _noop,
  onRecover: _noop,
);

Widget _wallet() => const Scaffold(
  appBar: WalletHomeAppBar(settingsTooltip: 'Settings', onOpenSettings: _noop),
);

Widget _landing() => const ExchangeLandingPage(
  data: ExchangeLandingData(
    brandName: 'BULL BITCOIN',
    heading: 'Connect your exchange account',
    benefits: ['Buy bitcoin'],
    disclaimer: 'Terms apply',
    signInLabel: 'Sign in',
  ),
  onSignIn: _noop,
  onExit: _noop,
);

Widget _dashboard() => Scaffold(
  body: ExchangeDashboardPage(
    depositButton: 'Deposit',
    withdrawButton: 'Withdraw',
    settingsScreenTitle: 'Settings',
    top: const SizedBox(height: 100),
    announcements: const SizedBox(),
    cards: const [],
    onRefresh: () async {},
    chartVisible: (_) => false,
    onHideChart: (_) {},
    onDeposit: _noop,
    onWithdraw: _noop,
    onExit: _noop,
    onOpenSettings: _noop,
  ),
);

Widget _backup() => const BackupOptionsPage(
  title: 'Backup',
  importanceWarning: 'Make a backup of your wallet.',
  encrypted: BackupOptionData(
    title: 'Encrypted',
    description: 'Store an encrypted backup.',
    onTap: _noop,
  ),
  physical: BackupOptionData(
    title: 'Physical',
    description: 'Write down the words.',
    onTap: _noop,
  ),
  helpLabel: 'Help',
  onBack: _noop,
);
