import 'dart:async';
import 'dart:convert';

import 'package:bb_mobile/core/themes/app_theme.dart';
import 'package:bb_mobile/core/utils/constants.dart';
import 'package:bb_mobile/core/widgets/buttons/button.dart';
import 'package:bb_mobile/locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:no_screenshot/no_screenshot.dart';

final _seedRecordKey = RegExp(r'^seed_');
final _fingerprintRecordKey = RegExp(r'^[0-9a-fA-F]{8}$');
final _walletRecordKey = RegExp(r'^(?:tn::)?[0-9a-fA-F]{8}_[A-Za-z0-9]+$');
final _wordShape = RegExp(r'^\p{L}+$', unicode: true);

const _wordCounts = {12, 15, 18, 21, 24};
const _passphraseFields = ['passphrase', 'password'];

class RecoveredWallet {
  final String key;
  final List<String> words;
  final String passphrase;
  final String seedHex;

  const RecoveredWallet({
    required this.key,
    this.words = const [],
    this.passphrase = '',
    this.seedHex = '',
  });

  String get phrase => words.join(' ');
}

String _passphraseOf(Map<dynamic, dynamic> json) {
  for (final field in _passphraseFields) {
    final value = json[field];
    if (value is String && value.isNotEmpty) return value;
  }
  final many = json['passphrases'];
  if (many is List) {
    final filled = many.whereType<String>().where((p) => p.isNotEmpty);
    if (filled.isNotEmpty) return filled.join('\n');
  }
  return '';
}

List<String> _wordsOfString(String value) {
  final words = value.trim().split(RegExp(r'\s+'));
  if (!_wordCounts.contains(words.length)) return const [];
  return words.every(_wordShape.hasMatch) ? words : const [];
}

List<String> _wordsOfList(List<dynamic> value) {
  if (!_wordCounts.contains(value.length)) return const [];
  final words = value.whereType<String>().toList();
  if (words.length != value.length) return const [];
  return words.every(_wordShape.hasMatch) ? words : const [];
}

void _scanForPhrases(
  Object? node,
  String passphrase,
  int depth,
  void Function(List<String> words, String passphrase) found,
) {
  if (depth > 5) return;
  if (node is String) {
    final words = _wordsOfString(node);
    if (words.isNotEmpty) {
      found(words, passphrase);
      return;
    }
    final trimmed = node.trimLeft();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        _scanForPhrases(jsonDecode(node), passphrase, depth + 1, found);
      } on FormatException {
        return;
      }
    }
  } else if (node is List) {
    final words = _wordsOfList(node);
    if (words.isNotEmpty) {
      found(words, passphrase);
      return;
    }
    for (final child in node) {
      _scanForPhrases(child, passphrase, depth + 1, found);
    }
  } else if (node is Map) {
    final own = _passphraseOf(node);
    for (final child in node.values) {
      _scanForPhrases(child, own.isEmpty ? passphrase : own, depth + 1, found);
    }
  }
}

