part of 'scan_anything_cubit.dart';

@freezed
sealed class ScanAnythingState with _$ScanAnythingState {
  /// Waiting for a scan or text. [input] is never a recovery phrase or a
  /// private key; [multipart] counts the parts of a multi-part code so far.
  const factory ScanAnythingState.input({
    @Default('') String input,
    ScanAnythingFailure? failure,
    MultipartPartial? multipart,
  }) = ScanInput;

  const factory ScanAnythingState.identifying({required String input}) =
      ScanIdentifying;

  /// [link] is an explorer page waiting to be opened; [actionFailure] is an
  /// action that could not run.
  const factory ScanAnythingState.identified({
    required ScannedContent content,
    ScanAnythingFailure? actionFailure,
    Uri? link,
  }) = ScanIdentified;
}
