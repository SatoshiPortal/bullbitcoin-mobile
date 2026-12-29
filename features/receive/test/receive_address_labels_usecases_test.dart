import 'package:flutter_test/flutter_test.dart';
import 'package:labels/labels.dart';
import 'package:mocktail/mocktail.dart';
import 'package:primitives/primitives.dart';
import 'package:receive/src/domain/receive_failure.dart';
import 'package:receive/src/domain/usecases/add_receive_address_label_usecase.dart';
import 'package:receive/src/domain/usecases/load_receive_address_labels_usecase.dart';
import 'package:receive/src/domain/usecases/remove_receive_address_label_usecase.dart';

class _Labels extends Mock implements Labels {}

const _address = 'bc1qreceive';

Label _addr(int id, String label) =>
    Label.addr(id: id, address: _address, label: label);

void main() {
  late _Labels labels;

  setUpAll(() {
    registerFallbackValue(
      NewLabel.addr(address: _address, origin: 'wallet', label: 'x'),
    );
  });

  setUp(() => labels = _Labels());

  void stored(List<Label> value) =>
      when(() => labels.fetch(reference: _address))
          .thenAnswer((_) async => Ok(value));

  group('LoadReceiveAddressLabelsUsecase', () {
    test('lists the address labels once each, in order, without system '
        'labels or other kinds', () async {
      stored([
        _addr(1, 'Rent'),
        _addr(2, LabelSystem.swaps.label),
        Label.tx(id: 3, transactionId: _address, label: 'Not an address'),
        _addr(4, 'Savings'),
        _addr(5, 'Rent'),
      ]);
      final result = await LoadReceiveAddressLabelsUsecase(labels)
          .execute(_address);
      expect(result, isA<Ok<List<String>, ReceiveFailure>>());
      expect((result as Ok<List<String>, ReceiveFailure>).value, [
        'Rent',
        'Savings',
      ]);
    });

    test('a store failure is a receive failure', () async {
      when(() => labels.fetch(reference: _address))
          .thenAnswer((_) async => const Err(LabelsStorageNotReadyFailure()));
      final result = await LoadReceiveAddressLabelsUsecase(labels)
          .execute(_address);
      expect(result, isA<Err<List<String>, ReceiveFailure>>());
    });
  });

  group('AddReceiveAddressLabelUsecase', () {
    test('stores the label on the address for its wallet', () async {
      when(() => labels.store(any()))
          .thenAnswer((_) async => Ok(_addr(9, 'Rent')));
      final result = await AddReceiveAddressLabelUsecase(labels)
          .execute(address: _address, walletId: 'wallet', label: 'Rent');
      expect(result, isA<Ok<void, ReceiveFailure>>());
      final saved =
          verify(() => labels.store(captureAny())).captured.single as NewLabel;
      expect(saved.reference, _address);
      expect(saved.label, 'Rent');
      expect(saved.type, LabelType.address);
    });

    test('a store failure means the label was not saved', () async {
      when(() => labels.store(any()))
          .thenAnswer((_) async => const Err(LabelsStorageNotReadyFailure()));
      final result = await AddReceiveAddressLabelUsecase(labels)
          .execute(address: _address, walletId: 'wallet', label: 'Rent');
      expect(result, isA<Err<void, ReceiveFailure>>());
      expect(
        (result as Err<void, ReceiveFailure>).failure,
        isA<ReceiveNoteNotSavedFailure>(),
      );
    });
  });

  group('RemoveReceiveAddressLabelUsecase', () {
    test('trashes every copy of that label and leaves the others', () async {
      stored([
        _addr(1, 'Rent'),
        _addr(2, 'Savings'),
        _addr(3, 'Rent'),
        Label.tx(id: 4, transactionId: _address, label: 'Rent'),
      ]);
      when(() => labels.trash(any())).thenAnswer((_) async => const Ok(null));
      final result = await RemoveReceiveAddressLabelUsecase(labels)
          .execute(address: _address, label: 'Rent');
      expect(result, isA<Ok<void, ReceiveFailure>>());
      final trashed = verify(() => labels.trash(captureAny())).captured;
      expect(trashed, [1, 3]);
    });

    test('a trash failure means the label was not removed', () async {
      stored([_addr(1, 'Rent')]);
      when(() => labels.trash(any()))
          .thenAnswer((_) async => const Err(LabelsStorageNotReadyFailure()));
      final result = await RemoveReceiveAddressLabelUsecase(labels)
          .execute(address: _address, label: 'Rent');
      expect(result, isA<Err<void, ReceiveFailure>>());
    });
  });
}
