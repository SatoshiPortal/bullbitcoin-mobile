import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// A pinned external binary or browser asset verified by SHA-256.
class PinnedAsset {
  const PinnedAsset({
    required this.name,
    required this.version,
    required this.url,
    required this.sha256Hex,
    required this.archiveFilename,
    this.binaryName,
    this.binarySha256Hex,
  });

  final String name;
  final String version;
  final String url;
  final String sha256Hex;
  final String archiveFilename;
  final String? binaryName;
  final String? binarySha256Hex;
}

/// Pinned versions and SHA-256 checksums for the docs site build toolchain.
class PinnedTools {
  static const mdbook = PinnedAsset(
    name: 'mdbook',
    version: '0.5.4',
    url: 'https://github.com/rust-lang/mdBook/releases/download/v0.5.4/mdbook-v0.5.4-x86_64-unknown-linux-musl.tar.gz',
    sha256Hex:
        '5222beabd3e37dc5be0d18ff99b79058469354db5c220153a1b92db5ba12be89',
    archiveFilename: 'mdbook-v0.5.4-x86_64-unknown-linux-musl.tar.gz',
    binaryName: 'mdbook',
    binarySha256Hex:
        'ef05511c54795f5641c94017495b9e61df9a95652cd7f6e301a135e6e7e7dd9e',
  );

  static const pagefind = PinnedAsset(
    name: 'pagefind',
    version: '1.6.0',
    url: 'https://github.com/Pagefind/pagefind/releases/download/v1.6.0/pagefind-v1.6.0-x86_64-unknown-linux-musl.tar.gz',
    sha256Hex:
        '004d40c9a644c995dadc42b8031196c6f17e7a6dacf9a6c15c63286dd6ead5f2',
    archiveFilename: 'pagefind-v1.6.0-x86_64-unknown-linux-musl.tar.gz',
    binaryName: 'pagefind',
    binarySha256Hex:
        '1707874c4da0dd58f18e7e111640bf8fbf5214903f9d1127c411d8f0ddb4fca0',
  );

  static const mermaid = PinnedAsset(
    name: 'mermaid',
    version: '11.17.2',
    url: 'https://cdn.jsdelivr.net/npm/mermaid@11.17.2/dist/mermaid.min.js',
    sha256Hex:
        '581ed7d74bd9048d0e3a91363927d72ef22942d7722546b27f7cc29e35390eb8',
    archiveFilename: 'mermaid-11.17.2.min.js',
  );
}

class ChecksumMismatchException implements Exception {
  ChecksumMismatchException({
    required this.path,
    required this.expected,
    required this.actual,
  });

  final String path;
  final String expected;
  final String actual;

  @override
  String toString() =>
      'SHA-256 mismatch for $path: expected $expected, got $actual';
}

class UnsafeArchiveException implements Exception {
  UnsafeArchiveException(this.message);
  final String message;

  @override
  String toString() => 'Unsafe archive: $message';
}

/// Computes the lowercase hex SHA-256 digest of [file].
Future<String> computeFileSha256(File file) async {
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString();
}

/// Verifies [file] against [expectedSha256] and throws
/// [ChecksumMismatchException] on mismatch.
Future<void> verifyFileSha256(File file, String expectedSha256) async {
  final actual = await computeFileSha256(file);
  if (actual.toLowerCase() != expectedSha256.toLowerCase()) {
    throw ChecksumMismatchException(
      path: file.path,
      expected: expectedSha256.toLowerCase(),
      actual: actual.toLowerCase(),
    );
  }
}

/// Resolves the default out-of-repo cache directory.
String defaultCacheDir() {
  final xdg = Platform.environment['XDG_CACHE_HOME'];
  if (xdg != null && xdg.isNotEmpty) {
    return p.join(xdg, 'bull_docs_site');
  }
  final home = Platform.environment['HOME'];
  if (home != null && home.isNotEmpty) {
    return p.join(home, '.cache', 'bull_docs_site');
  }
  return Directory.systemTemp.createTempSync('bull_docs_site_cache_').path;
}

/// Validates tar archive entries before extraction: rejects absolute paths,
/// `..` traversal, and symbolic/hard links.
void validateTarEntries(List<String> tarVerboseLines) {
  for (final rawLine in tarVerboseLines) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final mode = line[0];
    if (mode == 'l' || mode == 'h') {
      throw UnsafeArchiveException('archive contains link entry: $line');
    }
    // Extract the path column (after the 5th whitespace-separated field in tar -tvz).
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length < 6) continue;
    final entryPath = parts.sublist(5).join(' ');
    if (entryPath.startsWith('/')) {
      throw UnsafeArchiveException(
        'archive contains absolute path: $entryPath',
      );
    }
    final segments = entryPath.split('/');
    if (segments.contains('..')) {
      throw UnsafeArchiveException(
        'archive contains traversal path: $entryPath',
      );
    }
  }
}

