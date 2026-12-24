// The states of the framed Electrum and Mempool server screens.
//
// A state is the composition of independent dimensions: the selected chain, the
// custom servers of each chain, the saved advanced options, the open sheet, what
// was typed in it and the error it shows. Every dimension has a small set of
// values, so a state is named by its values (see `id`) and the frames hold no
// state of their own: every control asks the current state for the state it leads
// to and selects it. An input the fixture does not recognize leads to the neutral
// input, which keeps the typed text and submits nothing.

import 'package:network_pages/network_pages.dart';
import 'package:primitives/primitives.dart';

/// One default server row.
typedef ServerRow = ({String host, bool encrypted, String confirmUrl});

const bitcoinDefaults = <ServerRow>[
  (
    host: 'fulcrum.bullbitcoin.com:50002',
    encrypted: true,
    confirmUrl: 'ssl://fulcrum.bullbitcoin.com:50002',
  ),
  (
    host: 'wes.bullbitcoin.com:50002',
    encrypted: true,
    confirmUrl: 'ssl://wes.bullbitcoin.com:50002',
  ),
];

const liquidDefaults = <ServerRow>[
  (
    host: 'les.bullbitcoin.com:995',
    encrypted: true,
    confirmUrl: 'ssl://les.bullbitcoin.com:995',
  ),
];

const advancedDefault = (
  stopGap: '20',
  timeout: '5',
  retry: '5',
  validateDomain: true,
);

const advancedChanged = (
  stopGap: '20',
  timeout: '15',
  retry: '5',
  validateDomain: true,
);

/// The two advanced option sets the frame recognizes, and whether each is the
/// changed one.
const advancedPresets = <ElectrumAdvancedDraft, bool>{
  advancedDefault: false,
  advancedChanged: true,
};

/// The two list moves that change the order of two custom servers.
const swappingMoves = <(int, int)>{(0, 2), (1, 0)};

const maxCustomServers = 2;

Never _unknown(String family, String id) =>
    throw StateError('Unknown $family server variant: $id');

T _named<T extends Enum>(
  List<T> values,
  String name,
  String family,
  String id,
) => values.asNameMap()[name] ?? _unknown(family, id);

/// An address the Electrum frame lets the user add.
enum ServerHost {
  one('electrum-one.example:50002', 'server one'),
  two('electrum-two.example:50002', 'server two'),
  node('node.example:50002', 'plain node'),
  onion('hidden.onion:50002', 'onion server');

  final String address;
  final String describe;

  const ServerHost(this.address, this.describe);

  bool get isOnion => this == onion;

  bool onChain(NetworkChain chain) =>
      chain == NetworkChain.bitcoin || this == one || this == two;
}

/// A custom Electrum server: its address and whether it was added with SSL.
/// An onion server is always added without SSL, Tor encrypts it.
final class ServerEntry {
  final ServerHost host;
  final bool ssl;

  const ServerEntry(this.host, {required this.ssl});

  static final all = <ServerEntry>[
    for (final host in ServerHost.values) ...[
      ServerEntry(host, ssl: !host.isOnion),
      if (!host.isOnion) ServerEntry(host, ssl: false),
    ],
  ];

  String get token => ssl || host.isOnion ? host.name : '${host.name}-plain';

  bool get isNormalized => !host.isOnion || !ssl;

  ServerRow get row => (
    host: host.address,
    encrypted: ssl || host.isOnion,
    confirmUrl: '${ssl ? 'ssl' : 'tcp'}://${host.address}',
  );

  String get describe =>
      ssl || host.isOnion ? host.describe : '${host.describe} without SSL';

  @override
  bool operator ==(Object other) =>
      other is ServerEntry && other.host == host && other.ssl == ssl;

  @override
  int get hashCode => Object.hash(host, ssl);
}

/// What was typed in the Electrum add sheet. Each value but [neutral] is an
/// exact input the fixture recognizes.
enum ElectrumInput {
  empty(''),
  protocol('ssl://node.example:50002'),
  format('node.example'),
  one('electrum-one.example:50002', host: ServerHost.one),
  two('electrum-two.example:50002', host: ServerHost.two),
  node('node.example:50002:t', host: ServerHost.node),
  onionTcp('hidden.onion:50002:t', host: ServerHost.onion),
  onionSsl('hidden.onion:50002:s', host: ServerHost.onion),
  neutral('');

  final String text;
  final ServerHost? host;

  const ElectrumInput(this.text, {this.host});

  /// What submitting this input shows when it cannot be added.
  ElectrumUrlValidationError? get failure => switch (this) {
    empty => ElectrumUrlValidationError.empty,
    protocol => ElectrumUrlValidationError.hasProtocol,
    format => ElectrumUrlValidationError.invalidFormat,
    _ => null,
  };

