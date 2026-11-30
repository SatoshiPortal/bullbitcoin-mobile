import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:primitives/primitives.dart' show Err, Ok;

import '../domain/entities/explorer_page.dart';
import '../domain/entities/scanned_content.dart';
import '../domain/multipart_reader.dart';
import '../domain/scan_anything_failure.dart';
import '../domain/usecases/get_explorer_link_usecase.dart';
import '../domain/usecases/identify_scanned_content_usecase.dart';

part 'scan_anything_state.dart';
part 'scan_anything_cubit.freezed.dart';

class ScanAnythingCubit extends Cubit<ScanAnythingState> {
  final IdentifyScannedContentUsecase _identify;
  final GetExplorerLinkUsecase _explorerLink;
  final MultipartReader _multipart;

  ScanAnythingCubit({
    required this._identify,
    required this._explorerLink,
    MultipartReader? multipart,
  }) : _multipart = multipart ?? MultipartReader(),
       super(const ScanAnythingState.input());

  /// A camera or NFC read: one complete code or one part of a multi-part code.
  Future<void> onScanned(String payload) async {
    if (state is! ScanInput) return;
    if (!MultipartReader.isPart(payload)) {
      _multipart.reset();
      await _identifyText(payload);
      return;
    }
    final progress = await _multipart.add(payload);
    if (isClosed || state is! ScanInput) return;
    switch (progress) {
      case final MultipartPartial partial:
        emit(ScanAnythingState.input(input: _input, multipart: partial));
      case MultipartComplete(:final payload):
        await _identifyText(payload);
      case MultipartUnreadable():
        emit(
          ScanAnythingState.input(
            input: _input,
            failure: const ScanAnythingMultipartFailure(),
          ),
        );
    }
  }

  void updateInput(String input) {
    if (state is! ScanInput) return;
    emit(ScanAnythingState.input(input: input));
  }

  /// Identifies pasted text right away.
  Future<void> paste(String text) async {
    if (state is! ScanInput) return;
    await _identifyText(text);
  }

  Future<void> identifyInput() async {
    if (state is! ScanInput) return;
    await _identifyText(_input);
  }

  /// Resolves [page] on the configured explorer, for the screen to open.
  Future<void> openInExplorer(ExplorerPage page) async {
    final result = await _explorerLink.execute(page);
    if (isClosed) return;
    if (state case final ScanIdentified identified) {
      emit(switch (result) {
        Ok(:final value) => identified.copyWith(
          link: value,
          actionFailure: null,
        ),
        Err(:final failure) => identified.copyWith(
          link: null,
          actionFailure: failure,
        ),
      });
    }
  }

  void linkOpened() {
    if (state case final ScanIdentified identified) {
      emit(identified.copyWith(link: null));
    }
  }

  void reset() {
    _multipart.reset();
    emit(const ScanAnythingState.input());
  }

  String get _input => switch (state) {
    ScanInput(:final input) || ScanIdentifying(:final input) => input,
    ScanIdentified() => '',
  };

  Future<void> _identifyText(String text) async {
    emit(ScanAnythingState.identifying(input: _input));
    final result = await _identify.execute(text);
    if (isClosed) return;
    emit(switch (result) {
      Ok(:final value) => ScanAnythingState.identified(content: value),
      Err(:final failure) => ScanAnythingState.input(
        input: _input,
        failure: failure,
      ),
    });
  }
}
