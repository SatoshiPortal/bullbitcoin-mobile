import 'package:bull_ui/pages.dart';

import '../../../exchange_l10n.dart';
import '../../domain/entities/account_info.dart';
import '../../presentation/account_info_cubit.dart';
import '../../domain/exchange_settings_failure.dart';
import '../../presentation/exchange_settings_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class AccountInfoScreen extends StatefulWidget {
  const AccountInfoScreen({super.key});

  @override
  State<AccountInfoScreen> createState() => _AccountInfoScreenState();
}

class _AccountInfoScreenState extends State<AccountInfoScreen> {
  @override
  void initState() {
    super.initState();
    context.read<AccountInfoCubit>().loadAccountInfo();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AccountInfoCubit>().state;

    final info = state.accountInfo;
    final loc = context.loc;
    final signedOut = state.failure is ExchangeSettingsNotAuthenticatedFailure;
    return ExchangeAccountInfoPage(
      title: loc.exchangeAccountInfoTitle,
      loading: state.isLoading,
      error: signedOut
          ? loc.exchangeSettingsSignedOut
          : state.failure?.toTranslated(context) ??
                loc.exchangeAccountInfoLoadErrorMessage,
      retryLabel: loc.retry,
      copyLabel: loc.copyDialogButton,
      onRetry: signedOut
          ? null
          : context.read<AccountInfoCubit>().loadAccountInfo,
      onBack: () => context.pop(),
      fields: [
        if (info != null) ...[
          (
            label: loc.exchangeAccountInfoUserNumberLabel,
            value: info.userNumber.toString(),
            onCopy: () {
              Clipboard.setData(
                ClipboardData(text: info.userNumber.toString()),
              );
              BullSnackBar.show(
                context,
                message: loc.exchangeAccountInfoUserNumberCopiedMessage,
              );
            },
          ),
          (
            label: loc.exchangeAccountInfoVerificationLevelLabel,
            value: _verificationLevelLabel(context, info.verificationLevel),
            onCopy: null,
          ),
          (
            label: loc.exchangeAccountInfoEmailLabel,
            value: info.email,
            onCopy: null,
          ),
          (
            label: loc.exchangeAccountInfoFirstNameLabel,
            value: info.firstName,
            onCopy: null,
          ),
          (
            label: loc.exchangeAccountInfoLastNameLabel,
            value: info.lastName,
            onCopy: null,
          ),
        ],
      ],
    );
  }

  String _verificationLevelLabel(
    BuildContext context,
    VerificationLevel level,
  ) => switch (level) {
    VerificationLevel.identityVerified =>
      context.loc.exchangeAccountInfoVerificationIdentityVerified,
    VerificationLevel.light =>
      context.loc.exchangeAccountInfoVerificationLightVerification,
    VerificationLevel.limited =>
      context.loc.exchangeAccountInfoVerificationLimitedVerification,
    VerificationLevel.notVerified =>
      context.loc.exchangeAccountInfoVerificationNotVerified,
  };
}
