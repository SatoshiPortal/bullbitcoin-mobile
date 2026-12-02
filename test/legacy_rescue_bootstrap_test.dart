import 'dart:io';

import 'package:bb_mobile/bootstrap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// The documents directory. A null directory throws, so a path the rescue
/// branch was not supposed to request fails the test instead of resolving.
class _Paths {
  _Paths({this.documents, this.documentsFailure});

  final Directory? documents;
  Exception? documentsFailure;
  int calls = 0;

  Future<Directory> documentsDirectory() async {
    calls++;
    if (documentsFailure case final failure?) throw failure;
    final directory = documents;
    if (directory == null) {
      throw StateError('the documents directory must not be requested');
    }
    return directory;
  }
}

/// The step that shows the app and attaches its background work. It is the
/// only place `Bull.startBackgroundWork` is scheduled, so a launch that never
/// happens is a background start that never happens.
class _AppLaunch {
  int calls = 0;

  void call() => calls++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final documents = Directory('/documents');

  test(
    'an admitted rescue takes over startup before the app launches',
    () async {
      final paths = _Paths(documents: documents);
      final logged = <Directory>[];
      final launched = <Widget>[];
      var admitted = 0;
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          admit: () async {
            admitted++;
            return const SizedBox.shrink();
          },
          documentsDirectory: paths.documentsDirectory,
          initializeSupportLogging: (directory) async => logged.add(directory),
          launch: launched.add,
        ),
        prepare: () async {
          prepared++;
          return true;
        },
        launch: appLaunch.call,
      );

      expect(admitted, 1, reason: 'one admission decision per startup');
      expect(paths.calls, 1, reason: 'the rescue opens only its support log');
      expect(logged, [documents]);
      expect(launched, hasLength(1), reason: 'the rescue screen is shown once');
      expect(prepared, 0, reason: 'the wizard and Bull.init never run');
      expect(appLaunch.calls, 0, reason: 'no app launch, no background start');
    },
  );

  test('a documents directory failure never withholds the rescue', () async {
    final paths = _Paths(documentsFailure: Exception('documents unavailable'));
    final launched = <Widget>[];
    var prepared = 0;
    final appLaunch = _AppLaunch();

    await startAppWith(
      admit: () => admitLegacyRescue(
        admit: () async => const SizedBox.shrink(),
        documentsDirectory: paths.documentsDirectory,
        initializeSupportLogging: (directory) async =>
            fail('no support logs without a directory'),
        launch: launched.add,
      ),
      prepare: () async {
        prepared++;
        return true;
      },
      launch: appLaunch.call,
    );

    expect(
      paths.calls,
      1,
      reason: 'the only path the rescue asks for is its support log',
    );
    expect(launched, hasLength(1), reason: 'the rescue still mounts');
    expect(prepared, 0, reason: 'the ordinary startup never resumes');
    expect(appLaunch.calls, 0);
  });

  test('support logging is best effort and never blocks the rescue', () async {
    final paths = _Paths(documents: documents);
    final launched = <Widget>[];

    final rescued = await admitLegacyRescue(
      admit: () async => const SizedBox.shrink(),
      documentsDirectory: paths.documentsDirectory,
      initializeSupportLogging: (directory) async =>
          throw Exception('support logs unavailable'),
      launch: launched.add,
    );

    expect(rescued, isTrue);
    expect(launched, hasLength(1));
  });

  test('an ordinary store continues the ordinary startup untouched', () async {
    final paths = _Paths();
    var prepared = 0;
    final appLaunch = _AppLaunch();

    await startAppWith(
      admit: () => admitLegacyRescue(
        admit: () async => null,
        documentsDirectory: paths.documentsDirectory,
        initializeSupportLogging: (directory) async =>
            fail('support logs must not open'),
      ),
      prepare: () async {
        prepared++;
        return true;
      },
      launch: appLaunch.call,
    );

    expect(paths.calls, 0, reason: 'only the rescue resolves a path');
    expect(prepared, 1, reason: 'the ordinary startup keeps going');
    expect(appLaunch.calls, 1);
  });
}
