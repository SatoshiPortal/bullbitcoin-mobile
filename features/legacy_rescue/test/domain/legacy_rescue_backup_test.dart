import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_rescue/src/domain/legacy_rescue_backup.dart';

import '../support/fakes.dart';

void main() {
  final two = [FakeLegacyRescuePhrase(), FakeLegacyRescuePhrase()];

  test('a reveal that found nothing is empty and never complete', () {
    const backup = LegacyRescueBackup.none();

    expect(backup.isEmpty, isTrue);
    expect(backup.isComplete, isFalse);
    expect(backup.allowsReinstall(phrasesShown: 0), isFalse);
  });

  test('the reinstall waits for every phrase to have been shown', () {
    final backup = LegacyRescueBackup(phrases: two);

    expect(backup.isComplete, isTrue);
    expect(backup.allowsReinstall(phrasesShown: 0), isFalse);
    expect(backup.allowsReinstall(phrasesShown: 1), isFalse);
    expect(backup.allowsReinstall(phrasesShown: 2), isTrue);
  });

  test('one unreadable wallet forbids the reinstall whatever was shown', () {
    final backup = LegacyRescueBackup(phrases: two, unreadableWallets: 1);

    expect(backup.isEmpty, isFalse);
    expect(backup.isComplete, isFalse);
    expect(backup.allowsReinstall(phrasesShown: 2), isFalse);
  });

  test('a store that may hold more wallets forbids the reinstall', () {
    final backup = LegacyRescueBackup(phrases: two, mayMissWallets: true);

    expect(backup.isComplete, isFalse);
    expect(backup.allowsReinstall(phrasesShown: 2), isFalse);
  });

  test('a partial store that names no wallet is an empty reveal', () {
    const backup = LegacyRescueBackup(phrases: [], mayMissWallets: true);

    expect(backup.isEmpty, isTrue);
    expect(backup.allowsReinstall(phrasesShown: 0), isFalse);
  });

  test('unreadable wallets alone are not an empty reveal', () {
    const backup = LegacyRescueBackup(phrases: [], unreadableWallets: 2);

    expect(backup.isEmpty, isFalse);
    expect(backup.isComplete, isFalse);
    expect(backup.allowsReinstall(phrasesShown: 0), isFalse);
  });
}
