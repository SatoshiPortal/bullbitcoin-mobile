import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:bull_exchange/src/recipients/widgets/new_recipient_tab.dart';
import 'package:bull_exchange/src/recipients/widgets/recipient_details.dart';
import 'package:bull_exchange/src/recipients/widgets/recipients_list_tab.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_exchange/src/recipients/widgets/confidential_sepa_availability_status.dart';
import 'package:bull_exchange/src/recipients/recipients_scope.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialLocalizations, PopScope;
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_failure_l10n.dart';

/// What the screen shows: the list, the new-recipient form, or one
/// recipient's details.
sealed class _RecipientsMode {
  const _RecipientsMode();
}

final class _List extends _RecipientsMode {
  const _List();
}

final class _New extends _RecipientsMode {
  const _New();
}

final class _Details extends _RecipientsMode {
  final RecipientViewModel recipient;

  const _Details(this.recipient);
}

class RecipientsView extends StatelessWidget {
  const RecipientsView({
    required this.filter,
    required this.onRecipientSelected,
    required this.onBack,
    this.fixedRecipientType,
    this.enforceRecipientFilter = false,
    this.isHookRunning,
    this.onRecipientAddedHookError,
    this.onRecipientSelectedHookError,
    super.key,
  });

  final RecipientFilterCriteria filter;
  final Future<void>? Function(RecipientViewModel, {required bool isNew})
  onRecipientSelected;

  /// The back of the screen's host (a flow's back event); never implied by
  /// the navigator, which can't pop the first page of a flow.
  final VoidCallback onBack;
  final RecipientType? fixedRecipientType;
  final bool enforceRecipientFilter;
  final bool? isHookRunning;
  final String? onRecipientAddedHookError;
  final String? onRecipientSelectedHookError;

  @override
  Widget build(BuildContext context) {
    return BlocProvider<RecipientsBloc>(
      create: (context) =>
          RecipientsScope.read(context)
              .createRecipientsBloc(filter, onRecipientSelected)
            ..add(const RecipientsEvent.started()),
      child: _RecipientsScreenContent(
        onBack: onBack,
        fixedRecipientType: fixedRecipientType,
        enforceRecipientFilter: enforceRecipientFilter,
        isHookRunning: isHookRunning,
        onRecipientAddedHookError: onRecipientAddedHookError,
        onRecipientSelectedHookError: onRecipientSelectedHookError,
      ),
    );
  }
}

class _RecipientsScreenContent extends StatefulWidget {
  const _RecipientsScreenContent({
    required this.onBack,
    this.fixedRecipientType,
    this.enforceRecipientFilter = false,
    this.isHookRunning,
    this.onRecipientAddedHookError,
    this.onRecipientSelectedHookError,
  });
  final VoidCallback onBack;
  final RecipientType? fixedRecipientType;
  final bool enforceRecipientFilter;
  final bool? isHookRunning;
  final String? onRecipientAddedHookError;
  final String? onRecipientSelectedHookError;

  @override
  State<_RecipientsScreenContent> createState() =>
      _RecipientsScreenContentState();
}

class _RecipientsScreenContentState extends State<_RecipientsScreenContent> {
  _RecipientsMode _mode = const _List();
  bool _searching = false;

  void _show(_RecipientsMode mode) => setState(() => _mode = mode);

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final onList = _mode is _List;
    return PopScope(
      canPop: onList,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _show(const _List());
      },
      child: BullScaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.page),
            child: Column(
              crossAxisAlignment: .stretch,
              children: [
                BullTopBar(
                  title: switch (_mode) {
                    _List() => loc.recipientsScreenTitle,
                    _New() => loc.recipientsTabNew,
                    _Details() => loc.recipientsDetailTitle,
                  },
                  onBack: onList ? widget.onBack : () => _show(const _List()),
                  actionIcon: onList ? BullIcons.search : null,
                  actionTooltip: onList
                      ? MaterialLocalizations.of(context).searchFieldLabel
                      : null,
                  onAction: onList
                      ? () => setState(() => _searching = !_searching)
                      : null,
                ),
                BlocSelector<RecipientsBloc, RecipientsState, bool>(
                  selector: (state) =>
                      state.isLoading || (widget.isHookRunning ?? false),
                  builder: (context, isLoading) =>
                      BullFadingLinearProgress(trigger: isLoading),
                ),
                const Gap(BullSpacing.md),
                BlocBuilder<RecipientsBloc, RecipientsState>(
                  buildWhen: (previous, current) =>
                      previous.failedToLoadConfidentialSepaAvailability !=
                      current.failedToLoadConfidentialSepaAvailability,
                  builder: (context, state) => ConfidentialSepaAvailabilityStatus(
                    failure: state.failedToLoadConfidentialSepaAvailability,
                    onRetry: () => context.read<RecipientsBloc>().add(
                      const RecipientsEvent.confidentialSepaAvailabilityRetried(),
                    ),
                  ),
                ),
                BlocBuilder<RecipientsBloc, RecipientsState>(
                  builder: (context, state) {
                    final type = widget.fixedRecipientType;
                    if (type == null ||
                        state.isLoading ||
                        state.failedToLoadConfidentialSepaAvailability !=
                            null ||
                        state.selectableRecipientTypes.contains(type)) {
                      return const SizedBox.shrink();
                    }
                    return Text(
                      const RecipientsVirtualIbanNotAvailableFailure()
                          .toTranslated(context),
                      style: context.bullType.body,
                    );
                  },
                ),
                Expanded(
                  child: switch (_mode) {
                    _New() => NewRecipientTab(
                      fixedRecipientType: widget.fixedRecipientType,
                      hookError: widget.onRecipientAddedHookError,
                    ),
                    _Details(:final recipient) => _RecipientDetailsPane(
                      recipient: recipient,
                      isHookRunning: widget.isHookRunning ?? false,
                      hookError: widget.onRecipientSelectedHookError,
                    ),
                    _List() => RecipientsListTab(
                      enforceRecipientFilter: widget.enforceRecipientFilter,
                      showFilters: widget.fixedRecipientType == null,
                      showSearch: _searching,
                      isHookRunning: widget.isHookRunning ?? false,
                      hookError: widget.onRecipientSelectedHookError,
                      onDetails: (recipient) => _show(_Details(recipient)),
                      onNewRecipient: () => _show(const _New()),
                    ),
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The details of one recipient, picking it with the screen's own rules.
class _RecipientDetailsPane extends StatelessWidget {
  const _RecipientDetailsPane({
    required this.recipient,
    required this.isHookRunning,
    required this.hookError,
  });

  final RecipientViewModel recipient;
  final bool isHookRunning;
  final String? hookError;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<RecipientsBloc>().state;
    final types = state.selectableRecipientTypes;
    final canSelect =
        !state.isLoading &&
        !isHookRunning &&
        (recipient.type != RecipientType.confidentialSepaEur ||
            (types.contains(RecipientType.confidentialSepaEur) &&
                state.failedToLoadConfidentialSepaAvailability == null));
    final problem =
        hookError ?? state.failedToSelectRecipient?.toTranslated(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: RecipientDetailsContent(
            recipient: recipient,
            onUse: canSelect
                ? () => context.read<RecipientsBloc>().add(
                    RecipientsEvent.selected(recipient),
                  )
                : null,
          ),
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: BullSpacing.md),
            child: Text(
              problem,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ),
      ],
    );
  }
}
