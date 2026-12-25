// Registered variants of the Electrum and Mempool server frames.
//
// The viewer offers a curated list of starting states, each composed from the
// dimensions of `settings_server_fixture.dart`. Any other state a control leads
// to is a composition of the same dimensions, named by its id, and the registry
// accepts it too. An id that names no valid composition is an error.

import 'package:atlas/frames/pages/settings_server_fixture.dart';
import 'package:network_pages/network_pages.dart';
import 'package:primitives/primitives.dart';

const _oneTls = ServerEntry(ServerHost.one, ssl: true);
const _twoTls = ServerEntry(ServerHost.two, ssl: true);
const _nodePlain = ServerEntry(ServerHost.node, ssl: false);
const _onion = ServerEntry(ServerHost.onion, ssl: false);

final _electrumStarts = <ElectrumServerState>[
  const ElectrumServerState(),
  const ElectrumServerState(advancedSaved: true),
  const ElectrumServerState(bitcoin: [_oneTls]),
  const ElectrumServerState(bitcoin: [_oneTls, _twoTls]),
  const ElectrumServerState(bitcoin: [_onion, _nodePlain]),
  const ElectrumServerState(bitcoin: [_onion]),
  const ElectrumServerState(
    bitcoin: [_oneTls, _twoTls],
    liquid: [_oneTls],
    advancedSaved: true,
  ),
  const ElectrumServerState(chain: NetworkChain.liquid),
  const ElectrumServerState(chain: NetworkChain.liquid, liquid: [_oneTls]),
  const ElectrumServerState(
    chain: NetworkChain.liquid,
    bitcoin: [_oneTls, _twoTls],
    liquid: [_oneTls, _twoTls],
  ),
  const ElectrumServerState(sheet: ElectrumSheet.add),
  const ElectrumServerState(
    sheet: ElectrumSheet.add,
    input: ElectrumInput.empty,
    error: ElectrumUrlValidationError.empty,
  ),
  const ElectrumServerState(
    sheet: ElectrumSheet.add,
    input: ElectrumInput.protocol,
    error: ElectrumUrlValidationError.hasProtocol,
  ),
  const ElectrumServerState(
    sheet: ElectrumSheet.add,
    input: ElectrumInput.format,
    error: ElectrumUrlValidationError.invalidFormat,
  ),
  const ElectrumServerState(sheet: ElectrumSheet.add, input: ElectrumInput.one),
  const ElectrumServerState(
    sheet: ElectrumSheet.add,
    input: ElectrumInput.onionTcp,
  ),
  const ElectrumServerState(
    sheet: ElectrumSheet.add,
    input: ElectrumInput.neutral,
  ),
  const ElectrumServerState(sheet: ElectrumSheet.advanced),
  const ElectrumServerState(bitcoin: [_onion], sheet: ElectrumSheet.advanced),
  const ElectrumServerState(sheet: ElectrumSheet.advancedKept),
];

final _mempoolStarts = <MempoolServerState>[
  const MempoolServerState(),
  const MempoolServerState(bitcoin: true),
  const MempoolServerState(bitcoin: false),
  const MempoolServerState(chain: NetworkChain.liquid),
  const MempoolServerState(chain: NetworkChain.liquid, liquid: true),
  const MempoolServerState(bitcoin: true, liquid: false),
  const MempoolServerState(refreshing: true),
  const MempoolServerState(adding: true),
  const MempoolServerState(adding: true, error: MempoolServerInputError.empty),
  const MempoolServerState(
    adding: true,
    input: MempoolInput.invalid,
    error: MempoolServerInputError.invalidUrl,
  ),
  const MempoolServerState(adding: true, input: MempoolInput.http),
  const MempoolServerState(adding: true, input: MempoolInput.https),
  const MempoolServerState(adding: true, input: MempoolInput.neutral),
];

/// The Electrum variants the viewer lists, by id.
final electrumVariantLabels = <String, String>{
  for (final state in _electrumStarts) state.id: state.label,
};

/// The Mempool variants the viewer lists, by id.
final mempoolVariantLabels = <String, String>{
  for (final state in _mempoolStarts) state.id: state.label,
};

/// Whether [id] names a valid composition of the Electrum dimensions.
bool isElectrumVariant(String id) {
  try {
    ElectrumServerState.fromId(id);
    return true;
  } on StateError {
    return false;
  }
}

/// Whether [id] names a valid composition of the Mempool dimensions.
bool isMempoolVariant(String id) {
  try {
    MempoolServerState.fromId(id);
    return true;
  } on StateError {
    return false;
  }
}

String electrumVariantLabel(String id) => ElectrumServerState.fromId(id).label;

String mempoolVariantLabel(String id) => MempoolServerState.fromId(id).label;
