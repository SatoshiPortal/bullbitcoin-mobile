import 'book_source.dart';

/// Inline script injected into `<head>` to apply the saved theme before first
/// paint (defaults to `dark`).
const String earlyThemeInitScript = '''
<script>
(function(){try{var t=localStorage.getItem('bull-theme');var theme=(t==='light'||t==='dark')?t:'dark';var r=document.documentElement;r.setAttribute('data-theme',theme);if(r.classList.contains('light')||r.classList.contains('coal')||r.classList.contains('navy')||r.classList.contains('ayu')||r.classList.contains('rust')){r.classList.remove('light','rust','coal','navy','ayu');r.classList.add(theme==='dark'?'coal':'light');}}catch(_){}})();
</script>
''';

/// Custom mdBook CSS aligned with MAQUETTE sections 1 and 3.
const String mdbookCustomCss = r'''
/* BULL Developer Docs — mdBook theme override (MAQUETTE Tokens A + C) */
html {
  font-size: 100% !important;
  scroll-padding-top: calc(var(--topbar-h) + 16px) !important;
}

html, body {
  background: var(--paper) !important;
  color: var(--ink) !important;
  font-family: var(--font-body) !important;
}

.sidebar {
  top: var(--topbar-h) !important;
  height: calc(100vh - var(--topbar-h)) !important;
  background: var(--paper-2) !important;
  color: var(--ink) !important;
  border-right: 1px solid var(--rule);
}

.sidebar .sidebar-scrollbox a {
  color: var(--ink-2) !important;
}

.sidebar .sidebar-scrollbox a.active,
.sidebar .sidebar-scrollbox a:hover {
  color: var(--red-tx) !important;
}

/* Hide redundant mdBook top menu bar; keep only mobile sidebar toggle */
#mdbook-menu-bar {
  position: static !important;
  background: transparent !important;
  border: none !important;
  box-shadow: none !important;
  min-height: 0 !important;
  padding: 8px var(--gutter) 0 !important;
}

#mdbook-menu-bar .menu-title,
#mdbook-menu-bar .right-buttons,
#mdbook-theme-toggle,
#mdbook-search-toggle {
  display: none !important;
}

#mdbook-menu-bar .left-buttons {
  margin: 0 !important;
}

#mdbook-sidebar-toggle {
  color: var(--ink) !important;
  background: var(--paper-2) !important;
  border: 1px solid var(--rule) !important;
  border-radius: 4px !important;
  display: inline-grid !important;
  place-items: center;
  width: 44px;
  min-height: 44px;
  box-sizing: border-box;
}

#mdbook-sidebar-toggle:hover {
  color: var(--ink) !important;
  background: var(--surface-container) !important;
  border-color: var(--rule-2) !important;
}

#mdbook-sidebar-toggle:focus-visible {
  outline: 2px solid var(--ink) !important;
  outline-offset: 2px !important;
}

.page-wrapper {
  background: var(--paper) !important;
  transform: none !important;
}

#body-container, .page {
  transform: none !important;
}

.content {
  padding-top: 8px !important;
}

.content main {
  max-width: 68ch;
  font-size: 1rem;
  line-height: 1.55;
  font-weight: 400;
}

.content main p {
  margin-block: 1em;
}

.content h1 {
  font-family: var(--font-display) !important;
  font-size: 2.5rem;
  line-height: 1.08;
  font-weight: 400 !important;
  letter-spacing: 0;
  color: var(--ink) !important;
}

@media (max-width: 640px) {
  .content h1 {
    font-size: 2rem;
  }
}

.content h2 {
  font-family: var(--font-display) !important;
  font-size: 1.875rem;
  line-height: 1.05;
  font-weight: 400 !important;
  letter-spacing: 0;
  color: var(--ink) !important;
  border-bottom: 1px solid var(--rule);
  padding-bottom: 0.2rem;
}

.content h3 {
  font-family: var(--font-body) !important;
  font-size: 1.375rem;
  line-height: 1.27;
  font-weight: 700 !important;
  color: var(--ink) !important;
}

.content a {
  color: var(--red-tx) !important;
  text-decoration: underline;
  text-underline-offset: 2px;
}

.content a:focus-visible {
  outline: 2px solid var(--ink);
  outline-offset: 2px;
}

.content code {
  font-family: var(--font-mono) !important;
  font-size: 0.9em;
  background: var(--paper-2) !important;
  color: var(--ink) !important;
}

.content pre {
  font-family: var(--font-mono) !important;
  font-size: 0.875rem;
  line-height: 1.5;
  background: var(--paper-2) !important;
  color: var(--ink) !important;
  overflow-x: auto;
}

.content pre code {
  font-size: inherit;
}

.content table {
  border-collapse: collapse;
  background: var(--card) !important;
  border: 1px solid var(--rule) !important;
}

.content table th {
  background: var(--paper-2) !important;
  color: var(--ink) !important;
}

.content table td, .content table th {
  border: 1px solid var(--rule) !important;
}

.nav-chapters {
  color: var(--ink-2) !important;
}

.nav-chapters:hover {
  color: var(--ink) !important;
  background: var(--paper-2) !important;
}
''';

