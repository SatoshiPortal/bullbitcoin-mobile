import 'package:exchange/exchange.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart'
    show
        BullBottomSheet,
        BullButton,
        BullFadingLinearProgress,
        BullGlyph,
        BullGlyphShape,
        BullListGroup,
        BullListRow,
        BullListRowDensity,
        BullInputText,
        BullScaffold,
        BullShapesX,
        BullSizes,
        BullSnackBar,
        BullSpacing,
        BullText,
        BullTextLink,
        BullThemeX,
        BullTopBar,
        BullTypographyX,
        Gap,
        bullDateLocale;
import 'package:file_system/file_system.dart';
import 'package:intl/intl.dart';

import '../../exchange_l10n.dart';
import '../data/attachment_picker_repository_impl.dart';
import '../domain/usecases/create_log_attachment_usecase.dart';
import '../domain/usecases/get_support_chat_message_attachment_usecase.dart';
import '../domain/usecases/get_support_chat_messages_usecase.dart';
import '../domain/usecases/pick_file_attachment_usecase.dart';
import '../domain/usecases/open_support_chat_attachment_usecase.dart';
import '../domain/usecases/pick_image_attachments_usecase.dart';
import '../domain/usecases/send_support_chat_message_usecase.dart';
import '../presentation/exchange_support_chat_failure_l10n.dart';
import '../presentation/support_chat_bloc.dart';
import '../presentation/support_chat_machine.dart';
import '../widgets/support_chat_bubble.dart';
import '../widgets/support_chat_composer.dart';

class ExchangeSupportChatView extends StatelessWidget {
  const ExchangeSupportChatView({
    super.key,
    required this.exchange,
    required this.onBack,
    required this.onMessagesRead,
    this.initialMessage,
  });

  final Exchange exchange;
  final VoidCallback onBack;

  /// Called each time the newest messages have been shown to the user.
  final VoidCallback onMessagesRead;
  final String? initialMessage;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) {
        final messages = GetSupportChatMessagesUsecase(exchange: exchange);
        final send = SendSupportChatMessageUsecase(exchange: exchange);
        final pickFile = PickFileAttachmentUsecase(
          fileSystem: const FileSystem.open(),
        );
        final pick = PickImageAttachmentsUsecase(
          repository: AttachmentPickerRepositoryImpl(),
        );
        final logs = CreateLogAttachmentUsecase();
        final open = OpenSupportChatAttachmentUsecase(
          getAttachment: GetSupportChatMessageAttachmentUsecase(
            exchange: exchange,
          ),
        );
        return SupportChatBloc(
          effects: (
            fetchPage: (page) =>
                messages.execute(page: page, pageSize: supportChatPageSize),
            send: (text, attachments) => send.execute(
              text: text,
              attachments: attachments.isEmpty ? null : attachments,
            ),
            pickImages: pick.execute,
            pickFile: pickFile.execute,
            buildLogs: logs.execute,
            openAttachment: open.execute,
            newestShown: onMessagesRead,
          ),
          notifications: exchange.notifications,
          draft: initialMessage,
        );
      },
      child: BullScaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              BullTopBar(
                title: context.loc.exchangeSupportChatTitle,
                onBack: onBack,
              ),
              const SizedBox(height: 3, child: _ChatProgress()),
              const Expanded(child: _ChatBody()),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChatProgress extends StatelessWidget {
  const _ChatProgress();

  @override
  Widget build(BuildContext context) {
    final busy = context.select(
      (SupportChatBloc bloc) =>
          bloc.state.opening.isNotEmpty ||
          switch (bloc.state.thread) {
            ChatThreadLoading() => true,
            ChatThreadLoaded(older: ChatOlderLoading()) => true,
            ChatThreadLoaded() || ChatThreadLoadFailed() => false,
          },
    );
    return BullFadingLinearProgress(trigger: busy);
  }
}

class _ChatBody extends StatefulWidget {
  const _ChatBody();