  String get describe => switch (this) {
    empty => 'nothing typed',
    protocol => 'protocol typed',
    format => 'bad format typed',
    neutral => 'other input typed',
    _ => '${host?.describe ?? ''} typed',
  };

  static ElectrumInput of(String text) => values.firstWhere(
    (input) => input != neutral && input.text == text,
    orElse: () => neutral,
  );
}

enum ElectrumSheet {
  closed('closed'),
  add('add sheet'),
  advanced('advanced options sheet'),
  advancedKept('advanced options sheet, draft not applied');

  final String describe;

  const ElectrumSheet(this.describe);
}

/// One state of the framed Electrum screen.
final class ElectrumServerState {
  final NetworkChain chain;
  final List<ServerEntry> bitcoin;
  final List<ServerEntry> liquid;
  final bool advancedSaved;
  final ElectrumSheet sheet;
  final ElectrumInput input;
  final ElectrumUrlValidationError? error;

  const ElectrumServerState({
    this.chain = NetworkChain.bitcoin,
    this.bitcoin = const [],
    this.liquid = const [],
    this.advancedSaved = false,
    this.sheet = ElectrumSheet.closed,
    this.input = ElectrumInput.empty,
    this.error,
  });

  /// The state a variant id names. An id that names no valid state is an error.
  factory ElectrumServerState.fromId(String id) {
    final parts = id.split('.');
    if (parts.length != 5) _unknown('Electrum', id);
    final sheetPart = parts[4].split('-');
    final adding = sheetPart.first == 'add';
    if (adding && sheetPart.length != 3) _unknown('Electrum', id);
    final state = ElectrumServerState(
      chain: _named(NetworkChain.values, parts[0], 'Electrum', id),
      bitcoin: _entries(parts[1], id),
      liquid: _entries(parts[2], id),
      advancedSaved: switch (parts[3]) {
        'saved' => true,
        'default' => false,
        _ => _unknown('Electrum', id),
      },
      sheet: adding
          ? ElectrumSheet.add
          : _named(ElectrumSheet.values, parts[4], 'Electrum', id),
      input: adding
          ? _named(ElectrumInput.values, sheetPart[1], 'Electrum', id)
          : ElectrumInput.empty,
      error: adding && sheetPart[2] != 'none'
          ? _named(
              ElectrumUrlValidationError.values,
              sheetPart[2],
              'Electrum',
              id,
            )
          : null,
    );
    if (!state.isValid || state.id != id) _unknown('Electrum', id);
    return state;
  }

  static List<ServerEntry> _entries(String part, String id) => part == 'none'
      ? const []
      : [
          for (final token in part.split('+'))
            ServerEntry.all.firstWhere(
              (entry) => entry.token == token,
              orElse: () => _unknown('Electrum', id),
            ),
        ];

  static String _tokens(List<ServerEntry> entries) =>
      entries.isEmpty ? 'none' : entries.map((entry) => entry.token).join('+');

  String get id => [
    chain.name,
    _tokens(bitcoin),
    _tokens(liquid),
    advancedSaved ? 'saved' : 'default',
    sheet == ElectrumSheet.add
        ? 'add-${input.name}-${error?.name ?? 'none'}'
        : sheet.name,
  ].join('.');

  String get label => [
    chain == NetworkChain.bitcoin ? 'Bitcoin' : 'Liquid',
    _customLabel('Bitcoin', bitcoin),
    _customLabel('Liquid', liquid),
    if (advancedSaved) 'advanced options saved',
    if (sheet == ElectrumSheet.add) ...[
      ElectrumSheet.add.describe,
      input.describe,
      if (error != null) 'error shown',
    ] else if (sheet != ElectrumSheet.closed)
      sheet.describe,
  ].join(', ');

  static String _customLabel(String chain, List<ServerEntry> entries) =>
      entries.isEmpty
      ? '$chain: no custom server'
      : '$chain: ${entries.map((entry) => entry.describe).join(' then ')}';

  List<ServerEntry> get custom =>
      chain == NetworkChain.bitcoin ? bitcoin : liquid;

  List<ServerRow> get defaults =>
      chain == NetworkChain.bitcoin ? bitcoinDefaults : liquidDefaults;

  bool get hasOnion => bitcoin.any((entry) => entry.host.isOnion);

  bool get canAdd => custom.length < maxCustomServers;

  ElectrumAdvancedDraft get advanced =>
      advancedSaved ? advancedChanged : advancedDefault;

