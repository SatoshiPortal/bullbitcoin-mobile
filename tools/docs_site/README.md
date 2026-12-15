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

The documentation site URL is <https://satoshiportal.github.io/bullbitcoin-mobile/>. The [Documentation Site workflow](../../.github/workflows/docs-site.yml) builds all pull requests to `develop` without deploying, so it catches broken links when a tracked file moves even if its referring Markdown did not change.

Every push to `develop` requests a build, but production does not publish every intermediate revision. The running workflow is not canceled; a new run replaces the pending run. Each production build checks out the current `develop` head after acquiring the workflow slot, and its links point to that checked-out SHA. Before publishing, the deploy job checks that the artifact's SHA is still the head of `develop`. A stale first attempt is skipped; a stale rerun fails and instructs the maintainer to start a manual dispatch on `develop`.

A deploy-only rerun uses the artifact named by the successful build; a full rerun uploads a new artifact for its attempt. Once the artifact expires (one day by default), start a new manual dispatch on `develop` instead. Manual dispatch is available only once the workflow exists on the default branch.

Do not rerun only the deploy job while a production run is pending: it can replace that pending run without rebuilding the current head. Start a full rerun or a new manual dispatch instead. The stale-rerun failure also applies to a full rerun if `develop` advances during its build.

### Maintainer cutover

1. In **Settings → Environments → github-pages**, allow deployments only from the `develop` branch, with no tag rules.
2. Just before merging the deployment workflow, set **Settings → Pages → Build and deployment → Source** to **GitHub Actions** and remove the custom domain `wallet.bullbitcoin.com`.
3. After merging, check that the Pages URL serves the expected SHA on the home page and open a nested chapter and the search page. If the current revision was not published, start a new dispatch on `develop` once manual dispatch is available.

## Flutter surfaces

Production publishes the Atlas and Widgetbook Catalogue. The workflow selects one commit, builds both surfaces with the locked Flutter SDK, then passes their paired artifact to the site assembler. Pull requests always build the Markdown site; the Flutter job runs only for changes that can affect the bundles. A skipped Flutter job omits both navigation links and search cards. A failed required build stops assembly.

For a local build, prepare the locked workspace and translations with `make deps translations`. Build with `make atlas-web-site catalogue-web SITE_REVISION=<commit> SITE_BASE_PATH=/bullbitcoin-mobile/` on a clean checkout of that commit. Put the two `build/web` directories in one artifact directory as `atlas/` and `catalogue/`, with the full checkout SHA in `sha.txt`, then pass `--flutter-bundles <directory>` to the docs generator. It rejects missing bundles, a mismatched commit, and mismatched Flutter base URLs. The catalogue compiles its committed registry without code generation; the existing application CI checks its freshness after workspace code generation.

The stable entry URLs read an uncached release pointer before loading Flutter. All Flutter resources are served from the selected SHA directory, without a service worker. The shared Flutter bootstrap directs the font fallback service at a non-network URL: glyphs absent from the bundled fonts may render as missing, but do not trigger CDN requests or local HTTP 404s. Navigate again or reload after deployment if a tab still holds the previous version; old bundles are not retained. Pagefind indexes the Atlas manifest entries and mounted Widgetbook cases, but not the Flutter app shells. The catalogue inventory reads the literal registered tree and the literal directories in `BullUiCatalogue.build`; it fails rather than guessing when that declaration becomes dynamic.

## Publishing and link policy

- Chapter Markdown is passed to mdBook unchanged. Its default preprocessors (including `links`) and print page are disabled. The root README is `docs/index.html`; the root `SUMMARY.md` is reserved for the generated table of contents.
- The rendered DOM maps chapter references to local pages, copies allowlisted local images by Git blob, and points other committed file and directory references at the exact GitHub revision. Missing local targets and ambiguous or missing anchors fail the build. External URLs are not fetched.
- Query strings and fragments present in rendered URLs are preserved. The build rejects Markdown link destinations such as `guide.md?q=1#heading` because mdBook would silently discard the query and fragment. Use `guide.html?q=1#heading` instead. A committed `.html` file that would mask a chapter link is also rejected.
- The builder holds an exclusive `flock` on a stable sibling lock file from snapshot selection through publication and cleanup. Competing builds for the same output fail without staging. The lock file stays in place, but the kernel releases the lock when the descriptor closes, including after a crash.
- The builder switches the complete, checked, indexed site into place with one `renameat2` operation: `RENAME_NOREPLACE` for the first publication and `RENAME_EXCHANGE` to replace an existing marked directory. There is no symlink indirection or moment when an existing site is absent. Unmarked destinations and symlink ancestors are refused. A failed build does not erase the previous site.
- Build only trusted revisions: Markdown can contain raw HTML and the site ships JavaScript from the selected commit.

## Database schemas

Open **Database schemas** in the documentation sidebar. The explorer generates Markdown only in the build staging area. It reads the latest committed Drift JSON export (format 1.3.0) by numeric schema revision; it does not run code generation. Older migration fixtures stay untouched.

Update [`databases.json`](databases.json) when a production database, export directory, or documented relationship changes. The tool parses candidate Dart files from the selected commit to inventory class annotations, without resolving imports. Each database uses the package name from its owning `pubspec.yaml`. The manifest records storage locations, encryption, the historical legacy cutover, and logical references that the exports cannot describe. Each reference names a committed evidence file, optionally a supporting file, and distinguishes established uses from inferred correspondences. `PricerDatabase` has no export because it is a disposable cache.

## Pinned tools

mdBook 0.5.4, Pagefind 1.6.0 and Mermaid 11.17.2 are pinned in [`pinned_tools.dart`](lib/src/pinned_tools.dart). The downloads and cached binaries are SHA-256 checked. Mermaid is loaded through mdBook's `additional-js`; Node is not needed. When upgrading a pin, update the URL and digests together and run both checks.
