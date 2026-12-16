import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../tool/atlas_paths.dart';

/// Infrastructure files inside `lib/frames/pages/` that host the nested router
/// or the page-frame registry rather than a screen fixture.
const Set<String> _excludedInfrastructureFiles = {
  'atlas_navigable_frame.dart',
  'atlas_pages.dart',
};

/// Base classes that indicate a private visual widget or painter defined inside
/// an atlas page frame.
const Set<String> _forbiddenPrivateSuperclasses = {
  'CustomPainter',
  'StatefulWidget',
  'StatelessWidget',
};

/// Flutter layout and drawing widgets that belong in `package:bull_ui/pages.dart`
/// rather than in an atlas page frame.
///
/// A thin page frame only instantiates its `bull_ui` page with deterministic
/// fixture data and callbacks; composing scaffolds, boxes, text, icons, images,
/// lists or custom painters in Atlas lets the catalog drift from the app.
const Set<String> _forbiddenDirectWidgets = {
  'Align',
  'Center',
  'Column',
  'Container',
  'CustomPaint',
  'DecoratedBox',
  'Expanded',
  'Flexible',
  'Icon',
  'Image',
  'ListView',
  'Padding',
  'Positioned',
  'Row',
  'Scaffold',
  'SelectableText',
  'SingleChildScrollView',
  'SizedBox',
  'Stack',
  'Text',
  'Wrap',
};

/// Static helper calls on forbidden widget classes (such as `Scaffold.of` or
/// `Scaffold.maybeOf`) that are lookups rather than widget instantiations.
const Set<String> _ignoredStaticLookups = {'maybeOf', 'of'};

typedef _Violation = (String file, String symbol, String rule);

