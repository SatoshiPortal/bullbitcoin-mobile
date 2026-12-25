import 'dart:io';

import 'package:atlas/atlas_navigation.dart';
import 'package:atlas/atlas_navigation.g.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/atlas_manifest.dart';
import '../tool/generate_navigation.dart';
import '../tool/route_table.dart';

void main() {
  test('only top-level functions own a navigation call', () {
    expect(
      navigationCallOwners('''
Future<void> ask(BuildContext context) async {
  await showDialog<void>(context: context, builder: (_) => const Dialog());
}

void host(BuildContext context) {
  Future<void> local() async {
    await showDialog<void>(context: context, builder: (_) => const Dialog());
  }
}
'''),
      [
        ['ask'],
        ['host'],
      ],
    );
  });

  test('generated Send links use verified routes and the NFC overlay', () {
    expect(atlasNavigation.keys.toSet(), AtlasNavigationAction.values.toSet());
    expect(
      atlasNavigation.entries
          .where(
            (entry) => entry.value.status != AtlasNavigationStatus.resolved,
          )
          .map((entry) => entry.key),
      [
        AtlasNavigationAction.scanRecipientQr,
        AtlasNavigationAction.nameView,
        AtlasNavigationAction.confirmViewDelete,
        AtlasNavigationAction.openReceive,
        AtlasNavigationAction.writeSignerNfc,
        AtlasNavigationAction.showSignerInstructions,
      ],
    );
    // The Views sheets are real app call sites the atlas does not frame.
    for (final action in [
      AtlasNavigationAction.nameView,
      AtlasNavigationAction.confirmViewDelete,
    ]) {
      expect(atlasNavigation[action], (
        kind: AtlasNavigationKind.unavailable,
        status: AtlasNavigationStatus.notFramed,
        target: null,
      ));
    }
    expect(
      atlasNavigation[AtlasNavigationAction.openSend]?.target,
      'send-payment',
    );
    expect(
      atlasNavigation[AtlasNavigationAction.scanBroadcastQr]?.target,
      'send-broadcast-scan-qr',
    );
    expect(
      atlasNavigation[AtlasNavigationAction.scanBroadcastNfc]?.target,
      'send-broadcast-scan-nfc',
    );
    expect(atlasNavigation[AtlasNavigationAction.readColdcardNfc], (
      kind: AtlasNavigationKind.overlay,
      status: AtlasNavigationStatus.resolved,
      target: 'NfcSessionSheet',
    ));
    expect(
      atlasNavigation[AtlasNavigationAction.scanRecipientQr]?.kind,
      AtlasNavigationKind.unavailable,
    );
    expect(
      atlasNavigation[AtlasNavigationAction.finishSend]?.kind,
      AtlasNavigationKind.go,
    );
    expect(
      atlasNavigation[AtlasNavigationAction.finishImport]?.kind,
      AtlasNavigationKind.go,
    );
  });

  test('generated Exchange links resolve to the newly framed routes', () {
    expect(atlasNavigation[AtlasNavigationAction.openBuy], (
      kind: AtlasNavigationKind.push,
      status: AtlasNavigationStatus.resolved,
      target: 'exchange-buy',
    ));
    expect(atlasNavigation[AtlasNavigationAction.askAboutOrder], (
      kind: AtlasNavigationKind.push,
      status: AtlasNavigationStatus.resolved,
      target: 'exchange-support-chat',
    ));
  });

  test('generated Receive links replace the page in place and push the QR', () {
    for (final (action, target) in [
      (AtlasNavigationAction.openReceiveBitcoin, 'receive-bitcoin'),
      (AtlasNavigationAction.openReceiveLightning, 'receive-lightning'),
      (AtlasNavigationAction.openReceiveLiquid, 'receive-liquid'),
    ]) {
      expect(atlasNavigation[action], (
        kind: AtlasNavigationKind.replace,
        status: AtlasNavigationStatus.resolved,
        target: target,
      ));
    }
    expect(atlasNavigation[AtlasNavigationAction.continueReceiveLightning], (
      kind: AtlasNavigationKind.push,
      status: AtlasNavigationStatus.resolved,
      target: 'receive-lightning-qr',
    ));
  });

  test('the Payjoin settings link resolves a routeName enum constant', () {
    expect(atlasNavigation[AtlasNavigationAction.openReceivePayjoinSettings], (
      kind: AtlasNavigationKind.push,
      status: AtlasNavigationStatus.resolved,
      target: 'settings-payjoin',
    ));
  });

  test('Activity and Swap links only follow verified app destinations', () {
    for (final (action, target) in [
      (AtlasNavigationAction.openTransactionDetails, 'activity-transaction'),
      (AtlasNavigationAction.openOrderDetails, 'activity-order'),
      (AtlasNavigationAction.openSwapRestore, 'move-swap-restore'),
      (AtlasNavigationAction.openSwapRescue, 'move-swap-rescue'),
      (AtlasNavigationAction.openAutoSwapEditor, 'move-autoswap'),
      (AtlasNavigationAction.confirmSwap, 'move-swap-confirm'),
    ]) {
      expect(atlasNavigation[action], (
        kind: AtlasNavigationKind.push,
        status: AtlasNavigationStatus.resolved,
        target: target,
      ));
    }
  });

  test('navigation generation is deterministic and committed', () {
    final first = buildAtlasNavigation();
    expect(buildAtlasNavigation(), first);
    expect(File(atlasNavigationPath).readAsStringSync(), first);
  });

  test('Import Coldcard resolves the NFC sheet from its own app call', () {
    final seen = <String>[];
    buildAtlasNavigation(report: seen.add);
    expect(seen, contains('readImportColdcardNfc: resolved NfcSessionSheet'));
    expect(atlasNavigation[AtlasNavigationAction.readImportColdcardNfc], (
      kind: AtlasNavigationKind.overlay,
      status: AtlasNavigationStatus.resolved,
      target: 'NfcSessionSheet',
    ));
  });

  test('duplicate names or unframed targets never select a destination', () {
    const route = AtlasRouteEntry(
      kind: 'route',
      name: 'target',
      path: 'wallet',
      source: 'router.dart:1',
    );
    AtlasManifestEntry entry(String status) => AtlasManifestEntry(
      id: 'preview',
      flow: 'send',
      title: 'Preview',
      kind: 'route',
      name: 'target',
      path: '/group/wallet',
      source: 'router.dart:1',
      status: status,
    );
    AtlasNavigationEdge resolve(List<AtlasRouteEntry> routes, String status) =>
        resolveAtlasRouteTarget(
          target: 'target',
          named: true,
          kind: AtlasNavigationKind.push,
          routes: routes,
          entries: [entry(status)],
        );

    expect(resolve([route, route], 'covered').target, 'preview');
    expect(resolve([], 'covered').status, AtlasNavigationStatus.unresolved);
    expect(
      resolve([route], 'placeholder').status,
      AtlasNavigationStatus.notFramed,
    );
    expect(
      resolve([
        route,
        const AtlasRouteEntry(
          kind: 'route',
          name: 'target',
          path: '/other',
          source: 'router.dart:2',
        ),
      ], 'covered'),
      (
        kind: AtlasNavigationKind.unavailable,
        status: AtlasNavigationStatus.ambiguous,
        target: null,
      ),
    );
  });
}
