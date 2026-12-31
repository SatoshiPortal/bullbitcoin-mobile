import 'dart:math' as math;

import 'package:bull_ui/generated/l10n/bull_ui_localizations.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import '../data_display/bull_amount.dart';
import '../data_display/bull_amount_scope.dart';
import '../feedback/bull_shimmer.dart';
import '../layout/known_intrinsic_height.dart';
import '../theme/bull_shapes.dart';
import '../theme/bull_theme.dart';
import '../theme/bull_tokens.dart';
import '../theme/bull_typography.dart';
import 'bull_amount_input_formatter.dart';
import 'bull_amount_input_value.dart';
import '../buttons/bull_field_action.dart';
import '../buttons/bull_flip_button.dart';
import '../overlays/bull_bottom_sheet.dart';
import '../overlays/bull_picker_sheet.dart';
import 'bull_picker_item.dart';
import 'input_frame.dart';

typedef _QuotedAmount = ({
  String code,
  int decimals,
  String? equivalent,
  bool reserveEquivalent,
  bool equivalentLoading,
  bool error,
  String? flipLabel,
  VoidCallback? onFlip,
  String? codeTooltip,
  VoidCallback? onCodeTap,
  FormFieldValidator<String>? validator,
});

String _groupAmount(String text) {
  final parts = text.split('.');
  parts[0] = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return parts.join('.');
}

String _localeGroupingSeparator(BuildContext context) =>
    NumberFormat.decimalPattern(Localizations.localeOf(context).toString())
        .symbols
        .GROUP_SEP;

/// One amount editor. The controller is canonical; changing its representation never writes rounded fiat digits back into it. The caller owns prices, validation, Max calculation and the conversion record.
class BullAmountInput extends StatefulWidget {
  const BullAmountInput({
    super.key,
    required this.canonicalUnit,
    required this.amountController,
    this.label,
    this.trailingAction,
    this.amountEquivalent = '',
    this.emptyEquivalent,
    this.bitcoinDisplayUnit,
    this.onBitcoinUnitChanged,
    this.currencies = const [],
    this.defaultCurrencyCode,
    this.initialCurrencyCode,
    this.onEntryChanged,
    this.error,
    this.hasError = false,
    this.focusNode,
    this.readOnly = false,
    this.isMax = false,
    this.maxAmountSat,
    this.maxLoading = false,
    this.isLiquid = false,
    this.compact = false,
    this.inCard = false,
    this.framed = false,
    this.hero = false,
    this.showCurrencyMenu = true,
    this.showControls = true,
    this.showUnit = true,
    this.compactBorder = true,
  }) : _quoted = null,
       onRawChanged = null;

  /// The caller owns the quote and the exact text in the selected currency.
  /// No bitcoin conversion, rounding or global display preference is applied.
  const BullAmountInput.quoted({
    super.key,
    required this.amountController,
    required String code,
    required int decimals,
    this.label,
    this.trailingAction,
    this.focusNode,
    this.readOnly = false,
    this.onRawChanged,
    String? equivalent,
    bool reserveEquivalent = false,
    bool equivalentLoading = false,
    bool invalid = false,
    String? flipLabel,
    VoidCallback? onFlip,
    String? codeTooltip,
    VoidCallback? onCodeTap,
    FormFieldValidator<String>? validator,
  }) : _quoted = (
         code: code,
         decimals: decimals,
         equivalent: equivalent,
         reserveEquivalent: reserveEquivalent,
         equivalentLoading: equivalentLoading,
         error: invalid,
         flipLabel: flipLabel,
         onFlip: onFlip,
         codeTooltip: codeTooltip,
         onCodeTap: onCodeTap,
         validator: validator,
       ),
       canonicalUnit = BitcoinUnit.sats,
       amountEquivalent = '',
       emptyEquivalent = null,
       bitcoinDisplayUnit = null,
       onBitcoinUnitChanged = null,
       currencies = const [],
       defaultCurrencyCode = null,
       initialCurrencyCode = null,
       onEntryChanged = null,
       error = null,
       hasError = false,
       isMax = false,
       maxAmountSat = null,
       maxLoading = false,
       isLiquid = false,
       compact = false,
       inCard = false,
       framed = true,
       hero = false,
       showCurrencyMenu = false,
       showControls = false,
       showUnit = true,
       compactBorder = true,
       assert(onCodeTap == null || codeTooltip != null),
       assert(onFlip == null || flipLabel != null);

  final BitcoinUnit canonicalUnit;
  final TextEditingController amountController;
  final String? label;
  final BullFieldAction? trailingAction;
  final _QuotedAmount? _quoted;
  final ValueChanged<String>? onRawChanged;
  final String amountEquivalent;

  /// Supporting text for an empty editor (for example a localized “Optional”).
  /// An explicit zero and MAX still show their calculated equivalent.
  final String? emptyEquivalent;

  /// Optional shared display denomination, independent of the canonical unit.
  /// Incomplete edits retain their representation until they can be converted.
  final BitcoinUnit? bitcoinDisplayUnit;
  final ValueChanged<BitcoinUnit>? onBitcoinUnitChanged;
  final List<BullAmountCurrency> currencies;
  final String? defaultCurrencyCode;
  final String? initialCurrencyCode;
  final ValueChanged<BullAmountInputValue>? onEntryChanged;
  final String? error;

  /// Marks the amount's digits in the error colour when the caller renders the
  /// error message itself instead of passing [error].
  final bool hasError;
  final FocusNode? focusNode;
  final bool readOnly;
  final bool isMax;
  final BigInt? maxAmountSat;
  final bool maxLoading;
  final bool isLiquid;
  final bool compact;

  /// A caller-owned card does not reserve an empty error line.
  final bool inCard;

  /// Draw the standard body-sized field, with errors below its border.
  final bool framed;

  /// The bare, display-sized amount on a dedicated amount step.
  final bool hero;

  /// False drops the currency button beside the amount (prototype `r-options`
  /// has none); the currency code in the equivalent line opens the choice.
  final bool showCurrencyMenu;
  final bool showControls;

