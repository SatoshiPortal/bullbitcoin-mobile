import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeRecipientResults, ExchangeRecipientsListLayout;
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:bull_exchange/src/recipients/presentation/jurisdiction_l10n.dart';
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
    this.showSearch = false,
    this.enforceRecipientFilter = false,
    this.isHookRunning = false,
    super.key,
  });

  final ValueChanged<RecipientViewModel> onDetails;
  final VoidCallback onNewRecipient;
  final String? hookError;
  final bool showFilters;

  /// The search field, opened from the top bar's search action.
  final bool showSearch;
  final bool enforceRecipientFilter;
  final bool isHookRunning;

  @override
  RecipientsListTabState createState() => RecipientsListTabState();
}

class RecipientsListTabState extends State<RecipientsListTab> {
  Key _sepaTypeSelectorKey = const ValueKey(0);
  int _sepaTypeSelectorGeneration = 0;
  late ScrollController _scrollController;
  String _searchQuery = '';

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
    final searching = widget.showSearch || _searchQuery.isNotEmpty;
    final jurisdictions = {
      for (final type in state.allowedRecipientFilters.types) type.jurisdiction,
    }.toList();
    // Something sits between the page's top gap and the list: the search,
    // the country chips or the SEPA choice. Without it the page's own gap is
    // enough, and a second one pushes the first recipient down.
    final filtersShown =
        searching ||
        (widget.showFilters &&
            (jurisdictions.length >= 2 || state.canChooseSepaType));
    return ExchangeRecipientsListLayout(
      onNew: widget.onNewRecipient,
      above: [
        if (searching) ...[
          BullSearchBar(
            hint: context.loc.recipientsSearchHint,
            value: _searchQuery,
            clearTooltip: MaterialLocalizations.of(context).clearButtonTooltip,
            onChanged: _updateSearch,
            onCleared: () => _updateSearch(''),
          ),
          const Gap(BullSpacing.sm),
        ],
        if (widget.showFilters) ...[
          _JurisdictionChips(
            selected: state.jurisdictionFilter,
            jurisdictions: jurisdictions,
            onSelected: (jurisdiction) => context.read<RecipientsBloc>().add(
              RecipientsEvent.jurisdictionChanged(jurisdiction),
            ),
          ),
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
        ],
        if (filtersShown) const Gap(16.0),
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
      firstPageLoading: state.recipients == null && state.isLoadingRecipients,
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

/// Prototype `ex-recipients` country chips: All, then each country the user
/// can pay, one row that scrolls sideways.
class _JurisdictionChips extends StatelessWidget {
  const _JurisdictionChips({
    required this.selected,
    required this.jurisdictions,
    required this.onSelected,
  });

  final Jurisdiction? selected;
  final List<Jurisdiction> jurisdictions;
  final ValueChanged<Jurisdiction?> onSelected;

  @override
  Widget build(BuildContext context) {
    if (jurisdictions.length < 2) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final jurisdiction in [null, ...jurisdictions])
            Padding(
              padding: const EdgeInsets.only(right: BullSpacing.sm),
              child: BullChoiceChip(
                label:
                    jurisdiction?.filterLabel(context) ??
                    context.loc.recipientsFilterAll,
                selected: selected == jurisdiction,
                onSelected: () => onSelected(jurisdiction),
              ),
            ),
        ],
      ),
    );
  }
}
