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

/// Application directories. A null directory throws, so a path the rescue
/// branch was not supposed to request fails the test instead of resolving.
/// [documentsFailure] and [supportFailure] script a resolver that cannot answer,
/// as the platform does on a device whose storage is unavailable.
class _Paths {
  _Paths({
    this.documents,
    this.support,
    this.documentsFailure,
    this.supportFailure,
  });

  final Directory? documents;
  final Directory? support;
  Exception? documentsFailure;
  Exception? supportFailure;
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

  Future<Directory> supportDirectory() async {
    calls++;
    if (supportFailure case final failure?) throw failure;
    final directory = support;
    if (directory == null) {
      throw StateError('the support directory must not be requested');
    }
    return directory;
  }
}

/// The terminal screen a non-normal store reaches when a directory it needs
/// cannot be resolved. It depends on no directory and offers retry only.
class _UnavailableRescue extends StatelessWidget {
  const _UnavailableRescue({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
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
  final support = Directory('/support');

  test(
    'an Android legacy candidate takes over startup before the app launches',
    () async {
      final paths = _Paths(documents: documents, support: support);
      final probe = _ScriptedProbe(
        const Ok(LegacyRescuePresence.legacyCandidate),
      );
      final logged = <Directory>[];
      final mounted = <(Directory, Directory)>[];
      final launched = <Widget>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          supportDirectory: paths.supportDirectory,
          initializeSupportLogging: (directory) async => logged.add(directory),
          mountRescue: (documents, support) {
            mounted.add((documents, support));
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
      expect(paths.calls, 2);
      expect(logged, [documents]);
      expect(mounted, [(documents, support)]);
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
      final paths = _Paths(documents: documents, support: support);
      final probe = _ScriptedProbe(inspection);
      final launched = <Widget>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          supportDirectory: paths.supportDirectory,
          initializeSupportLogging: (directory) async {},
          mountRescue: (documents, support) => const SizedBox.shrink(),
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

  test(
    'a documents directory failure stays in the rescue terminal screen',
    () async {
      final paths = _Paths(
        documentsFailure: Exception('documents unavailable'),
      );
      final probe = _ScriptedProbe(
        const Ok(LegacyRescuePresence.legacyCandidate),
      );
      final launched = <Widget>[];
      final unavailable = <_UnavailableRescue>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          supportDirectory: paths.supportDirectory,
          initializeSupportLogging: (directory) async =>
              fail('no support logs without a directory'),
          mountRescue: (documents, support) =>
              fail('the rescue cannot open without its paths'),
          mountRescueUnavailable: (onRetry) {
            final screen = _UnavailableRescue(onRetry: onRetry);
            unavailable.add(screen);
            return screen;
          },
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
        reason: 'nothing resolves support without documents',
      );
      expect(unavailable, hasLength(1));
      expect(launched, [unavailable.single]);
      expect(prepared, 0, reason: 'the generic init error path never runs');
      expect(appLaunch.calls, 0);
    },
  );

  test(
    'a support directory failure stays in the rescue terminal screen',
    () async {
      final paths = _Paths(
        documents: documents,
        supportFailure: Exception('support unavailable'),
      );
      final probe = _ScriptedProbe(const Ok(LegacyRescuePresence.blocked));
      final launched = <Widget>[];
      final unavailable = <_UnavailableRescue>[];
      var prepared = 0;
      final appLaunch = _AppLaunch();

      await startAppWith(
        admit: () => admitLegacyRescue(
          inspect: probe.inspect,
          isAndroid: true,
          documentsDirectory: paths.documentsDirectory,
          supportDirectory: paths.supportDirectory,
          initializeSupportLogging: (directory) async =>
              fail('no support logs without a directory'),
          mountRescue: (documents, support) =>
              fail('the rescue cannot open without its paths'),
          mountRescueUnavailable: (onRetry) {
            final screen = _UnavailableRescue(onRetry: onRetry);
            unavailable.add(screen);
            return screen;
          },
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
        2,
        reason: 'both resolvers are attempted independently',
      );
      expect(unavailable, hasLength(1));
      expect(launched, [unavailable.single]);
      expect(prepared, 0);
      expect(appLaunch.calls, 0);
    },
  );

  test('a failed directory resolution retries into the rescue', () async {
    final paths = _Paths(
      documents: documents,
      support: support,
      documentsFailure: Exception('documents unavailable'),
    );
    final probe = _ScriptedProbe(
      const Ok(LegacyRescuePresence.legacyCandidate),
    );
    final launched = <Widget>[];
    final unavailable = <_UnavailableRescue>[];
    final mounted = <(Directory, Directory)>[];

    final startup = startAppWith(
      admit: () => admitLegacyRescue(
        inspect: probe.inspect,
        isAndroid: true,
        documentsDirectory: paths.documentsDirectory,
        supportDirectory: paths.supportDirectory,
        initializeSupportLogging: (directory) async {},
        mountRescue: (documents, support) {
          mounted.add((documents, support));
          return const SizedBox.shrink();
        },
        mountRescueUnavailable: (onRetry) {
          final screen = _UnavailableRescue(onRetry: onRetry);
          unavailable.add(screen);
          return screen;
        },
        launch: launched.add,
      ),
      prepare: () async => true,
      launch: () {},
    );

    await startup;
    expect(unavailable, hasLength(1));
    expect(mounted, isEmpty);

    paths.documentsFailure = null;
    unavailable.single.onRetry();
    await pumpEventQueue();

    expect(
      unavailable,
      hasLength(1),
      reason: 'a resolved path leaves the screen',
    );
    expect(mounted, [(documents, support)]);
    expect(launched, hasLength(2));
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
        supportDirectory: paths.supportDirectory,
        initializeSupportLogging: (directory) async =>
            fail('support logs must not open'),
        mountRescue: (documents, support) => fail('the rescue must not mount'),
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
        supportDirectory: paths.supportDirectory,
        initializeSupportLogging: (directory) async =>
            fail('support logs must not open'),
        mountRescue: (documents, support) => fail('the rescue must not mount'),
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
    final paths = _Paths(documents: documents, support: support);
    final probe = _ScriptedProbe(
      const Ok(LegacyRescuePresence.legacyCandidate),
    );
    final launched = <Widget>[];

    final rescued = await admitLegacyRescue(
      inspect: probe.inspect,
      isAndroid: true,
      documentsDirectory: paths.documentsDirectory,
      supportDirectory: paths.supportDirectory,
      initializeSupportLogging: (directory) async =>
          throw Exception('support logs unavailable'),
      mountRescue: (documents, support) => const SizedBox.shrink(),
      launch: launched.add,
    );

    expect(rescued, isTrue);
    expect(probe.calls, 1);
    expect(launched, hasLength(1));
  });
}