  bool get isValid {
    bool listIsValid(List<ServerEntry> entries, NetworkChain onChain) =>
        entries.length <= maxCustomServers &&
        entries.map((entry) => entry.host).toSet().length == entries.length &&
        entries.every(
          (entry) =>
              entry.isNormalized &&
              entry.host.onChain(onChain) &&
              (onChain == NetworkChain.bitcoin || entry.ssl),
        );
    final free =
        input.host == null ||
        (input.host?.onChain(chain) == true &&
            custom.every((entry) => entry.host != input.host));
    return listIsValid(bitcoin, NetworkChain.bitcoin) &&
        listIsValid(liquid, NetworkChain.liquid) &&
        (sheet != ElectrumSheet.add || (canAdd && free)) &&
        (sheet == ElectrumSheet.add ||
            (input == ElectrumInput.empty && error == null));
  }

  ElectrumServerState _with({
    NetworkChain? chain,
    List<ServerEntry>? custom,
    bool? advancedSaved,
    ElectrumSheet sheet = ElectrumSheet.closed,
    ElectrumInput input = ElectrumInput.empty,
    ElectrumUrlValidationError? error,
  }) {
    final target = chain ?? this.chain;
    return ElectrumServerState(
      chain: target,
      bitcoin: custom != null && target == NetworkChain.bitcoin
          ? custom
          : bitcoin,
      liquid: custom != null && target == NetworkChain.liquid ? custom : liquid,
      advancedSaved: advancedSaved ?? this.advancedSaved,
      sheet: sheet,
      input: input,
      error: error,
    );
  }

  ElectrumServerState selectChain(NetworkChain next) => _with(chain: next);

  ElectrumServerState openAdd() =>
      canAdd ? _with(sheet: ElectrumSheet.add) : this;

  ElectrumServerState openAdvanced() => _with(sheet: ElectrumSheet.advanced);

  ElectrumServerState close() => _with();

  /// Typing keeps the error the last submission showed until the next one.
  ElectrumServerState type(String text) {
    if (sheet != ElectrumSheet.add) return this;
    final typed = ElectrumInput.of(text);
    final usable =
        typed.host == null ||
        (typed.host?.onChain(chain) == true &&
            custom.every((entry) => entry.host != typed.host));
    return _with(
      sheet: ElectrumSheet.add,
      input: usable ? typed : ElectrumInput.neutral,
      error: error,
    );
  }

  /// Submits the add sheet with the SSL choice it holds.
  ElectrumServerState submit({required bool ssl}) {
    if (sheet != ElectrumSheet.add) return this;
    final host = input.host;
    if (host != null) {
      return _with(
        custom: [
          ...custom,
          ServerEntry(
            host,
            ssl: (ssl || chain == NetworkChain.liquid) && !host.isOnion,
          ),
        ],
      );
    }
    if (input == ElectrumInput.neutral) return this;
    return _with(sheet: ElectrumSheet.add, input: input, error: input.failure);
  }

  /// Applies the advanced options the user saved. A draft the fixture does not
  /// recognize leaves the saved options as they are and the sheet open.
  ElectrumServerState saveAdvanced(ElectrumAdvancedDraft draft) =>
      switch (advancedPresets[draft]) {
        final saved? => _with(advancedSaved: saved),
        null => _with(sheet: ElectrumSheet.advancedKept),
      };

  ElectrumServerState reorder(int from, int to) =>
      swappingMoves.contains((from, to))
      ? _with(custom: custom.reversed.toList())
      : this;

  ElectrumServerState remove(int index) =>
      _with(custom: [...custom]..removeAt(index));
}

/// What was typed in the Mempool add sheet.
enum MempoolInput {
  empty(''),
  invalid('not-a-domain'),
  http('http://mempool.example', suggestedSsl: false),
  https('https://mempool.example', suggestedSsl: true),
  neutral('');

  final String text;

  /// The SSL setting the address implies, as the app derives it.
  final bool? suggestedSsl;

  const MempoolInput(this.text, {this.suggestedSsl});

  MempoolServerInputError? get failure => switch (this) {
    empty => MempoolServerInputError.empty,
    invalid => MempoolServerInputError.invalidUrl,
    _ => null,
  };

  String get describe => switch (this) {
    empty => 'nothing typed',
    invalid => 'invalid address typed',
    http => 'http address typed',
    https => 'https address typed',
    neutral => 'other input typed',
  };

  static MempoolInput of(String text) => values.firstWhere(
    (input) => input != neutral && input.text == text,
    orElse: () => neutral,
  );

  /// The SSL setting each exact address implies.
  static bool? suggestSsl(String address) => of(address).suggestedSsl;
}

/// The custom Mempool server the framed sheet adds.
const mempoolCustomHost = 'mempool.example';

/// One state of the framed Mempool screen.
final class MempoolServerState {
  final NetworkChain chain;

