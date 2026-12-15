import 'dart:io';

import 'package:bull_docs_site/src/site_html.dart';
import 'package:bull_docs_site/src/site_templates.dart';
import 'package:html/parser.dart';
import 'package:test/test.dart';

import 'support.dart';

const _prefix = '/preview/';

String _home({
  required bool includeFlutter,
  Map<String, String> chapters = const {
    '.devcontainer/README.md': '.devcontainer/README.html',
    'CONTRIBUTING.md': 'CONTRIBUTING.html',
    'ARCHITECTURE.md': 'ARCHITECTURE.html',
  },
}) => buildHomeHtml(
  basePath: _prefix,
  shortSha: '0123456789',
  commitDate: '2026-12-14',
  docPageCount: 97,
  chapterPaths: chapters,
  includeFlutter: includeFlutter,
);

void main() {
  for (final includeFlutter in [false, true]) {
    test(
      'home lists only published destinations (Flutter: $includeFlutter)',
      () {
        final cards = parse(_home(includeFlutter: includeFlutter))
            .querySelectorAll('.cards a');
        expect(cards.map((link) => link.attributes['href']), [
          '${_prefix}docs/',
          '${_prefix}docs/database-schemas/',
          if (includeFlutter) ...['${_prefix}atlas/', '${_prefix}catalogue/'],
          '${_prefix}search/',
        ]);
        for (final card in cards) {
          expect(card.querySelector('.card-desc')?.text, isNotEmpty);
          final arrow = card.querySelector('.card-arrow');
          expect(arrow?.text, '→');
          expect(arrow?.attributes['aria-hidden'], 'true');
        }
      },
    );
  }

  test('schema section selects its own navigation link as current', () {
    // The generator ships this shared asset verbatim. Browser verification
    // exercises the resulting DOM and keyboard behavior.
    final nav = File('assets/nav.js').readAsStringSync();
    const schemaMatch =
        "if (rel.indexOf('docs/database-schemas/') === 0 || rel === 'docs/database-schemas') return 'schemas';";
    expect(nav, contains(schemaMatch));
    expect(
      nav.indexOf(schemaMatch),
      lessThan(nav.indexOf("rel.indexOf('docs/')")),
    );
    expect(
      nav,
      matches(
        RegExp(
          r"""basePath \+ 'docs/database-schemas/"'[\s\S]*?\(section === 'schemas' \? ' class="bt-active" aria-current="page"' : ''\)[\s\S]*?>Schemas</a>""",
        ),
      ),
    );
  });

  test('the link checker resolves all Start here chapters', () {
    final site = Directory.systemTemp.createTempSync('nav_check-');
    addTearDown(() => site.deleteSync(recursive: true));
    const shortcuts = [
      'docs/.devcontainer/README.html',
      'docs/CONTRIBUTING.html',
      'docs/ARCHITECTURE.html',
    ];
    final home = _home(includeFlutter: false);
    expect(
      parse(home)
          .querySelectorAll('.home-shortcuts a')
          .map((link) => link.attributes['href']),
      shortcuts.map((path) => '$_prefix$path'),
    );
    write(site, 'index.html', home);
    for (final path in [
      ...shortcuts,
      'docs/index.html',
      'docs/database-schemas/index.html',
      'search/index.html',
      'assets/nav.js',
      'assets/bull.css',
    ]) {
      write(site, path, '');
    }
    expect((HtmlSite(site, _prefix)..check()).errors, isEmpty);
    File('${site.path}/${shortcuts.first}').deleteSync();
    expect((HtmlSite(site, _prefix)..check()).errors, [
      contains(shortcuts.first),
    ]);
  });

  test('Start here lists only chapters available in the selected revision', () {
    final partial = parse(
      _home(
        includeFlutter: false,
        chapters: {'CONTRIBUTING.md': 'CONTRIBUTING.html'},
      ),
    );
    expect(
      partial
          .querySelectorAll('.home-shortcuts a')
          .map((link) => link.attributes['href']),
      ['${_prefix}docs/CONTRIBUTING.html'],
    );
    final empty = parse(_home(includeFlutter: false, chapters: {}));
    expect(empty.querySelector('.home-shortcuts'), isNull);
  });
}
