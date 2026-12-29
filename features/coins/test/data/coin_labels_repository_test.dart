import 'package:coins/src/data/wallet_utxo_repository_impl.dart';
import 'package:coins/src/domain/coins_failure.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:secrets/secrets.dart' show WalletInventory;

class _Labels extends Mock implements Labels {}

class _Inventory extends Mock implements WalletInventory {}

void main() {
  late _Labels labels;
  late WalletUtxoRepositoryImpl repository;

  const a = (txId: 'a', vout: 0);
  const b = (txId: 'b', vout: 1);

  Label stored(int id, String text, String reference, {LabelType? type}) =>
      Label(
        id: id,
        type: type ?? LabelType.output,
        label: text,
        reference: reference,
      );

  setUpAll(
    () => registerFallbackValue(NewLabel.tx(transactionId: '', label: '')),
  );

  setUp(() {
    labels = _Labels();
    repository = WalletUtxoRepositoryImpl(
      inventory: _Inventory(),
      labelsFacade: labels,
      loadWallet: (_) => fail('Labels must not load the wallet'),
      labelFrozenOutpoints: () => fail('Unexpected read'),
      freezeWalletOutpoints: (_, _) => fail('Unexpected freeze'),
      unfreezeOutpoints: (_) => fail('Unexpected unfreeze'),
    );
    when(() => labels.store(any())).thenAnswer((invocation) async {
      final label = invocation.positionalArguments.single as NewLabel;
      return Ok(stored(9, label.label, label.reference));
    });
    when(() => labels.trash(any())).thenAnswer((_) async => const Ok(null));
  });

  test('adding stores an output label on each coin that lacks it', () async {
    when(() => labels.fetch(reference: 'a:0'))
        .thenAnswer((_) async => Ok([stored(1, 'cold', 'a:0')]));
    when(() => labels.fetch(reference: 'b:1')).thenAnswer(
      (_) async => Ok([stored(2, 'cold', 'b:1', type: LabelType.address)]),
    );

    final result = await repository.addOutputLabel(
      walletId: 'w1',
      outpoints: [a, b],
      label: 'cold',
    );

    expect(result, isA<Ok<void, CoinsFailure>>());
    final added = verify(() => labels.store(captureAny())).captured;
    expect(added, hasLength(1));
    final label = added.single as NewLabel;
    expect(label.type, LabelType.output);
    expect(label.reference, 'b:1');
    expect(label.label, 'cold');
    expect(label.origin, 'w1');
  });

  test('removing trashes every output copy and leaves other labels', () async {
    when(() => labels.fetch(reference: 'a:0')).thenAnswer(
      (_) async => Ok([
        stored(1, 'cold', 'a:0'),
        stored(2, 'cold', 'a:0'),
        stored(3, 'rent', 'a:0'),
        stored(4, 'cold', 'a:0', type: LabelType.address),
      ]),
    );

    final result = await repository.removeOutputLabel(
      outpoints: [a],
      label: 'cold',
    );

    expect(result, isA<Ok<void, CoinsFailure>>());
    expect(verify(() => labels.trash(captureAny())).captured, [1, 2]);
  });

  test('a label store that cannot be read is a label failure', () async {
    when(() => labels.fetch(reference: 'a:0'))
        .thenAnswer((_) async => const Err(LabelsStorageNotReadyFailure()));

    final result = await repository.addOutputLabel(
      walletId: 'w1',
      outpoints: [a],
      label: 'cold',
    );

    expect(result, isA<Err<void, CoinsFailure>>());
    expect((result as Err).failure, isA<CoinsLabelFailure>());
    verifyNever(() => labels.store(any()));
  });

  test('an app label can be neither put on a coin nor taken off', () async {
    final added = await repository.addOutputLabel(
      walletId: 'w1',
      outpoints: [a],
      label: 'swaps',
    );
    final removed = await repository.removeOutputLabel(
      outpoints: [a],
      label: 'swaps',
    );

    expect((added as Err).failure, isA<CoinsLabelFailure>());
    expect((removed as Err).failure, isA<CoinsLabelFailure>());
    verifyNever(() => labels.store(any()));
    verifyNever(() => labels.trash(any()));
  });
}
