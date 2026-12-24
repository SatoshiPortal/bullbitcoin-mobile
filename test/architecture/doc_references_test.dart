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
    root = Directory.systemTemp.createTempSync('doc-references-');
    addTearDown(() => root.deleteSync(recursive: true));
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
}
