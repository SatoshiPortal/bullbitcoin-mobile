import 'package:bull_ui/bull_ui.dart';
import 'package:flutter_test/flutter_test.dart';

String _checked(String address) {
  final positions = BullAddressGrid.checkedPositions(address);
  return [
    for (final (index, character) in address.split('').indexed)
      positions.contains(index) ? character : '.',
  ].join();
}

void main() {
  test('a segwit address is checked after its network part and version', () {
    const address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
    final checked = _checked(address);
    expect(checked.substring(0, 4), '....');
    expect(checked.substring(4, 10), 'ar0srr');
    expect(checked.substring(address.length - 6), 'wf5mdq');
    expect(BullAddressGrid.checkedPositions(address), hasLength(18));
  });

  test('the middle six sit halfway through what follows the prefix', () {
    const address = 'bc1qar0srrr7xfkvy5l643lydnw9re59gtzzwf5mdq';
    final positions = BullAddressGrid.checkedPositions(address).toList()
      ..sort();
    final middle = positions.sublist(6, 12);
    expect(middle.first, 4 + (address.length - 4 - 6) ~/ 2);
    expect(middle.last - middle.first, 5);
  });

  test('a taproot or Liquid address skips its own prefix', () {
    expect(
      _checked('bc1p5d7rjq7g6rdk2yhzks9smlaqtedr4dekq08ge8ztwac72sfr9rusxg3297')
          .substring(0, 10),
      '....5d7rjq',
    );
    expect(
      _checked(
        'lq1qqvxk052kf3qtkxmrakx50a9gc3smqad2ync54hzntjt980kfej9kkfe0247rp5h4yzmdftsahhw64uy8pzfe7cpg4fgykm7cv',
      ).substring(0, 10),
      '....qvxk05',
    );
  });

  test('a base58 address skips only its version character', () {
    final checked = _checked('1BvBMSEYstWetqTFn5Au4m4GFg7xJaNVN2');
    expect(checked.substring(0, 7), '.BvBMSE');
  });

  test('a short value is checked whole after its prefix', () {
    expect(BullAddressGrid.checkedPositions('bc1qshort'), {4, 5, 6, 7, 8});
  });
}
