# BULL Developer Docs Site

This isolated Dart CLI builds a static site from committed repository Markdown with mdBook and indexes it with Pagefind. It targets x86-64 Linux with glibc and a filesystem supporting `renameat2`.

```sh
make docs-site-deps
make docs-site
make docs-site DOCS_SITE_ARGS="--sha HEAD --base-path / --out build/local-docs"
make docs-site-check
make docs-site-e2e
```

`--sha` accepts a Git revision and defaults to `HEAD`. The revision must contain the site assets and fonts. Neither a dirty checkout nor untracked files affect the built content. `--base-path` defaults to `/bullbitcoin-mobile/`; use `/` to host at the web server root. `--out` defaults to `build/docs_site`. `--cache-dir` overrides the pinned tool cache (`$XDG_CACHE_HOME/bull_docs_site` or `~/.cache/bull_docs_site`). `--repo-root` defaults to the current directory.

`docs-site-check` uses the existing pub cache without network access. On a cold machine, populate that cache with `docs-site-deps`. `docs-site-e2e` can download the pinned tools, builds outside the normal output directory, and serves a small fixture on an ephemeral loopback port. Set `DOCS_SITE_SHA` to test a specific commit.

## GitHub Pages

The documentation site URL is <https://satoshiportal.github.io/bullbitcoin-mobile/>. The [Documentation Site workflow](../../.github/workflows/docs-site.yml) builds documentation changes in pull requests to `develop` without deploying. Every `develop` push builds and deploys its own revision, including changes to files that the site links to.

Deployment requires the repository's Pages source to be **GitHub Actions** and the `github-pages` environment to allow deployments from `develop`. Manual dispatch requires the workflow to exist on the default branch, and deploys only when run for `develop`.

## Publishing and link policy

- Chapter Markdown is passed to mdBook unchanged. Its default preprocessors (including `links`) and print page are disabled. The root README is `docs/index.html`; the root `SUMMARY.md` is reserved for the generated table of contents.
- The rendered DOM maps chapter references to local pages, copies allowlisted local images by Git blob, and points other committed file and directory references at the exact GitHub revision. Missing local targets and ambiguous or missing anchors fail the build. External URLs are not fetched.
- Query strings and fragments present in rendered URLs are preserved. The build rejects Markdown link destinations such as `guide.md?q=1#heading` because mdBook would silently discard the query and fragment. Use `guide.html?q=1#heading` instead. A committed `.html` file that would mask a chapter link is also rejected.
- The builder holds an exclusive `flock` on a stable sibling lock file from snapshot selection through publication and cleanup. Competing builds for the same output fail without staging. The lock file stays in place, but the kernel releases the lock when the descriptor closes, including after a crash.
- The builder switches the complete, checked, indexed site into place with one `renameat2` operation: `RENAME_NOREPLACE` for the first publication and `RENAME_EXCHANGE` to replace an existing marked directory. There is no symlink indirection or moment when an existing site is absent. Unmarked destinations and symlink ancestors are refused. A failed build does not erase the previous site.
- Build only trusted revisions: Markdown can contain raw HTML and the site ships JavaScript from the selected commit.

## Pinned tools

mdBook 0.5.4, Pagefind 1.6.0 and Mermaid 11.17.2 are pinned in [`pinned_tools.dart`](lib/src/pinned_tools.dart). The downloads and cached binaries are SHA-256 checked. Mermaid is loaded through mdBook's `additional-js`; Node is not needed. When upgrading a pin, update the URL and digests together and run both checks.
