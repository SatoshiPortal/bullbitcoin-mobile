from __future__ import annotations

import importlib.util
import json
import os
import re
import subprocess
import textwrap
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
ACTION_YML = ROOT / ".github" / "actions" / "flutter-setup" / "action.yml"
ANALYZE_YML = ROOT / ".github" / "workflows" / "analyze_and_test.yml"
READINESS_YML = ROOT / ".github" / "workflows" / "pr-readiness.yml"
READINESS_FEEDBACK_YML = ROOT / ".github" / "workflows" / "pr-readiness-feedback.yml"
CUSTODY_REVIEW_YML = ROOT / ".github" / "workflows" / "pr-custody-review.yml"
ISSUE_LABEL_YML = ROOT / ".github" / "workflows" / "pr-readiness-issue-label.yml"
DOCS_SITE_YML = ROOT / ".github" / "workflows" / "docs-site.yml"
BUILD_ANDROID_YML = ROOT / ".github" / "workflows" / "build-android.yml"
UPLOAD_ASC_YML = ROOT / ".github" / "workflows" / "upload-app-store-connect.yml"


def _extract_block(text: str, header: str) -> str:
    lines = text.splitlines()
    for idx, line in enumerate(lines):
        if line.strip() == header:
            indent = len(line) - len(line.lstrip())
            collected = [line]
            for nxt in lines[idx + 1 :]:
                stripped = nxt.strip()
                if stripped and not stripped.startswith("#"):
                    nxt_indent = len(nxt) - len(nxt.lstrip())
                    if nxt_indent <= indent and not nxt.lstrip().startswith("- "):
                        break
                    if nxt_indent == indent and nxt.lstrip().startswith("- "):
                        break
                collected.append(nxt)
            return "\n".join(collected)
    raise AssertionError(f"Missing block header: {header!r}")


def _extract_top_job(text: str, job_id: str) -> str:
    pattern = re.compile(rf"^  {re.escape(job_id)}:\n((?:    .*\n|\s*\n)*)", re.MULTILINE)
    match = pattern.search(text)
    if not match:
        raise AssertionError(f"Missing job {job_id!r}")
    return match.group(0)


