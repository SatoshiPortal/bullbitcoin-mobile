import 'package:bull_ui/bull_ui.dart';

import '../generated/l10n/exchange_localizations.dart';
import 'exchange_explainer_page.dart';
import 'support_chat_composer.dart';

final class ExchangeSupportChatPage extends StatelessWidget {
  final Widget thread;
  final Widget progress;
  final VoidCallback onBack;

  const ExchangeSupportChatPage({
    required this.thread,
    this.progress = const SizedBox.shrink(),
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) => BullScaffold(
    body: SafeArea(
      bottom: false,
      child: Column(
        children: [
          BullTopBar(
            title: ExchangeLocalizations.of(context).exchangeSupportChatTitle,
            onBack: onBack,
          ),
          SizedBox(height: 3, child: progress),
          Expanded(child: thread),
        ],
      ),
    ),
  );
}

final class ExchangeSupportChatThread extends StatelessWidget {
  final int count;
  final Widget Function(BuildContext, int) message;
  final ScrollController? controller;
  final bool showOlder;
  final VoidCallback? onOlder;

  const ExchangeSupportChatThread({
    required this.count,
    required this.message,
    this.controller,
    this.showOlder = false,
    this.onOlder,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    if (count == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: BullText(
            loc.exchangeSupportChatEmptyState,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ),
      );
    }
    final older = onOlder;
    return ListView.builder(
      controller: controller,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xxs,
        BullSpacing.page,
        BullSpacing.md,
      ),
      itemCount: count + (showOlder ? 1 : 0),
      itemBuilder: (context, index) => index < count
          ? message(context, index)
          : Center(
              child: Padding(
                padding: const EdgeInsets.all(BullSpacing.xs),
                child: older == null
                    ? const SizedBox.shrink()
                    : BullTextLink(
                        text: loc.exchangeSupportChatLoadOlder,
                        onTap: older,
                      ),
              ),
            ),
    );
  }
}

final class ExchangeSupportChatContent extends StatelessWidget {
  final Widget thread;
  final Widget draft;

  const ExchangeSupportChatContent({
    required this.thread,
    required this.draft,
    super.key,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: thread),
      draft,
    ],
  );
}

final class ExchangeSupportChatDraft extends StatelessWidget {
  final String text;
  final bool hasAttachments;
  final List<Widget> above;
  final VoidCallback? onAttach;
  final VoidCallback? onSend;
  final ValueChanged<String> onChanged;

  const ExchangeSupportChatDraft({
    this.text = '',
    this.hasAttachments = false,
    this.above = const [],
    this.onAttach,
    this.onSend,
    required this.onChanged,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return SupportChatComposer(
      attachTooltip: loc.exchangeSupportChatAttachTooltip,
      sendTooltip: loc.exchangeSupportChatSendTooltip,
      onAttach: onAttach,
      onSend: onSend,
      above: above,
      field: BullInputText(
        value: text,
        semanticLabel: loc.exchangeSupportChatInputHint,
        hint: hasAttachments && text.trim().isEmpty
            ? loc.exchangeSupportChatMessageRequired
            : loc.exchangeSupportChatInputHint,
        maxLines: 4,
        onChanged: onChanged,
      ),
    );
  }
}

final class ExchangeSupportLoginPage extends StatelessWidget {
  final String? loginLabel;
  final VoidCallback? onLogin;
  final VoidCallback onBack;

  const ExchangeSupportLoginPage({
    this.loginLabel,
    this.onLogin,
    required this.onBack,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final loc = ExchangeLocalizations.of(context);
    return ExchangeExplainerPage(
      title: loc.exchangeSupportChatTitle,
      headline: loc.exchangeSupportLoginHeadline,
      lines: [loc.exchangeSupportLoginChatRequired],
      onBack: onBack,
      action: BullStackAction(
        label: loginLabel ?? loc.exchangeAccessSignIn,
        onPressed: onLogin,
      ),
    );
  }
}
