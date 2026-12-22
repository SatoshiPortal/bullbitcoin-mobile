// Conservative navigation pass for the Atlas. Like the navigation spike, read
// call expressions and resolve static route names against the app route table.
// Do not turn ambiguous routes, dynamic callbacks or native UI into fake links.
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:atlas/atlas_navigation.dart';
import 'package:path/path.dart' as p;

import 'atlas_manifest.dart';
import 'atlas_paths.dart';
import 'route_table.dart';

const _sendRoot = 'features/send/lib';
const _broadcastView =
    '$_sendRoot/src/broadcast_signed_tx/presentation/views/broadcast_signed_tx_view.dart';
const _sendRoutes = '$_sendRoot/src/payment/public/send_route.dart';
const _viewsView = 'features/views/lib/src/views_view.dart';
const _exchangeSettingsViews = 'features/bull_exchange/lib/src/settings/views';
const _exchangeSecurityView = '$_exchangeSettingsViews/security_view.dart';
const _exchangeReferralsView = '$_exchangeSettingsViews/referrals_view.dart';
const _showPsbtView =
    'features/signers/lib/src/psbt_flow/show_psbt/show_psbt_view.dart';
const _swapFeature = 'features/swap/lib/src/swap_feature.dart';
const _transactionsNavigation =
    'features/transactions/lib/src/transactions_navigation.dart';
const _receiveNetworkSelection =
    'features/receive/lib/src/widgets/receive_network_selection.dart';

