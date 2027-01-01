import '../../auth/regtest_login_answers.dart';
import '../../exchange_failure_l10n.dart';
import 'security_navigation.dart';

import 'package:exchange_pages/exchange_pages.dart' show ExchangeSecurityPage;

import 'dart:async';
import 'dart:io';

import 'package:bull_ui/bull_ui.dart'
    show BullFadingLinearProgress, BullSpacing, BullThemeX, BullTypographyX;
import 'package:exchange/exchange.dart';
import 'package:primitives/primitives.dart' show Ok, Result;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

typedef ReadRegtestLogin =
    Future<Result<ExchangeBasicAuthValues, ExchangeFailure>> Function();

class ExchangeSecurityView extends StatelessWidget {
  const ExchangeSecurityView({
    required this.securityUrl,
    this.readRegtestLogin,
    super.key,
  });

  /// Null when the exchange has no backend for the current environment.
  final Uri? securityUrl;

  /// Reads the login the regtest exchange's sites ask for; null on the other
  /// networks.
  final ReadRegtestLogin? readRegtestLogin;

  @override
  Widget build(BuildContext context) {
    final url = securityUrl;
    return ExchangeSecurityPage(
      onBack: context.pop,
      available: url != null,
      // Keyed: another environment must load its own page.
      webView: url == null
          ? null
          : _SecurityWebView(
              key: ValueKey(url),
              url: url.toString(),
              readRegtestLogin: readRegtestLogin,
            ),
    );
  }
}

class _SecurityWebView extends StatefulWidget {
  final String url;
  final ReadRegtestLogin? readRegtestLogin;

  const _SecurityWebView({
    required this.url,
    required this.readRegtestLogin,
    super.key,
  });

  @override
  State<_SecurityWebView> createState() => _SecurityWebViewState();
}

class _SecurityWebViewState extends State<_SecurityWebView> {
  late final WebViewController _controller = WebViewController();
  bool _loading = true;
  final _regtestLogin = RegtestLoginAnswers();
  bool _loginRefused = false;

  @override
  void initState() {
    super.initState();

    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (!_loginRefused) _regtestLogin.pageLoaded();
            _stopLoading();
          },
          onHttpAuthRequest: (request) => unawaited(_answer(request)),
          // iOS reports a failed load here only, without onPageFinished.
          onWebResourceError: (error) {
            if (error.isForMainFrame ?? true) _stopLoading();
          },
          onNavigationRequest: (NavigationRequest request) {
            // Allow navigation within the same domain
            if (allowsSecurityNavigation(widget.url, request.url)) {
              return NavigationDecision.navigate;
            }
            // Block external navigation
            return NavigationDecision.prevent;
          },
        ),
      )
      ..setUserAgent(
        'Mozilla/5.0 (iPhone; CPU iPhone OS 15_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/15.0 Mobile/15.0 Safari/604.1',
      )
      ..loadRequest(Uri.parse(widget.url));

    if (Platform.isAndroid) {
      AndroidWebViewController.enableDebugging(false);
      final platformController = _controller.platform;
      if (platformController is AndroidWebViewController) {
        platformController.setMediaPlaybackRequiresUserGesture(false);
      }
    } else if (Platform.isIOS) {
      final platformController = _controller.platform;
      if (platformController is WebKitWebViewController) {
        platformController.setAllowsBackForwardNavigationGestures(true);
      }
    }
  }

  Future<void> _answer(HttpAuthRequest request) async {
    final read = widget.readRegtestLogin;
    final answer = _regtestLogin.answer(request.host);
    if (read == null || answer == RegtestLoginAnswer.notOurs) {
      request.onCancel();
      return;
    }
    if (answer == RegtestLoginAnswer.give) {
      if (await read() case Ok(
        value: (username: final user?, password: final password?),
      )) {
        request.onProceed(WebViewCredential(user: user, password: password));
        return;
      }
    }
    request.onCancel();
    if (mounted) setState(() => _loginRefused = true);
  }

  void _stopLoading() {
    if (mounted && _loading) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => _loginRefused
      ? Center(
          child: Padding(
            padding: const EdgeInsets.all(BullSpacing.page),
            child: Text(
              const ExchangeServerLoginFailure().toTranslated(context),
              textAlign: TextAlign.center,
              style: context.bullType.body.copyWith(color: context.bull.error),
            ),
          ),
        )
      : Stack(
          children: [
            WebViewWidget(controller: _controller),
            BullFadingLinearProgress(trigger: _loading),
          ],
        );
}
