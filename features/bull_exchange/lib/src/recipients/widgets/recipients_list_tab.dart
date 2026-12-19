import 'package:bull_exchange/src/exchange_l10n.dart';
import 'package:exchange/exchange.dart';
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
    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        if (widget.showSearch || _searchQuery.isNotEmpty) ...[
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
            jurisdictions: {
              for (final type in state.allowedRecipientFilters.types)
                type.jurisdiction,
            }.toList(),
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
        const Gap(16.0),
        if (recipients.isNotEmpty)
          ConfidentialSepaAvailabilityStatus(
            failure: state.failedToLoadRecipients,
            onRetry: () {
              _onRefresh();
            },
          ),
        Expanded(
          child: BullRefreshIndicator(
            onRefresh: _onRefresh,
            child: _buildListContent(state, recipients, canSelect),
          ),
        ),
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
        BullButton.primary(
          label: context.loc.recipientsTabNew,
          iconData: BullIcons.add,
          iconFirst: true,
          uppercase: true,
          onPressed: widget.onNewRecipient,
        ),
        const Gap(16),
      ],
    );
  }

  Widget _buildListContent(
    RecipientsState state,
    List<RecipientViewModel> recipients,
    bool Function(RecipientViewModel) canSelect,
  ) {
    if (recipients.isEmpty) {
      // Placeholders only while the first page is on its way: once a page
      // arrived the list is its rows, empty, or the failure.
      if (state.recipients == null && state.isLoadingRecipients) {
        return ListView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            BullShimmerBox(height: 112, padding: EdgeInsets.zero),
            BullShimmerBox(height: 112, padding: EdgeInsets.zero),
            BullShimmerBox(height: 112, padding: EdgeInsets.zero),
          ],
        );
      }

      // Translated from the failure rather than one static string:
      //  RecipientsNetworkFailure exists to tell the user to check their
      //  connection, and this is the only place a load failure is shown, so a
      //  static message would throw that advice away. The pull-to-retry hint
      //  the static string used to carry is kept as its own line, since it is
      //  an affordance of THIS screen rather than something a failure knows.
      final failure = state.failedToLoadRecipients;
      final message =
          failure?.toTranslated(context) ?? context.loc.recipientsListEmpty;
      // Wrap in a scrollable so pull-to-refresh works while empty.
      return ListView(
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const Gap(96.0),
          Text(
            message,
            textAlign: TextAlign.center,
            style: context.bullType.body.copyWith(
              color: failure == null
                  ? context.bull.textMuted
                  : context.bull.error,
            ),
          ),
          if (failure != null) ...[
            const Gap(8.0),
            Text(
              context.loc.recipientsListPullToRetry,
              textAlign: TextAlign.center,
              style: context.bullType.caption.copyWith(
                color: context.bull.textMuted,
              ),
            ),
          ],
        ],
      );
    }

    return ListView.builder(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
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
      itemCount: recipients.length,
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
