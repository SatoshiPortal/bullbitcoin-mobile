import 'dart:async';

import 'package:bull_logger/bull_logger.dart';
import 'package:primitives/primitives.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/add_recipient_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/check_sinpe_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_preferred_jurisdiction_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_recipients_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/list_cad_billers_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_account_owner_name_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/usecases/get_confidential_sepa_availability_usecase.dart';
import 'package:bull_exchange/src/recipients/domain/entities/account_owner_name.dart';
import 'package:exchange/exchange.dart';
import 'package:bull_exchange/src/recipients/presentation/models/cad_biller_view_model.dart';
import 'package:bull_exchange/src/recipients/presentation/models/recipient_form_data_model.dart';
import 'package:bull_exchange/src/recipients/public/recipient_filter_criteria.dart';
import 'package:bull_exchange/src/recipients/public/recipient_view_model.dart';
import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'recipients_event.dart';
part 'recipients_state.dart';
part 'recipients_bloc.freezed.dart';

class RecipientsBloc extends Bloc<RecipientsEvent, RecipientsState> {
  RecipientsBloc({
    RecipientFilterCriteria? allowedRecipientFilters,
    this._onRecipientSelectedHook,
    required this._getPreferredJurisdictionUsecase,
    required this._getConfidentialSepaAvailabilityUsecase,
    required this._getAccountOwnerNameUsecase,
    required this._addRecipientUsecase,
    required this._getRecipientsUsecase,
    required this._checkSinpeUsecase,
    required this._listCadBillersUsecase,
  }) : super(
         RecipientsState(
           allowedRecipientFilters:
               allowedRecipientFilters ?? RecipientFilterCriteria(),
         ),
       ) {
    on<RecipientsStarted>(_onStarted);
    on<RecipientsMoreLoaded>(_onMoreLoaded);
    on<RecipientsRefreshed>(_onRefreshed, transformer: restartable());
    on<RecipientsConfidentialSepaAvailabilityRetried>(
      _onConfidentialSepaAvailabilityRetried,
      transformer: droppable(),
    );
    on<RecipientsJurisdictionsChanged>(
      _onJurisdictionsChanged,
      transformer: restartable(),
    );
    on<RecipientsSearchChanged>(_onSearchChanged, transformer: restartable());
    on<RecipientsAdded>(_onAdded);
    on<RecipientsSinpeChecked>(_onSinpeChecked);
    on<RecipientsCadBillersSearched>(_onCadBillersSearched);
    on<RecipientsSelected>(_onSelected);
    on<RecipientsVirtualIbanActivated>(_onVirtualIbanActivated);
    on<RecipientsNewRecipientFormChanged>(_onNewRecipientFormChanged);
    on<RecipientsSepaTypeChanged>(
      _onSepaTypeChanged,
      transformer: restartable(),
    );
  }

  static const pageSize = 50;
  static const searchDebounce = Duration(milliseconds: 300);
  // Monotonic token: a first-page load only commits its result if no newer
  // filter/refresh load has started meanwhile. Guards against out-of-order
  // responses racing across event types (e.g. jurisdiction vs search).
  int _loadGeneration = 0;
  final Future<void>? Function(
    RecipientViewModel recipient, {
    required bool isNew,
  })?
  _onRecipientSelectedHook;
  final AddRecipientUsecase _addRecipientUsecase;
  final GetRecipientsUsecase _getRecipientsUsecase;
  final CheckSinpeUsecase _checkSinpeUsecase;
  final ListCadBillersUsecase _listCadBillersUsecase;
  final GetPreferredJurisdictionUsecase _getPreferredJurisdictionUsecase;
  final GetConfidentialSepaAvailabilityUsecase
  _getConfidentialSepaAvailabilityUsecase;
  final GetAccountOwnerNameUsecase _getAccountOwnerNameUsecase;

