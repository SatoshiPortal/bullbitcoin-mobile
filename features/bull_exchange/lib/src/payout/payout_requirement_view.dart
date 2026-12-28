import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/presentation/interac_answer_problem_l10n.dart';
import 'package:bull_exchange/src/steps_l10n.dart';
import 'package:bull_exchange/src/widgets/flow_status_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:exchange/steps.dart';

/// The page of the payout requirement [running] is meeting (Interac
/// security answer, virtual IBAN, virtual payee). Every input and button is a
/// requirements event; the flow wraps it in its own.
class PayoutRequirementView extends StatelessWidget {
  const PayoutRequirementView({
    super.key,
    required this.title,
    required this.running,
    required this.onEvent,
    required this.onBack,
  });

  final String title;
  final RequirementsRunning running;

  /// The flow's back event, on every requirement page.
  final VoidCallback onBack;
  final void Function(RequirementsEvent event) onEvent;

  @override
  Widget build(BuildContext context) => switch (running.current) {
    InteracStep(:final state) => _InteracView(
      state: state,
      onEvent: (event) => onEvent(RequirementInteracEvent(event)),
      onBack: onBack,
    ),
    VirtualIbanStep(:final state) => _virtualIban(context, state),
    VirtualPayeeStep(:final state) => _virtualPayee(context, state),
  };

  Widget _virtualIban(BuildContext context, VirtualIbanState state) {
    void send(VirtualIbanEvent event) =>
        onEvent(RequirementVirtualIbanEvent(event));
    final regular = FlowAction(
      context.loc.recipientsConfidentialSepaUseRegularSepa,
      () => send(const VibanDeclinePressed()),
      primary: false,
    );
    final retry = FlowAction(
      context.loc.retry,
      () => send(const VibanRetryPressed()),
    );
    return switch (state) {
      VibanLoading() ||
      VibanActive() ||
      VibanDeclined() ||
      VibanSessionEnded() => FlowStatusView(
        title: title,
        onBack: onBack,
        busy: true,
      ),
      VibanLoadFailed(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry, regular],
      ),
      VibanIntro(:final ownerName) => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsVirtualIbanIntroTitle,
        message:
            '${context.loc.recipientsVirtualIbanIntroDescription}\n\n'
            '${context.loc.recipientsVirtualIbanAccountOwnerName}: $ownerName\n\n'
            '${context.loc.recipientsVirtualIbanNameWarningDescription}',
        actions: [
          FlowAction(
            context.loc.recipientsVirtualIbanActivate,
            () => send(const VibanCreatePressed()),
          ),
          regular,
        ],
      ),
      VibanCreating() || VibanVerifying() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsVirtualIbanActivatingTitle,
        busy: true,
      ),
      VibanCreateFailed(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry, regular],
      ),
      VibanUnverified(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        message:
            '${context.loc.exchangeStepUnverified}\n${problem.toTranslated(context)}',
        isError: true,
        actions: [retry, regular],
      ),
      VibanActivating() || VibanPaused() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsVirtualIbanActivatingTitle,
        message: context.loc.recipientsVirtualIbanActivatingDescription,
        busy: true,
        actions: [regular],
      ),
      VibanTimedOut() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsVirtualIbanActivatingTitle,
        message: context.loc.exchangeStepTimedOut,
        actions: [retry, regular],
      ),
    };
  }

  Widget _virtualPayee(BuildContext context, VirtualPayeeState state) {
    void send(VirtualPayeeEvent event) =>
        onEvent(RequirementVirtualPayeeEvent(event));
    final regular = FlowAction(
      context.loc.recipientsConfidentialSepaUseRegularSepa,
      () => send(const PayeeDeclinePressed()),
      primary: false,
    );
    final retry = FlowAction(
      context.loc.retry,
      () => send(const PayeeRetryPressed()),
    );
    return switch (state) {
      PayeeLoading() ||
      PayeeActivating() ||
      PayeeActive() ||
      PayeeDeclined() ||
      PayeeSessionEnded() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsConfidentialSepaActivatingTitle,
        busy: true,
      ),
      PayeeLoadFailed(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry, regular],
      ),
      PayeeActivateFailed(:final problem) => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsConfidentialSepaNotActivatedTitle,
        message: problem.toTranslated(context),
        isError: true,
        actions: [retry, regular],
      ),
      PayeePending() || PayeePaused() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsConfidentialSepaActivatingTitle,
        message: context.loc.recipientsConfidentialSepaActivatingDescription,
        busy: true,
        actions: [regular],
      ),
      PayeeTimedOut() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsConfidentialSepaActivatingTitle,
        message: context.loc.exchangeStepTimedOut,
        actions: [retry, regular],
      ),
      PayeeUnknownStatus() => FlowStatusView(
        title: title,
        onBack: onBack,
        headline: context.loc.recipientsConfidentialSepaStatusUnknownTitle,
        message: context.loc.recipientsConfidentialSepaStatusUnknownDescription,
        isError: true,
        actions: [retry, regular],
      ),
    };
  }
}

