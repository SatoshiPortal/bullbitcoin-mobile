import 'dart:async';

import 'package:dio/dio.dart';
import 'package:mocktail/mocktail.dart';

/// Delivers a successful response already in flight even if the token was
/// revoked, so these tests exercise the datasource rather than Dio's guards.
final class LatePqResponseDio extends Fake implements Dio {
  final started = Completer<CancelToken?>();
  final response = Completer<void>();
  var requests = 0;

  @override
  Future<Response<T>> post<T>(
    String path, {
    Object? data,
    Map<String, dynamic>? queryParameters,
    Options? options,
    CancelToken? cancelToken,
    ProgressCallback? onSendProgress,
    ProgressCallback? onReceiveProgress,
  }) async {
    requests++;
    if (!started.isCompleted) started.complete(cancelToken);
    await response.future;
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: <int>[0] as T,
    );
  }
}
