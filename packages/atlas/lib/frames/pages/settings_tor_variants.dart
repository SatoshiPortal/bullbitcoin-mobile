// Registered variants of the Tor settings frame.
//
// The viewer lists a curated set of starting states, each composed from the
// dimensions of `settings_tor_fixture.dart`. Any other state a control leads to
// is a composition of the same dimensions, named by its id, and the registry
// accepts it too. An id that names no valid composition is an error.

import 'package:atlas/frames/pages/settings_tor_fixture.dart';
import 'package:network_pages/network_pages.dart';

/// The states the viewer lists are the ones the frame shows as they are: the
/// page, closed. A sheet is reached by using the page, and the viewer then
/// shows the state it is in.
final _torStarts = <TorSettingsState>[
  const TorSettingsState(),
  const TorSettingsState(mode: TorTransportChoice.direct),
  const TorSettingsState(mode: TorTransportChoice.snowflake),
  const TorSettingsState(external: true),
  const TorSettingsState(external: true, port: 9150),
];

/// The Tor variants the viewer lists, by id.
final torVariantLabels = <String, String>{
  for (final state in _torStarts) state.id: state.label,
};

/// Whether [id] names a valid composition of the Tor dimensions.
bool isTorVariant(String id) {
  try {
    TorSettingsState.fromId(id);
    return true;
  } on StateError {
    return false;
  }
}

String torVariantLabel(String id) => TorSettingsState.fromId(id).label;
