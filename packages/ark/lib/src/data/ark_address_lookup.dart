import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One keyless GET of an address's confirmed unspent outputs. Only a hint: the native wallet verifies every output on-chain before it signs for it.
final class HttpArkAddressLookup {
  final Duration deadline;
  const HttpArkAddressLookup({this.deadline = const Duration(seconds: 15)});

  /// At most [limit] outpoints, each as `txid:vout`.
  Future<List<String>> confirmedUnspent(
    Uri source,
    String address, {
    int limit = 20,
  }) async {
    final http = HttpClient()..connectionTimeout = deadline;
    try {
      final base = source.path.replaceFirst(RegExp(r'/+$'), '');
      final request = await http
          .getUrl(source.replace(path: '$base/address/$address/utxo'))
          .timeout(deadline);
      request.followRedirects = false;
      final response = await request.close().timeout(deadline);
      if (response.statusCode != 200) {
        throw const HttpException('Rejected address lookup');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(deadline)) {
        if (bytes.length + chunk.length > 65536) {
          throw const FormatException('Oversize address reply');
        }
        bytes.addAll(chunk);
      }
      final reply = jsonDecode(utf8.decode(bytes));
      if (reply is! List) throw const FormatException('Invalid address reply');
      final txid = RegExp(r'^[0-9a-f]{64}$');
      return [
        for (final output in reply)
          if (output
              case {
                'txid': final String id,
                'vout': final int index,
                'status': {'confirmed': true},
              }
              when txid.hasMatch(id) && index >= 0)
            '$id:$index',
      ].take(limit).toList();
    } finally {
      http.close(force: true);
    }
  }
}
