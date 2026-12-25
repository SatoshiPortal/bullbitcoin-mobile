import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/atlas_fixture_variants.dart';
import 'package:atlas/frames/atlas_links.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show
        ExchangeLocalizations,
        ExchangeSupportChatContent,
        ExchangeSupportChatDraft,
        ExchangeSupportChatPage,
        ExchangeSupportChatThread,
        ExchangeSupportLoginPage,
        SupportChatBubble;
import 'package:material_ui/material_ui.dart';

const _conversation = <({bool isUser, String text})>[
  (isUser: false, text: 'Yes, we can check the status here.'),
  (isUser: true, text: 'Can you help me check my deposit?'),
];

final class ExchangeSupportChatFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeSupportChatFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) {
      final loc = ExchangeLocalizations.of(context);
      final variant = AtlasFixtureVariants.of(context, entry.id);
      void exit() =>
          AtlasLink.back(context, fallbackEntryId: 'exchange-dashboard');
      if (variant != 'thread' && variant != 'empty') {
        return ExchangeSupportLoginPage(
          onBack: exit,
          onLogin: () => AtlasLink.open(context, 'exchange-auth'),
        );
      }
      final messages = variant == 'empty'
          ? const <({bool isUser, String text})>[]
          : _conversation;
      return ExchangeSupportChatPage(
        onBack: exit,
        thread: ExchangeSupportChatContent(
          thread: ExchangeSupportChatThread(
            count: messages.length,
            message: (context, index) {
              final message = messages[index];
              return SupportChatBubble(
                isUser: message.isUser,
                sender: message.isUser
                    ? null
                    : loc.exchangeSupportChatSupportName,
                text: message.text,
              );
            },
          ),
          draft: ExchangeSupportChatDraft(onChanged: (_) {}),
        ),
      );
    },
  );
}