  @override
  State<_ChatBody> createState() => _ChatBodyState();
}

class _ChatBodyState extends State<_ChatBody> {
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 200) {
      context.read<SupportChatBloc>().add(const ChatOlderRequested());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: BlocConsumer<SupportChatBloc, SupportChatState>(
            listenWhen: (previous, current) =>
                previous.notice != current.notice && current.notice != null,
            listener: (context, state) {
              if (state.notice case final notice?) {
                BullSnackBar.show(
                  context,
                  message: notice.failure.toTranslated(context),
                );
              }
            },
            builder: (context, state) => switch (state.thread) {
              ChatThreadLoading() => const SizedBox.shrink(),
              ChatThreadLoadFailed(:final failure) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(BullSpacing.page),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      BullText(
                        failure.toTranslated(context),
                        textAlign: TextAlign.center,
                        style: context.bullType.body.copyWith(
                          color: context.bull.error,
                        ),
                      ),
                      const Gap(BullSpacing.md),
                      BullButton.secondary(
                        label: context.loc.retry,
                        onPressed: () => context.read<SupportChatBloc>().add(
                          const ChatRetryPressed(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              final ChatThreadLoaded thread => _thread(context, state, thread),
            },
          ),
        ),
        const _MessageInput(),
      ],
    );
  }

  Widget _thread(
    BuildContext context,
    SupportChatState state,
    ChatThreadLoaded thread,
  ) {
    final outgoing = state.outgoing.reversed.toList();
    if (thread.messages.isEmpty && outgoing.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(BullSpacing.page),
          child: BullText(
            context.loc.exchangeSupportChatEmptyState,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              color: context.bull.textMuted,
            ),
          ),
        ),
      );
    }
    final count = outgoing.length + thread.messages.length;
    return ListView.builder(
      controller: _scrollController,
      reverse: true,
      padding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.xxs,
        BullSpacing.page,
        BullSpacing.md,
      ),
      itemCount: count + (thread.startReached ? 0 : 1),
      itemBuilder: (context, index) {
        if (index < outgoing.length) {
          final message = outgoing[index];
          return _MessageBubble(
            message: SupportChatMessage(
              text: message.text,
              isAdmin: false,
              attachments: message.attachments,
            ),
            sending: message is ChatOutgoingSending,
          );
        }
        if (index < count) {
          return _MessageBubble(
            message: thread.messages[index - outgoing.length],
          );
        }
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(BullSpacing.xs),
            child: switch (thread.older) {
              ChatOlderLoading() => const SizedBox.shrink(),
              ChatOlderIdle() => BullTextLink(
                text: context.loc.exchangeSupportChatLoadOlder,
                onTap: () => context.read<SupportChatBloc>().add(
                  const ChatOlderRequested(),
                ),
              ),
            },
          ),
        );
      },
    );
  }
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, this.sending});

  final SupportChatMessage message;

  /// Set for a message sent from this screen that the thread doesn't show
  /// yet: true while it is sent, false once the exchange accepted it.
  final bool? sending;

  @override
  Widget build(BuildContext context) {
    // The side comes from the server's sender, never from a second lookup
    // (CHAT-11).
    final isUserMessage = message.isAdmin == false;
    final sending = this.sending;

    return SupportChatBubble(
      isUser: isUserMessage,
      sender: isUserMessage ? null : context.loc.exchangeSupportChatSupportName,
      text: message.text,
      attachments: [
        for (final attachment in message.attachments ?? const [])
          _AttachmentWidget(
            attachment: attachment,
            isUserMessage: isUserMessage,
            openable: sending == null,
          ),
      ],
      footer: switch ((sending, message.createdAt)) {
        (final sending?, _) => Icon(sending ? Icons.schedule : Icons.done),
        (null, final createdAt?) => Text(_formatTime(createdAt, context)),
        (null, null) => null,
      },
    );
  }

  String _formatTime(DateTime dateTime, BuildContext context) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);
    final locale = bullDateLocale(context);

    if (difference.inDays == 0) {
      return DateFormat.jm(locale).format(dateTime);
    } else if (difference.inDays == 1) {
      return '${context.loc.exchangeSupportChatYesterday} ${DateFormat.jm(locale).format(dateTime)}';
    } else if (difference.inDays < 7) {
      return DateFormat.E(locale).add_jm().format(dateTime);
    } else {
      return DateFormat.MMMd(locale).add_jm().format(dateTime);
    }
  }
}

