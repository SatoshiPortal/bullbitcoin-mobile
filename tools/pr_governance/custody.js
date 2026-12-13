'use strict';

// Changes that touch the boundary around users' seeds, and why each is flagged.
//
// One policy, two uses: `custody-check.js` fails `make custody-ci-check` on the whole tree, and the
// `PR custody review` workflow comments on a pull request's added lines to ask the contributor why.

const MARKER = '<!-- bull-custody-review -->';

const inSecrets = (path) => path.startsWith('packages/secrets/');
const isDart = (path) => path.endsWith('.dart');
const isJava = (path) => path.endsWith('.java');
// The extracted legacy rescue owns a read-only Android plugin. Only this production tree is governed
// here, and only by the two narrow rules below; Java elsewhere keeps its own review.
const legacyRescueJava = 'features/legacy_rescue/android/src/main/java/';
const inLegacyRescueNative = (path) => isJava(path) && path.startsWith(legacyRescueJava);
// The rescue's own preference file is the one production Java file allowed to write: its attempt
// budget must persist in a namespace of its own, never in the historical or current seed store.
const legacyRescueThrottlePreferences = `${legacyRescueJava}com/bullbitcoin/secrets/AndroidThrottlePreferences.java`;
const legacyRescuePlugin = `${legacyRescueJava}com/bullbitcoin/secrets/SecretsPlugin.java`;

// The bindings packages must never reach package:secrets (`bindings-secrets` below, enforced on resolved
// libraries by packages/secrets/tool/key_material_gate.dart). That keeps the
// suppression flutter_rust_bridge writes into every file it generates, for its own runtime's internal
// members, unable to silence the seal; hand-written files there stay checked.
const inBindings = (path) => /^packages\/(rust_bindings|onion|ark|hashcover)\//.test(path);
const isGeneratedBridge = (path) => /^packages\/(rust_bindings|onion|ark|hashcover)\/lib\/src\/rust\/.+\.dart$/.test(path);
const isPubspec = (path) => /(^|\/)pubspec\.yaml$/.test(path);

