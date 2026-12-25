import 'package:bull_ui/bull_ui.dart' show Widget;
import 'package:bull_ui/testing.dart' show wrapWithTheme;
import 'package:transactions_pages/transactions_pages.dart'
    show TransactionsLocalizations;

Widget wrapTransactionTheme(Widget child) => wrapWithTheme(
  child,
  localizationsDelegates: const [TransactionsLocalizations.delegate],
);
