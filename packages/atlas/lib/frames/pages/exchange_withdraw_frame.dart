import 'package:atlas/atlas_entry.dart';
import 'package:atlas/frames/pages/atlas_navigable_frame.dart';
import 'package:atlas/frames/pages/exchange_order_frame.dart';
import 'package:material_ui/material_ui.dart';

final class ExchangeWithdrawFrame extends StatelessWidget {
  final AtlasEntry entry;

  const ExchangeWithdrawFrame({required this.entry, super.key});

  @override
  Widget build(BuildContext context) => AtlasNavigableFrame(
    entry: entry,
    builder: (context) =>
        exchangeOrderFixture(context, entry, AtlasExchangeOrder.withdraw),
  );
}