  Future<void> _onStarted(
    RecipientsStarted event,
    Emitter<RecipientsState> emit,
  ) async {
    await _loadConfidentialSepaAvailability(emit);
    if (emit.isDone) return;

    final jurisdictions = state.availableJurisdictions;
    if (jurisdictions.length == 1) {
      emit(state.copyWith(jurisdictionFilter: jurisdictions));
    }
    await _loadFirstPage(emit, clearList: true);

    // Not surfaced as a failure: a missing preference only means no
    //  jurisdiction is offered first; the user picks one. The reason is
    //  logged inside the use-case.
    final preferredJurisdiction = switch (await _getPreferredJurisdictionUsecase
        .execute()) {
      Ok(:final value) => value,
      Err() => null,
    };
    emit(state.copyWith(preferredJurisdiction: preferredJurisdiction));
  }

  Future<void> _onMoreLoaded(
    RecipientsMoreLoaded event,
    Emitter<RecipientsState> emit,
  ) async {
    if (state.isLoadingRecipients || !state.hasMoreRecipientsToLoad) {
      return;
    }

    final generation = _loadGeneration;
    emit(
      state.copyWith(isLoadingRecipients: true, failedToLoadRecipients: null),
    );
    try {
      log.info('Loading more recipients');
      final outcome = await _getRecipientsUsecase.execute(
        GetRecipientsParams(
          page: state.loadedPages + 1,
          pageSize: pageSize,
          recipientTypes: _effectiveTypes(state),
          isOwner: state.allowedRecipientFilters.isOwner,
          search: state.searchQuery,
        ),
      );
      if (generation != _loadGeneration || emit.isDone) return;
      switch (outcome) {
        case Ok(:final value):
          log.fine(
            'Loaded additional ${value.recipients.length} recipients, '
            'total loaded: '
            '${state.recipients!.length + value.recipients.length} '
            'of ${value.totalRecipients} total',
          );
          emit(
            state.copyWith(
              // A page with no row this build can show ends the list: the
              // server's total can count rows it never returns, and the
              // list asks for more while it has none to show.
              totalRecipients: value.recipients.isEmpty
                  ? state.recipients!.length
                  : value.totalRecipients,
              loadedPages: state.loadedPages + 1,
              recipients: [
                ...state.recipients!,
                ..._toViewModels(value.recipients),
              ],
            ),
          );
        case Err(:final failure):
          emit(state.copyWith(failedToLoadRecipients: failure));
      }
    } finally {
      if (generation == _loadGeneration && !emit.isDone) {
        emit(state.copyWith(isLoadingRecipients: false));
      }
    }
  }

  Future<void> _onRefreshed(
    RecipientsRefreshed event,
    Emitter<RecipientsState> emit,
  ) async {
    if (state.failedToLoadConfidentialSepaAvailability != null) {
      add(const RecipientsEvent.confidentialSepaAvailabilityRetried());
      return;
    }
    await _loadFirstPage(emit, clearList: false);
  }

  Future<void> _onConfidentialSepaAvailabilityRetried(
    RecipientsConfidentialSepaAvailabilityRetried event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(state.copyWith(isLoadingRecipients: true));
    await _loadConfidentialSepaAvailability(emit);
    if (emit.isDone) return;
    await _loadFirstPage(emit, clearList: false);
  }

  Future<void> _loadConfidentialSepaAvailability(
    Emitter<RecipientsState> emit,
  ) async {
    if (!state.allowedRecipientFilters.types.contains(
          RecipientType.confidentialSepaEur,
        ) ||
        state.isLoadingConfidentialSepaAvailability) {
      return;
    }
    emit(
      state.copyWith(
        isLoadingConfidentialSepaAvailability: true,
        failedToLoadConfidentialSepaAvailability: null,
      ),
    );
    final outcome = await _getConfidentialSepaAvailabilityUsecase.execute();
    if (emit.isDone) return;
    switch (outcome) {
      case Ok(:final value):
        emit(state.copyWith(confidentialSepaAvailability: value));
        if (value != ConfidentialSepaAvailability.unavailable) {
          final ownerName = await _getAccountOwnerNameUsecase.execute();
          if (emit.isDone) return;
          switch (ownerName) {
            case Ok(:final value):
              emit(state.copyWith(accountOwnerName: value));
            case Err(:final failure):
              emit(
                state.copyWith(
                  failedToLoadConfidentialSepaAvailability: failure,
                ),
              );
          }
        }
      case Err(:final failure):
        emit(state.copyWith(failedToLoadConfidentialSepaAvailability: failure));
    }
    emit(state.copyWith(isLoadingConfidentialSepaAvailability: false));
  }