class _MessageInput extends StatelessWidget {
  const _MessageInput();

  Future<void> _openAttachSheet(BuildContext context) {
    final bloc = context.read<SupportChatBloc>();
    final logDraft = context.loc.exchangeSupportChatLogDraft;
    return BullBottomSheet.show<void>(
      context: context,
      child: Builder(
        builder: (sheetContext) {
          void pick(SupportChatEvent event) {
            Navigator.of(sheetContext).pop();
            bloc.add(event);
          }

          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                BullSpacing.page,
                0,
                BullSpacing.page,
                BullSpacing.md,
              ),
              child: BullListGroup(
                children: [
                  BullListRow(
                    title: sheetContext.loc.exchangeSupportChatAttachPhoto,
                    icon: Icons.photo_outlined,
                    density: BullListRowDensity.compact,
                    showChevron: false,
                    onTap: () => pick(const ChatAttachPressed()),
                  ),
                  BullListRow(
                    title: sheetContext.loc.exchangeSupportChatAttachFile,
                    icon: Icons.insert_drive_file_outlined,
                    density: BullListRowDensity.compact,
                    showChevron: false,
                    onTap: () => pick(const ChatAttachFilePressed()),
                  ),
                  BullListRow(
                    title: sheetContext.loc.exchangeSupportChatAttachAppLogs,
                    subtitle:
                        sheetContext.loc.exchangeSupportChatAttachAppLogsHint,
                    icon: Icons.format_list_bulleted,
                    density: BullListRowDensity.compact,
                    showChevron: false,
                    onTap: () => pick(ChatLogsPressed(logDraft)),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final composer = context.select(
      (SupportChatBloc bloc) => bloc.state.composer,
    );
    final bloc = context.read<SupportChatBloc>();

    return SupportChatComposer(
      attachTooltip: context.loc.exchangeSupportChatAttachTooltip,
      sendTooltip: context.loc.exchangeSupportChatSendTooltip,
      onAttach: composer.attaching is ChatAttachIdle
          ? () => _openAttachSheet(context)
          : null,
      onSend: composer.text.trim().isEmpty
          ? null
          : () => bloc.add(const ChatSendPressed()),
      above: [
        if (composer.problem case final problem?)
          SupportChatComposerProblem(problem.toTranslated(context)),
        if (composer.attachments.isNotEmpty)
          SizedBox(
            height: 68,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: BullSpacing.sm),
              itemCount: composer.attachments.length,
              separatorBuilder: (_, _) => const Gap(BullSpacing.xs),
              itemBuilder: (context, index) {
                final attachment = composer.attachments[index];
                return _AttachmentPreviewWidget(
                  attachment: attachment,
                  onRemove: () => bloc.add(ChatAttachmentRemoved(attachment)),
                );
              },
            ),
          ),
      ],
      field: BullInputText(
        value: composer.text,
        hint: composer.attachments.isNotEmpty && composer.text.trim().isEmpty
            ? context.loc.exchangeSupportChatMessageRequired
            : context.loc.exchangeSupportChatInputHint,
        maxLines: 4,
        onChanged: (text) => bloc.add(ChatDraftChanged(text)),
      ),
    );
  }
}

String _shortenFileName(String fileName) {
  if (fileName.length <= 20) return fileName;
  final lastDot = fileName.lastIndexOf('.');
  if (lastDot <= 0 || lastDot == fileName.length - 1) {
    return '${fileName.substring(0, 15)}...${fileName.substring(fileName.length - 4)}';
  }
  final extension = fileName.substring(lastDot + 1);
  final nameWithoutExt = fileName.substring(0, lastDot);
  if (nameWithoutExt.length <= 15) return fileName;
  return '${nameWithoutExt.substring(0, 15)}...$extension';
}

enum _AttachmentKind {
  image(Icons.photo_outlined),
  pdf(Icons.picture_as_pdf_outlined),
  log(Icons.format_list_bulleted),
  file(Icons.insert_drive_file_outlined);

  const _AttachmentKind(this.icon);

  final IconData icon;

  static _AttachmentKind of(SupportChatMessageAttachment attachment) {
    if (attachment.fileType?.startsWith('image/') ?? false) return image;
    if (attachment.fileType == 'application/pdf') return pdf;
    if (attachment.fileName?.contains('.BullLog.') ?? false) return log;
    return file;
  }
}

class _AttachmentWidget extends StatelessWidget {
  const _AttachmentWidget({
    required this.attachment,
    required this.isUserMessage,
    required this.openable,
  });

  final SupportChatMessageAttachment attachment;
  final bool isUserMessage;
  final bool openable;

  @override
  Widget build(BuildContext context) {
    final kind = _AttachmentKind.of(attachment);
    final attachmentId = openable ? attachment.attachmentId : null;
    final isLoading = context.select(
      (SupportChatBloc bloc) =>
          attachmentId != null && bloc.state.opening.contains(attachmentId),
    );
    final label = switch (attachment.fileName) {
      final name? => _shortenFileName(name),
      null => switch (kind) {
        _AttachmentKind.image => context.loc.exchangeSupportChatAttachmentImage,
        _ => context.loc.exchangeSupportChatAttachmentUnknownFile,
      },
    };

    return SupportChatAttachmentChip(
      icon: kind.icon,
      label: label,
      isUser: isUserMessage,
      trailing: !isUserMessage && attachmentId != null
          ? const Icon(Icons.download)
          : null,
      enabled: !isLoading,
      onTap: attachmentId == null
          ? null
          : () => context.read<SupportChatBloc>().add(
              ChatOpenPressed(attachmentId),
            ),
    );
  }
}

class _AttachmentPreviewWidget extends StatelessWidget {
  const _AttachmentPreviewWidget({
    required this.attachment,
    required this.onRemove,
  });

  final SupportChatMessageAttachment attachment;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final kind = _AttachmentKind.of(attachment);
    final radius = BorderRadius.circular(context.bullShapes.card);
    final fileData = attachment.fileData;
    // Decode at thumbnail size: a full-resolution decode of a large photo
    // costs far more memory than the 60 dp tile shows.
    final cacheSide = (60 * MediaQuery.devicePixelRatioOf(context)).round();

    return SizedBox(
      width: 72,
      height: 72,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: context.bull.surfaceContainer,
                borderRadius: radius,
                border: Border.all(color: context.bull.outlineVariant),
              ),
              child: kind == _AttachmentKind.image && fileData != null
                  ? ClipRRect(
                      borderRadius: radius,
                      child: Image.memory(
                        fileData,
                        width: 60,
                        height: 60,
                        fit: BoxFit.cover,
                        cacheWidth: cacheSide,
                        errorBuilder: (context, error, stackTrace) => Icon(
                          Icons.broken_image_outlined,
                          color: context.bull.textMuted,
                        ),
                      ),
                    )
                  : Icon(kind.icon, color: context.bull.text),
            ),
          ),
          // A 48 dp target whose visible badge sits on the thumbnail's
          // corner.
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              onPressed: onRemove,
              alignment: AlignmentDirectional.topEnd,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(
                width: BullSizes.touchTarget,
                height: BullSizes.touchTarget,
              ),
              icon: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: context.bull.secondary,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: BullGlyph(
                  BullGlyphShape.close,
                  size: 12,
                  color: context.bull.onSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
