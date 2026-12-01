import 'package:flutter/services.dart';

/// The native side of the folder storage as Android answers it: a pick returns
/// the persisted tree's token, account id and name; every other call needs a
/// persisted permission for its token; a document keeps its id from creation.
final class FakeFolderPlatform {
  final List<String> calls = [];

  /// Persisted tree permissions, as `dumpsys` would list them.
  final Set<String> persisted = {};
  final Map<String, Map<String, Uint8List>> _trees = {};

  /// The tree the user picks next.
  String tree = 'content://documents/tree/primary%3ADocuments';
  String name = 'Documents';

  /// Throws once on the named method, as the native side would.
  final Map<String, String> failures = {};

  String _accountOf(String token) =>
      'docs:${Uri.parse(token).pathSegments.last}';

  Map<String, Uint8List> files(String token) =>
      _trees.putIfAbsent(token, () => {});

  Future<Object?> invoke(MethodCall call) async {
    calls.add(call.method);
    final failure = failures.remove(call.method);
    if (failure != null) throw PlatformException(code: failure);
    if (call.method == 'persisted') return persisted.toList();
    if (call.method == 'pick') {
      persisted.add(tree);
      return {'token': tree, 'id': _accountOf(tree), 'name': name};
    }
    final args = call.arguments as Map<Object?, Object?>;
    final token = args['token'] as String;
    if (call.method == 'release') {
      persisted.remove(token);
      return null;
    }
    if (!persisted.contains(token)) {
      throw PlatformException(code: 'permissionRevoked');
    }
    final account = _accountOf(token);
    if (call.method == 'inspect') return {'id': account, 'name': name};
    if (args['accountId'] != account) {
      throw PlatformException(code: 'permissionRevoked');
    }
    final folder = files(token);
    switch (call.method) {
      case 'list':
      case 'listBounded':
        final limit = args['maxObjects'] as int?;
        final objects = [
          for (final entry in folder.entries.take(limit ?? folder.length))
            {
              'id': entry.key,
              'name': entry.key,
              'size': entry.value.length,
              'modifiedMs': 1700000000000,
            },
        ];
        return limit == null
            ? objects
            : {'objects': objects, 'truncated': folder.length > limit};
      case 'create':
        final fileName = args['name'] as String;
        if (folder.containsKey(fileName)) {
          throw PlatformException(code: 'unavailable');
        }
        final bytes = args['bytes'] as Uint8List;
        folder[fileName] = Uint8List.fromList(bytes);
        return {'id': fileName, 'name': fileName, 'size': bytes.length};
      case 'read':
        final bytes = folder[args['id']];
        if (bytes == null) throw PlatformException(code: 'notFound');
        if (bytes.length > (args['maxBytes'] as int)) {
          throw PlatformException(code: 'tooLarge');
        }
        return bytes;
      case 'delete':
        if (folder.remove(args['id']) == null) {
          throw PlatformException(code: 'notFound');
        }
        return null;
    }
    throw MissingPluginException();
  }
}
