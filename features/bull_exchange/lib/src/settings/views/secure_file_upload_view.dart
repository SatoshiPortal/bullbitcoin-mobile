import '../../exchange_l10n.dart';
import '../presentation/secure_file_upload_bloc.dart';
import '../presentation/secure_file_upload_machine.dart';
import '../presentation/exchange_settings_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class SecureFileUploadView extends StatelessWidget {
  const SecureFileUploadView({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.bull;
    final type = context.bullType;
    return BlocListener<SecureUploadBloc, SecureUploadState>(
      listenWhen: (previous, current) =>
          previous is! UploadDone && current is UploadDone,
      listener: (context, state) => BullSnackBar.show(
        context,
        message: context.loc.exchangeFileUploadSuccess,
      ),
      child: BullPageShell(
        title: context.loc.exchangeFileUploadTitle,
        onBack: () => context.pop(),
        progress: const _UploadProgress(),
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Gap(BullSpacing.sm),
            Semantics(
              header: true,
              child: Text(
                context.loc.exchangeFileUploadDocumentTitle,
                style: type.pageTitle.copyWith(color: colors.text),
              ),
            ),
            const Gap(BullSpacing.sm),
            Text(
              context.loc.exchangeFileUploadInstructions,
              style: type.body.copyWith(color: colors.textMuted),
            ),
            const Gap(BullSpacing.lg),
            const _UploadStatusRow(),
          ],
        ),
        footer: const _UploadFooter(),
      ),
    );
  }
}

class _UploadProgress extends StatelessWidget {
  const _UploadProgress();

  @override
  Widget build(BuildContext context) {
    final busy = context.select<SecureUploadBloc, bool>(
      (bloc) => switch (bloc.state) {
        UploadStatusLoading() ||
        UploadDone() ||
        UploadPicking() ||
        UploadSending() => true,
        UploadStatusFailed() || UploadReady() || UploadBlocked() => false,
      },
    );
    return BullFadingLinearProgress(trigger: busy);
  }
}

SecureUploadStatus? _statusOf(SecureUploadState state) => switch (state) {
  UploadStatusLoading() || UploadDone() || UploadStatusFailed() => null,
  UploadReady(:final status) || UploadBlocked(:final status) => status,
  UploadPicking(:final account) ||
  UploadSending(:final account) => secureUploadStatusOf(account.status),
};

/// The document on file and where review stands, as a dot and a word.
class _UploadStatusRow extends StatelessWidget {
  const _UploadStatusRow();

  @override
  Widget build(BuildContext context) {
    final status = _statusOf(context.watch<SecureUploadBloc>().state);
    final loc = context.loc;
    final (label, tone) = switch (status) {
      null || SecureUploadStatus.upload => (null, BullStatusTone.neutral),
      SecureUploadStatus.inReview => (
        loc.exchangeFileUploadStatusInReview,
        BullStatusTone.warning,
      ),
      SecureUploadStatus.accepted => (
        loc.exchangeFileUploadStatusAccepted,
        BullStatusTone.success,
      ),
      SecureUploadStatus.rejected => (
        loc.exchangeFileUploadStatusRejectedBadge,
        BullStatusTone.error,
      ),
      SecureUploadStatus.unknown => (
        loc.exchangeFileUploadStatusUnknown,
        BullStatusTone.neutral,
      ),
    };
    if (label == null) return const SizedBox.shrink();
    return BullListGroup(
      children: [
        BullListRow(
          icon: Icons.description_outlined,
          title: loc.exchangeFileUploadTitle,
          trailing: MergeSemantics(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                BullStatusDot(tone: tone),
                const Gap(BullSpacing.xs),
                Text(
                  label,
                  style: context.bullType.caption.copyWith(
                    color: tone.textColor(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The failure in red over the upload button, which is offered only while
/// the exchange accepts a new document.
class _UploadFooter extends StatelessWidget {
  const _UploadFooter();

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<SecureUploadBloc>();
    final state = bloc.state;
    final (failure, event) = switch (state) {
      UploadStatusFailed(:final failure) => (
        failure,
        const UploadRetryPressed(),
      ),
      UploadReady(problem: final failure?) => (
        failure,
        const UploadProblemDismissed(),
      ),
      UploadStatusLoading() ||
      UploadReady() ||
      UploadBlocked() ||
      UploadPicking() ||
      UploadSending() ||
      UploadDone() => (null, null),
    };
    final status = _statusOf(state);
    final offered =
        status == SecureUploadStatus.upload ||
        status == SecureUploadStatus.rejected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (failure != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              failure.toTranslated(context),
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ),
          const Gap(BullSpacing.sm),
        ],
        if (event is UploadRetryPressed)
          BullButton.secondary(
            label: context.loc.retry,
            onPressed: () => bloc.add(event),
          )
        else if (offered)
          BullButton.primary(
            label: status == SecureUploadStatus.rejected
                ? context.loc.exchangeFileUploadTapToReupload
                : context.loc.exchangeFileUploadButton,
            iconData: Icons.upload_file,
            uppercase: true,
            onPressed: state is UploadReady
                ? () => bloc.add(const UploadPressed())
                : null,
          ),
      ],
    );
  }
}