class CiCacheKeysTest(unittest.TestCase):
    def test_all_modified_yaml_files_parse_when_pyyaml_present(self):
        if not importlib.util.find_spec("yaml"):
            self.skipTest("PyYAML is not installed")
        import yaml

        for path in (
            ACTION_YML,
            ANALYZE_YML,
            READINESS_YML,
            READINESS_FEEDBACK_YML,
            CUSTODY_REVIEW_YML,
            ISSUE_LABEL_YML,
            DOCS_SITE_YML,
            BUILD_ANDROID_YML,
            UPLOAD_ASC_YML,
        ):
            parsed = yaml.safe_load(path.read_text(encoding="utf-8"))
            self.assertIsInstance(parsed, dict)

    def test_flutter_setup_exposes_content_addressed_and_daily_keys(self):
        text = ACTION_YML.read_text(encoding="utf-8")
        outputs_block = _extract_block(text, "outputs:")
        for expected in (
            "fvm-cache-key:",
            "fvm-cache-hit:",
            "pub-cache-key:",
            "pub-cache-hit:",
            "cargo-cache-key:",
            "cargo-cache-hit:",
            "buildrunner-cache-key:",
            "buildrunner-cache-hit:",
            "hooks-cache-key:",
            "hooks-cache-hit:",
        ):
            self.assertIn(expected, outputs_block)

        inputs_block = _extract_block(text, "inputs:")
        self.assertIn("install-rust:", inputs_block)
        for name in ("save-caches", "save-pr-codegen-caches"):
            self.assertIn("default: 'false'", _extract_block(inputs_block, f"{name}:"))

        rust_env_step = _extract_block(text, "- name: Export pinned Rust toolchain environment")
        self.assertNotIn("codegen-artifact", rust_env_step)
        self.assertIn("make -s rust-versions", rust_env_step)
        self.assertIn("RUSTUP_AUTO_INSTALL=0", rust_env_step)
        self.assertIn("RUSTUP_TOOLCHAIN=$RUST_VERSION", rust_env_step)

        rust_step = _extract_block(text, "- name: Install pinned Rust toolchains")
        self.assertIn("inputs.codegen-artifact == '' || inputs.install-rust == 'true'", rust_step)
        self.assertIn('for version in "$RUST_VERSION" "$PAYJOIN_RUST_VERSION"; do', rust_step)
        self.assertIn('rustup toolchain install "$version"', rust_step)
        self.assertNotIn("clippy", rust_step)
        self.assertNotIn("rustfmt", rust_step)

        fvm_cache_step = _extract_block(text, "- name: Cache Flutter SDK (FVM)")
        self.assertIn("id: fvm-cache", fvm_cache_step)
        self.assertIn("actions/cache/restore@", fvm_cache_step)

        install_fvm_step = _extract_block(text, "- name: Install FVM")
        self.assertIn("sha256sum --check --strict", install_fvm_step)
        self.assertIn("17dfced05f5b0cb32398dadd0691acc2bc458e8c4b0045a781cd5aa6c85f6ecb", install_fvm_step)
        self.assertIn("df05c7682eeac21b08939e7be131687dc3d54fd5575b5e4bca931717ddeb0a01", install_fvm_step)

        deps_step = _extract_block(text, "- name: Get dependencies")
        self.assertIn("fvm flutter pub get --offline --enforce-lockfile", deps_step)
        self.assertIn("make deps", deps_step)

        fvm_check_step = _extract_block(text, "- name: Check Flutter version")
        self.assertIn("steps.fvm-cache.outputs.cache-hit", fvm_check_step)
        self.assertIn(".frameworkVersion == $v and .flutterRoot == $r", fvm_check_step)
        self.assertIn("make fvm-check", fvm_check_step)

        cargo_step = _extract_block(text, "- name: Restore Cargo cache (FRB native crates)")
        self.assertIn("id: cargo-cache", cargo_step)
        self.assertIn("packages/ark/rust/Cargo.lock", cargo_step)

        buildrunner_step = _extract_block(text, "- name: Restore build_runner cache")
        self.assertIn("id: buildrunner-cache", buildrunner_step)
        key_line = next(line for line in buildrunner_step.splitlines() if line.strip().startswith("key:"))
        self.assertIn("steps.cache-date.outputs.utc", key_line)
        self.assertIn("runner.os", key_line)
        self.assertIn("runner.arch", key_line)
        self.assertNotIn("github.sha", key_line)
        restore_key_line = next(line for line in buildrunner_step.splitlines()
                                if line.strip().startswith("restore-keys:"))
        for line in (key_line, restore_key_line):
            self.assertIn("hashFiles('.github/actions/flutter-setup/action.yml')", line)
        for pattern in (
            "features/*/pages/l10n.yaml",
            "features/*/pages/lib/l10n/**",
            "features/*/pages/localization/**",
        ):
            self.assertIn(pattern, key_line)
            self.assertIn(pattern, restore_key_line)
        self.assertIn("features/*/pages/lib/generated/**", buildrunner_step)

        hooks_step = _extract_block(text, "- name: Restore Native Assets hook outputs")
        self.assertIn("id: hooks-cache", hooks_step)
        hooks_key = next(line for line in hooks_step.splitlines() if line.strip().startswith("key:"))
        for token in (
            ".fvmrc",
            "runner.os",
            "runner.arch",
            "env.RUST_VERSION",
            "env.PAYJOIN_RUST_VERSION",
            "steps.cache-date.outputs.week",
            "pubspec.lock",
            "packages/rust_bindings/rust/Cargo.lock",
            "packages/onion/rust/Cargo.lock",
            "packages/ark/rust/Cargo.lock",
        ):
            self.assertIn(token, hooks_key)
        self.assertNotIn("github.sha", hooks_key)
        self.assertIn("date -u +%G-%V", text)

        translations_step = _extract_block(text, "- name: Generate translations")
        self.assertIn("inputs.codegen-artifact == ''", translations_step)

    def test_cache_saves_are_best_effort_and_reuse_restore_paths_and_keys(self):
        text = ACTION_YML.read_text(encoding="utf-8")
        for pair, prefix in (
            (("Cache Flutter SDK (FVM)", "Save FVM cache"), "fvm-cache"),
            (("Restore pub cache (hosted + git deps)", "Save pub cache"), "pub-cache"),
            (("Restore Cargo cache (FRB native crates)", "Save Cargo cache"), "cargo-cache"),
            (("Restore build_runner cache", "Save build_runner cache"), "buildrunner-cache"),
            (("Restore Native Assets hook outputs", "Save Native Assets hook outputs"), "hooks-cache"),
        ):
            restore_header, save_header = (f"- name: {name}" for name in pair)
            restore = _extract_block(text, restore_header)
            save = _extract_block(text, save_header)
            self.assertIn("continue-on-error: true", save)
            self.assertIn("actions/cache/save@", save)
            self.assertIn(f"steps.{prefix}.outputs.cache-primary-key", save)
            paths = r"(?m)^        path:(.*?)^        key:"
            self.assertEqual(re.search(paths, save, re.DOTALL)[1],
                             re.search(paths, restore, re.DOTALL)[1])

            guard = save
            if prefix == "cargo-cache":
                self.assertIn("steps.cargo-sources.outputs.present == 'true'", save)
                guard = _extract_block(text, "- name: Check Cargo sources")
                self.assertIn("inputs.cargo-cache == 'true'", guard)
                self.assertLess(text.index("- name: Generate translations"),
                                text.index("- name: Check Cargo sources"))
            self.assertIn(f"steps.{prefix}.outputs.cache-hit != 'true'", guard)
            self.assertIn("inputs.save-caches == 'true'", guard)
            if prefix in ("buildrunner-cache", "hooks-cache"):
                self.assertIn("inputs.save-pr-codegen-caches == 'true'", guard)
                self.assertIn("inputs.codegen-artifact == ''", guard)
            else:
                self.assertNotIn("save-pr-codegen-caches", guard)

            after = "Get dependencies" if prefix in ("fvm-cache", "pub-cache") else "Generate translations"
            self.assertLess(text.index(f"- name: {after}"), text.index(save_header))

    def test_native_assets_restore_is_scoped_to_host_toolchain_and_week(self):
        text = ACTION_YML.read_text(encoding="utf-8")
        hooks_step = _extract_block(text, "- name: Restore Native Assets hook outputs")
        key = next(line.strip().removeprefix("key: ") for line in hooks_step.splitlines()
                   if line.strip().startswith("key:"))
        restore_keys = hooks_step.split("restore-keys: |", 1)[1].strip().splitlines()
        self.assertTrue(restore_keys)
        for cache_key in [key, *map(str.strip, restore_keys)]:
            self.assertIn("steps.host-cc.outputs.fingerprint", cache_key)
            self.assertIn("steps.cache-date.outputs.week", cache_key)
            self.assertIn("env.RUST_VERSION", cache_key)
            self.assertIn("env.PAYJOIN_RUST_VERSION", cache_key)
        for prefix in map(str.strip, restore_keys):
            self.assertTrue(key.startswith(prefix))

        install = "- name: Install host C/C++ tools"
        fingerprint = "- name: Fingerprint host C/C++ tools"
        self.assertLess(text.index(install), text.index(fingerprint))
        self.assertLess(text.index(fingerprint),
                        text.index("- name: Restore Native Assets hook outputs"))
        step = _extract_block(text, fingerprint)
        for token in ("id: host-cc", "clang", "ld.lld", "llvm-ar", "--version",
                      "sha256sum", "GITHUB_OUTPUT"):
            self.assertIn(token, step)

    def test_analyze_and_test_enables_prepare_cargo_cache_and_packs_l10n(self):
        text = ANALYZE_YML.read_text(encoding="utf-8")
        prepare_job = _extract_top_job(text, "prepare-x64")
        prepare_setup = _extract_block(prepare_job, "- name: Flutter setup")
        self.assertIn("cargo-cache: 'true'", prepare_setup)
        self.assertIn(
            "save-caches: ${{ github.repository == 'SatoshiPortal/bullbitcoin-mobile' && "
            "github.event_name == 'push' && github.ref == 'refs/heads/develop' }}",
            prepare_setup,
        )
        self.assertIn("save-pr-codegen-caches: ${{ github.event_name == 'pull_request' }}", prepare_setup)
        self.assertIn("timeout-minutes: 90", prepare_job)

        pack_step = _extract_block(prepare_job, "- name: Pack generated code and Native Assets")
        for pattern in (
            "'lib/generated/l10n/**'",
            "'lib/generated/novlang/**'",
            "'features/*/lib/generated/l10n/**'",
            "'features/*/lib/generated/novlang/**'",
            "'features/*/pages/lib/generated/**'",
            "'packages/*/lib/generated/l10n/**'",
            "'packages/*/lib/generated/novlang/**'",
        ):
            self.assertIn(pattern, pack_step)
        self.assertIn("compgen -G 'lib/generated/novlang/*.dart' >/dev/null", pack_step)

        upload_step = _extract_block(prepare_job, "- name: Upload generated code and Native Assets")
        self.assertIn("retention-days: 3", upload_step)

        host_checks = _extract_top_job(text, "host-checks")
        self.assertIn("needs: [classification, action-pins, readiness]", host_checks)
        self.assertNotIn("flutter-setup", host_checks)
        self.assertIn("run: make pr-governance-ci-test", host_checks)
        self.assertIn("run: make custody-ci-check", host_checks)
        architecture_job = _extract_top_job(text, "checks-architecture")
        self.assertIn("test/architecture/feature_pages_boundary_test.dart", architecture_job)
        docs_scope = _extract_block(
            _extract_top_job(DOCS_SITE_YML.read_text(encoding="utf-8"), "revision"),
            "- name: Select one revision for both builders",
        )
        self.assertIn("features/*/pages/*", docs_scope)

        for job_id in (
            "checks-quality",
            "checks-architecture",
            "checks-atlas",
            "checks-aot",
            "unit-tests",
            "unit-multiview",
            "integration-desktop",
            "integration-regtest",
        ):
            job = _extract_top_job(text, job_id)
            setup = _extract_block(job, "- name: Flutter setup")
            self.assertIn("codegen-artifact:", setup)
            self.assertNotIn("cargo-cache:", setup)
            self.assertNotIn("install-rust:", setup)
            self.assertNotIn("save-caches:", setup)
            self.assertNotIn("save-pr-codegen-caches:", setup)
            self.assertIn("--check-checksums .dart_tool/hooks_runner/ci_packed_checksums.sha256", job)
            self.assertNotIn("--warn-only", job)

        payjoin_job = _extract_top_job(text, "integration-payjoin")
        payjoin_setup = _extract_block(payjoin_job, "- name: Flutter setup")
        self.assertIn("codegen-artifact:", payjoin_setup)
        self.assertIn("cargo-cache: ${{ steps.payjoin-fixtures.outputs.needs-build }}", payjoin_setup)
        self.assertIn("install-rust: ${{ steps.payjoin-fixtures.outputs.needs-build }}", payjoin_setup)
        self.assertNotIn("save-caches:", payjoin_setup)
        self.assertNotIn("save-pr-codegen-caches:", payjoin_setup)
        self.assertIn("--check-checksums .dart_tool/hooks_runner/ci_packed_checksums.sha256", payjoin_job)
        self.assertNotIn("--warn-only", payjoin_job)

    def test_native_assets_hook_globs_match_across_workflows(self):
        expected = [
            ".dart_tool/hooks_runner/*/*/*.json",
            ".dart_tool/hooks_runner/*/*/hook.dill",
            ".dart_tool/hooks_runner/*/*/hook.dill.d",
            ".dart_tool/hooks_runner/shared/*/build/*/target/*/release/*.so",
            ".dart_tool/hooks_runner/shared/*/build/download-*/*.so",
            ".dart_tool/hooks_runner/shared/flutter_zxing/build/*/libfzx.so",
        ]
        blocks = [
            _extract_block(ACTION_YML.read_text(encoding="utf-8"), "- name: Restore Native Assets hook outputs"),
            _extract_block(ACTION_YML.read_text(encoding="utf-8"), "- name: Save Native Assets hook outputs"),
            _extract_block(
                _extract_top_job(ANALYZE_YML.read_text(encoding="utf-8"), "prepare-x64"),
                "- name: Pack generated code and Native Assets",
            ),
        ]
        for block in blocks:
            globs = [line.strip() for line in block.splitlines() if line.strip().startswith(".dart_tool/hooks_runner/")]
            self.assertEqual(globs, expected)

    def test_payjoin_fixture_binaries_cached_only_on_develop_and_built_locked(self):
        text = ANALYZE_YML.read_text(encoding="utf-8")
        integration_job = _extract_top_job(text, "integration-payjoin")

        rust_pos = integration_job.index("- name: Load pinned Rust versions")
        restore_pos = integration_job.index("- name: Restore Payjoin fixture binaries")
        check_pos = integration_job.index("- name: Check Payjoin fixture binaries")
        setup_pos = integration_job.index("- name: Flutter setup")
        self.assertLess(rust_pos, restore_pos)
        self.assertLess(restore_pos, check_pos)
        self.assertLess(check_pos, setup_pos)

        load_rust = _extract_block(integration_job, "- name: Load pinned Rust versions")
        self.assertIn('make -s rust-versions >> "$GITHUB_ENV"', load_rust)

        restore = _extract_block(integration_job, "- name: Restore Payjoin fixture binaries")
        self.assertIn("id: payjoin-fixtures-cache", restore)
        self.assertIn("payjoin-fixtures-v1-${{ runner.os }}-${{ runner.arch }}-${{ env.RUST_VERSION }}-", restore)
        self.assertIn("tools/local_payjoin_mailrooms/Cargo.lock", restore)
        self.assertIn("tools/local_payjoin_mailrooms/build-peer.sh", restore)

        check = _extract_block(integration_job, "- name: Check Payjoin fixture binaries")
        self.assertIn("id: payjoin-fixtures", check)
        self.assertIn('echo "needs-build=false" >> "$GITHUB_OUTPUT"', check)
        self.assertIn('echo "needs-build=true" >> "$GITHUB_OUTPUT"', check)
        self.assertIn("incomplete", check)

        build = _extract_block(integration_job, "- name: Build missing Payjoin fixture binaries")
        self.assertIn("if: ${{ steps.payjoin-fixtures.outputs.needs-build == 'true' }}", build)
        self.assertIn("cargo build --locked --manifest-path tools/local_payjoin_mailrooms/Cargo.toml", build)
        self.assertIn('[[ ! -x "$mailrooms_bin" ]]', build)
        self.assertIn('[[ ! -x "$RUNNER_TEMP/payjoin-peer/bin/payjoin-cli" ]]', build)

        save = _extract_block(integration_job, "- name: Save Payjoin fixture binaries on develop")
        self.assertIn("github.event_name == 'push' && github.ref == 'refs/heads/develop'", save)
        self.assertIn("steps.payjoin-fixtures-cache.outputs.cache-hit != 'true'", save)
        self.assertIn("steps.payjoin-fixtures-cache.outputs.cache-primary-key", save)

    def test_classify_considers_both_sides_of_a_rename(self):
        classification = _extract_top_job(ANALYZE_YML.read_text(encoding="utf-8"), "classification")
        step = _extract_block(classification, "- name: Classify pull request files")
        script = textwrap.dedent(step.split("run: |\n", 1)[1])
        for filename, previous, expected in (
            ("docs/example.md", "lib/example.dart", "true"),
            ("lib/example.dart", "docs/example.md", "true"),
            ("docs/new.md", "docs/old.md", "false"),
            ("docs/example.md", "WORKSPACE.md", "true"),
            ("docs/example.md", None, "false"),
            ("lib/example.dart", None, "true"),
        ):
            with self.subTest(filename=filename, previous=previous):
                file = {"filename": filename}
                if previous is not None:
                    file["previous_filename"] = previous
                result = subprocess.run(
                    ["bash", "-c", 'curl() { printf "%s" "$RESPONSE"; }\n' + script],
                    env={**os.environ, "RESPONSE": json.dumps([file]), "EVENT_NAME": "pull_request",
                         "REPOSITORY": "test/repo", "PR_NUMBER": "1", "GH_TOKEN": "unused",
                         "GITHUB_OUTPUT": "/dev/stdout"},
                    capture_output=True, text=True, check=True,
                )
                self.assertIn(f"run_app_checks={expected}", result.stdout.splitlines())
                self.assertIn("Enumerated 1 changed file(s)", result.stdout)

    def test_governance_docs_and_android_workflow_invariants(self):
        analyze_text = ANALYZE_YML.read_text(encoding="utf-8")
        self.assertIn("name: CI\n", analyze_text)
        self.assertIn("name: PR readiness\n", _extract_top_job(analyze_text, "readiness"))
        self.assertIn("name: All checks\n", _extract_top_job(analyze_text, "ci"))
        pr_block = _extract_block(analyze_text, "pull_request:")
        self.assertIn("types: [opened, synchronize, reopened, ready_for_review]", pr_block)
        self.assertNotIn("labeled", pr_block)

        concurrency = _extract_block(analyze_text, "concurrency:")
        self.assertIn("ci-pr-{0}", concurrency)
        self.assertIn("ci-dispatch-{0}", concurrency)
        self.assertIn("github.event.pull_request.number", concurrency)
        self.assertIn("github.event_name == 'workflow_dispatch'", concurrency)
        self.assertIn("github.run_id", concurrency)
        self.assertIn("cancel-in-progress: ${{ github.event_name == 'pull_request' }}", concurrency)

        readiness_text = READINESS_YML.read_text(encoding="utf-8")
        self.assertIn("name: PR readiness check", readiness_text)
        self.assertIn("types: [edited, labeled, unlabeled]", readiness_text)
        self.assertIn("group: pr-readiness-${{ github.event.pull_request.number }}", readiness_text)
        self.assertIn("if (!pr) {", readiness_text)
        self.assertIn("return;", readiness_text)
        self.assertIn("require('./tools/pr_governance/policy')", readiness_text)
        self.assertIn("github.event.repository.default_branch", readiness_text)
        self.assertIn("github.event.pull_request.draft == false", readiness_text)

        feedback_text = READINESS_FEEDBACK_YML.read_text(encoding="utf-8")
        custody_text = CUSTODY_REVIEW_YML.read_text(encoding="utf-8")
        self.assertIn('workflows: ["CI", "Analyze and Test", "PR readiness check"]', feedback_text)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/analyze_and_test.yml'", feedback_text)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/pr-readiness.yml'", feedback_text)
        self.assertIn("actions: write", feedback_text)
        self.assertIn("reRunWorkflowFailedJobs", feedback_text)
        self.assertIn("github.event.workflow_run.conclusion != 'cancelled'", feedback_text)
        feedback_concurrency = _extract_block(feedback_text, "concurrency:")
        custody_concurrency = _extract_block(custody_text, "concurrency:")
        self.assertIn("pr-readiness-feedback-skip-{0}", feedback_concurrency)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/analyze_and_test.yml'", feedback_concurrency)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/pr-readiness.yml'", feedback_concurrency)
        self.assertIn('workflows: ["CI", "Analyze and Test"]', custody_text)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/analyze_and_test.yml'", custody_text)
        self.assertIn("github.event.workflow_run.conclusion != 'cancelled'", custody_text)
        self.assertIn("pr-custody-review-skip-{0}", custody_concurrency)
        self.assertIn("github.event.workflow_run.path == '.github/workflows/analyze_and_test.yml'", custody_concurrency)

        issue_label_text = ISSUE_LABEL_YML.read_text(encoding="utf-8")
        self.assertIn("workflowId: 'pr-readiness.yml'", issue_label_text)
        self.assertIn("workflowId: 'analyze_and_test.yml'", issue_label_text)
        self.assertIn("readinessRerunAction", issue_label_text)
        self.assertIn("reRunWorkflowFailedJobs", issue_label_text)

        docs_text = DOCS_SITE_YML.read_text(encoding="utf-8")
        flutter_surfaces = _extract_top_job(docs_text, "flutter-surfaces")
        self.assertNotIn("docs-flutter-pub", flutter_surfaces)
        self.assertNotIn("key: docs-flutter-sdk-", flutter_surfaces)
        self.assertNotIn("Restore Flutter SDK", flutter_surfaces)
        self.assertNotIn("Save Flutter SDK", flutter_surfaces)
        self.assertIn("key: pub-${{ runner.os }}-${{ hashFiles('pubspec.lock') }}", flutter_surfaces)
        self.assertIn("tools/docs_site/flutter_sdk.sha256", flutter_surfaces)
        self.assertIn("sha256sum --check --strict", flutter_surfaces)

        android_text = BUILD_ANDROID_YML.read_text(encoding="utf-8")
        self.assertNotIn("jlumbroso/free-disk-space", android_text)
        self.assertIn("/usr/local/lib/android", android_text)

    def test_upload_app_store_connect_has_no_caches_and_simulator_is_opt_in(self):
        text = UPLOAD_ASC_YML.read_text(encoding="utf-8")
        self.assertNotIn("actions/cache", text)
        dispatch = _extract_block(text, "workflow_dispatch:")
        options = _extract_block(_extract_block(dispatch, "inputs:"), "include_simulator:")
        self.assertIn("type: boolean", options)
        self.assertIn("default: false", options)
        for name in ("Build iOS Simulator app", "Verify and package iOS Simulator app",
                     "Preserve iOS Simulator app"):
            self.assertIn("if: ${{ inputs.include_simulator }}", _extract_block(text, f"- name: {name}"))
        for name in ("Build signed IPA", "Verify signed IPA", "Preserve IPA and dSYMs",
                     "Upload build to App Store Connect"):
            self.assertNotIn("if:", _extract_block(text, f"- name: {name}"))
        hashes = _extract_block(text, "- name: Record artifact hashes")
        self.assertIn("INCLUDE_SIMULATOR: ${{ inputs.include_simulator }}", hashes)
        script = textwrap.dedent(hashes.split("run: |\n", 1)[1]).replace(
            "${{ steps.metadata.outputs.version_name }}", "6.13.0",
        )
        stubs = 'xcodebuild() { echo "Xcode 26.6"; }\nshasum() { test -n "$3" && echo "hash $3"; }\n'
        for include in ("true", "false"):
            with self.subTest(include_simulator=include):
                result = subprocess.run(
                    ["bash", "-e", "-c", stubs + script],
                    env={**os.environ, "INCLUDE_SIMULATOR": include, "IPA_PATH": "/mock/store.ipa",
                         "SIMULATOR_PATH": "/mock/simulator.zip" if include == "true" else "",
                         "BUILD_NUMBER": "42", "GITHUB_STEP_SUMMARY": "/dev/stdout"},
                    capture_output=True, text=True, check=True,
                )
                self.assertIn("- Store: `store.ipa`", result.stdout)
                self.assertIn("hash /mock/store.ipa", result.stdout)
                self.assertEqual("- Simulator: `simulator.zip`" in result.stdout, include == "true")
                self.assertEqual("hash /mock/simulator.zip" in result.stdout, include == "true")

    def test_upload_app_store_connect_preflight_and_poll_wrap_upload(self):
        text = UPLOAD_ASC_YML.read_text(encoding="utf-8")
        names = (
            "Validate App Store Connect configuration",
            "Resolve release metadata",
            "Preflight App Store Connect API",
            "Select Xcode 26.6",
            "Upload build to App Store Connect",
            "Check App Store Connect processing",
            "Remove provisioning profile",
        )
        positions = [text.index(f"- name: {name}") for name in names]
        self.assertEqual(positions, sorted(positions))
        preflight = _extract_block(text, f"- name: {names[2]}")
        poll = _extract_block(text, f"- name: {names[5]}")
        for mode, step in (("preflight", preflight), ("poll", poll)):
            self.assertIn(f"run: node tools/ci/app_store_connect.mjs {mode}", step)
            self.assertNotIn("if:", step)
        self.assertIn("wait-for-processing: 'false'", _extract_block(text, f"- name: {names[4]}"))
        self.assertIn("if: always()", _extract_block(text, f"- name: {names[6]}"))
        host_checks = _extract_top_job(ANALYZE_YML.read_text(encoding="utf-8"), "host-checks")
        self.assertIn("node --test tools/testing/test_app_store_connect.mjs", host_checks)

    def test_isolated_integration_jobs_prepare_linux_build(self):
        analyze_text = ANALYZE_YML.read_text(encoding="utf-8")
        for job_id, script in (
            ("integration-regtest", "tools/local_regtest_integration.sh"),
            ("integration-payjoin", "tools/local_payjoin_integration.sh"),
        ):
            job = _extract_top_job(analyze_text, job_id)
            build_idx = job.find("fvm flutter build linux --debug --no-pub")
            script_idx = job.find(script)
            self.assertNotEqual(build_idx, -1, f"{job_id} must build Linux debug app before isolation")
            self.assertNotEqual(script_idx, -1, f"{job_id} must invoke {script}")
            self.assertLess(build_idx, script_idx, f"{job_id} must build Linux debug app before entering network isolation")


if __name__ == "__main__":
    unittest.main()
