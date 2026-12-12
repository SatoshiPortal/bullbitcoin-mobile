import 'dart:convert';

import 'package:bull_ui/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';
import 'package:signers/signers.dart';
import 'package:wallet_import/wallet_import.dart';

void main() {
  testWidgets(
    'QR account choices distinguish invalid input from cancellation',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            ImportLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: Text('Scanner')),
        ),
      );
      final context = tester.element(find.text('Scanner'));
      final invalid = await readWatchOnlyQr(
        context,
        '{}',
        device: SignerDevice.passport,
      );
      expect((invalid as Err).failure, isA<InvalidWatchOnlyInputFailure>());

      final pending = readWatchOnlyQr(
        context,
        jsonEncode({'bip84': 'bip84 descriptor', 'bip49': 'bip49 descriptor'}),
        device: SignerDevice.keystone,
      );
      await tester.pumpAndSettle();
      expect(find.text('Segwit (BIP84)'), findsOneWidget);
      expect(find.text('Nested Segwit (BIP49)'), findsOneWidget);
      Navigator.of(context).pop();
      await tester.pumpAndSettle();
      expect((await pending as Ok).value, isNull);
    },
  );

  testWidgets(
    'Specter origin-prefixed xpub QR resolves to a Specter signer descriptor',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: testBullExtensions),
          localizationsDelegates: const [
            ImportLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: const Scaffold(body: Text('Scanner')),
        ),
      );
      final context = tester.element(find.text('Scanner'));
      const specterPayload =
          '[86241f88/84h/0h/0h]xpub6DJwRncrB8eNrzUq8XxgjwCZsEeWP8FeqBJbJQZ8JfuDwLdAzyjhHiHJieNuar1wjQTyihhMWtaKGE4DUd8uBgtyrNJqF5drwbNVUqb83b7';

      final parsed = await readWatchOnlyQr(
        context,
        specterPayload,
        device: SignerDevice.specter,
      );

      final input = (parsed as Ok<WatchOnlyInput?, ImportFailure>).value;
      expect(input, isA<WatchOnlyDescriptorInput>());
      final descriptorInput = input as WatchOnlyDescriptorInput;
      expect(descriptorInput.signerDevice, SignerDevice.specter);
      expect(descriptorInput.scriptType, ScriptType.bip84);
      expect(descriptorInput.value.descriptor.fingerprint, '86241f88');
    },
  );
}