// An anchor identifies a call site, not its destination. Multiple matches are
// intentional uncertainty: splitting an app action must not silently pick one.
const _bindings = <AtlasNavigationAction, _Anchor>{
  AtlasNavigationAction.openSend: (
    file: _sendRoutes,
    owner: 'open',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSilentSend: (
    file: _sendRoutes,
    owner: 'openSilent',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSelectedSend: (
    file: _sendRoutes,
    owner: 'openSelected',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSweep: (
    file: _sendRoutes,
    owner: 'openSweep',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openBroadcast: (
    file: 'features/settings/lib/src/settings_item.dart',
    owner: 'SettingsItemId.broadcastTransaction',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.scanBroadcastQr: (
    file: _broadcastView,
    owner: 'onCamera',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.scanBroadcastNfc: (
    file: _broadcastView,
    owner: 'onScanPushTx',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.readColdcardNfc: (
    file: _broadcastView,
    owner: 'onNfc',
    call: 'showReadNfc',
  ),
  AtlasNavigationAction.scanRecipientQr: (
    file: '$_sendRoot/src/payment/views/send_view.dart',
    owner: 'AddressField',
    call: 'push',
  ),
  AtlasNavigationAction.consolidate: (
    file: '$_sendRoot/src/payment/views/send_payment_binding.dart',
    owner: 'onConsolidate',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.accelerate: (
    file: '$_sendRoot/src/replace_by_fee/router.dart',
    owner: 'openForTransaction',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.finishSend: (
    file: 'lib/router.dart',
    owner: 'goToWalletHome',
    call: 'goNamed',
  ),
  AtlasNavigationAction.finishImport: (
    file: 'lib/locator.dart',
    owner: 'onImported',
    call: 'goNamed',
  ),
  AtlasNavigationAction.readImportColdcardNfc: (
    file: 'features/wallet_import/lib/src/views/import_coldcard_view.dart',
    owner: 'ImportColdcardView',
    call: 'showReadNfc',
  ),
  AtlasNavigationAction.openSpSettings: (
    file: 'features/silent/lib/src/views/sp_wallet_detail_view.dart',
    owner: 'onSettings',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSpCoins: (
    file: 'features/silent/lib/src/views/sp_wallet_detail_view.dart',
    owner: 'onCoins',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSpScan: (
    file: 'features/silent/lib/src/views/sp_wallet_detail_view.dart',
    owner: 'onScan',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSpHeaderValidation: (
    file: 'features/silent/lib/src/views/sp_wallet_detail_view.dart',
    owner: 'onHeaderValidation',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSpReceive: (
    file: 'features/silent/lib/src/views/sp_wallet_detail_view.dart',
    owner: 'onReceive',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSwapRestore: (
    file: _swapFeature,
    owner: 'openRestore',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openSwapRescue: (
    file: _swapFeature,
    owner: 'openRescue',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openAutoSwapEditor: (
    file: _swapFeature,
    owner: 'openAutoSwapEditor',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.confirmSwap: (
    file: 'features/swap/lib/src/swap_router.dart',
    owner: 'listener',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.nameView: (
    file: _viewsView,
    owner: '_askName',
    call: 'show',
  ),
  AtlasNavigationAction.confirmViewDelete: (
    file: _viewsView,
    owner: '_confirmDelete',
    call: 'show',
  ),
  AtlasNavigationAction.openExchangeSecuritySettings: (
    file: _exchangeSecurityView,
    owner: 'onAccessSettings',
    call: 'push',
  ),
  AtlasNavigationAction.openExchangeReferralMission: (
    file: _exchangeReferralsView,
    owner: 'onMission',
    call: 'launchUrl',
  ),
  // The NFC write and the device instructions are callbacks, not route or
  // overlay calls, so the scan leaves them unresolved on purpose.
  AtlasNavigationAction.writeSignerNfc: (
    file: _showPsbtView,
    owner: 'build',
    call: 'writeNfc',
  ),
  AtlasNavigationAction.showSignerInstructions: (
    file: _showPsbtView,
    owner: 'build',
    call: 'instructions',
  ),
  AtlasNavigationAction.openTransactionDetails: (
    file: _transactionsNavigation,
    owner: '_openWalletDetails',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openOrderDetails: (
    file: _transactionsNavigation,
    owner: '_openOrderDetails',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.askAboutOrder: (
    file: 'features/bull_exchange/lib/src/support_chat/exchange_support_chat_navigation.dart',
    owner: 'open',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openReceive: (
    file: 'features/receive/lib/routes.dart',
    owner: 'open',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openBuy: (
    file: 'lib/locator.dart',
    owner: 'openBuy',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openReceiveBitcoin: (
    file: _receiveNetworkSelection,
    owner: '_openBitcoin',
    call: 'replaceNamed',
  ),
  AtlasNavigationAction.openReceiveLightning: (
    file: _receiveNetworkSelection,
    owner: '_openLightning',
    call: 'replaceNamed',
  ),
  AtlasNavigationAction.openReceiveLiquid: (
    file: _receiveNetworkSelection,
    owner: '_openLiquid',
    call: 'replaceNamed',
  ),
  AtlasNavigationAction.continueReceiveLightning: (
    file: 'features/receive/lib/src/receive_router.dart',
    owner: 'onContinueNavigation',
    call: 'pushNamed',
  ),
  AtlasNavigationAction.openReceivePayjoinSettings: (
    file: 'lib/locator.dart',
    owner: 'openPayjoinSettings',
    call: 'pushNamed',
  ),
};

typedef _Anchor = ({String file, String owner, String call});

const _routeMethods = {
  'pushNamed',
  'pushReplacementNamed',
  'replaceNamed',
  'goNamed',
  'push',
  'pushReplacement',
  'replace',
  'go',
};

const _overlayMethods = {
  'showDialog',
  'showModalBottomSheet',
  'showGeneralDialog',
  'showReadNfc',
  'launchUrl',
};

typedef _Site = ({
  String file,
  int line,
  String method,
  Expression? target,
  String? receiver,
  List<String> owners,
});

const _unresolved = (
  kind: AtlasNavigationKind.unavailable,
  status: AtlasNavigationStatus.unresolved,
  target: null,
);

const _ambiguous = (
  kind: AtlasNavigationKind.unavailable,
  status: AtlasNavigationStatus.ambiguous,
  target: null,
);

const _notFramed = (
  kind: AtlasNavigationKind.unavailable,
  status: AtlasNavigationStatus.notFramed,
  target: null,
);

bool _appSource(String relative) {
  final parts = p.posix.split(relative);
  return (parts.first == 'lib' ||
          (parts.length > 2 &&
              parts.first == 'features' &&
              parts[2] == 'lib')) &&
      !parts.contains('generated') &&
      relative.endsWith('.dart') &&
      !const [
        '.g.dart',
        '.freezed.dart',
        '.gr.dart',
        '.mocks.dart',
      ].any(relative.endsWith);
}

/// The `static const` strings of the app, by `Owner.name`: a route named
/// through one is as static as a literal.
final _staticStrings = <String, String>{};

final class _Calls extends RecursiveAstVisitor<void> {
  final String file;
  final CompilationUnit unit;
  final List<_Site> sites;
  final Map<String, List<Map<String, String?>>> enums;
  final Map<String, String> constants;

  _Calls(this.file, this.unit, this.sites, this.enums, [Map<String, String>? c])
    : constants = c ?? {};

  @override
  void visitTopLevelVariableDeclaration(TopLevelVariableDeclaration node) {
    if (node.variables.isConst) {
      for (final variable in node.variables.variables) {
        if (variable.initializer case final StringLiteral literal) {
          final value = literal.stringValue;
          if (value != null) constants[variable.name.lexeme] = value;
        }
      }
    }
    super.visitTopLevelVariableDeclaration(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    // A constant also records its `routeName` when the enum declares that
    // field, which is the first string passed to the constant.
    final hasRouteName = node.body.members.any(
      (member) =>
          member is FieldDeclaration &&
          member.fields.variables.any(
            (variable) => variable.name.lexeme == 'routeName',
          ),
    );
    (enums[node.namePart.typeName.lexeme] ??= []).add({
      for (final constant in node.body.constants)
        constant.name.lexeme: hasRouteName
            ? switch (constant.arguments?.argumentList.arguments.firstOrNull) {
                final StringLiteral literal => literal.stringValue,
                _ => null,
              }
            : null,
    });
    super.visitEnumDeclaration(node);
  }

  @override
  void visitFieldDeclaration(FieldDeclaration node) {
    final owner = node.parent?.parent;
    if (node.isStatic && node.fields.isConst && owner is ClassDeclaration) {
      for (final variable in node.fields.variables) {
        if (variable.initializer case StringLiteral(:final stringValue?)) {
          _staticStrings['${owner.namePart.typeName.lexeme}.${variable.name.lexeme}'] =
              stringValue;
        }
      }
    }
    super.visitFieldDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final method = node.methodName.name;
    final receiver = node.target?.toSource();
    final overlay =
        _overlayMethods.contains(method) ||
        (method == 'show' &&
            const {'BullBottomSheet', 'NfcSessionSheet'}.contains(receiver));
    if (overlay || _routeMethods.contains(method)) {
      final owners = <String>[];
      for (var parent = node.parent; parent != null; parent = parent.parent) {
        switch (parent) {
          case NamedArgument(:final name):
            owners.add(name.lexeme);
          case MethodDeclaration(:final name):
            owners.add(name.lexeme);
          case FunctionDeclaration(:final name)
              when parent.parent is CompilationUnit:
            owners.add(name.lexeme);
          case ClassDeclaration():
            owners.add(parent.namePart.typeName.lexeme);
          case InstanceCreationExpression():
            for (final argument
                in parent.argumentList.arguments.whereType<NamedArgument>()) {
              if (argument.name.lexeme == 'id') {
                owners.add(argument.argumentExpression.toSource());
              }
            }
          case MethodInvocation(
            target: null,
            methodName: SimpleIdentifier(name: 'SettingsItem'),
          ):
            for (final argument
                in parent.argumentList.arguments.whereType<NamedArgument>()) {
              if (argument.name.lexeme == 'id') {
                owners.add(argument.argumentExpression.toSource());
              }
            }
          default:
            break;
        }
      }
      sites.add((
        file: file,
        line: unit.lineInfo.getLocation(node.offset).lineNumber,
        method: method,
        target: node.argumentList.arguments.whereType<Expression>().firstOrNull,
        receiver: receiver,
        owners: owners,
      ));
    }
    super.visitMethodInvocation(node);
  }
}

/// Both the app route declaration and exactly one covered manifest entry
/// must agree. The scanner does not use line numbers to join them.
AtlasNavigationEdge resolveAtlasRouteTarget({
  required String target,
  required bool named,
  required AtlasNavigationKind kind,
  required List<AtlasRouteEntry> routes,
  required List<AtlasManifestEntry> entries,
}) {
  final matches = {
    for (final route in routes)
      if (named ? route.name == target : route.path == target) route.identity,
  };
  if (matches.length > 1) return _ambiguous;
  final candidates = entries.where((entry) {
    if (entry.kind != 'route' || entry.path == null) return false;
    if (named ? entry.name != target : entry.path != target) return false;
    final name = entry.name ?? '';
    final segments = entry.path?.split('/') ?? [];
    return matches.contains('$name\u0000${entry.path}') ||
        (named &&
            segments.isNotEmpty &&
            matches.contains('$name\u0000${segments.last}'));
  }).toList();
  if (candidates.length > 1) return _ambiguous;
  if (candidates.isEmpty) return matches.isEmpty ? _unresolved : _notFramed;
  final entry = candidates.single;
  if (entry.status != 'covered') return _notFramed;
  return (kind: kind, status: AtlasNavigationStatus.resolved, target: entry.id);
}

String? _staticName(
  Expression? target,
  Map<String, List<Map<String, String?>>> enums,
  Map<String, String> constants,
  List<String> owners,
) {
  if (target is StringLiteral) return target.stringValue;
  // A route name held by a constant of the same library is as static as a
  // literal, and the app declares its swap route names that way.
  if (target is SimpleIdentifier) {
    final constant = constants[target.name];
    if (constant != null) return constant;
  }
  final source = target?.toSource();
  if (source == null) return null;
  if (target is Identifier) {
    final named = _staticStrings[source];
    if (named != null) return named;
    for (final owner in owners) {
      final inOwner = _staticStrings['$owner.$source'];
      if (inOwner != null) return inOwner;
    }
  }
  final match = RegExp(r'^(?:\w+\.)?(\w+)\.(\w+)\.(name|routeName)$')
      .firstMatch(source);
  if (match == null) return null;
  final value = match[2];
  return switch (enums[match[1]]) {
    [final constants] when constants.containsKey(value) =>
      match[3] == 'name' ? value : constants[value],
    _ => null,
  };
}

AtlasNavigationEdge _resolve(
  _Site site,
  List<_Site> sites,
  Map<String, List<Map<String, String?>>> enums,
  Map<String, Map<String, String>> constants,
  List<AtlasRouteEntry> routes,
  List<AtlasManifestEntry> entries,
) {
  if (site.receiver == 'NfcBottomSheet' && site.method == 'showReadNfc') {
    final overlay = sites.where(
      (canOpen) =>
          canOpen.file == 'features/scanning/lib/src/nfc_bottom_sheet.dart' &&
          canOpen.owners.contains('_runWithNfcSession') &&
          canOpen.receiver == 'NfcSessionSheet' &&
          canOpen.method == 'show',
    );
    if (overlay.length > 1) return _ambiguous;
    if (overlay.isEmpty) return _unresolved;
    return (
      kind: AtlasNavigationKind.overlay,
      status: AtlasNavigationStatus.resolved,
      target: 'NfcSessionSheet',
    );
  }
  if (site.target case InstanceCreationExpression(:final constructorName)
      when constructorName.type.name.lexeme.endsWith('PageRoute')) {
    return _notFramed;
  }
  if (site.target case MethodInvocation(target: null, :final methodName)
      when const {
        'MaterialPageRoute',
        'CupertinoPageRoute',
      }.contains(methodName.name)) {
    return _notFramed;
  }
  if (!_routeMethods.contains(site.method)) return _notFramed;
  final named = site.method.endsWith('Named');
  final target = _staticName(
    site.target,
    enums,
    constants[site.file] ?? {},
    site.owners,
  );
  if (target == null) return _unresolved;
  return resolveAtlasRouteTarget(
    target: target,
    named: named,
    kind: switch (site.method) {
      'go' || 'goNamed' => AtlasNavigationKind.go,
      final method
          when method.startsWith('push') && !method.contains('Replacement') =>
        AtlasNavigationKind.push,
      _ => AtlasNavigationKind.replace,
    },
    routes: routes,
    entries: entries,
  );
}

String get atlasNavigationPath =>
    p.join(atlasRepositoryRoot, 'packages/atlas/lib/atlas_navigation.g.dart');

void main(List<String> args) {
  final generated = buildAtlasNavigation(report: stdout.writeln);
  final file = File(atlasNavigationPath);
  if (file.existsSync() && file.readAsStringSync() == generated) return;
  if (args.contains('--check')) {
    stderr.writeln('Atlas navigation is stale. Run make atlas-graph.');
    exitCode = 1;
    return;
  }
  file.writeAsStringSync(generated);
}

/// Lists the owners enclosing each route or overlay call of [source].
///
/// Only top-level functions own a call: a function declared inside another
/// one is not a binding target.
List<List<String>> navigationCallOwners(String source) {
  const path = 'lib/probe.dart';
  final unit = parseString(content: source, path: path).unit;
  final sites = <_Site>[];
  unit.accept(_Calls(path, unit, sites, {}));
  return [for (final site in sites) site.owners];
}

String buildAtlasNavigation({void Function(String)? report}) {
  final root = atlasRepositoryRoot;
  final routes = scanRouteTable();
  final entries = loadAtlasManifest(atlasManifestPath).entries;
  final sites = <_Site>[];
  final enums = <String, List<Map<String, String?>>>{};
  final constants = <String, Map<String, String>>{};
  final sources = [
    for (final source in routeRoots)
      for (final entity in Directory(
        p.join(root, source),
      ).listSync(recursive: true, followLinks: false))
        if (entity is File)
          p.posix.joinAll(p.split(p.relative(entity.path, from: root))),
  ]..sort();
  for (final file in sources.where(_appSource)) {
    final unit = parseString(
      content: File(p.join(root, file)).readAsStringSync(),
      path: file,
    ).unit;
    unit.accept(_Calls(file, unit, sites, enums, constants[file] = {}));
  }
  final bySite = {
    for (final site in sites)
      site: _resolve(site, sites, enums, constants, routes, entries),
  };
  final output = StringBuffer('''
// Generated by make atlas-graph. Do not edit.
import 'package:atlas/atlas_navigation.dart';

const atlasNavigation = <AtlasNavigationAction, AtlasNavigationEdge>{
''');
  for (final action in AtlasNavigationAction.values) {
    final anchor = _bindings[action];
    final candidates = bySite.entries.where((entry) {
      final site = entry.key;
      return anchor != null &&
          site.file == anchor.file &&
          site.method == anchor.call &&
          site.owners.contains(anchor.owner);
    }).toList();
    final result = switch (candidates) {
      [] => _unresolved,
      [final candidate] => candidate.value,
      _ => _ambiguous,
    };
    output.writeln(
      '  AtlasNavigationAction.${action.name}: ${_literal(result)},',
    );
    report?.call(
      '${action.name}: ${result.status.name} ${result.target ?? '-'}',
    );
  }
  output.writeln('};');
  for (final status in AtlasNavigationStatus.values) {
    report?.call(
      '${status.name}: ${bySite.values.where((edge) => edge.status == status).length}',
    );
  }
  return output.toString();
}

String _literal(AtlasNavigationEdge edge) =>
    '(kind: AtlasNavigationKind.${edge.kind.name}, status: AtlasNavigationStatus.${edge.status.name}, target: ${jsonEncode(edge.target)})';
