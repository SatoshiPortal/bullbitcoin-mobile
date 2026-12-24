import 'package:bull_ui/bull_ui.dart' show BullSnackBar;
import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeSecureFileUploadPage, ExchangeUploadStatus;
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../exchange_l10n.dart';
import '../presentation/exchange_settings_failure_l10n.dart';
import '../presentation/secure_file_upload_bloc.dart';
import '../presentation/secure_file_upload_machine.dart';

class SecureFileUploadView extends StatelessWidget {
  const SecureFileUploadView({super.key});

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<SecureUploadBloc>();
    final state = bloc.state;
    final busy = switch (state) {
      UploadStatusLoading() ||
      UploadDone() ||
      UploadPicking() ||
      UploadSending() => true,
      UploadStatusFailed() || UploadReady() || UploadBlocked() => false,
    };
    final failure = switch (state) {
      UploadStatusFailed(:final failure) => failure,
      UploadReady(:final problem) => problem,
      _ => null,
    };
    final status = switch (state) {
      UploadStatusLoading() || UploadDone() || UploadStatusFailed() => null,
      UploadReady(:final status) || UploadBlocked(:final status) => status,
      UploadPicking(:final account) ||
      UploadSending(:final account) => secureUploadStatusOf(account.status),
    };
    return BlocListener<SecureUploadBloc, SecureUploadState>(
      listenWhen: (previous, current) =>
          previous is! UploadDone && current is UploadDone,
      listener: (context, state) => BullSnackBar.show(
        context,
        message: context.loc.exchangeFileUploadSuccess,
      ),
      child: ExchangeSecureFileUploadPage(
        status: switch (status) {
          null => null,
          SecureUploadStatus.upload => ExchangeUploadStatus.upload,
          SecureUploadStatus.inReview => ExchangeUploadStatus.inReview,
          SecureUploadStatus.accepted => ExchangeUploadStatus.accepted,
          SecureUploadStatus.rejected => ExchangeUploadStatus.rejected,
          SecureUploadStatus.unknown => ExchangeUploadStatus.unknown,
        },
        busy: busy,
        failure: failure?.toTranslated(context),
        onBack: () => context.pop(),
        onRetry: state is UploadStatusFailed
            ? () => bloc.add(const UploadRetryPressed())
            : null,
        onUpload: state is UploadReady
            ? () => bloc.add(const UploadPressed())
            : null,
      ),
    );
  }
}