/// Generates the minimal English home page (`index.html`).
String buildHomeHtml({
  required String basePath,
  required String shortSha,
  required String commitDate,
  required int docPageCount,
  required Map<String, String> chapterPaths,
  bool includeFlutter = false,
}) {
  final shortcuts = [
    for (final (source, label) in const [
      ('.devcontainer/README.md', 'Development setup'),
      ('CONTRIBUTING.md', 'Contributing'),
      ('ARCHITECTURE.md', 'Architecture'),
    ])
      if (chapterPaths[source] case final output?)
        '<li><a href="${basePath}docs/${encodePath(output)}">$label</a></li>',
  ];
  String card(String path, String title, String description) =>
      '''<a class="card" href="$basePath$path">
        <div class="card-head">
          <h2 class="card-title">$title</h2>
          <span class="card-arrow" aria-hidden="true">→</span>
        </div>
        <p class="card-desc">$description</p>
      </a>''';
  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="bull-base-path" content="$basePath">
  <title>BULL — Developer Documentation</title>
  $earlyThemeInitScript
  <link rel="stylesheet" href="${basePath}assets/bull.css">
  <style>
    * { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--paper);
      color: var(--ink);
      font-family: var(--font-body);
      font-size: 1rem;
      line-height: 1.55;
      -webkit-font-smoothing: antialiased;
    }
    .page {
      max-width: 64rem;
      margin: 0 auto;
      padding: 2rem var(--gutter) 4rem;
    }
    .masthead {
      border-top: 3px solid var(--ink);
      border-bottom: 1px solid var(--rule);
      padding: 1.25rem 0 1.5rem;
      margin-bottom: 2rem;
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      align-items: flex-end;
      gap: 1rem;
    }
    .eyebrow {
      font-size: 0.75rem;
      line-height: 1.333;
      font-weight: 700;
      letter-spacing: 1px;
      text-transform: uppercase;
      color: var(--muted);
      margin: 0 0 0.35rem;
    }
    .eyebrow-signal { color: var(--red-tx); }
    h1 {
      font-family: var(--font-display);
      font-size: clamp(2.5rem, 5vw, 4rem);
      font-weight: 400;
      letter-spacing: 0.2px;
      line-height: 0.95;
      margin: 0;
      color: var(--ink);
    }
    .masthead-note {
      margin: 0;
      max-width: 28rem;
      font-size: 1rem;
      line-height: 1.5;
      color: var(--ink-2);
    }
    .cards {
      display: grid;
      grid-template-columns: repeat(auto-fit, minmax(min(100%, 18rem), 1fr));
      gap: 1.25rem;
    }
    .card {
      display: flex;
      flex-direction: column;
      gap: 0.5rem;
      padding: 1.25rem;
      background: var(--card);
      border: 1px solid var(--rule);
      border-radius: 4px;
      text-decoration: none;
      color: inherit;
    }
    .card:hover {
      background: var(--paper-2);
      border-color: var(--rule-2);
    }
    .card:focus-visible {
      outline: 2px solid var(--ink);
      outline-offset: 2px;
    }
    .card-head {
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      gap: 0.75rem;
    }
    .card-title {
      font-family: var(--font-display);
      font-size: 1.875rem;
      line-height: 1.05;
      font-weight: 400;
      letter-spacing: 0;
      margin: 0;
      color: var(--ink);
    }
    .card-arrow {
      font-family: var(--font-mono);
      font-size: 0.875rem;
      font-weight: 700;
      color: var(--red-tx);
    }
    .card-desc {
      margin: 0;
      font-size: 0.95rem;
      color: var(--ink-2);
    }
    .colophon {
      margin-top: 2.5rem;
      padding-top: 1rem;
      border-top: 1px solid var(--rule);
      display: flex;
      flex-wrap: wrap;
      justify-content: space-between;
      gap: 0.5rem 1.5rem;
      font-size: 0.875rem;
      color: var(--muted);
    }
    .rev-tag {
      font-family: var(--font-mono);
      font-size: 0.75rem;
      line-height: 1.333;
      color: var(--ink-2);
      background: var(--card);
      border: 1px solid var(--rule);
      padding: 0.2rem 0.5rem;
      border-radius: 3px;
    }
  </style>
