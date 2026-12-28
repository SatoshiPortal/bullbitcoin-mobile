import 'package:satoshifier/bbqr.dart';
import 'package:send/src/broadcast_signed_tx/domain/broadcast_imported_bitcoin_usecase.dart';
import 'package:send/src/broadcast_signed_tx/domain/read_push_tx_nfc_uri_usecase.dart';
import 'package:sync/sync.dart' show BitcoinTx;
import 'package:primitives/primitives.dart';
import 'package:spend/spend.dart';
import 'package:send/src/broadcast_signed_tx/domain/broadcast_signed_tx_failure.dart';
import 'package:send/src/broadcast_signed_tx/domain/verify_broadcast_signed_tx_usecase.dart';
import 'package:send/src/broadcast_signed_tx/presentation/broadcast_signed_tx_state.dart';
import 'package:bull_logger/bull_logger.dart';
import 'package:sync/sync.dart'
    show SyncNotFinalizableFailure, finalizeBitcoinPsbts;
import 'package:bitcoin_base/bitcoin_base.dart' show Psbt, PsbtBuilder;
import 'package:convert/convert.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

class BroadcastSignedTxCubit extends Cubit<BroadcastSignedTxState> {
  final BroadcastImportedBitcoinUsecase _broadcastImportedBitcoin;
  final Future<BitcoinNetwork?> capturedNetwork;
  final VerifyBroadcastSignedTxUsecase _verifySignedTxUsecase;
  final ReadPushTxNfcUriUsecase _readPushTxNfcUri;
  final PreparedBitcoinSpend? _prepared;
  int _importAttempt = 0;
  Set<String>? _queuedQrFrames;

  BroadcastSignedTxCubit({
    required this._broadcastImportedBitcoin,
    required this._verifySignedTxUsecase,
    this._readPushTxNfcUri = const ReadPushTxNfcUriUsecase(),
    PreparedBitcoinSpend? prepared,
    BitcoinNetwork? network,
  }) : _prepared = prepared,
       capturedNetwork = network != null
           ? Future.value(network)
           : _broadcastImportedBitcoin.captureNetwork(),
       super(
         BroadcastSignedTxState(
           bbqr: Bbqr(),
           unsignedPsbt: prepared?.unsignedPsbt,
         ),
       );

  Future<void> onQrScanned(String payload) async {
    // The camera can deliver again before the accepted scan's route exits.
    // A new scan starts with resetState; incomplete and invalid scans can retry.
    if (isClosed || state.transaction != null) return;
    if (_queuedQrFrames case final pending?) {
      pending.add(payload);
      return;
    }
    // Serialize BBQR assembly. A distinct fragment delivered while an
    // incomplete frame is being handled still belongs to this scan.
    final pending = <String>{payload};
    _queuedQrFrames = pending;
    final attempt = _startImport();
    try {
      while (_isCurrentImport(attempt) && pending.isNotEmpty) {
        final frame = pending.first;
        pending.remove(frame);
        await _scanQrFrame(frame, attempt);
        if (state.transaction != null || state.failure != null) return;
      }
    } finally {
      if (identical(_queuedQrFrames, pending)) _queuedQrFrames = null;
    }
  }