List<RecoveredWallet> parseRecoveredWallets(
  Map<String, String> entries,
  List<String> failedKeys,
) {
  final wallets = <RecoveredWallet>[];
  bool isNew(RecoveredWallet wallet) => !wallets.any(
    (w) =>
        w.phrase == wallet.phrase &&
        w.passphrase == wallet.passphrase &&
        w.seedHex == wallet.seedHex,
  );

  final known = <String>{};
  for (final pattern in [
    _seedRecordKey,
    _fingerprintRecordKey,
    _walletRecordKey,
  ]) {
    final keys = entries.keys.where(pattern.hasMatch).toList()..sort();
    for (final key in keys) {
      if (!known.add(key)) continue;
      final value = entries[key] ?? '';
      Object? json;
      try {
        json = jsonDecode(value);
      } on FormatException {
        json = null;
      }

      List<String> words = [];
      String passphrase = '';
      String seedHex = '';
      if (json is Map) passphrase = _passphraseOf(json);
      if (pattern == _seedRecordKey) {
        if (json is Map && json['mnemonicWords'] is List) {
          final stored = json['mnemonicWords'] as List;
          words = stored.whereType<String>().toList();
          if (words.length != stored.length) words = [];
        } else if (json is Map && json['bytes'] is List) {
          final bytes = (json['bytes'] as List).whereType<int>().toList();
          if (bytes.length == (json['bytes'] as List).length &&
              bytes.length >= 16 &&
              bytes.length <= 64 &&
              bytes.every((b) => b >= 0 && b <= 255)) {
            seedHex = bytes
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join();
          }
        } else if (json == null && !value.contains(RegExp(r'[^a-z\s]'))) {
          words = value.trim().split(RegExp(r'\s+'));
        }
      } else if (json is Map) {
        final mnemonic = json['mnemonic'];
        if (mnemonic is String && mnemonic.trim().isNotEmpty) {
          words = mnemonic.trim().split(RegExp(r'\s+'));
        } else if (pattern == _walletRecordKey) {
          continue;
        }
      }

      if (seedHex.isEmpty && (words.length < 12 || words.length > 24)) {
        failedKeys.add(key);
        continue;
      }
      final wallet = RecoveredWallet(
        key: key,
        words: words,
        passphrase: passphrase,
        seedHex: seedHex,
      );
      if (isNew(wallet)) wallets.add(wallet);
    }
  }

  final others =
      entries.keys
          .where((key) => key != '__DEBUG_LOG__' && !known.contains(key))
          .toList()
        ..sort();
  for (final key in others) {
    _scanForPhrases(entries[key], '', 0, (words, passphrase) {
      final wallet = RecoveredWallet(
        key: key,
        words: words,
        passphrase: passphrase,
      );
      if (isNew(wallet)) wallets.add(wallet);
    });
  }
  return wallets;
}

Map<String, String> parseRecoveredSeeds(
  Map<String, String> entries,
  List<String> failedKeys,
) {
  final parsed = <String, String>{};
  for (final wallet in parseRecoveredWallets(entries, failedKeys)) {
    if (wallet.words.isEmpty) continue;
    if (!parsed.containsValue(wallet.phrase)) {
      parsed.putIfAbsent(wallet.key, () => wallet.phrase);
    }
  }
  return parsed;
}

class SeedRecoveryScreen extends StatefulWidget {
  const SeedRecoveryScreen({super.key});

  @override
  State<SeedRecoveryScreen> createState() => _SeedRecoveryScreenState();
}

class _SeedRecoveryScreenState extends State<SeedRecoveryScreen> {
  List<RecoveredWallet> _wallets = [];
  int _unreadRecords = 0;
  int _currentSeedIndex = 0;
  bool _isLoading = true;
  String? _error;
  String _debugLog = '';

  @override
  void initState() {
    super.initState();
    unawaited(_blockCapture());
    _recoverSeeds();
  }

  @override
  void dispose() {
    unawaited(_allowCapture());
    super.dispose();
  }

  Future<void> _blockCapture() async {
    try {
      await NoScreenshot.instance.screenshotOff();
    } catch (_) {
      return;
    }
  }

  Future<void> _allowCapture() async {
    try {
      await NoScreenshot.instance.screenshotOn();
    } catch (_) {
      return;
    }
  }

  Future<void> _recoverSeeds() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    if (DateTime.now().isAfter(SettingsConstants.buildExpirationTime)) {
      setState(() {
        _error = 'This release is expired';
        _isLoading = false;
      });
      return;
    }

