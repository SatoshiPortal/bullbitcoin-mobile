import 'package:bull_ui/app_theme.dart';
import 'package:bull_ui/bull_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The first-run screen as a pure page: the brand, the two ways in, the
/// advanced-options link, and the provisioning scene over the whole screen
/// while a wallet is being set up.
///
/// The owning feature resolves the bloc state (`loading`, `creating`,
/// `provisioning`), the copy and the callbacks, and passes its own setup scene
/// as [setupScene]. Nothing here reads the onboarding bloc, so the same widget
/// renders in the app and in the dev atlas.
class OnboardingSplashPage extends StatelessWidget {
  const OnboardingSplashPage({
    super.key,
    required this.loading,
    required this.brandName,
    required this.tagline,
    required this.logo,
    required this.background,
    required this.createLabel,
    required this.recoverLabel,
    required this.advancedOptionsLabel,
    required this.onCreate,
    required this.onRecover,
    required this.onAdvancedOptions,
    this.creating = false,
    this.provisioning = false,
    this.setupScene,
    this.description,
  }) : assert(
         !provisioning || setupScene != null,
         'A provisioning screen has the scene that reports its progress',
       );

  /// Whether the app is still resolving whether a wallet exists: the two ways
  /// in are replaced by a progress line.
  final bool loading;

  /// Whether a wallet is being created: the same progress line, without the
  /// buttons that could start a second attempt.
  final bool creating;

  /// Whether a wallet is being provisioned: the setup scene covers the
  /// screen, whose controls no longer answer.
  final bool provisioning;

  /// The setup scene shown while [provisioning].
  final Widget? setupScene;

  /// Wordmark.
  final String brandName;

  /// Second wordmark line.
  final String tagline;

  /// Optional sentence under the wordmark; Bitcoin Jungle shows none.
  final String? description;

  /// Brand glyph.
  final Widget logo;

  /// Background image behind the brand.
  final ImageProvider background;

  /// Label of the create-wallet action.
  final String createLabel;

  /// Label of the recover-wallet action.
  final String recoverLabel;

  /// Label of the advanced-options link.
  final String advancedOptionsLabel;

  final VoidCallback onCreate;
  final VoidCallback onRecover;
  final VoidCallback onAdvancedOptions;

  @override
  Widget build(BuildContext context) {
    final scene = setupScene;
    final busy = creating || loading;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: Stack(
          children: [
            ExcludeSemantics(
              excluding: provisioning,
              child: Stack(
                children: [
                  _Background(background),
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        const Spacer(flex: 2),
                        logo,
                        const Gap(36),
                        BullText(
                          brandName,
                          style: TextStyle(
                            fontFamily: context.bullType.display.fontFamily,
                            fontSize: 40, // Brand wordmark: a layout size, not a role (bull-ui-check allowlist).
                            fontWeight: FontWeight.w500,
                            color: context.appColors.onPrimaryFixed,
                            height: 1,
                          ),
                        ),
                        const Gap(8),
                        BullText(
                          tagline,
                          style: TextStyle(
                            fontFamily: context.bullType.display.fontFamily,
                            fontSize: 34, // Brand wordmark: a layout size, not a role (bull-ui-check allowlist).
                            fontWeight: FontWeight.w500,
                            color: context.appColors.onTertiary,
                            height: 1,
                          ),
                        ),
                        if (description case final description?) ...[
                          const Gap(10),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 48),
                            child: BullText(
                              description,
                              style: context.bullType.caption,
                              color: context.appColors.onPrimaryFixed,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                            ),
                          ),
                        ],
                        const Spacer(flex: 2),
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 16,
                            right: 16,
                            bottom: 40,
                          ),
                          child: Theme(
                            data: AppTheme.themeData(AppThemeType.light),
                            child: _Actions(
                              busy: busy,
                              createLabel: createLabel,
                              recoverLabel: recoverLabel,
                              advancedOptionsLabel: advancedOptionsLabel,
                              onCreate: onCreate,
                              onRecover: onRecover,
                              onAdvancedOptions: onAdvancedOptions,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (provisioning && scene != null) Positioned.fill(child: scene),
          ],
        ),
      ),
    );
  }
}

/// Two ways in, or one progress line while either is starting.
class _Actions extends StatelessWidget {
  const _Actions({
    required this.busy,
    required this.createLabel,
    required this.recoverLabel,
    required this.advancedOptionsLabel,
    required this.onCreate,
    required this.onRecover,
    required this.onAdvancedOptions,
  });

  final bool busy;
  final String createLabel;
  final String recoverLabel;
  final String advancedOptionsLabel;
  final VoidCallback onCreate;
  final VoidCallback onRecover;
  final VoidCallback onAdvancedOptions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (busy) ...[
            BullFadingLinearProgress(
              trigger: true,
              height: 3,
              backgroundColor: context.appColors.primaryFixed,
              foregroundColor: context.appColors.onPrimaryFixed,
            ),
          ] else ...[
            BullButton.big(
              label: createLabel,
              bgColor: context.appColors.onPrimaryFixed,
              textColor: context.appColors.primaryFixed,
              iconData: Icons.account_balance_wallet_outlined,
              onPressed: onCreate,
            ),
            const Gap(10),
            // On the teal splash: a white outline.
            BullButton.big(
              outlined: true,
              bgColor: context.appColors.transparent,
              textColor: context.appColors.onPrimaryFixed,
              borderColor: context.appColors.onPrimaryFixed,
              label: recoverLabel,
              iconData: Icons.history_edu,
              onPressed: onRecover,
            ),
            const Gap(8),
            Center(
              child: BullAdvancedOptionsLink(
                label: advancedOptionsLabel,
                color: context.appColors.onPrimaryFixed,
                bold: true,
                onPressed: onAdvancedOptions,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Background extends StatelessWidget {
  const _Background(this.background);

  final ImageProvider background;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Container(
          color: context.appColors.primaryFixed,
          height: double.infinity,
          width: double.infinity,
        ),
        Image(
          image: background,
          fit: BoxFit.cover,
          alignment: Alignment.bottomCenter,
          height: double.infinity,
          width: double.infinity,
        ),
      ],
    );
  }
}
