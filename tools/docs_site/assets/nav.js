(function () {
  var STORAGE_KEY = 'bull-theme';
  var root = document.documentElement;

  function getBasePath() {
    var meta = document.querySelector('meta[name="bull-base-path"]');
    var raw = meta ? meta.getAttribute('content') : '/';
    if (!raw || raw.charAt(0) !== '/') raw = '/' + (raw || '');
    if (raw.charAt(raw.length - 1) !== '/') raw += '/';
    return raw;
  }

  function getPreferredTheme() {
    try {
      var saved = localStorage.getItem(STORAGE_KEY);
      if (saved === 'light' || saved === 'dark') return saved;
    } catch (_) {}
    return 'dark';
  }

  function applyTheme(theme) {
    root.setAttribute('data-theme', theme);
    try {
      localStorage.setItem(STORAGE_KEY, theme);
    } catch (_) {}
    if (
      root.classList.contains('light') ||
      root.classList.contains('navy') ||
      root.classList.contains('coal') ||
      root.classList.contains('ayu') ||
      root.classList.contains('rust')
    ) {
      root.classList.remove('light', 'rust', 'coal', 'navy', 'ayu');
      root.classList.add(theme === 'dark' ? 'coal' : 'light');
    }
    var btn = document.getElementById('bull-theme-toggle');
    if (btn) {
      btn.textContent = theme === 'dark' ? 'Light' : 'Dark';
      btn.setAttribute(
        'aria-label',
        theme === 'dark' ? 'Switch to light mode' : 'Switch to dark mode'
      );
    }
  }

  applyTheme(getPreferredTheme());

  function detectSection(basePath) {
    var path = window.location.pathname || '/';
    var rel = path.indexOf(basePath) === 0 ? path.slice(basePath.length) : path.replace(/^\/+/, '');
    if (rel.indexOf('docs/database-schemas/') === 0 || rel === 'docs/database-schemas') return 'schemas';
    if (rel.indexOf('docs/') === 0 || rel === 'docs') return 'docs';
    if (rel.indexOf('search/') === 0 || rel === 'search') return 'search';
    return 'home';
  }

  function mountTopbar() {
    if (document.getElementById('bull-topbar')) return;
    var basePath = getBasePath();
    var section = detectSection(basePath);

    var bar = document.createElement('header');
    bar.id = 'bull-topbar';
    bar.setAttribute('role', 'banner');
    bar.setAttribute('data-pagefind-ignore', 'all');

    var docsActive = section === 'docs';
    var searchActive = section === 'search';
    var surfaces = document.querySelector('meta[name="bull-flutter-surfaces"]');

    bar.innerHTML =
      '<div class="bt-left">' +
        '<a class="bt-brand" href="' + basePath + '">' +
          '<span class="bt-brand-dot" aria-hidden="true"></span>BULL' +
        '</a>' +
      '</div>' +
      '<button type="button" class="bt-menu-btn" aria-expanded="false" aria-controls="bull-main-nav">Menu</button>' +
      '<nav id="bull-main-nav" class="bt-nav" aria-label="Main navigation">' +
        '<a href="' + basePath + 'docs/"' +
          (docsActive ? ' class="bt-active" aria-current="page"' : '') +
        '>Docs</a>' +
        '<a href="' + basePath + 'docs/database-schemas/"' +
          (section === 'schemas' ? ' class="bt-active" aria-current="page"' : '') +
        '>Schemas</a>' +
        '<a href="' + basePath + 'search/"' +
          (searchActive ? ' class="bt-active" aria-current="page"' : '') +
        '>Search</a>' +
        (surfaces
          ? '<a href="' + basePath + 'atlas/">Atlas</a>' +
            '<a href="' + basePath + 'catalogue/">Catalogue</a>'
          : '') +
        '<button type="button" id="bull-theme-toggle" class="bt-theme-btn"></button>' +
      '</nav>';

    document.body.insertBefore(bar, document.body.firstChild);
    document.body.classList.add('bull-has-topbar');
    var menu = bar.querySelector('.bt-menu-btn');
    function setMenu(isOpen) {
      menu.setAttribute('aria-expanded', isOpen ? 'true' : 'false');
    }
    menu.addEventListener('click', function () {
      setMenu(menu.getAttribute('aria-expanded') !== 'true');
    });
    document.addEventListener('keydown', function (event) {
      if (event.key === 'Escape' && menu.getAttribute('aria-expanded') === 'true') {
        setMenu(false);
        menu.focus();
      }
    });
    document.addEventListener('click', function (event) {
      if (!bar.contains(event.target)) setMenu(false);
    });
    var sidebar = document.getElementById('mdbook-sidebar-toggle');
    if (sidebar && sidebar.tagName === 'LABEL') {
      sidebar.setAttribute('role', 'button');
      sidebar.tabIndex = 0;
      sidebar.addEventListener('keydown', function (event) {
        if (event.key === 'Enter' || event.key === ' ') {
          event.preventDefault();
          sidebar.click();
        }
      });
    }
    if (typeof ResizeObserver !== 'undefined') {
      new ResizeObserver(function () {
        root.style.setProperty('--topbar-h', bar.offsetHeight + 'px');
      }).observe(bar);
    }

    var toggle = document.getElementById('bull-theme-toggle');
    if (toggle) {
      toggle.addEventListener('click', function () {
        var cur = root.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
        applyTheme(cur === 'dark' ? 'light' : 'dark');
      });
    }
    applyTheme(getPreferredTheme());
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', mountTopbar);
  } else {
    mountTopbar();
  }
})();
