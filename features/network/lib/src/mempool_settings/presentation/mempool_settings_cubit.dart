import 'dart:async';

import 'package:mempool/mempool.dart';

import 'mempool_server_row.dart';

import '../domain/usecases/delete_custom_mempool_server_usecase.dart';
import '../domain/usecases/load_mempool_server_data_usecase.dart';
import '../domain/usecases/set_custom_mempool_server_usecase.dart';
import '../domain/usecases/check_mempool_server_status_usecase.dart';

import 'package:primitives/primitives.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'mempool_settings_state.dart';
part 'mempool_settings_cubit.freezed.dart';

class MempoolSettingsCubit extends Cubit<MempoolSettingsState> {
  final LoadMempoolServerDataUsecase _loadDataUsecase;
  final SetCustomMempoolServerUsecase _setCustomServerUsecase;
  final DeleteCustomMempoolServerUsecase _deleteCustomServerUsecase;
  final CheckMempoolServerStatusUsecase _checkStatusUsecase;
  // Latest probe per row (custom or default); an older probe never writes.
  final _latestProbe = <bool, int>{};
  // Latest load/refresh token; an answer from an older request never writes.
  int _loadGeneration = 0;

  MempoolSettingsCubit({
    required this._loadDataUsecase,
    required this._setCustomServerUsecase,
    required this._deleteCustomServerUsecase,
    required this._checkStatusUsecase,
  }) : super(const MempoolSettingsState());

  Future<void> loadData({MempoolSettingsChain? chain}) async {
    final generation = ++_loadGeneration;
    emit(
      state.copyWith(
        network: chain?.selection ?? state.network,
        isLoading: true,
        failure: null,
      ),
    );
    try {
      await _fetchAndApplyData(state.network, generation);
    } finally {
      if (generation == _loadGeneration) {
        emit(state.copyWith(isLoading: false));
      }
    }
    if (generation != _loadGeneration) return;
    // Probe the listed servers so the screen shows a real status on open, as
    // the Electrum settings do. Not awaited: callers (and a save) only wait
    // for the list, and a late answer is dropped if the list moved on.
    final defaultServer = state.defaultServer;
    final customServer = state.customServer;
    unawaited(
      Future.wait([
        if (defaultServer != null) checkServerStatus(defaultServer),
        if (customServer != null) checkServerStatus(customServer),
      ]),
    );
  }

  /// Reload server data from local DB then probe each server's status, all
  /// under a single `isLoading` flag so the top progress bar reflects the
  /// full pull-to-refresh duration.
  Future<void> refresh() async {
    final generation = ++_loadGeneration;
    emit(state.copyWith(isLoading: true));
    try {
      await _fetchAndApplyData(state.network, generation);
      if (generation != _loadGeneration) return;
      final defaultServer = state.defaultServer;
      final customServer = state.customServer;
      await Future.wait([
        if (defaultServer != null) checkServerStatus(defaultServer),
        if (customServer != null) checkServerStatus(customServer),
      ]);
    } finally {
      if (generation == _loadGeneration) {
        emit(state.copyWith(isLoading: false));
      }
    }
  }

  Future<void> _fetchAndApplyData(Network network, int generation) async {
    final result = await _loadDataUsecase.execute(network);
    // A newer load or refresh owns the state now; this answer is stale.
    if (generation != _loadGeneration) return;
    switch (result) {
      case Ok(:final value):
        final custom = value.customServer;
        emit(
          state.copyWith(
            network: value.defaultServer.network,
            defaultServer: MempoolServerRow(value.defaultServer),
            customServer: custom == null ? null : MempoolServerRow(custom),
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
    }
  }

  Future<bool> setCustomServer(String url, {bool enableSsl = true}) async {
    emit(state.copyWith(isSavingServer: true, failure: null));

    switch (await _setCustomServerUsecase.execute(
      url,
      network: state.network,
      enableSsl: enableSsl,
    )) {
      case Ok():
        await loadData();
        emit(state.copyWith(isSavingServer: false));
        return true;
      case Err(:final failure):
        emit(state.copyWith(isSavingServer: false, failure: failure));
        return false;
    }
  }

  Future<void> deleteCustomServer() async {
    emit(state.copyWith(isDeletingServer: true, failure: null));

    switch (await _deleteCustomServerUsecase.execute(state.network)) {
      case Ok():
        emit(state.copyWith(customServer: null, isDeletingServer: false));
      case Err(:final failure):
        emit(state.copyWith(isDeletingServer: false, failure: failure));
    }
  }

  Future<void> checkServerStatus(MempoolServerRow row) async {
    final server = row.server;
    if (row.status == MempoolServerStatus.checking) {
      return;
    }
    final probe = (_latestProbe[server.isCustom] ?? 0) + 1;
    _latestProbe[server.isCustom] = probe;

    final updatedServer = MempoolServerRow(
      server,
      status: MempoolServerStatus.checking,
    );

    if (server.isCustom) {
      emit(state.copyWith(customServer: updatedServer));
    } else {
      emit(state.copyWith(defaultServer: updatedServer));
    }

    // A validation Err here just means the server is offline — not a
    // user-facing error, so it's never surfaced as a failure.
    final isValid = await _checkStatusUsecase.execute(server);
    // The screen may have closed, started a newer probe, switched network or
    // deleted this server while the probe ran; never write a stale answer.
    if (isClosed || _latestProbe[server.isCustom] != probe) return;
    if (!_shows(server)) return;

    final finalServer = MempoolServerRow(
      server,
      status: isValid
          ? MempoolServerStatus.online
          : MempoolServerStatus.offline,
    );
    if (server.isCustom) {
      emit(state.copyWith(customServer: finalServer));
    } else {
      emit(state.copyWith(defaultServer: finalServer));
    }
  }

  bool _shows(MempoolServer server) {
    final shown = server.isCustom ? state.customServer : state.defaultServer;
    return shown?.server == server;
  }

  void clearError() {
    emit(state.copyWith(failure: null));
  }
}
