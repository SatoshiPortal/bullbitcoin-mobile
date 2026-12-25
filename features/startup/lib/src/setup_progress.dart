import 'dart:async';

import 'package:legacy_storage/coordination.dart';
import 'package:material_ui/material_ui.dart';

import 'views/setup_progress_view.dart';

enum StartupOwnerState {
  pending,
  inFlight,
  initialized,
  imported,
  skipped,
  failed,
}

/// Owns the transient observations for this foreground startup only.
final class StartupProgressController extends ChangeNotifier {
  final void Function(Widget root) _mount;
  final Map<String, StartupOwnerState> _owners = {};
  bool _legacy = false;
  bool _mounted = false;
  bool _closed = false;
  bool _started = false;
  bool _storageAdmitted = false;
  bool _inventoryOpen = false;
  bool _fault = false;
  bool _migrationDone = false;
  bool _inventoryFailed = false;
  StorageCutoverFailureStage _failureStage =
      StorageCutoverFailureStage.unclassified;
  bool _success = false;
  Completer<void>? _finished;
  Future<void>? _finishFuture;
  Timer? _hold;

  StartupProgressController({void Function(Widget root)? mount})
    : _mount = mount ?? runApp;

  void showPreparing() {
    if (_closed || _mounted) return;
    _mounted = true;
    _mount(StartupProgressView(controller: this));
  }

  void observe(StorageCutoverProgress event) {
    if (_closed) return;
    if (!_started &&
        event is! StorageCutoverStarted &&
        event is! StorageCutoverFailed) {
      return;
    }
    switch (event) {
      case StorageCutoverStarted(
        :final ownerIds,
        :final legacyPresent,
        :final admittedOwnerIds,
      ):
        if (_started) _mounted = false;
        _started = true;
        _owners
          ..clear()
          ..addEntries(
            ownerIds.map(
              (id) => MapEntry(
                id,
                admittedOwnerIds.contains(id)
                    ? StartupOwnerState.skipped
                    : StartupOwnerState.pending,
              ),
            ),
          );
        _legacy = legacyPresent;
        _storageAdmitted = false;
        _inventoryOpen = false;
        _fault = false;
        _migrationDone = false;
        _failureStage = StorageCutoverFailureStage.unclassified;
      case StorageCutoverOwnerStarted(:final ownerId):
        _migrationDone = true;
        _owners[ownerId] = StartupOwnerState.inFlight;
        if (!_mounted) {
          _mounted = true;
          _mount(StartupProgressView(controller: this));
        }
      case StorageCutoverOwnerAdmitted(:final ownerId, :final origin):
        _owners[ownerId] = origin == OwnerOrigin.fresh
            ? StartupOwnerState.initialized
            : StartupOwnerState.imported;
      case StorageCutoverOwnerSkippedAdmitted(:final ownerId):
        _migrationDone = true;
        _owners[ownerId] = StartupOwnerState.skipped;
        if (!_mounted) {
          _mounted = true;
          _mount(StartupProgressView(controller: this));
        }
      case StorageCutoverCompleted():
        _storageAdmitted = true;
      case StorageCutoverFailed(:final ownerId, :final stage):
        _failureStage = stage;
        if (ownerId != null && _owners.containsKey(ownerId)) {
          _owners[ownerId] = StartupOwnerState.failed;
        } else {
          _fault = true;
        }
        if (!_mounted) {
          _mounted = true;
          _mount(StartupProgressView(controller: this));
        }
    }
    notifyListeners();
  }

  void inventoryAttempt() {
    if (_closed) return;
    if (_inventoryFailed) _mounted = false;
    _inventoryFailed = false;
    _fault = false;
  }

  void inventoryFailed() {
    if (_closed) return;
    _inventoryFailed = true;
    notifyListeners();
  }

  void inventoryOpened() {
    if (_closed || !_mounted) return;
    _storageAdmitted = true;
    _inventoryOpen = true;
    notifyListeners();
  }

  Future<void> finish() {
    if (_closed || !_mounted) return Future.value();
    final existing = _finishFuture;
    if (existing != null) return existing;
    final completion = Completer<void>();
    _finished = completion;
    _success = true;
    notifyListeners();
    // Allow the 2.585 s finale to finish even if a few frames arrive late.
    // Bound the wait in case the view goes offstage and misses the callback.
    final future = completion.future.timeout(
      const Duration(seconds: 3),
      onTimeout: () {},
    );
    _finishFuture = future;
    return future;
  }

  void animationDone({required bool reducedMotion}) {
    final completion = _finished;
    if (_closed ||
        completion == null ||
        completion.isCompleted ||
        _hold != null) {
      return;
    }
    if (reducedMotion) {
      _hold = Timer(const Duration(milliseconds: 500), () {
        if (!completion.isCompleted) completion.complete();
      });
    } else {
      completion.complete();
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _hold?.cancel();
    final completion = _finished;
    if (completion != null && !completion.isCompleted) completion.complete();
  }

  Map<String, StartupOwnerState> get owners => Map.unmodifiable(_owners);
  bool get legacyPresent => _legacy;
  bool get globalFault => _fault;
  bool get migrationDone => _migrationDone;
  bool get inventoryFailure => _inventoryFailed;
  StorageCutoverFailureStage get failureStage => _failureStage;
  bool get storageAdmitted => _storageAdmitted;
  bool get inventoryOpen => _inventoryOpen;
  bool get success => _success;
}
