import 'package:flutter/widgets.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

class FakeWebViewPlatform extends WebViewPlatform {
  /// Last created navigation delegate, so tests can drive its callbacks
  /// (e.g. simulate a main-frame load failure or a finished page load).
  static FakePlatformNavigationDelegate? lastNavigationDelegate;

  /// Last created controller, so tests can inspect the JavaScript primed into
  /// the page and whether a reload was requested.
  static FakePlatformWebViewController? lastController;

  @override
  PlatformWebViewController createPlatformWebViewController(
    PlatformWebViewControllerCreationParams params,
  ) {
    final controller = FakePlatformWebViewController(params);
    lastController = controller;
    return controller;
  }

  @override
  PlatformWebViewWidget createPlatformWebViewWidget(
    PlatformWebViewWidgetCreationParams params,
  ) {
    return FakePlatformWebViewWidget(params);
  }

  @override
  PlatformNavigationDelegate createPlatformNavigationDelegate(
    PlatformNavigationDelegateCreationParams params,
  ) {
    final delegate = FakePlatformNavigationDelegate(params);
    lastNavigationDelegate = delegate;
    return delegate;
  }
}

class FakePlatformWebViewController extends PlatformWebViewController {
  FakePlatformWebViewController(super.params) : super.implementation();

  /// JavaScript strings run via [runJavaScript], in order.
  final List<String> ranJavaScript = [];

  /// Number of times [reload] was requested.
  int reloadCount = 0;
  Uri? loadedUri;

  @override
  Future<void> setJavaScriptMode(JavaScriptMode javaScriptMode) async {}

  @override
  Future<void> loadRequest(LoadRequestParams params) async {
    loadedUri = params.uri;
  }

  @override
  Future<void> setUserAgent(String? userAgent) async {}

  @override
  Future<void> runJavaScript(String javaScript) async {
    ranJavaScript.add(javaScript);
  }

  @override
  Future<void> reload() async {
    reloadCount++;
  }

  @override
  Future<bool> canGoBack() async => false;

  @override
  Future<void> setPlatformNavigationDelegate(
    PlatformNavigationDelegate handler,
  ) async {}
}

class FakePlatformWebViewWidget extends PlatformWebViewWidget {
  FakePlatformWebViewWidget(super.params) : super.implementation();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.shrink();
  }
}

class FakePlatformNavigationDelegate extends PlatformNavigationDelegate {
  FakePlatformNavigationDelegate(super.params) : super.implementation();

  WebResourceErrorCallback? webResourceErrorCallback;
  PageEventCallback? pageFinishedCallback;
  HttpAuthRequestCallback? httpAuthRequestCallback;

  @override
  Future<void> setOnPageFinished(PageEventCallback onPageFinished) async {
    pageFinishedCallback = onPageFinished;
  }

  @override
  Future<void> setOnNavigationRequest(
    NavigationRequestCallback onNavigationRequest,
  ) async {}

  @override
  Future<void> setOnPageStarted(PageEventCallback onPageStarted) async {}

  @override
  Future<void> setOnProgress(ProgressCallback onProgress) async {}

  @override
  Future<void> setOnWebResourceError(
    WebResourceErrorCallback onWebResourceError,
  ) async {
    webResourceErrorCallback = onWebResourceError;
  }

  @override
  Future<void> setOnUrlChange(UrlChangeCallback onUrlChange) async {}

  @override
  Future<void> setOnHttpAuthRequest(
    HttpAuthRequestCallback onHttpAuthRequest,
  ) async {
    httpAuthRequestCallback = onHttpAuthRequest;
  }

  @override
  Future<void> setOnHttpError(HttpResponseErrorCallback onHttpError) async {}
}
