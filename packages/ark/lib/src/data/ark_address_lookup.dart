import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Keyless GETs of what an address received. Only a hint: the native wallet verifies every output on-chain before it signs for it.
final class HttpArkAddressLookup {
  final Duration deadline;
  const HttpArkAddressLookup({this.deadline = const Duration(seconds: 15)});

  /// At most [limit] outpoints, each as `txid:vout`.
  Future<List<String>> confirmedUnspent(
    Uri source,
    String address, {
    int limit = 20,
  }) async {
    final reply = await _list(source, 'address/$address/utxo', 65536);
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
  }

  /// The latest transactions that pay [address]: the outputs each one spends, as `txid:vout`, and the time of its block once it has one.
  Future<List<({String txid, DateTime? confirmedAt, Set<String> spent})>>
  payments(Uri source, String address) async {
    final reply = await _list(source, 'address/$address/txs', 1 << 20);
    final txid = RegExp(r'^[0-9a-f]{64}$');
    return [
      for (final tx in reply)
        if (tx
            case {
              'txid': final String id,
              'vin': final List<Object?> inputs,
              'vout': final List<Object?> outputs,
              'status': final Map<String, Object?> status,
            }
            when txid.hasMatch(id) &&
                outputs.any(
                  (o) => o is Map && o['scriptpubkey_address'] == address,
                ))
          (
            txid: id,
            confirmedAt: switch (status) {
              {'confirmed': true, 'block_time': final int seconds} =>
                DateTime.fromMillisecondsSinceEpoch(
                  seconds * 1000,
                  isUtc: true,
                ),
              _ => null,
            },
            spent: {
              for (final input in inputs)
                if (input case {
                  'txid': final String from,
                  'vout': final int index,
                })
                  '$from:$index',
            },
          ),
    ];
  }

  Future<List<Object?>> _list(Uri source, String path, int maxBytes) async {
    final http = HttpClient()..connectionTimeout = deadline;
    try {
      final base = source.path.replaceFirst(RegExp(r'/+$'), '');
      final request = await http
          .getUrl(source.replace(path: '$base/$path'))
          .timeout(deadline);
      request.followRedirects = false;
      final response = await request.close().timeout(deadline);
      if (response.statusCode != 200) {
        throw const HttpException('Rejected address lookup');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(deadline)) {
        if (bytes.length + chunk.length > maxBytes) {
          throw const FormatException('Oversize address reply');
        }
        bytes.addAll(chunk);
      }
      final reply = jsonDecode(utf8.decode(bytes));
      if (reply is! List) throw const FormatException('Invalid address reply');
      return reply;
    } finally {
      http.close(force: true);
    }
  }
}