  Future<void> _scanQrFrame(String payload, int attempt) async {
    try {
      if (payload.startsWith('cHN')) {
        // Jade returns a non-finalized PSBT, but BDK doesn't finalize transactions it did not sign itself
        // So here we have to finalize the PSBT with bitcoin_base before we broadcast it
        final psbt = Psbt.fromBase64(payload);
        final builder = PsbtBuilder.fromPsbt(psbt);
        String finalTx;
        try {
          finalTx = builder.finalizeAll().toHex();
        } catch (e) {
          final unsignedPsbt = state.unsignedPsbt;
          if (unsignedPsbt == null) {
            rethrow;
          }

          // Seedsigner doesn't return the original input data, so here we try to add inputs data from the unsigned tx
          switch (finalizeBitcoinPsbts(
            unsignedBase64: unsignedPsbt,
            signedBase64: payload,
          )) {
            case Ok(:final value):
              finalTx = hex.encode(value.bytes);
            case Err(failure: SyncNotFinalizableFailure()):
              log.warning('Could not finalize the combined PSBT');
              emit(state.copyWith(failure: const PsbtFinalizationFailure()));
              return;
            case Err(:final failure):
              log.warning(
                'Scanned PSBT is unreadable category=${failure.logCode}',
              );
              emit(state.copyWith(failure: const InvalidTransactionFailure()));
              return;
          }
        }
        if (!await _verifyAgainstOriginal(finalTx, attempt: attempt)) return;
        final tx = await BitcoinTx.fromBytes(hex.decode(finalTx));
        if (!_isCurrentImport(attempt)) return;

        emit(
          state.copyWith(
            transaction: ScannedTransaction(
              format: TxFormat.hex,
              data: finalTx,
              tx: tx,
            ),
          ),
        );
      } else {
        final (tx, bbqr) = await state.bbqr.scanTransaction(payload);
        if (!_isCurrentImport(attempt)) return;
        emit(state.copyWith(bbqr: bbqr));
        if (tx != null) {
          if (!await _verifyAgainstOriginal(
            tx.data,
            attempt: attempt,
            isPsbt: tx.format == TxFormat.psbt,
          )) {
            return;
          }
          if (!_isCurrentImport(attempt)) return;
          emit(state.copyWith(transaction: tx));
        }
      }
    } on Exception catch (e, st) {
      if (!_isCurrentImport(attempt)) return;
      log.warning(
        'Failed to scan QR transaction',
        error: e.runtimeType,
        trace: st,
      );
      emit(
        state.copyWith(
          failure: BroadcastUnexpectedFailure(e.runtimeType.toString()),
        ),
      );
    }
  }

  Future<void> resetState() async {
    _importAttempt++;
    _queuedQrFrames = null;
    emit(
      BroadcastSignedTxState(bbqr: Bbqr(), unsignedPsbt: state.unsignedPsbt),
    );
  }

  Future<void> onNfcScanned() async {
    final attempt = _startImport();
    final result = await _readPushTxNfcUri.execute();
    if (!_isCurrentImport(attempt)) return;
    switch (result) {
      case Ok(value: final pushTx):
        await _parseTransaction(
          pushTx.transactionHex,
          attempt: attempt,
          pushTxUri: pushTx.uri,
        );
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
    }
  }

