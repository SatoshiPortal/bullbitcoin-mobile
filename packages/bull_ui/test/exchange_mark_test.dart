import 'dart:io';

import 'package:bull_ui/src/animations/exchange/exchange_mark.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves the app's logo, or fails until [failures] reaches zero.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.logo, {this.failures = 0});
  final Uint8List logo;
  int failures;
  int loads = 0;
  final keys = <String>[];

  @override
  Future<ByteData> load(String key) async {
    loads++;
    keys.add(key);
    if (failures > 0) {
      failures--;
      throw StateError('asset unavailable');
    }
    return ByteData.sublistView(logo);
  }
}

void main() {
  final logo = [
    File('assets/bull_exchange_mark.png'),
    File('packages/bull_ui/assets/bull_exchange_mark.png'),
  ].firstWhere((file) => file.existsSync()).readAsBytesSync();

  setUp(resetExchangeMark);

  testWidgets('decodes the app logo at the size the seal needs', (
    tester,
  ) async {
    final bundle = _Bundle(logo);
    final image = await tester.runAsync(() => loadExchangeMark(bundle: bundle));
    // The package's own asset, never a path of the host app.
    expect(bundle.keys, ['packages/bull_ui/assets/bull_exchange_mark.png']);
    expect(image, isNotNull);
    expect(image?.width, lessThanOrEqualTo(256));
    expect(image?.height, lessThanOrEqualTo(256));
    // Cropped to the bull, not the full field.
    expect(image?.width, greaterThan(50));
    // Shared: the second scene does not decode again.
    final again = await tester.runAsync(() => loadExchangeMark(bundle: bundle));
    expect(identical(again, image), isTrue);
    expect(bundle.loads, 1);
  });

  testWidgets('a failed load is retried, not remembered', (tester) async {
    final bundle = _Bundle(logo, failures: 1);
    final first = await tester.runAsync(() => loadExchangeMark(bundle: bundle));
    expect(first, isNull);
    final second = await tester.runAsync(
      () => loadExchangeMark(bundle: bundle),
    );
    expect(second, isNotNull);
    expect(bundle.loads, 2);
  });
}