  Future<void> _onSepaTypeChanged(
    RecipientsSepaTypeChanged event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(state.copyWith(sepaType: event.sepaType));
    await _loadFirstPage(emit, clearList: true);
  }

  Future<void> _onJurisdictionsChanged(
    RecipientsJurisdictionsChanged event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(
      state.copyWith(
        jurisdictionFilter: event.jurisdictions,
        isListOutdated: true,
      ),
    );
    await _loadFirstPage(emit, clearList: false);
  }

  Future<void> _onSearchChanged(
    RecipientsSearchChanged event,
    Emitter<RecipientsState> emit,
  ) async {
    // Taking the generation drops a page still loading for the last query.
    final generation = ++_loadGeneration;
    // The loaded rows are narrowed at once; the server then answers for the
    // whole list.
    emit(
      state.copyWith(
        searchQuery: event.query,
        isListOutdated: true,
        isLoadingRecipients: true,
        failedToLoadRecipients: null,
      ),
    );
    if (event.query.isNotEmpty) {
      await Future<void>.delayed(searchDebounce);
      // Another filter loaded this query meanwhile.
      if (generation != _loadGeneration || emit.isDone) return;
    }
    await _loadFirstPage(emit, clearList: false);
  }

  Future<void> _loadFirstPage(
    Emitter<RecipientsState> emit, {
    required bool clearList,
  }) async {
    final generation = ++_loadGeneration;
    emit(
      state.copyWith(
        isLoadingRecipients: true,
        failedToLoadRecipients: null,
        recipients: clearList ? null : state.recipients,
      ),
    );
    try {
      log.info('Loading first page of recipients with current filters');
      final outcome = await _getRecipientsUsecase.execute(
        GetRecipientsParams(
          pageSize: pageSize,
          recipientTypes: _effectiveTypes(state),
          isOwner: state.allowedRecipientFilters.isOwner,
          search: state.searchQuery,
        ),
      );
      if (generation != _loadGeneration || emit.isDone) return;
      switch (outcome) {
        case Ok(:final value):
          emit(
            state.copyWith(
              totalRecipients: value.totalRecipients,
              loadedPages: 1,
              isListOutdated: false,
              recipients: _toViewModels(value.recipients),
            ),
          );
        case Err(:final failure):
          emit(
            state.copyWith(
              failedToLoadRecipients: failure,
              // Rows of an earlier filter do not answer this one.
              recipients: state.isListOutdated ? null : state.recipients,
              isListOutdated: false,
            ),
          );
      }
    } finally {
      if (generation == _loadGeneration && !emit.isDone) {
        emit(state.copyWith(isLoadingRecipients: false));
      }
    }
  }

  /// Runs the caller-supplied selection hook, or null when it succeeded.
  ///
  /// The one place this bloc catches. The hook is a callback owned by
  /// whichever feature opened the recipients screen (`pay`, `withdraw`), so
  /// it sits outside this feature's Result contract and can throw. Catching
  /// it here — at the boundary with that foreign code, in one place rather
  /// than at each call site — keeps the two handlers free of error handling.
  ///
  /// Making the hook return a Result instead would remove this catch, but the
  /// signature belongs to the calling features and changing it is their PR.
  Future<RecipientsFailure?> _runSelectionHook(
    RecipientViewModel recipient, {
    required bool isNew,
  }) async {
    final hook = _onRecipientSelectedHook;
    if (hook == null) return null;
    try {
      await hook(recipient, isNew: isNew);
      return null;
    } on Object catch (e, st) {
      log.warning(
        'Recipient selection hook failed',
        error: e.runtimeType,
        trace: st,
      );
      return const RecipientsSelectionFailure();
    }
  }

  List<RecipientType> _effectiveTypes(RecipientsState state) =>
      state.listedTypes.toList();

  List<RecipientViewModel> _toViewModels(List<Recipient> recipients) =>
      recipients.map(RecipientViewModel.new).toList();

