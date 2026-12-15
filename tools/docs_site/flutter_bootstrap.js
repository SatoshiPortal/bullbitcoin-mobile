{{flutter_js}}
{{flutter_build_config}}

(() => {
  const serviceWorkerVersion = {{flutter_service_worker_version}};
  _flutter.loader.load({
    serviceWorkerSettings: serviceWorkerVersion ? {serviceWorkerVersion} : undefined,
    // A missing glyph must not start a request to the engine's font CDN.
    // Resolving a font path here produces a non-network URL, not a font.
    config: {
      fontFallbackBaseUrl: 'data:application/octet-stream,/',
      hostElement: document.getElementById('bull-flutter-host') ?? undefined,
    },
  });
})();
