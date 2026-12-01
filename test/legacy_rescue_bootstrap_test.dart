import 'dart:io';

import 'package:bb_mobile/bootstrap.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart'
    show
        LegacyRescueFailure,
        LegacyRescuePresence,
        LegacyStoreProblem,
        LegacyStoreUnavailableFailure;

/// The classification production calls into the native plugin. Tests script
/// it: no MethodChannel is installed in this binary.
class _ScriptedProbe {
  _ScriptedProbe(this.result);

  final Result<LegacyRescuePresence, LegacyRescueFailure> result;
  int calls = 0;

  Future<Result<LegacyRescuePresence, LegacyRescueFailure>> inspect() async {
    calls++;
    return result;
  }
}

Future<Result<LegacyRescuePresence, LegacyRescueFailure>> _forbiddenProbe() =>
    throw StateError('the legacy probe must not run');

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
    'an Android legacy candidate takes over startup before the app launches',
    () async {
      final paths = _Paths(documents: documents);
      final probe = _ScriptedProbe(
        const Ok(LegacyRescuePresence.legacyCandidate),
      );
      final logged = <Directory>[];
      var mounted = 0;
      final launched = <Widget>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          initializeSupportLogging: (directory) async => logged.add(directory),
          mountRescue: () {
            mounted++;
            return const SizedBox.shrink();
          },
          launch: launched.add,
        ),
        prepare: () async {
          prepared++;
          return true;
        },
        launch: appLaunch.call,
      );

      expect(probe.calls, 1, reason: 'one read-only inspection per startup');
      expect(paths.calls, 1);
      expect(logged, [documents]);
      expect(mounted, 1);
      expect(launched, hasLength(1), reason: 'the rescue screen is shown once');
      expect(prepared, 0, reason: 'the wizard and Bull.init never run');
      expect(appLaunch.calls, 0, reason: 'no app launch, no background start');
    },
  );

  const failClosed =
      <(String, Result<LegacyRescuePresence, LegacyRescueFailure>)>[
        ('a legacy candidate', Ok(LegacyRescuePresence.legacyCandidate)),
        ('a blocked store', Ok(LegacyRescuePresence.blocked)),
        (
          'a failed inspection',
          Err(LegacyStoreUnavailableFailure(LegacyStoreProblem.unreadable)),
        ),
      ];

  for (final (label, inspection) in failClosed) {
    test('$label fails closed into the rescue', () async {
      final paths = _Paths(documents: documents);
      final probe = _ScriptedProbe(inspection);
      final launched = <Widget>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          initializeSupportLogging: (directory) async {},
          mountRescue: () => const SizedBox.shrink(),
          launch: launched.add,
        ),
        prepare: () async {
          prepared++;
          return true;
        },
        launch: appLaunch.call,
      );

      expect(probe.calls, 1);
      expect(launched, hasLength(1));
      expect(prepared, 0);
      expect(appLaunch.calls, 0);
    });
  }

  test('a thrown inspection failure fails closed into the rescue', () async {
    final paths = _Paths(documents: documents);
    final launched = <Widget>[];

    final rescued = await admitLegacyRescue(
      inspect: () async => throw Exception('inspection unavailable'),
      isAndroid: true,
      documentsDirectory: paths.documentsDirectory,
      initializeSupportLogging: (directory) async {},
      mountRescue: () => const SizedBox.shrink(),
      launch: launched.add,
    );

    expect(rescued, isTrue);
    expect(launched, hasLength(1));
  });

  test('a documents directory failure never withholds the rescue', () async {
    final paths = _Paths(documentsFailure: Exception('documents unavailable'));
    final probe = _ScriptedProbe(
      const Ok(LegacyRescuePresence.legacyCandidate),
    );
    final launched = <Widget>[];
    var prepared = 0;
    final appLaunch = _AppLaunch();

    await startAppWith(
      admit: () => admitLegacyRescue(
        inspect: probe.inspect,
        isAndroid: true,
        documentsDirectory: paths.documentsDirectory,
        initializeSupportLogging: (directory) async =>
            fail('no support logs without a directory'),
        mountRescue: () => const SizedBox.shrink(),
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
    expect(prepared, 0, reason: 'the generic init error path never runs');
    expect(appLaunch.calls, 0);
  });

  test('a normal store continues the ordinary startup untouched', () async {
    final paths = _Paths();
    final probe = _ScriptedProbe(const Ok(LegacyRescuePresence.normal));
    var prepared = 0;
    final appLaunch = _AppLaunch();

    await startAppWith(
      admit: () => admitLegacyRescue(
        inspect: probe.inspect,
        isAndroid: true,
        documentsDirectory: paths.documentsDirectory,
        initializeSupportLogging: (directory) async =>
            fail('support logs must not open'),
        mountRescue: () => fail('the rescue must not mount'),
      ),
      prepare: () async {
        prepared++;
        return true;
      },
      launch: appLaunch.call,
    );

    expect(probe.calls, 1);
    expect(paths.calls, 0, reason: 'only the rescue resolves a path');
    expect(prepared, 1, reason: 'the ordinary startup keeps going');
    expect(appLaunch.calls, 1);
  });

  test('a non-Android platform never probes the legacy store', () async {
    final paths = _Paths();
    var prepared = 0;
    final appLaunch = _AppLaunch();

    await startAppWith(
      admit: () => admitLegacyRescue(
        inspect: _forbiddenProbe,
        isAndroid: false,
        documentsDirectory: paths.documentsDirectory,
        initializeSupportLogging: (directory) async =>
            fail('support logs must not open'),
        mountRescue: () => fail('the rescue must not mount'),
      ),
      prepare: () async {
        prepared++;
        return true;
      },
      launch: appLaunch.call,
    );

    expect(paths.calls, 0);
    expect(prepared, 1);
    expect(appLaunch.calls, 1);
  });

  test('support logging is best effort and never blocks the rescue', () async {
    final paths = _Paths(documents: documents);
    final probe = _ScriptedProbe(
      const Ok(LegacyRescuePresence.legacyCandidate),
    );
    final launched = <Widget>[];

    final rescued = await admitLegacyRescue(
      inspect: probe.inspect,
      isAndroid: true,
      documentsDirectory: paths.documentsDirectory,
      initializeSupportLogging: (directory) async =>
          throw Exception('support logs unavailable'),
      mountRescue: () => const SizedBox.shrink(),
      launch: launched.add,
    );

    expect(rescued, isTrue);
    expect(probe.calls, 1);
    expect(launched, hasLength(1));
  });
}
