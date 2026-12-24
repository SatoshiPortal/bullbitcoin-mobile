import 'package:bull_ui/bull_ui.dart';
import 'package:receive_pages/receive_pages.dart'
    show ReceiveAmountRequestRow, ReceiveAmountRequestSheet;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:receive/src/presentation/bloc/receive_bloc.dart';
import 'package:receive/src/presentation/receive_navigation.dart';
import 'package:receive/src/widgets/receive_amount_input.dart';

/// The optional amount of a Bitcoin or Liquid request, inside "More options"
/// (prototype `r-btc-more`): a row that opens "Request an amount".
class ReceiveRequestAmountField extends StatelessWidget {
  const ReceiveRequestAmountField({super.key});

  @override
  Widget build(BuildContext context) {
    final sats = context.select(
      (ReceiveBloc bloc) => bloc.state.confirmedAmountSat,
    );
    return ReceiveAmountRequestRow(
      sats: sats,
      onTap: () => ReceiveRequestAmountSheet.show(context),
    );
  }
}

/// Where the amount to request is typed (prototype `r-options`).
class ReceiveRequestAmountSheet extends StatefulWidget {
  const ReceiveRequestAmountSheet({super.key});

  static Future<void> show(BuildContext context) async {
    final bloc = context.read<ReceiveBloc>();
    await ReceiveAmountRequestSheet.show(
      context,
      child: BlocProvider.value(
        value: bloc,
        child: const ReceiveRequestAmountSheet(),
      ),
    );
    // The field confirms after a short pause; a sheet closed earlier
    // confirms what was typed itself, so nothing is lost.
    if (!bloc.isClosed &&
        bloc.state.liveAmount.canUpdate &&
        !canReuseConfirmedReceiveDetails(bloc.state)) {
      bloc.add(const ReceiveAmountConfirmed());
    }
  }

  @override
  State<ReceiveRequestAmountSheet> createState() =>
      _ReceiveRequestAmountSheetState();
}

class _ReceiveRequestAmountSheetState extends State<ReceiveRequestAmountSheet> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ReceiveAmountRequestSheet(
    amountInput: ReceiveAmountInput(
      focusNode: _focus,
      live: true,
      inCard: true,
      showCurrencyMenu: false,
    ),
    onDone: () => Navigator.of(context).pop(),
  );
}
