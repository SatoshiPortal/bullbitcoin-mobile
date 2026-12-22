import 'dart:collection';

import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/pages/settings_server_fixture.dart';
import 'package:atlas/frames/pages/settings_server_variants.dart';
import 'package:bull_ui/pages.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every state a control of [state] leads to, whatever it is given.
Iterable<ElectrumServerState> _electrumNext(ElectrumServerState state) => [
  for (final chain in NetworkChain.values) state.selectChain(chain),
  state.openAdd(),
  state.openAdvanced(),
  state.close(),
  for (final input in ElectrumInput.values) state.type(input.text),
  state.type('unrecognized'),
  state.submit(ssl: true),
  state.submit(ssl: false),
  for (final draft in advancedPresets.keys) state.saveAdvanced(draft),
  state.saveAdvanced((
    stopGap: '1',
    timeout: '2',
    retry: '3',
    validateDomain: false,
  )),
  for (final (from, to) in [(0, 2), (1, 0), (0, 1), (1, 2)])
    state.reorder(from, to),
  for (var index = 0; index < state.custom.length; index++) state.remove(index),
];

Iterable<MempoolServerState> _mempoolNext(MempoolServerState state) => [
  for (final chain in NetworkChain.values) state.selectChain(chain),
  state.openAdd(),
  state.close(),
  for (final input in MempoolInput.values) state.type(input.text),
  state.type('unrecognized'),
  state.submit(ssl: true),
  state.submit(ssl: false),
  state.remove(),
  state.startRefresh(),
  state.finishRefresh(),
];

Set<String> _closure<T>(
  Iterable<T> starts,
  String Function(T) id,
  Iterable<T> Function(T) next,
  bool Function(T) valid,
) {
  final seen = <String>{};
  final queue = Queue<T>.of(starts);
  while (queue.isNotEmpty) {
    final state = queue.removeFirst();
    expect(valid(state), isTrue, reason: id(state));
    if (!seen.add(id(state))) continue;
    queue.addAll(next(state));
  }
  return seen;
}

void main() {
  test('every listed variant is a registered composition named by its id', () {
    for (final id in electrumVariantLabels.keys) {
      expect(ElectrumServerState.fromId(id).id, id);
      expect(AtlasFixtureVariants.labels['settings-electrum'], contains(id));
    }
    for (final id in mempoolVariantLabels.keys) {
      expect(MempoolServerState.fromId(id).id, id);
      expect(AtlasFixtureVariants.labels['settings-mempool'], contains(id));
    }
    expect(
      AtlasFixtureVariants.labels['settings-electrum'],
      electrumVariantLabels,
    );
    expect(
      AtlasFixtureVariants.labels['settings-mempool'],
      mempoolVariantLabels,
    );
  });

  test('an id that names no valid composition is an error', () {
    for (final id in [
      '',
      'bitcoin',
      'bitcoin.none.none.default.closed.extra',
      'dogecoin.none.none.default.closed',
      'bitcoin.stranger.none.default.closed',
      'bitcoin.one+one-plain.none.default.closed',
      'bitcoin.one+two+onion.none.default.closed',
      'bitcoin.none.onion.default.closed',
      'bitcoin.none.none.maybe.closed',
      'bitcoin.none.none.default.add-empty',
      'bitcoin.one+two.none.default.add-empty-none',
      'bitcoin.one.none.default.add-one-none',
      'liquid.none.none.default.add-onionTcp-none',
      'bitcoin.none.none.default.closed-extra',
    ]) {
      expect(
        () => ElectrumServerState.fromId(id),
        throwsStateError,
        reason: id,
      );
      expect(isElectrumVariant(id), isFalse, reason: id);
    }
    for (final id in [
      '',
      'bitcoin.none.none.idle.closed.extra',
      'bitcoin.stranger.none.idle.closed',
      'bitcoin.ssl.none.idle.add-empty-none',
      'bitcoin.none.none.refreshing.add-empty-none',
      'bitcoin.none.none.idle.add-empty-unknown',
    ]) {
      expect(() => MempoolServerState.fromId(id), throwsStateError, reason: id);
      expect(isMempoolVariant(id), isFalse, reason: id);
    }
  });

  test('the registry accepts a composition the viewer does not list', () {
    const composed = 'liquid.one.one.saved.add-neutral-none';
    expect(electrumVariantLabels, isNot(contains(composed)));
    expect(isElectrumVariant(composed), isTrue);
    expect(
      AtlasFixtureVariants.options('settings-electrum', composed),
      contains(composed),
    );
    expect(AtlasFixtureVariants.options('settings-electrum', 'nonsense'), {
      ...electrumVariantLabels,
    });
  });

  test('every control of every Electrum composition leads to a valid one', () {
    final seen = _closure<ElectrumServerState>(
      [
        for (final id in electrumVariantLabels.keys)
          ElectrumServerState.fromId(id),
      ],
      (state) => state.id,
      _electrumNext,
      (state) => state.isValid,
    );
    for (final id in seen.take(500)) {
      expect(ElectrumServerState.fromId(id).id, id);
    }
    expect(seen.length, greaterThan(electrumVariantLabels.length));
  });

  test('every control of every Mempool composition leads to a valid one', () {
    final seen = _closure<MempoolServerState>(
      [
        for (final id in mempoolVariantLabels.keys)
          MempoolServerState.fromId(id),
      ],
      (state) => state.id,
      _mempoolNext,
      (state) => state.isValid,
    );
    for (final id in seen) {
      expect(MempoolServerState.fromId(id).id, id);
    }
    expect(seen.length, greaterThan(mempoolVariantLabels.length));
  });

  test('an unrecognized input keeps the sheet and submits nothing', () {
    const adding = ElectrumServerState(sheet: ElectrumSheet.add);
    final neutral = adding.type('unrecognized');
    expect(neutral.input, ElectrumInput.neutral);
    expect(neutral.submit(ssl: true), same(neutral));
    const mempool = MempoolServerState(adding: true);
    final other = mempool.type('unrecognized');
    expect(other.input, MempoolInput.neutral);
    expect(other.submit(ssl: true), same(other));
  });

  test('state survives the controls that do not concern it', () {
    const saved = ElectrumServerState(
      advancedSaved: true,
      bitcoin: [ServerEntry(ServerHost.one, ssl: true)],
    );
    final adding = saved.openAdd();
    expect(adding.advancedSaved, isTrue);
    expect(adding.bitcoin, saved.bitcoin);
    final liquid = saved.selectChain(NetworkChain.liquid);
    expect(liquid.bitcoin, saved.bitcoin);
    expect(liquid.selectChain(NetworkChain.bitcoin).bitcoin, saved.bitcoin);
    final typed = saved
        .openAdd()
        .submit(ssl: true)
        .type('electrum-one.example:50002');
    expect(typed.error, saved.openAdd().submit(ssl: true).error);
  });
}
