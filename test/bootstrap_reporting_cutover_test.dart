import 'dart:io';

import 'package:bb_mobile/init.dart';
import 'package:bb_mobile/locator.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:bull_reporting/bull_reporting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_storage/coordination.dart';
import 'package:legacy_storage/legacy_storage.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:primitives/primitives.dart' show Err, Failure;
import 'package:rust_bindings/rust_bindings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:startup/startup.dart';

final class _Paths extends PathProviderPlatform {
  _Paths(this.root);

  final String root;

  @override
  Future<String> getApplicationDocumentsPath() async => '$root/documents';

  @override
  Future<String> getApplicationSupportPath() async => '$root/support';

  @override
  Future<String> getApplicationCachePath() async => '$root/cache';

  @override
  Future<String> getTemporaryPath() async => '$root/scratch';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('foreground cutover failure never starts reporting from the wizard hint', () async {
    final root = await Directory.systemTemp.createTemp('reporting-cutover-');
    addTearDown(() => root.delete(recursive: true));

    final paths = _Paths(root.path);
    await Directory(await paths.getTemporaryPath()).create();
    final previousPaths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = paths;
    addTearDown(() => PathProviderPlatform.instance = previousPaths);

    final previousLog = log;
    addTearDown(() async {
      if (identical(log, previousLog)) return;
      await log.flush();
      log = Logger.replace(directory: previousLog.dir);
    });
    addTearDown(() => locator.reset());

    PackageInfo.setMockInitialValues(
      appName: 'Bull Bitcoin',
      packageName: 'com.bullbitcoin.mobile',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    SharedPreferences.setMockInitialValues({'error_reporting_consent': true});
    var starts = 0;
    Report.sdkForTesting = (start: (_) async => starts++, close: () async {});
    addTearDown(() async {
      await Report.updateConsent(false);
      Report.sdkForTesting = null;
      Report.fromVersion = null;
      Report.toVersion = null;
      Report.installUuid = null;
      SharedPreferences.setMockInitialValues({});
    });

    // A destination without a cutover marker is rejected before owner import.
    await File(
      '${await paths.getApplicationSupportPath()}/databases/preferences.sqlite',
    ).create(recursive: true);
    final progress = StartupProgressController(mount: (_) {});
    addTearDown(progress.dispose);
    addTearDown(BullSdk.dispose);

    final result = await Bull.init(progress: progress);

    expect(
      result,
      isA<Err<void, Failure>>().having(
        (result) => result.failure,
        'failure',
        isA<LegacyImportUnavailable>(),
      ),
    );
    expect(progress.failureStage, StorageCutoverFailureStage.cutover);
    expect(starts, 0);
    expect(Report.consent, isFalse);
  });
}
