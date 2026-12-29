import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeRecipientResults, ExchangeRecipientsListLayout;
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:bull_exchange/src/recipients/widgets/recipients_list_tile.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_bloc.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bull_exchange/src/recipients/presentation/recipients_failure_l10n.dart';
import 'package:bull_exchange/src/recipients/views/virtual_iban_onboarding_view.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:bull_exchange/src/recipients/widgets/confidential_sepa_availability_status.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

class RecipientsListTab extends StatefulWidget {
  const RecipientsListTab({
    required this.onDetails,
    required this.onNewRecipient,
    this.hookError,
    this.showFilters = true,
    this.enforceRecipientFilter = false,
    this.isHookRunning = false,
    super.key,
  });

  final ValueChanged<RecipientViewModel> onDetails;
  final VoidCallback onNewRecipient;
  final String? hookError;
  final bool showFilters;
  final bool enforceRecipientFilter;
  final bool isHookRunning;

  @override
  RecipientsListTabState createState() => RecipientsListTabState();
}

class RecipientsListTabState extends State<RecipientsListTab> {
  Key _sepaTypeSelectorKey = const ValueKey(0);
  int _sepaTypeSelectorGeneration = 0;
  late ScrollController _scrollController;
  // The list is still searched when the user returns to it.
  late String _searchQuery = context.read<RecipientsBloc>().state.searchQuery;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _scrollController.addListener(_onScroll);
  }

  void _onScroll() {
    if (_scrollController.hasClients &&
        _scrollController.position.extentAfter < 200) {
      context.read<RecipientsBloc>().add(const RecipientsEvent.moreLoaded());
    }
  }

  void _updateSearch(String query) {
    setState(() => _searchQuery = query);
    context.read<RecipientsBloc>().add(RecipientsEvent.searchChanged(query));
  }

  Future<void> _onRefresh() async {
    final bloc = context.read<RecipientsBloc>();
    bloc.add(const RecipientsEvent.refreshed());
    // orElse guards against the bloc closing (route popped) before completion,
    // which would otherwise throw an unhandled StateError on this future.
    await bloc.stream.firstWhere(
      (state) =>
          !state.isLoadingRecipients &&
          !state.isLoadingConfidentialSepaAvailability,
      orElse: () => bloc.state,
    );
  }

  Future<void> _onSepaTypeChanged(RecipientType type) async {
    final bloc = context.read<RecipientsBloc>();
    var next = type;
    if (type == RecipientType.confidentialSepaEur &&
        bloc.state.confidentialSepaAvailability ==
            ConfidentialSepaAvailability.needsVirtualIban) {
      final result = await VirtualIbanOnboardingView.showForWithdraw(context);
      if (!mounted) return;
      if (result == null) {
        setState(
          () => _sepaTypeSelectorKey = ValueKey(++_sepaTypeSelectorGeneration),
        );
        return;
      }
      next = result;
      if (next == RecipientType.confidentialSepaEur) {
        bloc.add(const RecipientsEvent.virtualIbanActivated());
      }
    }
    bloc.add(RecipientsEvent.sepaTypeChanged(next));
    setState(
      () => _sepaTypeSelectorKey = ValueKey(++_sepaTypeSelectorGeneration),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<RecipientsBloc>().state;
    final types = state.selectableRecipientTypes;
    final recipients =
        state.shownRecipients(strict: widget.enforceRecipientFilter) ??
        const <RecipientViewModel>[];
    bool canSelect(RecipientViewModel recipient) =>
        !state.isLoading &&
        !widget.isHookRunning &&
        (recipient.type != RecipientType.confidentialSepaEur ||
            (types.contains(RecipientType.confidentialSepaEur) &&
                state.failedToLoadConfidentialSepaAvailability == null));
    if (!state.isLoading &&
        state.failedToLoadRecipients == null &&
        state.hasMoreRecipientsToLoad) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onScroll();
      });
    }
    return ExchangeRecipientsListLayout(
      onNew: widget.onNewRecipient,
      above: [
        BullSearchBar(
          hint: context.loc.recipientsSearchHint,
          value: _searchQuery,
          clearTooltip: MaterialLocalizations.of(context).clearButtonTooltip,
          onChanged: _updateSearch,
          onCleared: () => _updateSearch(''),
        ),
        if (widget.showFilters)
          BlocBuilder<RecipientsBloc, RecipientsState>(
            buildWhen: (previous, current) =>
                previous.canChooseSepaType != current.canChooseSepaType ||
                previous.sepaType != current.sepaType,
            builder: (context, state) {
              if (!state.canChooseSepaType) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: 16.0),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    BullSegmented(
                      key: _sepaTypeSelectorKey,
                      items: {
                        RecipientType.sepaEur.name,
                        RecipientType.confidentialSepaEur.name,
                      },
                      labelBuilder: (value) =>
                          value == RecipientType.sepaEur.name
                          ? context.loc.recipientsTypeSepa
                          : context.loc.recipientsTypeConfidentialSepa,
                      height: BullSpacing.xxl,
                      fitLabels: true,
                      initialValue: state.sepaType.name,
                      onSelected: (value) => _onSepaTypeChanged(
                        RecipientType.values.byName(value),
                      ),
                    ),
                    if (state.sepaType ==
                        RecipientType.confidentialSepaEur) ...[
                      const Gap(BullSpacing.xs),
                      Text(
                        context.loc.recipientsTypeConfidentialSepaDescription,
                        style: context.bullType.caption.copyWith(
                          color: context.bull.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        const Gap(16.0),
        if (recipients.isNotEmpty)
          ConfidentialSepaAvailabilityStatus(
            failure: state.failedToLoadRecipients,
            onRetry: () {
              _onRefresh();
            },
          ),
      ],
      list: BullRefreshIndicator(
        onRefresh: _onRefresh,
        child: _buildListContent(state, recipients, canSelect),
      ),
      below: [
        if (widget.hookError case final hookError?)
          Padding(
            padding: const EdgeInsets.only(bottom: 16.0),
            child: Text(
              hookError,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ),
        BlocSelector<RecipientsBloc, RecipientsState, RecipientsFailure?>(
          selector: (state) => state.failedToSelectRecipient,
          builder: (context, failure) {
            if (failure == null) return const SizedBox.shrink();

            return Padding(
              padding: const EdgeInsets.only(bottom: 16.0),
              child: Text(
                failure.toTranslated(context),
                style: context.bullType.body.copyWith(
                  color: context.bull.error,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildListContent(
    RecipientsState state,
    List<RecipientViewModel> recipients,
    bool Function(RecipientViewModel) canSelect,
  ) {
    return ExchangeRecipientResults(
      controller: _scrollController,
      // No page answers the current search and filters yet. Nothing loaded and
      // nothing failed counts too: the first fetch starts after the first
      // frame, so the loading flag alone would flash the empty message.
      firstPageLoading:
          state.failedToLoadRecipients == null &&
          (state.recipients == null || state.isListOutdated),
      failure: state.failedToLoadRecipients?.toTranslated(context),
      itemBuilder: (context, index) {
        final recipient = recipients[index];
        return RecipientsListTile(
          recipient: recipient,
          onTap: !canSelect(recipient)
              ? null
              : () => context.read<RecipientsBloc>().add(
                  RecipientsEvent.selected(recipient),
                ),
          onDetails: () => widget.onDetails(recipient),
        );
      },
      count: recipients.length,
    );
  }
}
