import 'package:primitives/primitives.dart' show RegtestProfile;

/// What an exchange web page may do when a server asks for the regtest login.
enum RegtestLoginAnswer { give, notOurs, refused }

/// Decides who gets the regtest login in one web view: only the regtest
/// exchange's own sites. The parts of a page can ask at the same time, but one
/// that keeps asking has refused the login, and answering again would never
/// end.
final class RegtestLoginAnswers {
  static const _maxPerPage = 3;

  int _given = 0;

  RegtestLoginAnswer answer(String host) {
    if (!RegtestProfile.isBehindLogin(Uri(scheme: 'https', host: host))) {
      return RegtestLoginAnswer.notOurs;
    }
    return ++_given > _maxPerPage
        ? RegtestLoginAnswer.refused
        : RegtestLoginAnswer.give;
  }

  /// A page loaded, so its server took the login.
  void pageLoaded() => _given = 0;
}