</head>
<body>
  <main class="page" data-pagefind-body data-pagefind-filter="section:Home">
    <header class="masthead">
      <div>
        <p class="eyebrow"><span class="eyebrow-signal">BULL</span> · Developer Documentation</p>
        <h1>BULL</h1>
      </div>
      <p class="masthead-note">Find guides, inspect the data model, and explore the interface of Bull Bitcoin Mobile.</p>
    </header>

    <div class="cards">
      ${card('docs/', 'Docs', 'Browse $docPageCount guides, architecture notes, and package references.')}
      ${card('docs/database-schemas/', 'Database schemas', 'Inspect database tables, owners, migrations, and relationships.')}
      ${includeFlutter ? card('atlas/', 'Atlas', 'Explore full app screens and the flows that connect them.') : ''}
      ${includeFlutter ? card('catalogue/', 'Catalogue', 'Browse UI components with interactive states and settings.') : ''}
      ${card('search/', 'Search', includeFlutter ? 'Search guides, schemas, screens, and component examples.' : 'Search guides, schemas, and package references.')}
    </div>

    ${shortcuts.isEmpty ? '' : '''
    <section class="home-shortcuts" aria-labelledby="home-shortcuts-title">
      <h2 id="home-shortcuts-title">Start here</h2>
      <ul>
        ${shortcuts.join('\n        ')}
      </ul>
    </section>'''}

    <footer class="colophon">
      <span>Git revision</span>
      <span class="rev-tag">$shortSha · $commitDate</span>
    </footer>
  </main>
  <script src="${basePath}assets/nav.js"></script>
</body>
</html>
''';
}

/// Generates the English Pagefind search page (`search/index.html`).
String buildSearchHtml({required String basePath}) {
  return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta name="bull-base-path" content="$basePath">
  <title>Search — BULL</title>
  $earlyThemeInitScript
  <link rel="stylesheet" href="${basePath}assets/bull.css">
  <link rel="stylesheet" href="${basePath}pagefind/pagefind-ui.css">
  <style>
    * { box-sizing: border-box; }
    body {
      margin: 0;
      background: var(--paper);
      color: var(--ink);
      font-family: var(--font-body);
      font-size: 1rem;
      line-height: 1.55;
    }
    .sr-page {
      max-width: 60rem;
      margin: 0 auto;
      padding: 2rem var(--gutter) 4rem;
    }
    h1 {
      font-family: var(--font-display);
      font-size: 2.5rem;
      line-height: 1;
      font-weight: 400;
      letter-spacing: 0;
      margin: 0 0 0.5rem;
    }
    .sr-note {
      color: var(--ink-2);
      margin: 0 0 1.5rem;
      font-size: 1rem;
      line-height: 1.5;
    }
    :root {
      --pagefind-ui-scale: 0.95;
      --pagefind-ui-primary: var(--red-tx);
      --pagefind-ui-text: var(--ink);
      --pagefind-ui-background: var(--card);
      --pagefind-ui-border: var(--rule);
      --pagefind-ui-tag: var(--paper-2);
      --pagefind-ui-border-width: 1px;
      --pagefind-ui-border-radius: 4px;
      --pagefind-ui-font: var(--font-body);
    }
    .pagefind-ui__search-input {
      background: var(--card) !important;
      color: var(--ink) !important;
      border-color: var(--rule-2) !important;
    }
    .pagefind-ui__search-input::placeholder {
      color: var(--muted) !important;
      opacity: 1 !important;
    }
    .pagefind-ui__search-clear {
      background: var(--paper-2) !important;
      color: var(--ink) !important;
    }
    .pagefind-ui__result-link {
      color: var(--red-tx) !important;
    }
    .pagefind-ui__result-excerpt,
    .pagefind-ui__message,
    .pagefind-ui__filter-name,
    .pagefind-ui__filter-label {
      color: var(--ink-2) !important;
    }
    .pagefind-ui__result-excerpt mark {
      background: var(--amber-wash) !important;
      color: var(--ink) !important;
      padding: 0 2px;
      border-radius: 2px;
    }
  </style>
</head>
<body data-pagefind-ignore="all">
  <main class="sr-page">
    <h1>Search</h1>
    <p class="sr-note">Full-text search across the BULL developer documentation.</p>
    <div id="search"></div>
  </main>
  <script src="${basePath}assets/nav.js"></script>
  <script src="${basePath}pagefind/pagefind-ui.js"></script>
  <script>
    window.addEventListener('DOMContentLoaded', function () {
      var ui = new PagefindUI({
        element: '#search',
        bundlePath: '${basePath}pagefind/',
        showSubResults: true,
        showImages: false,
        resetStyles: false
      });
      var params = new URLSearchParams(window.location.search);
      var q = params.get('q');
      if (q) ui.triggerSearch(q);
    });
  </script>
</body>
</html>
''';
}
