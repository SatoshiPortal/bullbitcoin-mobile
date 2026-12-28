import 'security_navigation.dart';

import 'package:exchange_pages/exchange_pages.dart' show ExchangeSecurityPage;

import 'dart:io';

import 'package:bull_ui/bull_ui.dart' show BullFadingLinearProgress;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

class ExchangeSecurityView extends StatelessWidget {
  const ExchangeSecurityView({required this.securityUrl, super.key});

  /// Null when the exchange has no backend for the current environment.
  final Uri? securityUrl;

  @override
  Widget build(BuildContext context) {
    final url = securityUrl;
    return ExchangeSecurityPage(
      onBack: context.pop,
      available: url != null,
      // Keyed: another environment must load its own page.
      webView: url == null
          ? null
          : _SecurityWebView(key: ValueKey(url), url: url.toString()),
    );
  }
}

class _SecurityWebView extends StatefulWidget {
  final String url;

  const _SecurityWebView({required this.url, super.key});

  @override
  State<_SecurityWebView> createState() => _SecurityWebViewState();
}

class _SecurityWebViewState extends State<_SecurityWebView> {
  late final WebViewController _controller = WebViewController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();

    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _stopLoading(),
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

  void _stopLoading() {
    if (mounted && _loading) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      WebViewWidget(controller: _controller),
      BullFadingLinearProgress(trigger: _loading),
    ],
  );
}