/// The Interac page while the order its answer belongs to is created (Sell):
/// the answer as given, locked, with the loading bar under the top bar, so
/// Continue does not fall back to the recipients before the review opens.
class InteracSubmittingView extends StatelessWidget {
  const InteracSubmittingView({
    super.key,
    required this.evidence,
    required this.onBack,
  });

  final InteracSecurityEvidence evidence;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => _InteracView(
    state: InteracAnswered(evidence),
    onEvent: (_) {},
    onBack: onBack,
    submitting: true,
  );
}

/// The Interac security question and answer: prefilled from the recipient,
/// checked by the step on Continue (3–40 characters, answer letters, digits
/// and hyphens).
class _InteracView extends StatefulWidget {
  const _InteracView({
    required this.state,
    required this.onEvent,
    required this.onBack,
    this.submitting = false,
  });

  final InteracSecurityState state;
  final void Function(InteracSecurityEvent event) onEvent;
  final VoidCallback onBack;

  /// The order this answer belongs to is being created: the fields are
  /// locked and the loading bar runs under the top bar.
  final bool submitting;

  @override
  State<_InteracView> createState() => _InteracViewState();
}

class _InteracViewState extends State<_InteracView> {
  late final TextEditingController _question;
  late final TextEditingController _answer;

  @override
  void initState() {
    super.initState();
    final (question, answer) = switch (widget.state) {
      InteracEditing(:final question, :final answer) => (question, answer),
      InteracAnswered(:final evidence) => (
        evidence.answer.question,
        evidence.answer.answer,
      ),
    };
    _question = TextEditingController(text: question);
    _answer = TextEditingController(text: answer);
  }

  @override
  void dispose() {
    _question.dispose();
    _answer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    final editing = switch (widget.state) {
      final InteracEditing editing => editing,
      InteracAnswered() => null,
    };
    final problem = editing?.problem?.toTranslated(context);
    final saveAsDefault = switch (widget.state) {
      InteracEditing(:final saveAsDefault) => saveAsDefault,
      InteracAnswered(:final evidence) => evidence.saveAsDefault,
    };
    final submitting = widget.submitting;
    Widget label(String text) => Padding(
      padding: const EdgeInsets.only(bottom: BullSpacing.xs),
      child: Text(
        text.toUpperCase(),
        style: type.sectionLabel.copyWith(color: colors.text),
      ),
    );
    void continuePressed() => widget.onEvent(const InteracContinuePressed());
    // Field Manual form page (prototype `ex-pay-security`): a line on why the
    // answer matters, the two fields, the default choice, the action pinned.
    return BullPageShell(
      title: context.loc.withdrawInteracSecurityDetailsTitle,
      onBack: widget.onBack,
      progress: BullFadingLinearProgress(trigger: submitting),
      bodyPadding: const EdgeInsets.fromLTRB(
        BullSpacing.page,
        BullSpacing.sm,
        BullSpacing.page,
        BullSpacing.lg,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.loc.withdrawInteracSecurityIntro,
            style: type.body.copyWith(color: colors.textMuted),
          ),
          const Gap(BullSpacing.md),
          label(context.loc.recipientsFieldSecurityQuestion),
          BullInputText(
            controller: _question,
            value: _question.text,
            semanticLabel: context.loc.recipientsFieldSecurityQuestion,
            maxLength: 40,
            maxLines: 1,
            disabled: submitting,
            onChanged: (text) => widget.onEvent(InteracQuestionTyped(text)),
          ),
          const Gap(BullSpacing.md),
          label(context.loc.recipientsFieldSecurityAnswer),
          BullInputText(
            controller: _answer,
            value: _answer.text,
            semanticLabel: context.loc.recipientsFieldSecurityAnswer,
            maxLength: 40,
            maxLines: 1,
            disabled: submitting,
            enableSuggestions: false,
            autocorrect: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            onChanged: (text) => widget.onEvent(InteracAnswerTyped(text)),
            onDone: (_) => continuePressed(),
          ),
          // Right under the answer's counter; the row keeps its 48 dp target.
          // The whole row toggles; it reads as one checkbox named by its text.
          MergeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: editing == null
                  ? null
                  : () => widget.onEvent(
                      InteracSaveAsDefaultSet(save: !saveAsDefault),
                    ),
              child: BullListRow(
                title: context.loc.withdrawInteracSaveAsDefault,
                density: BullListRowDensity.compact,
                padding: EdgeInsets.zero,
                leading: BullCheckbox(
                  checked: saveAsDefault,
                  disabled: editing == null,
                  onChanged: (checked) =>
                      widget.onEvent(InteracSaveAsDefaultSet(save: checked)),
                ),
              ),
            ),
          ),
          if (problem != null) ...[
            const Gap(BullSpacing.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                problem,
                style: type.label.copyWith(color: colors.error),
              ),
            ),
          ],
        ],
      ),
      footer: BullButton.primary(
        label: context.loc.recipientsContinue,
        uppercase: true,
        onPressed: editing == null ? null : continuePressed,
      ),
    );
  }
}
