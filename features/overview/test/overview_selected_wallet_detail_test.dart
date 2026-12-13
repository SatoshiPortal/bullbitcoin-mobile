import 'package:bull_ui/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:overview/catalogue.dart';
import 'package:overview/detail.dart';
import 'package:primitives/primitives.dart';
import 'package:startup/startup.dart';
import 'package:sync/sync.dart';

import '../../../packages/secrets/test/support/open_inventory.dart';

void main() {
  testWidgets('history scope follows the displayed wallet controller', (
    tester,
  ) async {
    const network = BitcoinNetwork.regtest;
    const wallets = {
      'wpkh([aaaaaaaa/84h/1h/0h]):regtest': 'Savings',
      'wpkh([bbbbbbbb/84h/1h/0h]):regtest': 'Spending',
    };
    final catalogue = await tester.runAsync(() async {
      final directory = await vaultTestDirectory('overview-history-scope-');
      addTearDown(() => directory.delete(recursive: true));
      final fixture = await openFreshInventory(directory);
      final inventory = fixture.inventory;
      addTearDown(fixture.admission.close);
      addTearDown(inventory.close);
      for (final MapEntry(key: id, value: label) in wallets.entries) {
        valueOf(
          await inventory.registerWallet(
            watchOnlyWallet(
              id,
              network: 'bitcoinRegtest',
              external: 'wpkh(public)',
              internal: 'wpkh(change)',
              label: label,
            ),
          ),
        );
      }
      final startup = ForegroundBalanceStartup.testing(
        catalogue: inventory.walletCatalogue,
        session: inventory.foregroundSession,
        transitions: const Stream<bool>.empty(),
        environmentChanging: () => false,
        readEnvironment: () async => NetworkEnv.regtest,
        select: (_) async => Ok([
          for (final id in wallets.keys) WalletKey(id: id, network: network),
        ]),
        revisions: () => const Stream<WalletRevisionState>.empty(),
        open: (key) async {
          final revision = WalletRevision(key: key, generation: 1, revision: 1);
          return Ok((
            balances: _ReadyBalance(revision),
            generation: revision.generation,
            load: (_) async => Ok(revision),
          ));
        },
      );
      addTearDown(startup.dispose);
      final catalogue = OverviewCatalogue.mount(
        balances: startup.observation,
        inventory: inventory,
      );
      addTearDown(catalogue.close);
      final ready = catalogue.changes.firstWhere((_) {
        final rows = catalogue.snapshot.rows;
        return rows.length == wallets.length &&
            rows.every((row) => row.balanceSat != null);
      });
      startup.admitUnlock();
      startup.initialized(const Ok(null));
      await ready.timeout(const Duration(seconds: 5));
      return catalogue;
    });
    if (catalogue == null) fail('Wallet catalogue setup failed');

    final scopedIds = <String>[];
    Widget scopeHistory(String id, Widget child) {
      scopedIds.add(id);
      return child;
    }

    for (final MapEntry(key: id, value: label) in wallets.entries) {
      final controller = OverviewDetailController.byId(
        catalogue: catalogue,
        walletId: id,
      );
      addTearDown(controller.dispose);
      scopedIds.clear();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeData(AppThemeType.light),
          home: OverviewSelectedWalletDetail(
            controller: controller,
            defaultBitcoinLabel: 'Bitcoin',
            defaultLiquidLabel: 'Liquid',
            unavailableMessage: 'Unavailable',
            settings: const SizedBox.shrink(),
            scopeWalletHistory: scopeHistory,
            refreshPrice: (_) async {},
            refreshWalletHistory: (_) async {},
            balanceCard: (_, _) => const SizedBox.shrink(),
            notice: (_, wallet) => Text('notice:${wallet.key.id}'),
            consolidation: (_, _) => const SizedBox.shrink(),
            coinsEntry: (_, _) => const SizedBox.shrink(),
            liquidDisclosure: (_, _) => const SizedBox.shrink(),
            history: (_, _) => const SliverToBoxAdapter(),
            receiveLabel: 'Receive',
            sendLabel: 'Send',
            onReceive: (_) {},
            onSend: (_) {},
          ),
        ),
      );
      expect(find.text(label), findsOneWidget);
      expect(find.text('notice:$id'), findsOneWidget);
      expect(scopedIds, [id]);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

final class _ReadyBalance implements Observed<WalletBalances> {
  @override
  final WalletBalances now;

  _ReadyBalance(WalletRevision revision)
    : now = WalletValue.ready(
        Balances(
          confirmedSat: BigInt.zero,
          immatureSat: BigInt.zero,
          trustedPendingSat: BigInt.zero,
          untrustedPendingSat: BigInt.zero,
          spendableSat: BigInt.zero,
          totalSat: BigInt.zero,
        ),
        revision,
      );

  @override
  Stream<WalletBalances> watch() => Stream.value(now);
}
