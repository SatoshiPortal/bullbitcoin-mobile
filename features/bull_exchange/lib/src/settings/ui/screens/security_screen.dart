import 'security_navigation.dart';

import 'package:bull_ui/pages.dart';

import 'dart:io';

import '../../../exchange_l10n.dart';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

class ExchangeSecurityScreen extends StatelessWidget {
  const ExchangeSecurityScreen({required this.securityUrl, super.key});

  /// Null when the exchange has no backend for the current environment.
  final Uri? securityUrl;

  @override
  Widget build(BuildContext context) {
    final url = securityUrl;
    final loc = context.loc;
    return ExchangeSecurityView(
      title: loc.exchangeSettingsSecuritySettingsTitle,
      description: loc.exchangeSecurityManage2FAPasswordLabel,
      accessSettingsLabel: loc.exchangeSecurityAccessSettingsButton,
      onBack: context.pop,
      onAccessSettings: url == null
          ? null
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    _SecurityWebViewScreen(url: url.toString()),
              ),
            ),
    );
  }
}

class _SecurityWebViewScreen extends StatefulWidget {
  final String url;

  const _SecurityWebViewScreen({required this.url});

  @override
  State<_SecurityWebViewScreen> createState() => _SecurityWebViewScreenState();
}

class _SecurityWebViewScreenState extends State<_SecurityWebViewScreen> {
  late final WebViewController _controller = WebViewController();

  @override
  void initState() {
    super.initState();

    _controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.loc.exchangeSettingsSecuritySettingsTitle),
        leading: IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: SafeArea(child: WebViewWidget(controller: _controller)),
    );
  }
}
