import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';

// Deterministic fixtures for the shared transaction Details and Status kit.
const _txid =
    '0123456789abcdef0123456789abcdef'
    'abcdef0123456789abcdef0123456789';

void _noop() {}

Widget _frame(BuildContext context, Widget child) => ColoredBox(
  color: context.bull.background,
  child: Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Padding(
        padding: const EdgeInsets.all(BullSpacing.page),
        child: child,
      ),
    ),
  ),
);

Widget _sheet(BuildContext context, String label, WidgetBuilder builder) =>
    _frame(
      context,
      // Keep the modal under the preview's Material UI theme and localizations.
      // Widgetbook's outer navigator belongs to its separate Material shell.
      Navigator(
        initialRoute: Navigator.defaultRouteName,
        onGenerateRoute: (settings) => MaterialPageRoute<void>(
          settings: settings,
          builder: (context) => Align(
            alignment: Alignment.topCenter,
            child: BullButton.primary(
              label: label,
              onPressed: () => BullBottomSheet.show<void>(
                context: context,
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      ),
    );

Widget transactionAmount(BuildContext context) => _frame(
  context,
  const Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _AmountPreview(),
      Gap(BullSpacing.lg),
      BullAmountHero(
        amount: '99,464',
        unit: 'sats',
        sign: BullAmountSign.credit,
        fiat: r'$60.08',
        status: 'Amount received',
        statusTone: BullStatusTone.success,
        compact: true,
      ),
    ],
  ),
);

final class _AmountPreview extends StatefulWidget {
  const _AmountPreview();

  @override
  State<_AmountPreview> createState() => _AmountPreviewState();
}

final class _AmountPreviewState extends State<_AmountPreview> {
  var _sats = true;

  @override
  Widget build(BuildContext context) => BullAmountHero(
    amount: _sats ? '156,700' : '0.001567',
    sign: BullAmountSign.debit,
    unit: _sats ? 'sats' : 'BTC',
    fiat: r'$104.64',
    status: 'Awaiting confirmation',
    statusTone: BullStatusTone.warning,
    unitTooltip: 'Change amount unit',
    onUnitTap: () => setState(() => _sats = !_sats),
  );
}

Widget transactionLinks(BuildContext context) =>
    _frame(context, const BullTextLink(text: 'Transaction ID', onTap: _noop));

Widget amountTextPreview(BuildContext context) => _frame(
  context,
  Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      BullAmountText(
        amount: '250,000',
        unit: 'sats',
        style: context.bullType.subtitle,
      ),
      const Gap(BullSpacing.xs),
      const BullAmountText(amount: '0.00250000', unit: 'BTC'),
      const Gap(BullSpacing.xs),
      const BullAmountText(amount: '25.00', unit: 'USD'),
    ],
  ),
);

Widget transactionCopyValue(BuildContext context) => _frame(
  context,
  BullCopyValue(
    value: _txid,
    copyLabel: 'Copy',
    semanticsLabel: 'Transfer ID',
    copiedMessage: 'Copied to clipboard',
  ),
);

Widget transactionIdentifier(BuildContext context) => _sheet(
  context,
  'Show transaction ID',
  (_) => const BullValueSheet(
    title: 'Transaction ID',
    value: _txid,
    copyLabel: 'Copy',
    copiedMessage: 'Copied to clipboard',
    actions: [
      BullValueAction(label: 'View in explorer', onPressed: _noop),
      BullValueAction(label: 'Share', onPressed: _noop),
    ],
  ),
);

Widget transactionFees(BuildContext context) => _sheet(
  context,
  'Show fees',
  (_) => const BullFeeSheet(
    title: 'Fee details',
    rows: [
      BullFeeLine(label: 'Invoice amount', value: '+155,000 sats'),
      BullFeeLine(label: 'Network fee', value: '−125 sats'),
    ],
    total: BullFeeLine(label: 'Total received', value: '+154,875 sats'),
    explanation: 'The network fee is deducted from the invoice amount.',
  ),
);

Widget transactionNote(BuildContext context) =>
    _frame(context, const _NotePreview());

final class _NotePreview extends StatefulWidget {
  const _NotePreview();

  @override
  State<_NotePreview> createState() => _NotePreviewState();
}

final class _NotePreviewState extends State<_NotePreview> {
  var _deleted = false;

  @override
  Widget build(BuildContext context) => _deleted
      ? BullButton.secondary(
          label: 'Restore example note',
          onPressed: () => setState(() => _deleted = false),
        )
      : BullNoteRow(
          label: 'Note',
          note: 'Invoice 2026-042 paid by bank transfer on Friday.',
          copyLabel: 'Copy note',
          deleteLabel: 'Delete invoice note',
          onDelete: () => setState(() => _deleted = true),
          copiedMessage: 'Copied to clipboard',
        );
}

Widget transactionActionStack(BuildContext context) => _frame(
  context,
  const BullActionStack(
    primary: BullStackAction(label: 'Details', onPressed: _noop),
    secondary: [
      BullStackAction(label: 'Share', onPressed: _noop),
      BullStackAction(label: 'Add note', onPressed: _noop),
    ],
  ),
);

Widget transactionNotices(BuildContext context) => _frame(
  context,
  const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      BullNotice(
        body: 'Waiting for confirmation.',
        tone: BullNoticeTone.warning,
        tinted: true,
      ),
      Gap(BullSpacing.xs),
      BullNotice(
        body: 'Verification failed.',
        tone: BullNoticeTone.error,
        tinted: true,
      ),
    ],
  ),
);

Widget transactionDetailsSkeleton(BuildContext context) => _frame(
  context,
  const BullDetailsSkeleton(loadingLabel: 'Loading transaction details'),
);

Widget transactionStatusSkeleton(BuildContext context) => _frame(
  context,
  const BullStatusSkeleton(
    loadingLabel: 'Loading transaction status',
    stepCount: 3,
  ),
);
