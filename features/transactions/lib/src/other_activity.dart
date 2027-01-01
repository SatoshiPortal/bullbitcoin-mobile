import 'package:flutter/widgets.dart';

/// Which way the funds went, for the Activity filters. [own] moved between the user's wallets.
enum OtherActivityFlow { incoming, outgoing, own }

/// A row of Activity that another feature owns.
final class OtherActivity {
  final Object id;

  /// When it settled; null while it is pending.
  final DateTime? at;
  final OtherActivityFlow flow;

  /// The bitcoin transaction behind it. When a wallet here has it too, the two are one transfer between the user's wallets and only this row shows.
  final String? transactionId;

  /// [labels] are those of the bitcoin transaction this row stands for.
  final Widget Function(
    BuildContext context, {
    required OtherActivityFlow flow,
    required List<Widget> labels,
    required bool showDivider,
  })
  row;

  const OtherActivity({
    required this.id,
    required this.at,
    required this.flow,
    required this.transactionId,
    required this.row,
  });
}

/// Rebuilds [builder] with the rows another feature adds to Activity.
typedef OtherActivityScope = Widget Function(
  Widget Function(BuildContext context, List<OtherActivity> activity) builder,
);