/// Existing private-visual debt in `packages/atlas/lib/frames/pages/`.
///
/// This baseline may only shrink:
/// - Adding a new private visual widget or direct layout/drawing widget fails
///   the test.
/// - Removing an existing violation also fails until its entry is deleted from
///   this set.
const Set<_Violation> _allowedViolations = {
  ('accounts_addresses_frame.dart', 'Align', 'direct-layout-widget'),
  (
    'accounts_addresses_frame.dart',
    '_AddressesFixture',
    'private-visual-class',
  ),
  ('activity_exchange_frame.dart', '_ExchangeFixture', 'private-visual-class'),
  ('activity_export_frame.dart', '_ExportFixture', 'private-visual-class'),
  ('activity_pending_frame.dart', '_PendingFixture', 'private-visual-class'),
  (
    'activity_transaction_details_frame.dart',
    '_TransactionFixture',
    'private-visual-class',
  ),
  ('ark_frame.dart', '_ArkFixture', 'private-visual-class'),
  ('autoswap_settings_frame.dart', 'Column', 'direct-layout-widget'),
  (
    'autoswap_settings_frame.dart',
    '_AutoSwapSettingsFixture',
    'private-visual-class',
  ),
  ('backup_physical_test_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('backup_physical_test_frame.dart', 'Text', 'direct-layout-widget'),
  ('backup_recoverbull_frame.dart', '_SettingsFixture', 'private-visual-class'),
  ('coins_frame.dart', '_CoinsFixture', 'private-visual-class'),
  ('exchange_dashboard_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('exchange_dashboard_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'Row', 'direct-layout-widget'),
  ('exchange_default_wallets_frame.dart', 'SizedBox', 'direct-layout-widget'),
  (
    'exchange_default_wallets_frame.dart',
    '_DemoWalletField',
    'private-visual-class',
  ),
  ('exchange_kyc_frame.dart', 'Center', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', 'Text', 'direct-layout-widget'),
  ('exchange_kyc_frame.dart', '_KycPreviewPage', 'private-visual-class'),
  ('exchange_settings_frame.dart', 'Column', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Padding', 'direct-layout-widget'),
  ('exchange_settings_frame.dart', 'Row', 'direct-layout-widget'),
  (
    'import_hardware_frame.dart',
    '_ImportHardwareFixture',
    'private-visual-class',
  ),
  ('import_home_frame.dart', '_ImportHomeFixture', 'private-visual-class'),
  ('import_mnemonic_frame.dart', 'Column', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Container', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Expanded', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'ListView', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Padding', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', 'Row', 'direct-layout-widget'),
  ('import_mnemonic_frame.dart', '_MnemonicFixture', 'private-visual-class'),
  (
    'import_script_type_frame.dart',
    '_ScriptTypeFixture',
    'private-visual-class',
  ),
  ('import_watch_only_frame.dart', '_WatchOnlyFixture', 'private-visual-class'),
  ('onboarding_physical_recovery_frame.dart', 'Column', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    'Container',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'Expanded',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'Padding',
    'direct-layout-widget',
  ),
  ('onboarding_physical_recovery_frame.dart', 'Row', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    'SingleChildScrollView',
    'direct-layout-widget',
  ),
  (
    'onboarding_physical_recovery_frame.dart',
    'SizedBox',
    'direct-layout-widget',
  ),
  ('onboarding_physical_recovery_frame.dart', 'Text', 'direct-layout-widget'),
  (
    'onboarding_physical_recovery_frame.dart',
    '_RecoveryFormFixture',
    'private-visual-class',
  ),
  ('pin_settings_frame.dart', '_PinSettingsFixture', 'private-visual-class'),
  ('pin_unlock_frame.dart', '_UnlockFixture', 'private-visual-class'),
  (
    'receive_lightning_qr_frame.dart',
    '_LightningQrFixture',
    'private-visual-class',
  ),
  ('receive_liquid_frame.dart', '_LiquidFixture', 'private-visual-class'),
  ('scan_watch_only_frame.dart', 'Center', 'direct-layout-widget'),
  ('scan_watch_only_frame.dart', '_ScannerFixture', 'private-visual-class'),
  ('send_broadcast_frame.dart', '_BroadcastFixture', 'private-visual-class'),
  ('send_broadcast_scan_nfc_frame.dart', 'Center', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Column', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Icon', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', 'Text', 'direct-layout-widget'),
  ('send_broadcast_scan_nfc_frame.dart', '_NfcFixture', 'private-visual-class'),
  ('send_broadcast_scan_qr_frame.dart', 'Center', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', 'Container', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', 'Text', 'direct-layout-widget'),
  ('send_broadcast_scan_qr_frame.dart', '_QrFixture', 'private-visual-class'),
  (
    'send_consolidation_frame.dart',
    '_ConsolidationFixture',
    'private-visual-class',
  ),
  ('send_replace_by_fee_frame.dart', 'Column', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Icon', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Padding', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Row', 'direct-layout-widget'),
  ('send_replace_by_fee_frame.dart', 'Text', 'direct-layout-widget'),
  (
    'send_replace_by_fee_frame.dart',
    '_ReplaceByFeeFixture',
    'private-visual-class',
  ),
  ('settings_app_frame.dart', '_AppSettingsFixture', 'private-visual-class'),
  ('settings_app_frame.dart', '_ExampleSwitch', 'private-visual-class'),
  ('settings_logs_frame.dart', 'ListView', 'direct-layout-widget'),
  ('settings_logs_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('settings_logs_frame.dart', '_LogsFixture', 'private-visual-class'),
  (
    'settings_payjoin_advanced_frame.dart',
    '_AdvancedFixture',
    'private-visual-class',
  ),
  ('settings_payjoin_frame.dart', '_PayjoinFixture', 'private-visual-class'),
  (
    'settings_permissions_frame.dart',
    '_PermissionsFixture',
    'private-visual-class',
  ),
  ('settings_quick_actions_frame.dart', 'Container', 'direct-layout-widget'),
  ('settings_quick_actions_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('settings_server_fixture.dart', 'Padding', 'direct-layout-widget'),
  ('settings_server_fixture.dart', 'Text', 'direct-layout-widget'),
  ('settings_service_status_frame.dart', 'Center', 'direct-layout-widget'),
  ('settings_service_status_frame.dart', 'SizedBox', 'direct-layout-widget'),
  (
    'settings_service_status_frame.dart',
    '_ServiceFixture',
    'private-visual-class',
  ),
  ('settings_tor_frame.dart', 'Column', 'direct-layout-widget'),
  ('settings_tor_frame.dart', '_TorFixture', 'private-visual-class'),
  ('signers_fixture.dart', 'Column', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Expanded', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Row', 'direct-layout-widget'),
  ('signers_fixture.dart', 'Text', 'direct-layout-widget'),
  ('signers_show_psbt_frame.dart', 'Column', 'direct-layout-widget'),
  ('sp_receive_frame.dart', '_SpReceiveFixture', 'private-visual-class'),
  ('sp_settings_frame.dart', '_SpSettingsFixture', 'private-visual-class'),
  ('sp_setup_frame.dart', 'Column', 'direct-layout-widget'),
  ('sp_setup_frame.dart', 'Text', 'direct-layout-widget'),
  ('sp_setup_frame.dart', '_SpSetupFixture', 'private-visual-class'),
  ('sp_transaction_frame.dart', 'SelectableText', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', 'Text', 'direct-layout-widget'),
  ('sp_wallet_detail_frame.dart', '_SpWalletFixture', 'private-visual-class'),
  ('swap_confirm_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('swap_frame.dart', 'Column', 'direct-layout-widget'),
  ('swap_frame.dart', 'Padding', 'direct-layout-widget'),
  ('swap_frame.dart', '_SwapFixture', 'private-visual-class'),
  ('swap_rescue_frame.dart', '_SwapRescueFixture', 'private-visual-class'),
  ('swap_settings_frame.dart', 'Column', 'direct-layout-widget'),
  ('swap_settings_frame.dart', '_SwapSettingsFixture', 'private-visual-class'),
  ('tools_fee_source_frame.dart', '_FeeSourceFixture', 'private-visual-class'),
  ('tools_map_frame.dart', 'Align', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'CustomPaint', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Icon', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Padding', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('tools_map_frame.dart', 'Stack', 'direct-layout-widget'),
  ('tools_map_frame.dart', '_Blocks', 'private-visual-class'),
  ('tools_map_frame.dart', '_OfflineMap', 'private-visual-class'),
  (
    'tools_price_history_frame.dart',
    '_PriceHistoryFixture',
    'private-visual-class',
  ),
  (
    'transaction_history_frame.dart',
    '_TransactionHistoryFixture',
    'private-visual-class',
  ),
  ('wallet_detail_frame.dart', 'Padding', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', 'SizedBox', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', 'Text', 'direct-layout-widget'),
  ('wallet_detail_frame.dart', '_WalletDetailFixture', 'private-visual-class'),
  ('wallet_home_frame.dart', 'Scaffold', 'direct-layout-widget'),
  ('wallet_home_frame.dart', 'SizedBox', 'direct-layout-widget'),
};

void main() {
  test('the guard flags named constructors of forbidden widgets', () {
    final found = _violationsIn('''
Widget shrink() => const SizedBox.shrink();
Widget rich() => const Text.rich(TextSpan(text: 'rich'));
Widget fill(Widget child) => const Positioned.fill(child: child);
''', file: 'sample_frame.dart');

    expect(found, {
      ('sample_frame.dart', 'Positioned', 'direct-layout-widget'),
      ('sample_frame.dart', 'SizedBox', 'direct-layout-widget'),
      ('sample_frame.dart', 'Text', 'direct-layout-widget'),
    });
  });

  test(
    'page frames do not introduce private visuals or direct layout widgets',
    () {
      final pagesDir = Directory(
        p.join(
          atlasRepositoryRoot,
          'packages',
          'atlas',
          'lib',
          'frames',
          'pages',
        ),
      );
      expect(pagesDir.existsSync(), isTrue, reason: pagesDir.path);

      final dartFiles =
          pagesDir
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));

      final found = <_Violation>{};
      for (final file in dartFiles) {
        final relative = p.posix.joinAll(
          p.split(p.relative(file.path, from: pagesDir.path)),
        );
        if (_excludedInfrastructureFiles.contains(relative)) continue;

        found.addAll(_violationsIn(file.readAsStringSync(), file: relative));
      }

      final unexpected = found.difference(_allowedViolations).toList()
        ..sort(_compareViolations);
      final obsolete = _allowedViolations.difference(found).toList()
        ..sort(_compareViolations);

      expect(
        unexpected,
        isEmpty,
        reason:
            'New private visual constructions in packages/atlas/lib/frames/pages/ '
            'are forbidden. Move the presentation into package:bull_ui/pages.dart '
            'instead of adding layout/drawing widgets or private widgets in Atlas:\n'
            '${unexpected.map(_formatViolation).join('\n')}',
      );
      expect(
        obsolete,
        isEmpty,
        reason:
            'These baseline violations were fixed — remove them from '
            '_allowedViolations in packages/atlas/test/atlas_thin_frames_test.dart '
            'so the debt list can only shrink:\n'
            '${obsolete.map(_formatViolation).join('\n')}',
      );
    },
  );
}

int _compareViolations(_Violation a, _Violation b) {
  final byFile = a.$1.compareTo(b.$1);
  if (byFile != 0) return byFile;
  final byRule = a.$3.compareTo(b.$3);
  if (byRule != 0) return byRule;
  return a.$2.compareTo(b.$2);
}

String _formatViolation(_Violation v) => "  ('${v.$1}', '${v.$2}', '${v.$3}'),";

/// Violations found in the unresolved AST of [content], attributed to [file].
Set<_Violation> _violationsIn(String content, {required String file}) {
  final unit = parseString(
    content: content,
    path: file,
    throwIfDiagnostics: false,
  ).unit;
  final found = <_Violation>{};
  unit.visitChildren(_PrivateVisualVisitor(file, found));
  return found;
}

class _PrivateVisualVisitor extends RecursiveAstVisitor<void> {
  final String _file;
  final Set<_Violation> _violations;

  _PrivateVisualVisitor(this._file, this._violations);

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final name = node.namePart.typeName.lexeme;
    if (name.startsWith('_')) {
      final superclass = node.extendsClause?.superclass.name.lexeme;
      if (superclass != null &&
          _forbiddenPrivateSuperclasses.contains(superclass)) {
        _violations.add((_file, name, 'private-visual-class'));
      }
    }
    super.visitClassDeclaration(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.type;
    // An explicit `const X.named(...)` is an instance creation whose type is
    // unresolved: the parser keeps `X` as the import prefix and the constructor
    // name as `type.name`. A real import prefix never matches the forbidden
    // widget list, so checking both is unambiguous.
    final prefix = type.importPrefix?.name.lexeme;
    for (final name in [type.name.lexeme, ?prefix]) {
      if (_forbiddenDirectWidgets.contains(name)) {
        _violations.add((_file, name, 'direct-layout-widget'));
      }
    }
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    final target = node.target;
    if (target == null) {
      final name = node.methodName.name;
      if (_forbiddenDirectWidgets.contains(name)) {
        _violations.add((_file, name, 'direct-layout-widget'));
      }
    } else if (target is SimpleIdentifier &&
        _forbiddenDirectWidgets.contains(target.name) &&
        !_ignoredStaticLookups.contains(node.methodName.name)) {
      _violations.add((_file, target.name, 'direct-layout-widget'));
    }
    super.visitMethodInvocation(node);
  }
}