  /// False hides the unit after a compact amount and aligns the number to the
  /// end, for a list whose unit is shown once in its header.
  final bool showUnit;

  /// False drops the compact amount's own field border, for an amount that
  /// shares a caller-drawn card (several recipients, each in one card).
  final bool compactBorder;

  @override
  State<BullAmountInput> createState() =>
      _quoted == null ? _BullAmountInputState() : _QuotedAmountInputState();
}

final class _QuotedAmountInputState extends State<BullAmountInput> {
  final _display = TextEditingController();
  final _localFocus = FocusNode();
  final _states = WidgetStatesController();
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  bool _writing = false;
  bool _validatorError = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refreshDisplay);
    _states.addListener(_onStatesChanged);
    widget.amountController.addListener(_refreshDisplay);
    _refreshDisplay();
  }

  void _onStatesChanged() {
    final next = _states.value.contains(WidgetState.error);
    if (next == _validatorError) return;
    _validatorError = next;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  @override
  void didUpdateWidget(BullAmountInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _localFocus).removeListener(_refreshDisplay);
      _focus.addListener(_refreshDisplay);
    }
    if (oldWidget.amountController != widget.amountController) {
      oldWidget.amountController.removeListener(_refreshDisplay);
      widget.amountController.addListener(_refreshDisplay);
    }
    _refreshDisplay();
  }

  @override
  void dispose() {
    widget.amountController.removeListener(_refreshDisplay);
    _states.removeListener(_onStatesChanged);
    _states.dispose();
    _focus.removeListener(_refreshDisplay);
    _localFocus.dispose();
    _display.dispose();
    super.dispose();
  }

  void _refreshDisplay() {
    if (_writing) return;
    final raw = widget.amountController.text;
    final text = _focus.hasFocus ? raw : _groupAmount(raw);
    if (_display.text == text) return;
    _display.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  void _onEdit(String text) {
    _writing = true;
    try {
      widget.amountController.value = _display.value;
      widget.onRawChanged?.call(text);
    } finally {
      _writing = false;
    }
    _refreshDisplay();
  }

  @override
  Widget build(BuildContext context) {
    final quote = widget._quoted;
    if (quote == null) throw StateError('Expected a quoted amount');
    final copy = BullUiLocalizations.of(context);
    final label = widget.label ?? copy.amountField;
    final colors = context.bull;
    final style = context.bullType.body.copyWith(
      color: quote.error || _validatorError ? colors.error : colors.text,
    );
    final hint = NumberFormat.decimalPatternDigits(
      decimalDigits: quote.decimals,
    ).format(0);
    final controller = widget.amountController;
    final flipLabel = quote.flipLabel;
    final flip = quote.onFlip;
    final equivalent = quote.equivalent;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: _display,
          builder: (context, _) => KnownIntrinsicHeight(
            height: BullSizes.input,
            child: InputFrame.editable(
              label: label,
              valueStyle: style,
              shaded: widget.readOnly,
              trailing:
                  widget.trailingAction ??
                  (flip != null && flipLabel != null
                      ? BullFieldAction(
                          label: flipLabel,
                          icon: Icons.swap_vert,
                          onPressed: flip,
                        )
                      : null),
              unit: (
                value: _display.text.isEmpty ? hint : _display.text,
                text: quote.code,
                style: inputUnitStyle(context, style, quote.code),
                actionLabel: quote.codeTooltip,
                onTap: quote.onCodeTap,
              ),
              editor: (context, decoration) => Semantics(
                label: '$label ${quote.code}',
                child: TextFormField(
                  controller: _display,
                  focusNode: _focus,
                  statesController: _states,
                  readOnly: widget.readOnly,
                  validator: quote.validator == null
                      ? null
                      : (_) => quote.validator?.call(controller.text),
                  onChanged: _onEdit,
                  keyboardType: TextInputType.numberWithOptions(
                    decimal: quote.decimals > 0,
                  ),
                  inputFormatters: [
                    BullAmountInputFormatter(
                      quote.code,
                      maxDecimals: quote.decimals,
                      integerGroupingSeparator: _localeGroupingSeparator(
                        context,
                      ),
                    ),
                  ],
                  textAlignVertical: TextAlignVertical.top,
                  style: style,
                  decoration: decoration.copyWith(
                    hintText: _display.text.isEmpty ? hint : null,
                    hintStyle: inputHintStyle(context, valueStyle: style),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (equivalent != null && equivalent.isNotEmpty ||
            quote.reserveEquivalent ||
            quote.equivalentLoading) ...[
          const SizedBox(height: BullSpacing.xxs),
          Stack(
            alignment: AlignmentDirectional.centerStart,
            children: [
              Text(
                equivalent == null || equivalent.isEmpty ? ' ' : equivalent,
                style: context.bullType.caption.copyWith(
                  color: colors.textMuted,
                ),
              ),
              if ((equivalent == null || equivalent.isEmpty) &&
                  quote.equivalentLoading)
                const ExcludeSemantics(
                  child: BullShimmerLine(width: 96, padding: EdgeInsets.zero),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _BullAmountInputState extends State<BullAmountInput> {
  static const _bitcoinChoice = 'bitcoin';
  late BitcoinUnit _unit;
  late final TextEditingController _display;
  late FocusNode _focusNode;
  bool _ownsFocusNode = false;
  bool _updating = false;
  bool _initialized = false;
  bool _preferenceApplied = false;
  bool _userInteracted = false;
  bool _fiatTextEdited = false;
  bool _editedOutOfMax = false;
  bool _pendingGlobalReset = false;
  BitcoinUnit? _globalUnit;
  int? _globalRevision;
  String? _defaultCurrency;
  String? _fiatCurrency;
  String? _lastFiatCurrency;
  String _raw = '';
  String _lastCanonical = '';
  String _observedDisplay = '';
  TextRange _observedComposition = TextRange.empty;
  BigInt? _sats;
  Object? _priceSignature;
  int _notification = 0;
  int _canonicalWrite = 0;

  @override
  void initState() {
    super.initState();
    _unit = widget.canonicalUnit;
    _display = TextEditingController();
    _attachFocusNode(widget.focusNode);
    _syncCanonical(notify: false);
    _display.addListener(_onDisplayChanged);
    widget.amountController.addListener(_onCanonicalChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = BullAmountScope.maybeOf(context);
    _defaultCurrency = widget.currencies.isEmpty
        ? null
        : scope?.snapshot.defaultCurrencyCode ?? widget.defaultCurrencyCode;
    final global = scope?.snapshot.unit;
    final revision = scope?.generation;
    if (!_initialized) {
      _initialized = true;
      _globalUnit = global;
      _globalRevision = revision;
      _unit =
          widget.bitcoinDisplayUnit ??
          (widget.isMax ? BitcoinUnit.sats : global ?? widget.canonicalUnit);
      final initial = widget.isMax ? null : widget.initialCurrencyCode;
      _preferenceApplied =
          widget.isMax || (initial != null && initial.isNotEmpty);
      _restoreInitialCurrency(initial);
      _lastFiatCurrency = _fiatCurrency ?? _defaultCurrency;
      _syncCanonical();
    } else if (global != _globalUnit || revision != _globalRevision) {
      _globalUnit = global;
      _globalRevision = revision;
      _pendingGlobalReset = true;
      _applyPendingGlobalReset();
    }
    _tryInitialPreference(scope);
    _refreshPrice();
    _applyDisplayUnit();
  }

  void _restoreInitialCurrency(String? code) {
    switch (code) {
      case null || '':
        _fiatCurrency = null;
      case 'BTC' || 'L-BTC':
        _fiatCurrency = null;
        _unit = BitcoinUnit.btc;
      case 'sats' || 'L-sats':
        _fiatCurrency = null;
        _unit = BitcoinUnit.sats;
      case final value:
        _fiatCurrency = value;
    }
  }

  void _tryInitialPreference(BullAmountScopeData? scope) {
    if (_preferenceApplied || _userInteracted || widget.isMax) return;
    final initial = widget.initialCurrencyCode;
    if (initial != null && initial.isNotEmpty) {
      _restoreInitialCurrency(initial);
    } else {
      if (scope != null && !scope.snapshot.isReady) return;
      final fiat = scope?.snapshot.startInFiat == true;
      if (fiat && (widget.currencies.isEmpty || _defaultCurrency == null)) {
        return;
      }
      _fiatCurrency = fiat ? _defaultCurrency : null;
      _unit = widget.bitcoinDisplayUnit ?? _globalUnit ?? widget.canonicalUnit;
    }
    _preferenceApplied = true;
    _lastFiatCurrency = _fiatCurrency ?? _defaultCurrency;
    _syncCanonical();
  }

  @override
  void didUpdateWidget(BullAmountInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      _detachFocusNode();
      _attachFocusNode(widget.focusNode);
    }
    if (oldWidget.amountController != widget.amountController) {
      oldWidget.amountController.removeListener(_onCanonicalChanged);
      widget.amountController.addListener(_onCanonicalChanged);
    }
    if (!oldWidget.isMax && widget.isMax) {
      _editedOutOfMax = false;
      _userInteracted = true;
      _fiatCurrency = null;
      _unit = BitcoinUnit.sats;
    }
    final controllerChanged =
        oldWidget.amountController != widget.amountController ||
        oldWidget.canonicalUnit != widget.canonicalUnit;
    final preserveExit =
        oldWidget.isMax &&
        !widget.isMax &&
        _editedOutOfMax &&
        !controllerChanged &&
        widget.amountController.text == _lastCanonical;
    final maxChanged =
        oldWidget.isMax != widget.isMax ||
        (widget.isMax &&
            (oldWidget.maxAmountSat != widget.maxAmountSat ||
                oldWidget.maxLoading != widget.maxLoading));
    if (controllerChanged ||
        (maxChanged && !preserveExit && !_editedOutOfMax)) {
      _syncCanonical();
    }
    if (!widget.isMax) _editedOutOfMax = false;
    _defaultCurrency = widget.currencies.isEmpty
        ? null
        : BullAmountScope.maybeOf(context)?.snapshot.defaultCurrencyCode ??
              widget.defaultCurrencyCode;
    _tryInitialPreference(BullAmountScope.maybeOf(context));
    _refreshPrice();
    _applyPendingGlobalReset();
    _applyDisplayUnit();
  }

  void _applyDisplayUnit() {
    final unit = widget.bitcoinDisplayUnit;
    if (unit == null || unit == _unit) return;
    if (_fiatCurrency == null && !_canChangeRepresentation && !_showMax) return;
    _unit = unit;
    if (_fiatCurrency == null) {
      final sats = _sats;
      _setRaw(sats == null ? '' : _bitcoinText(sats, unit));
    }
    _notify(defer: true);
  }

  @override
  void dispose() {
    _notification++;
    _detachFocusNode();
    widget.amountController.removeListener(_onCanonicalChanged);
    _display.removeListener(_onDisplayChanged);
    _display.dispose();
    super.dispose();
  }

  BullAmountCurrency? _currency(String? code) =>
      widget.currencies.where((currency) => currency.code == code).firstOrNull;
  String? get _equivalentCode => _lastFiatCurrency ?? _defaultCurrency;
  BullAmountCurrency? get _price => _currency(_fiatCurrency ?? _equivalentCode);
  bool get _composing =>
      _display.value.composing.isValid && !_display.value.composing.isCollapsed;
  bool get _showMax => widget.isMax && !_editedOutOfMax;
  bool get _canChangeRepresentation =>
      !_showMax && !_composing && (_raw.isEmpty || _sats != null);
  bool get _canRecoverBitcoin => !_composing && _missingPrice;
  bool get _missingPrice => _fiatCurrency != null && _price?.hasPrice != true;
  bool get _priceLoading => _missingPrice && _price?.loading == true;
  String get _shown => _display.text.isNotEmpty
      ? _display.text
      : _showMax && (widget.maxLoading || widget.maxAmountSat == null)
      ? '—'
      : '0';
  String get _unitCode => _fiatCurrency ?? _bitcoinCode(_unit);
  String _bitcoinCode(BitcoinUnit unit) => widget.isLiquid
      ? (unit == BitcoinUnit.btc ? 'L-BTC' : 'L-sats')
      : unit.code;

  void _attachFocusNode(FocusNode? node) {
    _ownsFocusNode = node == null;
    _focusNode = node ?? FocusNode();
    _focusNode.addListener(_onFocusChanged);
  }

  void _detachFocusNode() {
    _focusNode.removeListener(_onFocusChanged);
    if (_ownsFocusNode) _focusNode.dispose();
  }

  void _onFocusChanged() {
    if (!_composing) _showRaw();
    _applyPendingGlobalReset(startingEdit: _focusNode.hasFocus);
    if (mounted) setState(() {});
  }

  void _applyPendingGlobalReset({bool startingEdit = false}) {
    if (!_pendingGlobalReset ||
        (_focusNode.hasFocus && !startingEdit) ||
        _composing) {
      return;
    }
    if (!startingEdit && _raw.isNotEmpty && _sats == null) return;
    _pendingGlobalReset = false;
    _unit =
        widget.bitcoinDisplayUnit ??
        (_showMax ? BitcoinUnit.sats : _globalUnit ?? widget.canonicalUnit);
    if (_fiatCurrency == null) _syncCanonical();
    if (mounted) setState(() {});
  }

  void _showRaw() {
    final text = _focusNode.hasFocus ? _raw : _groupAmount(_raw);
    _updating = true;
    _display.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _observedDisplay = text;
    _observedComposition = TextRange.empty;
    _updating = false;
  }

  void _setRaw(String text) {
    _raw = text;
    _showRaw();
  }

  BigInt? _parseBitcoin(String text, BitcoinUnit unit) =>
      Sats.tryParseBitcoin(text, unit)?.value;
  String _bitcoinText(BigInt sats, BitcoinUnit unit) =>
      Sats(sats).toBitcoinText(unit);

  String? _fiatText(BigInt sats, BullAmountCurrency? currency) {
    final rate = currency?.price;
    if (currency == null || !currency.hasPrice || rate == null) return null;
    return Sats(sats).toFiatText(rate, decimals: currency.decimals);
  }

  BigInt? _parseFiat(String text, BullAmountCurrency? currency) {
    final rate = currency?.price;
    if (currency?.hasPrice != true || rate == null) return null;
    return Sats.tryFromFiat(text, rate)?.value;
  }

  void _refreshPrice() {
    final price = _price;
    final signature = (
      price?.code,
      price?.hasPrice == true ? price?.price : null,
      price?.hasPrice == true ? price?.priceAt : null,
      price?.decimals,
      price?.loading,
    );
    if (signature == _priceSignature) return;
    _priceSignature = signature;
    if (_fiatCurrency != null && price?.hasPrice == true) {
      if (_fiatTextEdited && _raw.isNotEmpty && !_composing) {
        _sats = _parseFiat(_raw, price);
        _writeCanonical(defer: true);
        _notify(isEdit: true, defer: true);
        return;
      }
      final sats = _sats;
      if (!_fiatTextEdited && sats != null) {
        _setRaw(_fiatText(sats, price) ?? '');
      }
    }
    _notify(defer: true);
  }

  void _syncCanonical({bool notify = true}) {
    _canonicalWrite++;
    final canonical = widget.amountController.text;
    _fiatTextEdited = false;
    _lastCanonical = canonical;
    _sats = _showMax && (widget.maxLoading || widget.maxAmountSat == null)
        ? null
        : _showMax && widget.maxAmountSat != null
        ? widget.maxAmountSat
        : _parseBitcoin(canonical, widget.canonicalUnit);
    final sats = _sats;
    if (sats == null) {
      if (_fiatCurrency == null && canonical.isNotEmpty && !widget.isMax) {
        _unit = widget.canonicalUnit;
        _setRaw(canonical);
      } else {
        _setRaw('');
      }
    } else if (_fiatCurrency == null) {
      _setRaw(_bitcoinText(sats, _unit));
    } else {
      _setRaw(_fiatText(sats, _price) ?? '');
    }
    if (notify) _notify(defer: true);
  }

  void _onCanonicalChanged() {
    if (_updating || widget.amountController.text == _lastCanonical) return;
    _syncCanonical();
    if (mounted) setState(() {});
  }

  void _writeCanonical({bool defer = false}) {
    final revision = ++_canonicalWrite;
    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && revision == _canonicalWrite) _writeCanonical();
      });
      return;
    }
    final sats = _sats;
    final canonical = _raw.isEmpty || sats == null
        ? ''
        : _bitcoinText(sats, widget.canonicalUnit);
    _lastCanonical = canonical;
    if (widget.amountController.text == canonical) return;
    _updating = true;
    widget.amountController.value = TextEditingValue(
      text: canonical,
      selection: TextSelection.collapsed(offset: canonical.length),
    );
    _updating = false;
    if (widget.amountController.text != canonical) {
      _syncCanonical(notify: false);
    }
  }

  void _onDisplayChanged() {
    if (_updating) return;
    if (_display.text == _observedDisplay &&
        _display.value.composing == _observedComposition) {
      return;
    }
    _observedDisplay = _display.text;
    _observedComposition = _display.value.composing;
    _userInteracted = true;
    _fiatTextEdited = _fiatCurrency != null;
    if (widget.isMax) _editedOutOfMax = true;
    _raw = _display.text;
    _sats = _composing
        ? null
        : _fiatCurrency == null
        ? _parseBitcoin(_raw, _unit)
        : _parseFiat(_raw, _price);
    _writeCanonical();
    _notify(isEdit: true);
    _applyPendingGlobalReset();
    _applyDisplayUnit();
    if (mounted) setState(() {});
  }

  void _notify({bool isEdit = false, bool defer = false}) {
    final callback = widget.onEntryChanged;
    if (callback == null) return;
    final price = _price;
    final value = BullAmountInputValue(
      sats: _sats,
      currencyCode: _unitCode,
      text: _raw,
      price: !isEdit || _fiatCurrency == null || price?.hasPrice != true
          ? null
          : price?.price,
      priceAt: !isEdit || _fiatCurrency == null || price?.hasPrice != true
          ? null
          : price?.priceAt,
      isValid:
          !_composing &&
          !_missingPrice &&
          (!_showMax || (!widget.maxLoading && widget.maxAmountSat != null)) &&
          (_raw.isEmpty || _sats != null),
      isEdit: isEdit,
      isMax: _showMax && !isEdit,
    );
    final notification = ++_notification;
    if (!defer) {
      callback(value);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && notification == _notification) {
          widget.onEntryChanged?.call(value);
        }
      });
    }
  }

  void _toggleUnit() {
    if (!_canChangeRepresentation && !_showMax) return;
    _userInteracted = true;
    _fiatTextEdited = false;
    _unit = _unit == BitcoinUnit.btc ? BitcoinUnit.sats : BitcoinUnit.btc;
    final sats = _sats;
    _setRaw(sats == null ? '' : _bitcoinText(sats, _unit));
    _notify();
    widget.onBitcoinUnitChanged?.call(_unit);
    setState(() {});
  }

  void _selectCurrency(String? code) {
    if (!_canChangeRepresentation && !(code == null && _canRecoverBitcoin)) {
      return;
    }
    final currency = _currency(code);
    final sats = _sats;
    if (code != null && currency?.hasPrice != true) return;
    if (code != null && sats != null && _fiatText(sats, currency) == null) {
      return;
    }
    _userInteracted = true;
    _fiatTextEdited = false;
    _fiatCurrency = code;
    if (code != null) _lastFiatCurrency = code;
    _setRaw(
      sats == null
          ? ''
          : code == null
          ? _bitcoinText(sats, _unit)
          : _fiatText(sats, currency) ?? '',
    );
    _priceSignature = null;
    _notify();
    setState(() {});
  }

  /// The large amount's flip (prototype `.amt .flip`): bitcoin and the
  /// currency of the equivalent trade places.
  String? get _flipTarget {
    if (_fiatCurrency != null) return null;
    final code = _equivalentCode;
    return _currency(code)?.hasPrice == true ? code : null;
  }

  bool get _canFlip => _fiatCurrency != null
      ? true
      : _flipTarget != null && _canChangeRepresentation;

  void _flip() {
    if (_fiatCurrency != null) {
      _selectCurrency(null);
    } else if (_flipTarget case final code?) {
      _selectCurrency(code);
    }
  }

  Widget _equivalentLine(
    BuildContext context,
    String equivalent, {
    bool boxed = false,
  }) {
    final style = (boxed ? context.bullType.caption : context.bullType.body)
        .copyWith(color: context.bull.textMuted);
    // "≈ $0.00 USD": the code at the end opens the currency choice.
    final split = equivalent.lastIndexOf(' ');
    final hasCode =
        widget.showControls &&
        widget.currencies.isNotEmpty &&
        equivalent.startsWith('≈') &&
        split > 0;
    if (!hasCode) {
      return Text(
        equivalent,
        style: style,
        textAlign: boxed ? TextAlign.start : TextAlign.center,
      );
    }
    final l10n = BullUiLocalizations.of(context);
    final code = equivalent.substring(split + 1);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text('${equivalent.substring(0, split)} ', style: style),
        ),
        Semantics(
          button: true,
          label: l10n.amountCurrency(_fiatCurrency ?? l10n.amountBitcoin),
          excludeSemantics: true,
          onTap: _openMenu,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _openMenu,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: BullSizes.touchTarget,
                minHeight: BullSizes.touchTarget,
              ),
              child: Center(
                child: Text(
                  code,
                  style: style.copyWith(
                    fontWeight: FontWeight.w600,
                    color: context.bull.textSecondary,
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.dotted,
                    decorationColor: context.bull.outline,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _flipButton(BuildContext context) {
    final l10n = BullUiLocalizations.of(context);
    final target = _fiatCurrency != null ? l10n.amountBitcoin : _flipTarget;
    return BullFieldAction(
      label: l10n.amountFlipTo(target ?? _equivalentCode ?? ''),
      onPressed: _canFlip ? _flip : null,
      icon: Icons.swap_vert,
    );
  }

  Widget _heroFlipButton(BuildContext context) {
    final l10n = BullUiLocalizations.of(context);
    final target = _fiatCurrency != null ? l10n.amountBitcoin : _flipTarget;
    return BullFlipButton(
      label: l10n.amountFlipTo(target ?? _equivalentCode ?? ''),
      onPressed: !widget.readOnly && _canFlip ? _flip : null,
    );
  }

  Future<void> _openMenu() async {
    final l10n = BullUiLocalizations.of(context);
    final defaultCurrency = _defaultCurrency;
    final first = _currency(defaultCurrency);
    final ordered = [
      ?first,
      for (final currency in widget.currencies)
        if (currency.code != defaultCurrency) currency,
    ];
    final current = _fiatCurrency ?? _bitcoinChoice;
    final items = [
      BullPickerItem(
        value: _bitcoinChoice,
        label: l10n.amountBitcoin,
        subtitle: l10n.amountBitcoinUnits(
          _bitcoinCode(BitcoinUnit.btc),
          _bitcoinCode(BitcoinUnit.sats),
        ),
        enabled: _canChangeRepresentation || _canRecoverBitcoin || _showMax,
      ),
      for (final (index, currency) in ordered.indexed)
        BullPickerItem(
          value: currency.code,
          label: currency.code,
          dividerBefore: first != null && index == 1,
          enabled: currency.hasPrice && _canChangeRepresentation,
          disabledReason: currency.hasPrice
              ? (_showMax
                    ? l10n.amountLeaveMax
                    : _canChangeRepresentation
                    ? null
                    : l10n.amountIncomplete)
              : currency.loading
              ? l10n.amountLoadingPrice
              : l10n.amountNoPrice,
        ),
    ];
    final chosen = await BullBottomSheet.show<String>(
      context: context,
      child: BullPickerSheet<BullPickerItem<String>>(
        title: l10n.amountEnterIn,
        options: items,
        isSelected: (item) => item.value == current,
        label: (item) => item.label,
        subtitle: (item) =>
            item.enabled ? item.subtitle : item.disabledReason ?? item.subtitle,
        isEnabled: (item) => item.enabled,
        onSelected: (sheetContext, item) =>
            Navigator.pop(sheetContext, item.value),
      ),
    );
    if (!mounted || chosen == null) return;
    _selectCurrency(chosen == _bitcoinChoice ? null : chosen);
  }

  String get _equivalent {
    if (_raw.isEmpty && !_showMax && widget.emptyEquivalent != null) {
      return widget.emptyEquivalent ?? '';
    }
    final sats = _sats ?? (_raw.isEmpty && !_showMax ? BigInt.zero : null);
    if (_fiatCurrency != null) {
      final unit = _showMax ? BitcoinUnit.sats : _unit;
      if (_missingPrice || sats == null) {
        return '≈ — ${_bitcoinCode(BitcoinUnit.sats)}';
      }
      return '≈ ${_groupAmount(_bitcoinText(sats, unit))} ${_bitcoinCode(unit)}';
    }
    final code = _equivalentCode;
    if (code == null) {
      return widget.amountEquivalent.isEmpty
          ? ''
          : '≈ ${widget.amountEquivalent}';
    }
    final text = sats == null ? null : _fiatText(sats, _price);
    if (text == null) return '≈ — $code';
    // The symbol and currency code carry the equivalent; there is no action on it.
    return '≈ ${_groupAmount(text)} $code';
  }

  Widget _framedEditor(
    BuildContext context,
    String? error, {
    required bool hasError,
  }) {
    final copy = BullUiLocalizations.of(context);
    final label = widget.label ?? copy.amountField;
    final style = context.bullType.body.copyWith(
      fontWeight: FontWeight.w500,
      color: hasError ? context.bull.error : context.bull.text,
    );
    final bitcoin = _fiatCurrency == null;
    final canPickUnit = widget.showControls && !widget.readOnly && bitcoin;
    final nextUnit = _unit == BitcoinUnit.sats
        ? BitcoinUnit.btc
        : BitcoinUnit.sats;
    final switchCode = _bitcoinCode(nextUnit);
    final actions = [
      if (widget.showControls &&
          widget.currencies.isNotEmpty &&
          widget.showCurrencyMenu)
        _flipButton(context),
      ?widget.trailingAction,
    ];
    return InputFrame.editable(
      label: label,
      valueStyle: style,
      shaded: widget.readOnly,
      error: error,
      trailing: actions.isEmpty
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: actions),
      unit: !widget.showUnit
          ? null
          : (
              value: _shown,
              text: _unitCode,
              style: inputUnitStyle(context, style, _unitCode),
              actionLabel: canPickUnit ? copy.amountCurrency(switchCode) : null,
              onTap: canPickUnit && (_canChangeRepresentation || _showMax)
                  ? _toggleUnit
                  : null,
            ),
      editor: (context, decoration) => Semantics(
        label: '$label $_unitCode',
        child: TextField(
          controller: _display,
          focusNode: _focusNode,
          readOnly: widget.readOnly,
          keyboardType: TextInputType.numberWithOptions(
            decimal: bitcoin
                ? _unit == BitcoinUnit.btc
                : (_price?.decimals ?? 0) > 0,
          ),
          inputFormatters: [
            BullAmountInputFormatter(
              _unitCode,
              maxDecimals: bitcoin ? _unit.decimals : _price?.decimals,
              integerGroupingSeparator: _localeGroupingSeparator(context),
            ),
          ],
          textAlignVertical: TextAlignVertical.top,
          style: style,
          decoration: decoration.copyWith(
            hintText: _display.text.isEmpty ? _shown : null,
            hintStyle: inputHintStyle(context, valueStyle: style),
          ),
        ),
      ),
    );
  }

  Widget _numberRow(
    BuildContext context,
    String equivalent, {
    required bool hasError,
  }) {
    final l10n = BullUiLocalizations.of(context);
    final boxed = !widget.hero && widget.compact && widget.compactBorder;
    final digitColor = hasError ? context.bull.error : context.bull.text;
    final base = widget.hero
        ? context.bullType.heroAmount.copyWith(color: digitColor)
        : (widget.compact || widget.inCard || boxed
                  ? context.bullType.body
                  : context.bullType.display)
              .copyWith(fontWeight: FontWeight.w500, color: digitColor);
    TextStyle unitStyleOf(TextStyle style) => widget.hero
        ? context.bullType
              .heroUnit(style)
              .copyWith(color: context.bull.textMuted)
        : boxed
        ? inputUnitStyle(context, style, _unitCode)
        : style.copyWith(color: context.bull.textMuted);
    final visibleUnit = boxed ? inputUnitText(context, _unitCode) : _unitCode;
    return LayoutBuilder(
      builder: (context, constraints) {
        Size measure(String text, {TextStyle? textStyle}) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: textStyle ?? base),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final size = painter.size;
          painter.dispose();
          return size;
        }

        // RenderEditable reserves one pixel plus the cursor width at the
        // trailing edge; the hint needs the same inset as the entered digits.
        const cursorWidth = 2.0;
        const caretMargin = 1.0 + cursorWidth;
        final number = _shown;
        final unitPadding = boxed ? measure(' ').width : BullSpacing.xs;
        final available = widget.compact
            ? constraints.maxWidth - BullSpacing.xxs
            : constraints.maxWidth - BullSpacing.xs - caretMargin;
        final numberWidth = measure(number).width;
        final unitWidth = widget.showUnit
            ? measure(visibleUnit, textStyle: unitStyleOf(base)).width
            : 0.0;
        final needed = numberWidth + unitWidth;
        var scale = constraints.maxWidth.isFinite && needed > 0
            ? math.min(1.0, math.max(0.0, available - unitPadding) / needed)
            : 1.0;
        if (widget.showControls &&
            unitWidth * scale + unitPadding < BullSpacing.xxl &&
            numberWidth > 0) {
          scale = math.min(
            1.0,
            math.max(0.0, available - BullSpacing.xxl) / numberWidth,
          );
        }
        final size = base.fontSize;
        final style = size == null
            ? base
            : base.copyWith(fontSize: size * scale);
        final numberSize = measure(number, textStyle: style);
        final verticalPadding = math.max(
          0.0,
          (BullSpacing.xxl - numberSize.height) / 2,
        );
        final fieldWidth = math.max(
          BullSpacing.xxl,
          numberSize.width + caretMargin,
        );
        final hintInset = Directionality.of(context) == TextDirection.ltr
            ? caretMargin
            : 0.0;
        final fieldInset = fieldWidth - numberSize.width - hintInset;
        final unitStyle = unitStyleOf(style);
        final hintStyle = widget.hero
            ? style.copyWith(
                color: context.bull.textMuted,
                fontStyle: FontStyle.normal,
              )
            : inputHintStyle(context, valueStyle: style);
        final labelWidth = measure(visibleUnit, textStyle: unitStyle).width;
        final unitInset = math.max(
          BullSpacing.xxs,
          (BullSpacing.xxl - labelWidth) / 2,
        );
        final centerControls = !boxed && !widget.compact && widget.showControls;
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: boxed
              ? CrossAxisAlignment.baseline
              : CrossAxisAlignment.center,
          textBaseline: TextBaseline.alphabetic,
          mainAxisAlignment: boxed
              ? MainAxisAlignment.start
              : widget.showUnit
              ? MainAxisAlignment.center
              : MainAxisAlignment.end,
          children: [
            // Keep the editor at a stable child index as the number changes.
            SizedBox(
              width: centerControls ? math.max(0, unitInset - fieldInset) : 0,
            ),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: boxed
                      ? fieldWidth
                      : widget.compact
                      ? BullSpacing.xxl
                      : fieldWidth,
                  maxWidth: boxed
                      ? fieldWidth
                      : widget.compact
                      ? double.infinity
                      : fieldWidth,
                  minHeight: BullSpacing.xxl,
                ),
                child: IntrinsicWidth(
                  child: Semantics(
                    label: '${l10n.amountField} $_unitCode',
                    child: TextField(
                      controller: _display,
                      focusNode: _focusNode,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: _fiatCurrency == null
                            ? _unit == BitcoinUnit.btc
                            : (_price?.decimals ?? 0) > 0,
                      ),
                      inputFormatters: [
                        BullAmountInputFormatter(
                          _unitCode,
                          maxDecimals: _fiatCurrency == null
                              ? _unit.decimals
                              : _price?.decimals,
                          integerGroupingSeparator: boxed
                              ? _localeGroupingSeparator(context)
                              : null,
                        ),
                      ],
                      readOnly: widget.readOnly,
                      style: style,
                      cursorWidth: cursorWidth,
                      textAlign: boxed
                          ? TextAlign.end
                          : widget.compact && widget.showUnit
                          ? TextAlign.center
                          : TextAlign.end,
                      decoration: InputDecoration(
                        border: InputBorder.none,
                        // This editor shares its surrounding payment surface.
                        // Avoid the filled decorator's extra horizontal inset.
                        filled: widget.compact && !boxed ? null : false,
                        // A compact row centres its body line in the 48 dp
                        // target, on the same line as its unit.
                        contentPadding: boxed
                            ? EdgeInsets.symmetric(vertical: verticalPadding)
                            : widget.compact
                            ? const EdgeInsets.symmetric(
                                vertical: BullSpacing.sm,
                              )
                            : EdgeInsets.symmetric(vertical: verticalPadding),
                        isDense: true,
                        hint: Row(
                          mainAxisAlignment: boxed
                              ? MainAxisAlignment.end
                              : widget.compact && widget.showUnit
                              ? MainAxisAlignment.center
                              : MainAxisAlignment.end,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            ExcludeSemantics(
                              child: Text(
                                _showMax &&
                                        (widget.maxLoading ||
                                            widget.maxAmountSat == null)
                                    ? '—'
                                    : '0',
                                style: hintStyle,
                              ),
                            ),
                            if (!widget.compact || boxed)
                              SizedBox(width: hintInset),
                          ],
                        ),
                        hintStyle: hintStyle,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (widget.showUnit && boxed)
              SizedBox(width: measure(' ', textStyle: style).width),
            if (!widget.showControls && widget.showUnit)
              Text(
                visibleUnit,
                semanticsLabel: boxed ? _unitCode : null,
                style: boxed
                    ? unitStyle
                    : context.bullType.body.copyWith(
                        color: context.bull.textMuted,
                      ),
              ),
            if (widget.showControls && _fiatCurrency == null) ...[
              BullAmountUnitToggle(
                text: visibleUnit,
                unit: _unit,
                semanticValue: '$number $_unitCode $equivalent',
                onPressed: _canChangeRepresentation || _showMax
                    ? _toggleUnit
                    : null,
                style: unitStyle,
                child: boxed
                    ? ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: BullSizes.touchTarget,
                        ),
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          widthFactor: 1,
                          child: Text(visibleUnit, style: unitStyle),
                        ),
                      )
                    : null,
              ),
            ] else if (widget.showControls)
              TextButton(
                onPressed: boxed && widget.readOnly ? null : _openMenu,
                style: TextButton.styleFrom(
                  minimumSize: const Size(BullSpacing.xxl, BullSpacing.xxl),
                  alignment: boxed
                      ? AlignmentDirectional.centerStart
                      : Alignment.center,
                  padding: boxed
                      ? EdgeInsets.zero
                      : const EdgeInsets.symmetric(horizontal: BullSpacing.xxs),
                  foregroundColor: context.bull.text,
                ),
                child: boxed && !widget.showCurrencyMenu
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            visibleUnit,
                            style: unitStyle,
                            semanticsLabel: _unitCode,
                          ),
                          inputChoiceIndicator(
                            context,
                            enabled: !widget.readOnly,
                          ),
                        ],
                      )
                    : Text(
                        visibleUnit,
                        style: unitStyle,
                        semanticsLabel: boxed ? _unitCode : null,
                      ),
              ),
            // Keep the visible number/unit pair centred without shrinking the
            // editor's 48 dp pointer and semantics target for a short number.
            SizedBox(
              width: centerControls ? math.max(0, fieldInset - unitInset) : 0,
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = BullUiLocalizations.of(context);
    final equivalent = _equivalent;
    final error = _missingPrice && !_priceLoading
        ? l10n.amountPriceUnavailable
        : widget.error;
    final inError = error != null || widget.hasError;
    final boxed =
        !widget.hero &&
        (widget.framed || widget.compact && widget.compactBorder);
    final amount = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (boxed && widget.framed)
          KnownIntrinsicHeight(
            height: BullSizes.input,
            child: _framedEditor(context, error, hasError: inError),
          )
        else if (boxed)
          ListenableBuilder(
            listenable: _focusNode,
            builder: (context, _) => InputFrame(
              label: l10n.amountField,
              shaded: widget.readOnly,
              focused: _focusNode.hasFocus,
              hasMutedValue: true,
              error: error,
              child: Row(
                children: [
                  Expanded(
                    child: _numberRow(context, equivalent, hasError: inError),
                  ),
                  if (widget.showControls &&
                      widget.currencies.isNotEmpty &&
                      widget.showCurrencyMenu)
                    BullFieldAction(
                      label: l10n.amountCurrency(
                        _fiatCurrency ?? l10n.amountBitcoin,
                      ),
                      onPressed: widget.readOnly ? null : _openMenu,
                      decorateChild: false,
                      child: inputChoiceIndicator(
                        context,
                        enabled: !widget.readOnly,
                      ),
                    ),
                ],
              ),
            ),
          )
        else if (widget.compact)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: BullSpacing.xs),
            decoration: widget.compactBorder
                ? BoxDecoration(
                    color: context.bull.cardBackground,
                    border: Border.all(color: context.bull.border),
                    borderRadius: BorderRadius.circular(
                      context.bullShapes.input,
                    ),
                  )
                : null,
            child: Row(
              children: [
                Expanded(
                  child: _numberRow(context, equivalent, hasError: inError),
                ),
                if (widget.showControls && widget.currencies.isNotEmpty)
                  BullFieldAction(
                    label: l10n.amountCurrency(
                      _fiatCurrency ?? l10n.amountBitcoin,
                    ),
                    icon: Icons.expand_more,
                    onPressed: () => _openMenu(),
                  ),
              ],
            ),
          )
        else if (widget.hero)
          Row(
            children: [
              const SizedBox(width: BullSpacing.xxl + 4),
              Expanded(
                child: _numberRow(context, equivalent, hasError: inError),
              ),
              const SizedBox(width: BullSpacing.xxl + 4),
            ],
          )
        else
          Row(
            children: [
              if (widget.showControls) const SizedBox(width: BullSpacing.xxl),
              Expanded(
                child: _numberRow(context, equivalent, hasError: inError),
              ),
              if (widget.showControls &&
                  (widget.currencies.isEmpty || !widget.showCurrencyMenu))
                const SizedBox(width: BullSpacing.xxl),
              if (widget.showControls &&
                  widget.currencies.isNotEmpty &&
                  widget.showCurrencyMenu)
                BullFieldAction(
                  label: l10n.amountCurrency(
                    _fiatCurrency ?? l10n.amountBitcoin,
                  ),
                  icon: Icons.expand_more,
                  onPressed: () => _openMenu(),
                ),
            ],
          ),
        if (!widget.compact && (!widget.framed || equivalent.isNotEmpty))
          const SizedBox(height: BullSpacing.xxs),
        if (equivalent.isEmpty &&
            (widget.framed || widget.compact || widget.inCard))
          const SizedBox.shrink()
        else if (!widget.hero && (boxed || widget.inCard))
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _equivalentLine(context, equivalent, boxed: true),
          )
        else if (widget.hero || !widget.showCurrencyMenu)
          Center(child: _equivalentLine(context, equivalent))
        else if (!widget.compact)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  equivalent,
                  style: context.bullType.label.copyWith(
                    fontWeight: FontWeight.w500,
                    color: context.bull.textMuted,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        if (_showMax) ...[
          const SizedBox(height: BullSpacing.xxs),
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.bull.text,
                borderRadius: BorderRadius.circular(context.bullShapes.button),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: BullSpacing.xs,
                  vertical: BullSpacing.xxs,
                ),
                child: Text(
                  l10n.amountMaxAfterFees,
                  style: context.bullType.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: context.bull.background,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
    final content =
        widget.hero && widget.showControls && widget.currencies.isNotEmpty
        ? Stack(
            alignment: Alignment.center,
            children: [
              amount,
              PositionedDirectional(end: 0, child: _heroFlipButton(context)),
            ],
          )
        : amount;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!boxed) ...[
            if ((!widget.compact && !widget.inCard && !widget.hero) ||
                error != null)
              ExcludeSemantics(
                excluding: error == null,
                child: Semantics(
                  liveRegion: error != null,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: BullSpacing.xxl,
                    ),
                    child: Text(
                      error ?? '\n',
                      style: context.bullType.body.copyWith(
                        fontWeight: FontWeight.w500,
                        color: context.bull.error,
                      ),
                      maxLines: 2,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            if (!widget.compact &&
                ((!widget.inCard && !widget.hero) || error != null))
              const SizedBox(height: BullSpacing.xs),
          ],
          content,
        ],
      ),
    );
  }
}
