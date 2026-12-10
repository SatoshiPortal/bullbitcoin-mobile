/// Manifest ids the desktop tier frames and the web tier cannot.
///
/// The web build publishes the atlas as static HTML, so a frame that reaches
/// an app feature package (drift, sqlite or the Rust bridge) cannot ship there.
/// Those are the only ids whose placeholder may point at `make atlas-run`;
/// every other entry says it has no frame yet, because the desktop build shows
/// the same placeholder.
///
/// Empty today: every framed page compiles for the browser.
/// `test/atlas_frames_test.dart` fails when this list and the desktop tier
/// disagree, so the hint cannot drift into a lie.
const Set<String> atlasDesktopOnlyFrameIds = <String>{};
