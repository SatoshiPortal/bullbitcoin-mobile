import 'package:bip85/src/presentation/bip85_clipboard.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'copy lifetime is independent of the screen and preserves later copies',
    (tester) async {
      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String?;
          }
          if (call.method == 'Clipboard.getData') return {'text': clipboard};
          return null;
        },
      );
      await Bip85Clipboard.copy('test-only-entropy', mayCopy: () => true);
      await tester.pump(const Duration(seconds: 30));
      expect(clipboard, '');
      await Bip85Clipboard.copy('test-only-next', mayCopy: () => true);
      clipboard = 'unrelated copy';
      await tester.pump(const Duration(seconds: 30));
      expect(clipboard, 'unrelated copy');
      await Bip85Clipboard.copy('first', mayCopy: () => true);
      await tester.pump(const Duration(seconds: 20));
      await Bip85Clipboard.copy('second', mayCopy: () => true);
      await tester.pump(const Duration(seconds: 10));
      expect(clipboard, 'second');
      await tester.pump(const Duration(seconds: 20));
      expect(clipboard, '');

      // A refused copy writes nothing and reports it, and leaves the clear of
      // the copy before it in place.
      expect(await Bip85Clipboard.copy('kept', mayCopy: () => true), isTrue);
      expect(clipboard, 'kept');
      expect(
        await Bip85Clipboard.copy('refused', mayCopy: () => false),
        isFalse,
      );
      expect(clipboard, 'kept', reason: 'a refused copy writes nothing');
      await tester.pump(const Duration(seconds: 30));
      expect(
        clipboard,
        '',
        reason: 'a refused copy must not disturb the earlier clear',
      );
    },
  );
}
