import 'package:bull_ui/bull_ui.dart' show BullAlertCard, BullSizes;
import 'package:overview_pages/overview_pages.dart'
    show WalletDetailConsolidationNotice;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:send/src/consolidation/domain/consolidation.dart';
import 'package:send/src/consolidation/presentation/consolidation_banner_cubit.dart';
import 'package:send/src/consolidation/consolidation_router.dart';
import 'package:send/src/send_localizations.dart';

class ConsolidationBanner extends StatelessWidget {
  const ConsolidationBanner({
    super.key,
    required this.consolidation,
    required this.walletId,
    required this.isRefreshing,
    this.walletName,
  }) : detailSubtitle = null;

  const ConsolidationBanner.walletDetail({
    super.key,
    required this.consolidation,
    required this.walletId,
    required this.isRefreshing,
    required this.walletName,
    required this.detailSubtitle,
  });

  final Consolidation consolidation;
  final String walletId;
  final bool isRefreshing;
  final String? walletName;
  final String? detailSubtitle;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      key: ValueKey(walletId),
      create: (_) => ConsolidationBannerCubit(
        consolidation: consolidation,
        walletId: walletId,
      )..reload(),
      child: _ConsolidationBannerView(
        walletId: walletId,
        walletName: walletName,
        isRefreshing: isRefreshing,
        detailSubtitle: detailSubtitle,
      ),
    );
  }
}

class _ConsolidationBannerView extends StatefulWidget {
  const _ConsolidationBannerView({
    required this.walletId,
    required this.walletName,
    required this.isRefreshing,
    required this.detailSubtitle,
  });

  final String walletId;
  final String? walletName;
  final bool isRefreshing;
  final String? detailSubtitle;

  @override
  State<_ConsolidationBannerView> createState() =>
      _ConsolidationBannerViewState();
}

class _ConsolidationBannerViewState extends State<_ConsolidationBannerView> {
  @override
  void didUpdateWidget(_ConsolidationBannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isRefreshing && !widget.isRefreshing) {
      context.read<ConsolidationBannerCubit>().reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ConsolidationBannerCubit, bool>(
      builder: (context, required) {
        if (!required) return const SizedBox.shrink();
        final title = switch (widget.walletName) {
          final name? => context.loc.consolidationRequiredTitleNamed(name),
          null => context.loc.consolidationRequiredTitle,
        };
        void open() => context.pushNamed(
          ConsolidationRoute.consolidation.name,
          pathParameters: {'walletId': widget.walletId},
        );
        if (widget.detailSubtitle case final subtitle?) {
          return WalletDetailConsolidationNotice(
            title: title,
            subtitle: subtitle,
            onTap: open,
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, BullSizes.homeCardGap, 16, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: BullSizes.homeCard),
            child: BullAlertCard(title: title, onTap: open),
          ),
        );
      },
    );
  }
}