    try {
      final secureStorage = locator<FlutterSecureStorage>();
      final seeds = await secureStorage.getAllSeeds();

      // Store debug log if available
      if (seeds.containsKey('__DEBUG_LOG__')) {
        _debugLog = seeds['__DEBUG_LOG__'] ?? '';
      } else {
        _debugLog = 'No debug log available';
      }

      if (seeds.isEmpty ||
          (seeds.length == 1 && seeds.containsKey('__DEBUG_LOG__'))) {
        setState(() {
          _error =
              'No seeds found in storage.\n\nPress "View Debug Log" to see detailed recovery information.';
          _isLoading = false;
        });
        return;
      }

      final failedSeeds = <String>[];
      final wallets = parseRecoveredWallets(seeds, failedSeeds);
      final totalSeedCount = wallets.length + failedSeeds.length;

      if (wallets.isEmpty) {
        final message = totalSeedCount > 0
            ? 'Found $totalSeedCount seed${totalSeedCount > 1 ? 's' : ''} but recovery failed.\n\nThe seed data could not be decrypted or parsed correctly.\n\nPress "View Debug Log" for detailed diagnostic information.'
            : 'No wallet records found.\n\nPress "View Debug Log" to see what was searched.';

        setState(() {
          _error = message;
          _isLoading = false;
        });
        return;
      }

      setState(() {
        _wallets = wallets;
        _unreadRecords = failedSeeds.length;
        _currentSeedIndex = 0;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Failed to recover seeds: $e';
        _isLoading = false;
      });
    }
  }

  void _nextSeed() {
    if (_currentSeedIndex < _wallets.length - 1) {
      setState(() {
        _currentSeedIndex++;
      });
    }
  }

  void _previousSeed() {
    if (_currentSeedIndex > 0) {
      setState(() {
        _currentSeedIndex--;
      });
    }
  }

  Future<void> _exportRawBackup() async {
    // Show warning dialog first
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Export Encrypted Backup', style: context.font.titleMedium),
        content: Text(
          'WARNING: This backup is STILL ENCRYPTED!\n\n'
          'The exported data cannot be used without the original encryption keys. '
          'This is a last-resort option to preserve your encrypted data for:\n\n'
          '• Future recovery if keys are ever recovered\n'
          '• Forensic analysis by security researchers\n\n'
          'Export anyway?',
          style: context.font.bodyMedium,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Export'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    if (DateTime.now().isAfter(SettingsConstants.buildExpirationTime)) return;

    try {
      // Get FlutterSecureStorage from the locator
      final secureStorage = locator<FlutterSecureStorage>();

      // Export raw encrypted backup
      final backup = await secureStorage.exportRawBackup();

      // Convert to JSON string
      final backupJson = const JsonEncoder.withIndent('  ').convert(backup);

      // Copy to clipboard
      await Clipboard.setData(ClipboardData(text: backupJson));

      if (!mounted) return;

      // Show success message
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Encrypted backup copied to clipboard'),
          duration: Duration(seconds: 3),
        ),
      );
    } catch (e) {
      if (!mounted) return;

      // Show error
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Export failed: $e'),
          backgroundColor: context.appColors.error,
          duration: const Duration(seconds: 5),
        ),
      );
    }
  }

  void _showDebugLog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Recovery Debug Log', style: context.font.titleMedium),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: SelectableText(
              _debugLog,
              style: context.font.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontSize: 10,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _debugLog));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Debug log copied to clipboard')),
              );
            },
            child: const Text('Copy'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildWalletSecret(RecoveredWallet wallet) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wallet.words.isNotEmpty) _buildSeedWordsDisplay(wallet.phrase),
        if (wallet.seedHex.isNotEmpty) ...[
          Text(
            'This wallet was stored as a raw seed, not as recovery words. Write down every character.',
            style: context.font.bodyMedium,
          ),
          const SizedBox(height: 8),
          SelectableText(
            wallet.seedHex,
            style: context.font.bodyMedium?.copyWith(fontFamily: 'monospace'),
          ),
        ],
        if (wallet.passphrase.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'This wallet also has a passphrase. The words alone will not restore it: write down the passphrase exactly as shown.',
            style: context.font.bodyMedium?.copyWith(
              color: context.appColors.error,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: context.appColors.border),
              color: context.appColors.surface,
            ),
            child: SelectableText(
              wallet.passphrase,
              style: context.font.bodyMedium?.copyWith(
                fontFamily: 'monospace',
                color: context.appColors.text,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSeedWordsDisplay(String seedPhrase) {
    final words = seedPhrase.trim().split(RegExp(r'\s+'));

    if (words.isEmpty) {
      return Text(
        'No words found',
        style: context.font.bodyMedium?.copyWith(
          color: context.appColors.error,
        ),
      );
    }

    // Split into 2 columns
    final splitIndex = (words.length / 2).ceil();
    final leftWords = words.sublist(0, splitIndex);
    final rightWords = words.sublist(splitIndex);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            children: List.generate(
              leftWords.length,
              (i) => _buildWordItem(i + 1, leftWords[i]),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            children: List.generate(
              rightWords.length,
              (i) => _buildWordItem(i + splitIndex + 1, rightWords[i]),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWordItem(int index, String word) {
    final displayIndex = index < 10 ? '0$index' : '$index';

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: context.appColors.border),
        color: context.appColors.surface,
      ),
      height: 41,
      child: Row(
        children: [
          Container(
            height: 34,
            width: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: context.appColors.success,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              displayIndex,
              style: context.font.headlineMedium?.copyWith(
                color: context.appColors.surface,
              ),
              textAlign: TextAlign.right,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              word,
              style: context.font.bodyMedium?.copyWith(
                color: context.appColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recovery Mode'),
        backgroundColor: context.appColors.error,
        foregroundColor: context.appColors.onError,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48).clamp(
                  0,
                  double.infinity,
                ),
              ),
              child: Center(child: _buildBody(context)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    return _isLoading
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: context.appColors.primary),
              const SizedBox(height: 24),
              Text(
                'Attempting to recover seeds...',
                style: context.font.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Trying all algorithm combinations',
                style: context.font.bodySmall?.copyWith(
                  color: context.appColors.onSurface.withValues(alpha: 0.6),
                ),
                textAlign: TextAlign.center,
              ),
            ],
          )
        : _error != null
        ? Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.error_outline,
                size: 64,
                color: context.appColors.error,
              ),
              const SizedBox(height: 24),
              Text(
                'Recovery Failed',
                style: context.font.headlineSmall?.copyWith(
                  color: context.appColors.error,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                _error!,
                style: context.font.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),
              BBButton.big(
                onPressed: _exportRawBackup,
                label: 'Export Encrypted Backup',
                bgColor: context.appColors.error.withValues(alpha: 0.2),
                textColor: context.appColors.error,
              ),
              const SizedBox(height: 16),
              BBButton.big(
                onPressed: _showDebugLog,
                label: 'View Debug Log',
                bgColor: context.appColors.surface,
                textColor: context.appColors.onSurface,
              ),
              const SizedBox(height: 16),
              BBButton.big(
                onPressed: () => Navigator.of(context).pop(),
                label: 'Back',
                bgColor: context.appColors.primary,
                textColor: context.appColors.onPrimary,
              ),
            ],
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: context.appColors.surfaceContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(
                      'Seed ${_currentSeedIndex + 1} of ${_wallets.length}',
                      style: context.font.titleMedium?.copyWith(
                        color: context.appColors.primary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _wallets[_currentSeedIndex].key,
                      style: context.font.bodySmall?.copyWith(
                        color: context.appColors.onSurface.withValues(
                          alpha: 0.6,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              ExcludeSemantics(
                child: _buildWalletSecret(_wallets[_currentSeedIndex]),
              ),
              if (_unreadRecords > 0) ...[
                const SizedBox(height: 16),
                Text(
                  '$_unreadRecords other wallet record${_unreadRecords > 1 ? 's' : ''} could not be read. Copy the debug log and send it to support.',
                  style: context.font.bodyMedium?.copyWith(
                    color: context.appColors.error,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  if (_currentSeedIndex > 0)
                    Expanded(
                      child: BBButton.big(
                        onPressed: _previousSeed,
                        label: 'Previous',
                        bgColor: context.appColors.surface,
                        textColor: context.appColors.onSurface,
                      ),
                    ),
                  if (_currentSeedIndex > 0 &&
                      _currentSeedIndex < _wallets.length - 1)
                    const SizedBox(width: 16),
                  if (_currentSeedIndex < _wallets.length - 1)
                    Expanded(
                      child: BBButton.big(
                        onPressed: _nextSeed,
                        label: 'Next',
                        bgColor: context.appColors.primary,
                        textColor: context.appColors.onPrimary,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 32),
              BBButton.big(
                onPressed: _showDebugLog,
                label: 'View Debug Log',
                bgColor: context.appColors.surface,
                textColor: context.appColors.onSurface,
              ),
              const SizedBox(height: 16),
              BBButton.big(
                onPressed: () => Navigator.of(context).pop(),
                label: 'DONE',
                bgColor: context.appColors.secondary,
                textColor: context.appColors.onSecondary,
              ),
            ],
          );
  }
}
