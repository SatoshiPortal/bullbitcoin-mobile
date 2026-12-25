import 'package:fees_pages/fees_pages.dart' show FeeSourceOption, FeeSourcePage;
import 'package:fees/fees.dart' show FeeSource;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import 'presentation/fee_source_cubit.dart';
import 'presentation/fee_source_settings_failure_l10n.dart';

class FeeSourceView extends StatelessWidget {
  const FeeSourceView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FeeSourceCubit, FeeSourceState>(
      builder: (context, state) {
        final cubit = context.read<FeeSourceCubit>();
        final busy = state is FeeSourceLoading;
        return FeeSourcePage(
          onBack: () => Navigator.of(context).maybePop(),
          busy: busy,
          options: [
            if (state.source case final selected?)
              for (final source in [FeeSource.mempool, FeeSource.electrum])
                (
                  option: switch (source) {
                    FeeSource.electrum => FeeSourceOption.electrum,
                    FeeSource.mempool => FeeSourceOption.mempool,
                  },
                  selected: selected == source,
                  onTap: busy ? null : () => cubit.select(source),
                ),
          ],
          failure: switch (state) {
            FeeSourceFailed(:final failure) => (
              message: failure.toTranslated(context),
              onRetry: cubit.retry,
            ),
            _ => null,
          },
        );
      },
    );
  }
}
