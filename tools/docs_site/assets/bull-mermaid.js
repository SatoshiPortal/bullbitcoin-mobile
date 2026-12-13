(function () {
  function isDark() {
    return document.documentElement.getAttribute('data-theme') !== 'light';
  }

  function getMermaidConfig(dark) {
    return {
      startOnLoad: false,
      securityLevel: 'strict',
      theme: 'base',
      fontFamily: '"Golos Text", system-ui, -apple-system, sans-serif',
      flowchart: { useMaxWidth: false, htmlLabels: true },
      themeVariables: dark
        ? {
            darkMode: true,
            fontSize: '15px',
            background: '#14161B',
            primaryColor: '#181A20',
            primaryTextColor: '#F5F4F0',
            primaryBorderColor: '#3E4048',
            secondaryColor: '#14161B',
            secondaryTextColor: '#D2D0CA',
            secondaryBorderColor: '#26282F',
            tertiaryColor: '#181A20',
            lineColor: '#D2D0CA',
            textColor: '#F5F4F0',
            mainBkg: '#181A20',
            nodeBorder: '#3E4048',
            clusterBkg: '#000000',
            clusterBorder: '#26282F',
            edgeLabelBackground: '#14161B',
            fontFamily: '"Golos Text", system-ui, -apple-system, sans-serif'
          }
        : {
            darkMode: false,
            fontSize: '15px',
            background: '#FFFFFF',
            primaryColor: '#EBE9E3',
            primaryTextColor: '#15171C',
            primaryBorderColor: '#BDB9AE',
            secondaryColor: '#F5F4F0',
            secondaryTextColor: '#3A3C42',
            secondaryBorderColor: '#D8D5CC',
            tertiaryColor: '#EBE9E3',
            lineColor: '#3A3C42',
            textColor: '#15171C',
            mainBkg: '#EBE9E3',
            nodeBorder: '#BDB9AE',
            clusterBkg: '#F5F4F0',
            clusterBorder: '#D8D5CC',
            edgeLabelBackground: '#FFFFFF',
            fontFamily: '"Golos Text", system-ui, -apple-system, sans-serif'
          }
    };
  }

  var seq = 0;

  function collectBlocks() {
    var nodes = document.querySelectorAll(
      'pre > code.language-mermaid, pre > code[data-lang="mermaid"], pre > code.bull-mermaid-code'
    );
    nodes.forEach(function (code) {
      var pre = code.parentElement;
      if (!pre || pre.getAttribute('data-bull-mermaid-done')) return;
      var src = code.textContent || '';
      var wrap = document.createElement('div');
      wrap.className = 'bull-mermaid-wrap';
      wrap.setAttribute('data-mermaid-src', src);
      pre.parentNode.replaceChild(wrap, pre);
    });
  }

  async function renderAll() {
    if (!window.mermaid) return;
    collectBlocks();
    var wraps = document.querySelectorAll('.bull-mermaid-wrap[data-mermaid-src]');
    if (!wraps.length) return;
    window.mermaid.initialize(getMermaidConfig(isDark()));
    for (var i = 0; i < wraps.length; i++) {
      var wrap = wraps[i];
      var src = wrap.getAttribute('data-mermaid-src') || '';
      var id = 'bull-mmd-' + (++seq);
      try {
        var res = await window.mermaid.render(id, src);
        wrap.innerHTML = res.svg;
        var svg = wrap.querySelector('svg');
        if (svg) {
          svg.style.maxWidth = 'none';
          svg.style.height = 'auto';
        }
      } catch (err) {
        wrap.innerHTML =
          '<pre class="bull-mermaid-err"><code>' +
          src.replace(/</g, '&lt;') +
          '</code></pre>';
      }
    }
  }

  function init() {
    renderAll();
    var obs = new MutationObserver(function (mutations) {
      for (var i = 0; i < mutations.length; i++) {
        if (mutations[i].attributeName === 'data-theme') {
          renderAll();
          break;
        }
      }
    });
    obs.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ['data-theme']
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