  Future<void> pushTxUri() async {
    final uri = state.pushTxUri;
    if (uri == null || state.unsignedPsbt != null) return;

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        throw Exception('Unable to open PushTx URI');
      }
    } catch (e, st) {
      log.warning('Failed to open PushTx URI', error: e.runtimeType, trace: st);
      emit(
        state.copyWith(
          failure: BroadcastUnexpectedFailure(e.runtimeType.toString()),
        ),
      );
    }
  }

  int _startImport() {
    final attempt = ++_importAttempt;
    emit(state.copyWith(failure: null, transaction: null, pushTxUri: null));
    return attempt;
  }

  bool _isCurrentImport(int attempt) => !isClosed && attempt == _importAttempt;

  Future<void> tryParseTransaction(String input) =>
      _parseTransaction(input, attempt: _startImport());

  Future<void> _parseTransaction(
    String input, {
    required int attempt,
    Uri? pushTxUri,
  }) async {
    late final BitcoinTx tx;
    late final TxFormat format;
    try {
      tx = await BitcoinTx.fromPsbt(input);
      format = TxFormat.psbt;
    } on Exception {
      try {
        tx = await BitcoinTx.fromBytes(hex.decode(input));
        format = TxFormat.hex;
      } on Exception catch (e, st) {
        if (!_isCurrentImport(attempt)) return;
        log.warning(
          'Pasted input is not a valid PSBT or tx',
          error: e.runtimeType,
          trace: st,
        );
        emit(state.copyWith(failure: const InvalidTransactionFailure()));
        return;
      }
    }

    // A signer such as Jade or SeedSigner returns a signed PSBT that is not
    // finalized. Extracted as is, it has no witnesses: the review would show a
    // wrong rate and the node would reject it. Finalize it as the QR path
    // does; a PSBT that cannot be finalized (unsigned, or already final) is
    // kept as it is.
    var parsed = tx;
    var parsedFormat = format;
    var data = input;
    if (format == TxFormat.psbt) {
      final finalized = _tryFinalize(input);
      if (finalized != null) {
        parsed = await BitcoinTx.fromBytes(hex.decode(finalized));
        parsedFormat = TxFormat.hex;
        data = finalized;
      }
    }

    if (!await _verifyAgainstOriginal(
      data,
      attempt: attempt,
      isPsbt: parsedFormat == TxFormat.psbt,
    )) {
      return;
    }
    if (!_isCurrentImport(attempt)) return;
    emit(
      state.copyWith(
        pushTxUri: pushTxUri,
        transaction: ScannedTransaction(
          format: parsedFormat,
          data: data,
          tx: parsed,
        ),
      ),
    );
  }

  String? _tryFinalize(String psbtBase64) {
    try {
      return PsbtBuilder.fromPsbt(Psbt.fromBase64(psbtBase64))
          .finalizeAll()
          .toHex();
    } on Exception {
      return null;
    }
  }

  Future<bool> _verifyAgainstOriginal(
    String signedTransaction, {
    required int attempt,
    bool isPsbt = false,
  }) async {
    if (!_isCurrentImport(attempt)) return false;
    final unsignedPsbt = state.unsignedPsbt;
    if (unsignedPsbt == null) return true;
    final result = await _verifySignedTxUsecase.execute(
      unsignedPsbt: unsignedPsbt,
      signedTransaction: signedTransaction,
      isPsbt: isPsbt,
    );
    if (!_isCurrentImport(attempt)) return false;
    switch (result) {
      case Ok():
        return true;
      case Err(:final failure):
        log.warning(
          'Signed transaction does not match the exported PSBT',
          error: failure.logMessage,
        );
        emit(state.copyWith(failure: failure));
        return false;
    }
  }

  Future<void> broadcastTransaction() async {
    final transaction = state.transaction;
    if (state.isBroadcasting ||
        state.isBroadcasted ||
        transaction == null ||
        state.unsignedPsbt != null) {
      return;
    }
    // Clear any error from a previous failed attempt so the stale message
    // doesn't linger under the spinner while the retry is in flight.
    emit(state.copyWith(isBroadcasting: true, failure: null));
    final result = await _broadcastImportedBitcoin.execute(
      transaction: transaction.data,
      isPsbt: transaction.format == TxFormat.psbt,
      network: await capturedNetwork,
    );
    if (isClosed) return;
    switch (result) {
      case Ok():
        emit(state.copyWith(isBroadcasted: true, isBroadcasting: false));
      case Err(:final failure):
        log.warning(
          'Signed transaction broadcast failed category=${failure.runtimeType}',
        );
        emit(state.copyWith(failure: failure, isBroadcasting: false));
    }
  }

  /// The Send reader never broadcasts. Finalize the signed transaction, then
  /// verify it again before returning it to the owner of the original PSBT.
  Future<String?> signedForSend() async {
    final prepared = _prepared;
    final transaction = state.transaction;
    if (prepared == null || transaction == null) return null;
    final String signed;
    if (transaction.format == TxFormat.psbt) {
      switch (finalizeBitcoinPsbts(
        unsignedBase64: prepared.unsignedPsbt,
        signedBase64: transaction.data,
      )) {
        case Ok(:final value):
          signed = hex.encode(value.bytes);
        case Err():
          emit(state.copyWith(failure: const PsbtFinalizationFailure()));
          return null;
      }
    } else {
      signed = transaction.data;
    }
    final verified = await _verifySignedTxUsecase.verifyPrepared(
      prepared: prepared,
      signedTransaction: signed,
    );
    if (isClosed || !identical(state.transaction, transaction)) {
      return null;
    }
    switch (verified) {
      case Ok():
        return signed;
      case Err(:final failure):
        emit(state.copyWith(failure: failure));
        return null;
    }
  }
}