/// Downloads and verifies [asset] into [cacheDir], returning the local file
/// path (or extracted binary path if [asset.binaryName] is set).
///
/// Both the archive and any extracted binary are verified by SHA-256 on every
/// invocation.
Future<String> ensurePinnedAsset(
  PinnedAsset asset, {
  required String cacheDir,
}) async {
  final downloadsDir = Directory(p.join(cacheDir, 'downloads'));
  downloadsDir.createSync(recursive: true);

  final archiveFile = File(p.join(downloadsDir.path, asset.archiveFilename));
  if (archiveFile.existsSync()) {
    final type = FileSystemEntity.typeSync(
      archiveFile.path,
      followLinks: false,
    );
    if (type != FileSystemEntityType.file) {
      archiveFile.deleteSync();
    } else {
      try {
        await verifyFileSha256(archiveFile, asset.sha256Hex);
      } on ChecksumMismatchException {
        archiveFile.deleteSync();
      }
    }
  }

  if (!archiveFile.existsSync()) {
    final tmpFile = File('${archiveFile.path}.tmp.$pid');
    await _downloadUrl(asset.url, tmpFile);
    try {
      await verifyFileSha256(tmpFile, asset.sha256Hex);
    } catch (_) {
      if (tmpFile.existsSync()) tmpFile.deleteSync();
      rethrow;
    }
    tmpFile.renameSync(archiveFile.path);
  }

  final binName = asset.binaryName;
  if (binName == null) {
    return archiveFile.path;
  }

  final expectedBinSha = asset.binarySha256Hex;
  if (expectedBinSha == null || expectedBinSha.isEmpty) {
    throw StateError('Missing pinned binarySha256Hex for ${asset.name}');
  }

  final binRoot = Directory(p.join(cacheDir, 'bin'));
  binRoot.createSync(recursive: true);
  final binDir = Directory(
    p.join(binRoot.path, '${asset.name}-${asset.version}'),
  );
  final binFile = File(p.join(binDir.path, binName));

  // Verify existing cached binary on every run.
  if (FileSystemEntity.typeSync(binFile.path, followLinks: false) ==
      FileSystemEntityType.file) {
    try {
      await verifyFileSha256(binFile, expectedBinSha);
      return binFile.path;
    } on ChecksumMismatchException {
      // Fall through to re-extract from the verified archive.
    }
  }

  // Inspect archive entries before extracting.
  final listRes = Process.runSync('tar', ['-tvzf', archiveFile.path]);
  if (listRes.exitCode != 0) {
    throw StateError(
      'Failed to inspect ${archiveFile.path}: ${listRes.stderr}',
    );
  }
  validateTarEntries(const LineSplitter().convert(listRes.stdout as String));

  // Extract into a fresh private temp directory, verify binary, then publish.
  final tempExtractDir = binRoot.createTempSync('.extract_${asset.name}_');
  try {
    final tarRes = Process.runSync('tar', [
      '-xzf',
      archiveFile.path,
      '-C',
      tempExtractDir.path,
      binName,
    ]);
    if (tarRes.exitCode != 0) {
      throw StateError(
        'Failed to extract $binName from ${archiveFile.path}: ${tarRes.stderr}',
      );
    }
    final extractedBin = File(p.join(tempExtractDir.path, binName));
    if (FileSystemEntity.typeSync(extractedBin.path, followLinks: false) !=
        FileSystemEntityType.file) {
      throw StateError(
        'Expected regular binary $binName not found after extracting ${archiveFile.path}',
      );
    }
    await verifyFileSha256(extractedBin, expectedBinSha);
    Process.runSync('chmod', ['+x', extractedBin.path]);

    binDir.createSync(recursive: true);
    final stagedDir = binDir.createTempSync('.stage_${asset.name}_');
    try {
      final stagedBin = File(p.join(stagedDir.path, binName));
      extractedBin.copySync(stagedBin.path);
      Process.runSync('chmod', ['+x', stagedBin.path]);
      stagedBin.renameSync(binFile.path);
    } finally {
      if (stagedDir.existsSync()) {
        stagedDir.deleteSync(recursive: true);
      }
    }
    return binFile.path;
  } finally {
    if (tempExtractDir.existsSync()) {
      tempExtractDir.deleteSync(recursive: true);
    }
  }
}

Future<void> _downloadUrl(String url, File destination) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(url));
    request.headers.set(HttpHeaders.userAgentHeader, 'bull_docs_site/1.0');
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        'HTTP ${response.statusCode} downloading $url',
        uri: Uri.parse(url),
      );
    }
    final sink = destination.openWrite();
    await response.pipe(sink);
    await sink.close();
  } finally {
    client.close(force: true);
  }
}
