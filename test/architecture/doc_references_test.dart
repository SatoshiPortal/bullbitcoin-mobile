import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tools/doc_references.dart';

void main() {
  test(
    'repository documentation points to existing paths, anchors and goals',
    () {
      final issues = checkDocReferences(Directory.current);
      expect(issues, isEmpty, reason: issues.join('\n'));
    },
  );

  late Directory root;
  void write(String path, String text) {
    File.fromUri(root.uri.resolve(path))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  setUp(() {
    final fixture = Directory.systemTemp.createTempSync('doc-references-');
    addTearDown(() => fixture.deleteSync(recursive: true));
    root = fixture;
    write('makefile', '''
checks: lint
lint:
android:
release debug beta:
# nonexistent:
''');
  });

  List<String> issues() => checkDocReferences(root, documents: ['AGENTS.md']);

  test('reports missing paths, heading anchors and make targets', () {
    write('guide.md', '# A heading\n\n```md\n# Not a heading\n```\n');
    write('AGENTS.md', r'''
[Broken](missing.dart)
[`Broken label`](missing.md)
[Broken heading](guide.md#not-a-heading)
[Broken local anchor](#absent)
`make nonexistent`

~~~bash
make -C . checks missing-shell-goal
~~~
''');
    expect(issues(), [
      'AGENTS.md: missing link target missing.dart',
      'AGENTS.md: missing link target missing.md',
      'AGENTS.md: missing Markdown anchor guide.md#not-a-heading',
      'AGENTS.md: missing Markdown anchor #absent',
      'AGENTS.md: unknown make target nonexistent',
      'AGENTS.md: unknown make target missing-shell-goal',
    ]);
  });

  test('checks real Markdown links without reading code or external URLs', () {
    write('sub/a (b).md', '# A heading');
    write('AGENTS.md', r'''
# 🏛️ The architecture we tend toward
## A `code_name` heading: with  spaces
## A `code_name` heading: with  spaces

[Emoji](#-the-architecture-we-tend-toward)
[Duplicate](#a-code_name-heading-with--spaces-1)
[Directory](sub/)
[Encoded file with line range](sub/a%20%28b%29.md#L12-L34)
[Angle brackets](<sub/a (b).md#a-heading> "a title")
[External](https://example.com/no-such-page)
[External](http://example.com/no-such-page)
[Email](mailto:team@example.com)
``[Code example](invalid.md) with `literal backticks` inside``

````md
[Fenced example](invalid.md)
```
`make ignored`
````

`make <target>`, `make <target name>`, `make $TARGET` and `make android release beta`

```sh
# make a shell comment, not a command
make --directory . -f makefile \
  checks TEST_PACKAGES="a b"
make --no-print-directory lint
```
''');
    expect(issues(), isEmpty);
  });

  test('rejects link targets and checked documents outside the repository', () {
    final parent = root;
    root = parent.createTempSync('repo-');
    File('${parent.path}/outside.md').writeAsStringSync('# Outside');
    Link('${root.path}/external.md').createSync('../outside.md');
    write('makefile', 'checks:\n');
    write('AGENTS.md', '''
[Absolute path](/etc/hosts)
[Parent path](../outside.md)
[External symlink](external.md#outside)
''');
    expect(
      checkDocReferences(
        root,
        documents: ['AGENTS.md', '../outside.md', 'external.md'],
      ),
      [
        'AGENTS.md: link escapes repository root /etc/hosts',
        'AGENTS.md: link escapes repository root ../outside.md',
        'AGENTS.md: link escapes repository root external.md#outside',
        '../outside.md: checked document escapes repository root',
        'external.md: checked document escapes repository root',
      ],
    );
  });

  test('reports malformed percent escapes and continues checking links', () {
    write('AGENTS.md', '''
[Malformed path](%ZZ)
[Malformed fragment](#%ZZ)
[Invalid UTF-8 fragment](#%FF)
[Missing](missing.md)
''');
    expect(issues(), [
      'AGENTS.md: malformed link target %ZZ',
      'AGENTS.md: malformed link target #%ZZ',
      'AGENTS.md: malformed link target #%FF',
      'AGENTS.md: missing link target missing.md',
    ]);
  });

  test('keeps generic types in inline code while stripping HTML tags', () {
    write('AGENTS.md', '''
### `Result<T, F>` at the <em>boundary</em>
### [`Result<T, F>`](#resultt-f-at-the-boundary) link

[Generic result](#resultt-f-at-the-boundary)
[Generic link label](#resultt-f-link)
''');
    expect(issues(), isEmpty);
  });
}
