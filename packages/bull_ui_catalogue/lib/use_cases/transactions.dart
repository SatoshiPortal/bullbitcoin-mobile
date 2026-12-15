import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:widgetbook_annotation/widgetbook_annotation.dart' as widgetbook;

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

@widgetbook.UseCase(
  name: 'Signed with status',
  type: BullAmountHero,
  path: 'Transactions',
)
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
        status: 'Credited to destination',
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

@widgetbook.UseCase(
  name: 'Themed status tones',
  type: BullTextLink,
  path: 'Transactions',
)
Widget transactionLinks(BuildContext context) => _frame(
  context,
  const Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      BullTextLink(text: 'Transaction ID', onTap: _noop),
      BullTextLink(
        text: 'Unverified',
        tone: BullStatusTone.neutral,
        onTap: _noop,
      ),
      BullTextLink(
        text: 'Verifying',
        tone: BullStatusTone.warning,
        onTap: _noop,
      ),
      BullTextLink(
        text: 'Verified',
        tone: BullStatusTone.success,
        onTap: _noop,
      ),
      BullTextLink(
        text: 'Verification failed',
        tone: BullStatusTone.error,
        onTap: _noop,
      ),
    ],
  ),
);

@widgetbook.UseCase(
  name: 'Copy on tap',
  type: BullCopyValue,
  path: 'Transactions',
)
Widget transactionCopyValue(BuildContext context) => _frame(
  context,
  BullCopyValue(
    value: _txid,
    text: bullShortIdentifier(_txid),
    semanticsLabel: 'Copy transfer ID',
    copiedMessage: 'Copied to clipboard',
  ),
);

@widgetbook.UseCase(
  name: 'Full transaction identifier',
  type: BullIdentifierSheet,
  path: 'Transactions',
)
Widget transactionIdentifier(BuildContext context) => _sheet(
  context,
  'Show transaction ID',
  (_) => const BullIdentifierSheet(
    title: 'Transaction ID',
    value: _txid,
    copyLabel: 'Copy',
    copiedMessage: 'Copied to clipboard',
    explorerLabel: 'View in explorer',
    onExplorer: _noop,
    shareLabel: 'Share',
    onShare: _noop,
    splitTransactionId: true,
  ),
);

@widgetbook.UseCase(
  name: 'Invoice fees',
  type: BullFeeSheet,
  path: 'Transactions',
)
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

@widgetbook.UseCase(
  name: 'Copy or delete a note',
  type: BullNoteRow,
  path: 'Transactions',
)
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

@widgetbook.UseCase(
  name: 'New empty note',
  type: BullNoteSheet,
  path: 'Transactions',
)
Widget transactionAddNote(BuildContext context) => _sheet(
  context,
  'Add note',
  (context) => BullNoteSheet(
    title: 'Note',
    inputLabel: 'Note',
    hintText: 'Add a note',
    saveLabel: 'Save',
    onSave: (_) => Navigator.pop(context),
  ),
);

@widgetbook.UseCase(
  name: 'Primary and alternatives',
  type: BullActionStack,
  path: 'Transactions',
)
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

@widgetbook.UseCase(
  name: 'Tinted warning and error',
  type: BullNotice,
  path: 'Transactions',
)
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

@widgetbook.UseCase(
  name: 'Waiting for details',
  type: BullDetailsSkeleton,
  path: 'Transactions',
)
Widget transactionDetailsSkeleton(BuildContext context) => _frame(
  context,
  const BullDetailsSkeleton(loadingLabel: 'Loading transaction details'),
);

@widgetbook.UseCase(
  name: 'Waiting for status',
  type: BullStatusSkeleton,
  path: 'Transactions',
)
Widget transactionStatusSkeleton(BuildContext context) => _frame(
  context,
  const BullStatusSkeleton(
    loadingLabel: 'Loading transaction status',
    stepCount: 3,
  ),
);