const RULES = [
  {
    id: 'seal-ignore',
    applies: (path) => isDart(path) && !isGeneratedBridge(path),
    matches: (text) => /\bignore(_for_file)?\s*:.*\binvalid_use_of_internal_member\b/.test(text),
    why: 'silences `invalid_use_of_internal_member`, the analyzer seal on package:secrets (`Secret.revealMnemonic`, every constructor the package does not export)',
  },
  {
    id: 'fss-import',
    applies: (path) => isDart(path) && !inSecrets(path),
    // The URI, not the `import` keyword: a directive may be split across lines or conditional.
    matches: (text) => /['"]package:flutter_secure_storage/.test(text),
    why: 'reaches the OS keystore that holds the seeds from outside packages/secrets',
  },
  {
    id: 'secrets-src-import',
    applies: (path) => isDart(path) && !inSecrets(path),
    matches: (text) => /['"]package:secrets\/src\//.test(text),
    why: 'imports package:secrets internals instead of `package:secrets/secrets.dart`',
  },
  {
    id: 'bindings-secrets',
    applies: (path) => inBindings(path) && isDart(path),
    // Comments the plain spelling on a pull request. `make custody-check` enforces the boundary on
    // resolved libraries, so relative or encoded spellings and inferred types are caught there.
    matches: (text) => /['"]package:secrets[/'"]/.test(text),
    why: 'makes the Rust bindings reach package:secrets, whose seal their generated files may silence',
  },
  {
    id: 'bindings-secrets-dependency',
    applies: (path) => inBindings(path) && isPubspec(path),
    matches: (text) => /^\s*secrets\s*:/.test(text),
    why: 'makes the Rust bindings reach package:secrets, whose seal their generated files may silence',
  },
  {
    id: 'fss-dependency',
    applies: (path) => isPubspec(path) && path !== 'packages/secrets/pubspec.yaml',
    matches: (text) => /^\s*flutter_secure_storage(_[a-z_]+)?\s*:/.test(text),
    why: 'adds a dependency on the keystore plugin outside packages/secrets',
  },
  {
    id: 'rescue-native-write',
    applies: (path) => inLegacyRescueNative(path) && path !== legacyRescueThrottlePreferences,
    // A preferences editor and its terminal calls, plus the writes, removals and purge addressed to a
    // preferences handle by name. A plain buffer, map or collection is not one: `ByteBuffer.putLong`,
    // `Map.putIfAbsent` and the reveal registry's `sessions.clear()` stay unflagged, while
    // `preferences.clear()` still names a persistent store. `LegacyThrottlePreferences.commit(int,
    // long, boolean)` is not the editor's no-argument `commit()`.
    matches: (text) =>
      /\.(?:edit|commit|apply)\s*\(\s*\)/.test(text) ||
      /\b(?:editor|preferences|prefs|sharedPreferences)\s*\.\s*clear\s*\(\s*\)/i.test(text) ||
      /\b(?:editor|preferences|prefs|sharedPreferences)\s*\.\s*(?:remove|put(?:Int|Long|Boolean|Float|String|StringSet))\s*\(/i.test(text),
    why: 'writes through the rescue\'s read-only native store; the rescue may only persist its own attempt budget, in AndroidThrottlePreferences',
  },
  {
    id: 'rescue-seed-store-handle',
    applies: (path) => path === legacyRescuePlugin,
    // The plugin that reads the historical store must open only the throttle file: a foreign argument
    // would point the rescue's attempt budget at a seed or PIN store.
    matches: (text) =>
      /getSharedPreferences\s*\(/.test(text) &&
      !/getSharedPreferences\s*\(\s*THROTTLE_PREFERENCES\b/.test(text),
    why: 'opens a preference store other than the rescue\'s throttle namespace from the plugin that reads the historical seeds',
  },
];

const relevant = (path) => RULES.some((rule) => rule.applies(path));

function check(path, line, text) {
  return RULES.filter((rule) => rule.applies(path) && rule.matches(text)).map((rule) => ({ rule: rule.id, path, line, text: text.trim(), why: rule.why }));
}

// Added lines of a pull request, from the REST `pulls.listFiles` entries ({ filename, status, patch }).
function reviewFiles(files) {
  const findings = [];
  const uninspected = [];
  for (const file of files || []) {
    const path = file.filename;
    if (!relevant(path) || file.status === 'removed') continue;
    if (typeof file.patch !== 'string') {
      // A pure rename needs no line review only when its custody policy is unchanged.
      // Moving out of secrets or an allowed importer can introduce a violation without additions.
      const unchangedRename = file.status === 'renamed'
        && typeof file.previous_filename === 'string' && file.previous_filename.length > 0
        && file.changes === 0 && file.additions === 0 && file.deletions === 0
        && RULES.every((rule) => rule.applies(file.previous_filename) === rule.applies(path));
      if (unchangedRename) continue;
      uninspected.push(path); // An absent patch does not establish why GitHub omitted it.
      continue;
    }
    let line = 0;
    for (const raw of file.patch.split('\n')) {
      const hunk = /^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/.exec(raw);
      if (hunk) {
        line = Number(hunk[1]);
      } else if (raw.startsWith('+')) {
        findings.push(...check(path, line, raw.slice(1)));
        line++;
      } else if (!raw.startsWith('-') && !raw.startsWith('\\')) {
        line++;
      }
    }
  }
  return { findings, uninspected };
}

// Every line of every tracked file ({ path, text }), for the tree-wide gate.
function reviewTree(files) {
  const findings = [];
  for (const { path, text } of files || []) {
    if (!relevant(path)) continue;
    text.split('\n').forEach((content, index) => findings.push(...check(path, index + 1, content)));
  }
  return findings;
}

const cell = (text) => '`' + text.replace(/`/g, "'").replace(/\|/g, '\\|') + '`';

// The PR comment, or null when there is nothing to say and no earlier comment to update.
function commentBody({ findings, uninspected }, { hadComment = false } = {}) {
  if (findings.length === 0 && uninspected.length === 0) {
    return hadComment ? `${MARKER}\n### Custody review\n\nNo change to the custody boundary remains in this pull request. Thank you.` : null;
  }
  const lines = [
    MARKER,
    '### Custody review',
    '',
    findings.length > 0
      ? 'This pull request touches the boundary around users\' seeds. Could you explain, in a reply, why each change below is needed? A maintainer reviews it before merge, and a safer route usually exists: `package:secrets/secrets.dart` is the only supported way to reach seed material. Closed owner-scoped keychain capabilities serve access, exchange, Silent Payments and swaps.'
      : 'Custody inspection is incomplete. No custody finding was identified in the inspected changes.',
    '',
  ];
  if (findings.length > 0) {
    lines.push('| file | line | change | why it is flagged |', '|---|---|---|---|');
    for (const f of findings) lines.push(`| ${cell(f.path)} | ${f.line} | ${cell(f.text)} | ${f.why} |`);
    lines.push('');
  }
  if (uninspected.length > 0) {
    lines.push('GitHub did not provide a patch for these files, so they could not be inspected; please say whether they touch the keystore or the package seal:', '');
    for (const path of uninspected) lines.push(`- ${cell(path)}`);
    lines.push('');
  }
  return lines.join('\n');
}

module.exports = { MARKER, RULES, reviewFiles, reviewTree, commentBody };
