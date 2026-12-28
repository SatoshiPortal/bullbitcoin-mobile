import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

const _gitEnvironment = {'GIT_NO_REPLACE_OBJECTS': '1'};

final class GitSnapshot {
  final String _repo;
  final String commit;
  final String commitDate;
  final Map<String, String> blobs;
  final Set<String> directories;

  GitSnapshot._(
    this._repo,
    this.commit,
    this.commitDate,
    this.blobs,
    this.directories,
  );

  /// Use Git to shortlist source files, then read candidates by blob ID.
  Iterable<String> dartFilesMentioning(String word) sync* {
    final output = _git(_repo, [
      'grep',
      '--name-only',
      '-z',
      '--fixed-strings',
      '-e',
      word,
      commit,
      '--',
      '*.dart',
    ], allowNoMatches: true);
    for (final entry in output.split('\x00')) {
      if (entry.isEmpty) continue;
      final path = entry.substring(commit.length + 1);
      if (blobs.containsKey(path)) yield path;
    }
  }

  static GitSnapshot read(String repo, String revision) {
    final commit = _git(repo, [
      'rev-parse',
      '--verify',
      '--end-of-options',
      '$revision^{commit}',
    ]).trim();
    final date = _git(repo, ['show', '-s', '--format=%cs', commit]).trim();
    final blobs = <String, String>{};
    final directories = {'.'};
    for (final entry in _git(repo, [
      'ls-tree',
      '-r',
      '-z',
      commit,
    ]).split('\x00')) {
      if (entry.isEmpty) continue;
      final tab = entry.indexOf('\t');
      final metadata = entry.substring(0, tab).split(' ');
      if (!const {'100644', '100755'}.contains(metadata[0]) ||
          metadata[1] != 'blob') {
        continue;
      }
      final path = entry.substring(tab + 1);
      blobs[path] = metadata[2];
      var parent = p.posix.dirname(path);
      while (directories.add(parent)) {
        parent = p.posix.dirname(parent);
      }
    }
    return GitSnapshot._(
      repo,
      commit,
      date,
      Map.unmodifiable(blobs),
      Set.unmodifiable(directories),
    );
  }
}

String _git(String repo, List<String> args, {bool allowNoMatches = false}) {
  final result = Process.runSync(
    'git',
    ['-C', repo, ...args],
    environment: _gitEnvironment,
    stdoutEncoding: null,
  );
  if (allowNoMatches && result.exitCode == 1) return '';
  if (result.exitCode != 0) {
    throw StateError('git ${args.join(' ')} failed: ${result.stderr}');
  }
  return utf8.decode(result.stdout as List<int>);
}

/// Shares one batch process across staging and post-processing. Reads one
/// request at a time, treating only the header as text.
Future<T> withGitBlobs<T>(
  String repo,
  GitSnapshot snapshot,
  Future<T> Function(GitBlobs blobs) use,
) async {
  final process = await Process.start('git', [
    '-C',
    repo,
    'cat-file',
    '--batch',
  ], environment: _gitEnvironment);
  final errors = process.stderr.transform(utf8.decoder).join();
  final chunks = StreamIterator(process.stdout);
  try {
    final result = await use(GitBlobs._(snapshot, process.stdin, chunks));
    await process.stdin.close();
    if (await chunks.moveNext() || await process.exitCode != 0) {
      throw StateError('git cat-file --batch failed: ${await errors}');
    }
    return result;
  } finally {
    process.kill();
    await chunks.cancel();
    await process.exitCode;
    await errors;
  }
}

final class GitBlobs {
  final GitSnapshot _snapshot;
  final IOSink _input;
  final StreamIterator<List<int>> _chunks;
  List<int> _chunk = const [];
  int _offset = 0;

  GitBlobs._(this._snapshot, this._input, this._chunks);

  Future<void> write(String source, String destination) async {
    final bytes = await _read(source);
    final file = File(destination);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }

  Future<String> readText(String source) async =>
      utf8.decode(await _read(source));

  bool hasFile(String source) => _snapshot.blobs.containsKey(source);

  Future<Uint8List> _read(String source) async {
    final oid = _snapshot.blobs[source];
    if (oid == null) throw StateError('Not a regular committed file: $source');
    _input.writeln(oid);
    await _input.flush();
    final header = <int>[];
    while (true) {
      await _ensureChunk();
      final byte = _chunk[_offset++];
      if (byte == 10) break;
      header.add(byte);
    }
    final fields = ascii.decode(header).split(' ');
    final length = fields.length == 3 ? int.tryParse(fields[2]) : null;
    if (length == null ||
        length < 0 ||
        fields[0] != oid ||
        fields[1] != 'blob') {
      throw StateError('Unexpected Git blob header for $source: $fields');
    }
    final bytes = Uint8List(length);
    var read = 0;
    while (read < length) {
      await _ensureChunk();
      final end = (read + _chunk.length - _offset).clamp(read, length);
      bytes.setRange(read, end, _chunk, _offset);
      _offset += end - read;
      read = end;
    }
    await _ensureChunk();
    if (_chunk[_offset++] != 10) {
      throw StateError('Missing Git blob delimiter after $source');
    }
    return bytes;
  }

  Future<void> _ensureChunk() async {
    while (_offset == _chunk.length) {
      if (!await _chunks.moveNext()) throw StateError('Truncated Git blob');
      _chunk = _chunks.current;
      _offset = 0;
    }
  }
}
