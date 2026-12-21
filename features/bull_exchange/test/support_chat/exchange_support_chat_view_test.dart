import 'package:bull_exchange/bull_exchange.dart';
import 'package:bull_exchange/src/support_chat/views/exchange_support_chat_view.dart';
import 'package:bull_ui/bull_ui.dart' show BullUiLocalizations;
import 'package:bull_ui/testing.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

void main() {
  Future<void> pumpChat(
    WidgetTester tester, {
    List<SupportChatMessage> messages = const [],
  }) async {
    final exchange = exchangeForTesting(
      chat: (
        getMessages: ({page, pageSize}) async => Ok(messages),
        sendMessage: ({required text, attachments}) async =>
            fail('unexpected send'),
        getAttachment: (_) async => fail('unexpected download'),
        getUnreadCount: (_) async => fail('unexpected unread count'),
        markAllRead: (_) async => fail('unexpected mark read'),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: testBullExtensions),
        locale: const Locale('en'),
        localizationsDelegates: const [
          BullUiLocalizations.delegate,
          ...ExchangeLocalizations.localizationsDelegates,
        ],
        supportedLocales: ExchangeLocalizations.supportedLocales,
        home: ExchangeSupportChatView(
          exchange: exchange,
          onBack: () {},
          onMessagesRead: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('names the support side of the thread', (tester) async {
    await pumpChat(
      tester,
      messages: [
        SupportChatMessage(
          messageId: '2',
          text: 'Hi! How can we help?',
          isAdmin: true,
          createdAt: DateTime.now(),
        ),
        SupportChatMessage(
          messageId: '1',
          text: 'I hit an error',
          isAdmin: false,
          createdAt: DateTime.now(),
        ),
      ],
    );

    expect(find.text('Bull Bitcoin'), findsOneWidget);
    expect(find.text('Hi! How can we help?'), findsOneWidget);
    expect(find.text('I hit an error'), findsOneWidget);
    expect(find.bySemanticsLabel('Support Chat'), findsOneWidget);
  });

  testWidgets('send is enabled only once the draft has text', (tester) async {
    await pumpChat(tester);
    IconButton send() => tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.send_outlined),
    );

    expect(send().onPressed, isNull);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();

    expect(send().onPressed, isNotNull);
  });

  testWidgets('attach opens a sheet with the photo, file and app log sources', (
    tester,
  ) async {
    await pumpChat(tester);

    await tester.tap(find.byTooltip('Attach'));
    await tester.pumpAndSettle();

    expect(find.text('Attach a photo'), findsOneWidget);
    expect(find.text('Attach a file'), findsOneWidget);
    expect(find.text('Attach app logs'), findsOneWidget);
    expect(find.text('Helps support find the problem'), findsOneWidget);
  });

  testWidgets('composer controls meet the tap target guidelines', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpChat(tester);

    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  testWidgets('renders long dotless attachment names without crashing', (
    tester,
  ) async {
    await pumpChat(
      tester,
      messages: [
        SupportChatMessage(
          messageId: '3',
          text: 'File attached',
          isAdmin: false,
          createdAt: DateTime.now(),
          attachments: const [
            SupportChatMessageAttachment(
              attachmentId: 'a1',
              fileName: 'attachment_without_extension_longer_than_twenty',
              fileType: 'application/octet-stream',
            ),
          ],
        ),
      ],
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('attachment_with...'), findsOneWidget);
  });
}
