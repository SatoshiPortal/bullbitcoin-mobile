import 'package:exchange_pages/exchange_pages.dart'
    show ExchangeAccountInfoPage, ExchangeVerificationLevel;

import '../../exchange_l10n.dart';
import '../domain/entities/account_info.dart';
import '../presentation/account_info_cubit.dart';
import '../domain/exchange_settings_failure.dart';
import '../presentation/exchange_settings_failure_l10n.dart';

import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class AccountInfoView extends StatefulWidget {
  const AccountInfoView({super.key});

  @override
  State<AccountInfoView> createState() => _AccountInfoViewState();
}

class _AccountInfoViewState extends State<AccountInfoView> {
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
      loading: state.isLoading,
      error: signedOut
          ? loc.exchangeSettingsSignedOut
          : state.failure?.toTranslated(context) ??
                loc.exchangeAccountInfoLoadErrorMessage,
      onRetry: signedOut
          ? null
          : context.read<AccountInfoCubit>().loadAccountInfo,
      onBack: () => context.pop(),
      info: info == null
          ? null
          : (
              userNumber: info.userNumber.toString(),
              verification: exchangeVerification(info.verificationLevel),
              email: info.email,
              firstName: info.firstName,
              lastName: info.lastName,
            ),
      onCopy: info == null
          ? null
          : () {
              Clipboard.setData(
                ClipboardData(text: info.userNumber.toString()),
              );
              BullSnackBar.show(
                context,
                message: loc.exchangeAccountInfoUserNumberCopiedMessage,
              );
            },
    );
  }
}

ExchangeVerificationLevel exchangeVerification(VerificationLevel level) =>
    switch (level) {
      VerificationLevel.identityVerified =>
        ExchangeVerificationLevel.identityVerified,
      VerificationLevel.light => ExchangeVerificationLevel.light,
      VerificationLevel.limited => ExchangeVerificationLevel.limited,
      VerificationLevel.notVerified => ExchangeVerificationLevel.notVerified,
    };
