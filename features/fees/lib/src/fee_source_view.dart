import 'package:bull_ui/pages.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:fees/fees.dart' show FeeSource;
import 'package:flutter_bloc/flutter_bloc.dart';

import 'fees_l10n.dart';
import 'presentation/fee_source_cubit.dart';
import 'presentation/fee_source_settings_failure_l10n.dart';

class FeeSourceView extends StatelessWidget {
  const FeeSourceView({super.key});

  @override
  Widget build(BuildContext context) {
    final copy = feesCopy(Localizations.localeOf(context).toLanguageTag());
    return BlocBuilder<FeeSourceCubit, FeeSourceState>(
      builder: (context, state) {
        final cubit = context.read<FeeSourceCubit>();
        final busy = state is FeeSourceLoading;
        return FeeSourcePage(
          title: copy.settingsTitle,
          onBack: () => Navigator.of(context).maybePop(),
          busy: busy,
          defaultLabel: copy.mempoolDefault,
          defaultOption: switch (state.defaultSource) {
            FeeSource.electrum => copy.electrumLabel,
            FeeSource.mempool => copy.mempoolLabel,
            null => null,
          },
          caption: copy.feeSourceCaption,
          options: [
            if (state.source case final selected?)
              for (final source in [FeeSource.mempool, FeeSource.electrum])
                (
                  label: switch (source) {
                    FeeSource.electrum => copy.electrumLabel,
                    FeeSource.mempool => copy.mempoolLabel,
                  },
                  description: switch (source) {
                    FeeSource.electrum => copy.electrumDescription,
                    FeeSource.mempool => copy.mempoolDescription,
                  },
                  icon: switch (source) {
                    FeeSource.electrum => BullIcons.accountTree,
                    FeeSource.mempool => BullIcons.showChart,
                  },
                  selected: selected == source,
                  onTap: busy ? null : () => cubit.select(source),
                ),
          ],
          error: switch (state) {
            FeeSourceFailed(:final failure) => BullErrorState(
              message: failure.toTranslated(context),
              retryLabel: copy.retry,
              onRetry: cubit.retry,
            ),
            _ => null,
          },
        );
      },
    );
  }
}