  Future<void> _onAdded(
    RecipientsAdded event,
    Emitter<RecipientsState> emit,
  ) async {
    // The last save may have created the recipient: never send another
    // from this form.
    if (state.failedToAddRecipient is RecipientsSaveOutcomeUnknownFailure) {
      return;
    }
    emit(state.copyWith(isAddingRecipient: true, failedToAddRecipient: null));
    log.info('Adding a recipient');
    switch (await _addRecipientUsecase.execute(
      AddRecipientParams(recipientDetails: event.recipient.toInput()),
    )) {
      case Ok(:final value):
        log.fine('Recipient added');
        final hookFailure = await _runSelectionHook(
          RecipientViewModel(value.recipient),
          isNew: true,
        );
        if (hookFailure != null) {
          // The recipient IS saved; only the onward step failed. Reported as
          //  its own failure so the message does not read as "save failed"
          //  under a Continue button the user would then press again.
          emit(
            state.copyWith(
              failedToAddRecipient:
                  const RecipientsSavedButNotSelectedFailure(),
            ),
          );
        }
      case Err(:final failure):
        emit(state.copyWith(failedToAddRecipient: failure));
        if (failure is RecipientsSaveOutcomeUnknownFailure) {
          // The list says whether the recipient was saved.
          add(const RecipientsEvent.refreshed());
        }
    }
    emit(state.copyWith(isAddingRecipient: false));
  }

  /// A save failure belongs to the form it was shown under; another country
  /// or payout method starts without one. Its outcome-unknown guard goes
  /// too: the new form is a different recipient.
  void _onNewRecipientFormChanged(
    RecipientsNewRecipientFormChanged event,
    Emitter<RecipientsState> emit,
  ) {
    if (state.failedToAddRecipient == null) return;
    emit(state.copyWith(failedToAddRecipient: null));
  }

  void _onVirtualIbanActivated(
    RecipientsVirtualIbanActivated event,
    Emitter<RecipientsState> emit,
  ) {
    emit(
      state.copyWith(
        confidentialSepaAvailability: ConfidentialSepaAvailability.ready,
      ),
    );
  }

  Future<void> _onSinpeChecked(
    RecipientsSinpeChecked event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(
      state.copyWith(
        isCheckingSinpe: true,
        sinpeOwnerName: '',
        failedToCheckSinpe: null,
      ),
    );
    // The phone number and the returned owner name are the user's personal
    // data, so neither is logged.
    log.info('Checking SINPE');
    switch (await _checkSinpeUsecase.execute(
      CheckSinpeParams(phoneNumber: event.phoneNumber),
    )) {
      case Ok(:final value):
        emit(state.copyWith(sinpeOwnerName: value.ownerName));
      case Err(:final failure):
        emit(state.copyWith(failedToCheckSinpe: failure));
    }
    emit(state.copyWith(isCheckingSinpe: false));
  }

  Future<void> _onCadBillersSearched(
    RecipientsCadBillersSearched event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(
      state.copyWith(
        isSearchingCadBillers: true,
        cadBillers: null,
        failedToSearchCadBillers: null,
      ),
    );
    log.info('Searching CAD billers');
    final outcome = await _listCadBillersUsecase.execute(
      ListCadBillersParams(searchTerm: event.query),
    );
    switch (outcome) {
      case Ok(:final value):
        log.fine('Found ${value.billers.length} CAD billers');
        emit(
          state.copyWith(
            cadBillers: value.billers
                .map(CadBillerViewModel.fromSummary)
                .toList(),
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(failedToSearchCadBillers: failure));
    }
    emit(state.copyWith(isSearchingCadBillers: false));
  }

  Future<void> _onSelected(
    RecipientsSelected event,
    Emitter<RecipientsState> emit,
  ) async {
    emit(state.copyWith(failedToSelectRecipient: null));
    // The recipient holds bank details, so only the fact of a selection is
    // logged.
    log.info('Recipient selected');
    final hookFailure = await _runSelectionHook(event.recipient, isNew: false);
    if (hookFailure != null) {
      emit(state.copyWith(failedToSelectRecipient: hookFailure));
    }
  }
}