  /// The custom server of each chain: null for none, else whether it uses SSL.
  final bool? bitcoin;
  final bool? liquid;
  final bool refreshing;
  final bool adding;
  final MempoolInput input;
  final MempoolServerInputError? error;

  const MempoolServerState({
    this.chain = NetworkChain.bitcoin,
    this.bitcoin,
    this.liquid,
    this.refreshing = false,
    this.adding = false,
    this.input = MempoolInput.empty,
    this.error,
  });

  factory MempoolServerState.fromId(String id) {
    final parts = id.split('.');
    if (parts.length != 5) _unknown('Mempool', id);
    final sheetPart = parts[4].split('-');
    final adding = sheetPart.first == 'add';
    if (adding && sheetPart.length != 3) _unknown('Mempool', id);
    bool? custom(String part) => switch (part) {
      'none' => null,
      'ssl' => true,
      'plain' => false,
      _ => _unknown('Mempool', id),
    };
    final state = MempoolServerState(
      chain: _named(NetworkChain.values, parts[0], 'Mempool', id),
      bitcoin: custom(parts[1]),
      liquid: custom(parts[2]),
      refreshing: switch (parts[3]) {
        'refreshing' => true,
        'idle' => false,
        _ => _unknown('Mempool', id),
      },
      adding: adding,
      input: adding
          ? _named(MempoolInput.values, sheetPart[1], 'Mempool', id)
          : MempoolInput.empty,
      error: adding && sheetPart[2] != 'none'
          ? _named(MempoolServerInputError.values, sheetPart[2], 'Mempool', id)
          : null,
    );
    if (!state.isValid || state.id != id) _unknown('Mempool', id);
    return state;
  }

  static String _custom(bool? ssl) => switch (ssl) {
    null => 'none',
    true => 'ssl',
    false => 'plain',
  };

  String get id => [
    chain.name,
    _custom(bitcoin),
    _custom(liquid),
    refreshing ? 'refreshing' : 'idle',
    adding ? 'add-${input.name}-${error?.name ?? 'none'}' : 'closed',
  ].join('.');

  String get label => [
    chain == NetworkChain.bitcoin ? 'Bitcoin' : 'Liquid',
    _customLabel('Bitcoin', bitcoin),
    _customLabel('Liquid', liquid),
    if (refreshing) 'refreshing',
    if (adding) ...[
      'add sheet',
      input.describe,
      if (error != null) 'error shown',
    ],
  ].join(', ');

  static String _customLabel(String chain, bool? ssl) => switch (ssl) {
    null => '$chain: no custom server',
    true => '$chain: custom server',
    false => '$chain: custom server without SSL',
  };

  /// Whether the selected chain has a custom server, and its SSL setting.
  bool? get custom => chain == NetworkChain.bitcoin ? bitcoin : liquid;

  bool get hasCustom => custom != null;

  String get defaultHost => chain == NetworkChain.bitcoin
      ? 'mempool.bullbitcoin.com'
      : 'liquid.bullbitcoin.com';

  bool get isValid =>
      (!adding || (!hasCustom && !refreshing)) &&
      (adding || (input == MempoolInput.empty && error == null));

  MempoolServerState _with({
    NetworkChain? chain,
    bool? Function()? custom,
    bool? refreshing,
    bool adding = false,
    MempoolInput input = MempoolInput.empty,
    MempoolServerInputError? error,
  }) {
    final target = chain ?? this.chain;
    final next = custom == null ? null : custom();
    return MempoolServerState(
      chain: target,
      bitcoin: custom != null && target == NetworkChain.bitcoin
          ? next
          : bitcoin,
      liquid: custom != null && target == NetworkChain.liquid ? next : liquid,
      refreshing: refreshing ?? this.refreshing,
      adding: adding,
      input: input,
      error: error,
    );
  }

  MempoolServerState selectChain(NetworkChain next) =>
      _with(chain: next, refreshing: false);

  MempoolServerState openAdd() =>
      hasCustom || refreshing ? this : _with(adding: true);

  MempoolServerState close() => _with();

  MempoolServerState type(String text) => adding
      ? _with(adding: true, input: MempoolInput.of(text), error: error)
      : this;

  MempoolServerState submit({required bool ssl}) {
    if (!adding || input == MempoolInput.neutral) return this;
    if (input.failure case final failure?) {
      return _with(adding: true, input: input, error: failure);
    }
    return _with(custom: () => ssl);
  }

  MempoolServerState remove() => _with(custom: () => null);

  MempoolServerState startRefresh() => _with(refreshing: true, adding: false);

  MempoolServerState finishRefresh() => _with(refreshing: false);
}
