import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart' show FocusScope, ModalRoute;
import 'package:electrum/electrum.dart'
    show ElectrumServerUrl, ElectrumUrlParser;
import 'package:mempool/mempool.dart' show MempoolUrlParser;
import 'package:primitives/primitives.dart' show BitcoinNetwork, Err;
import 'package:wizard/src/domain/usecase/probe_wizard_server_usecase.dart';
import 'package:wizard/src/domain/wizard_failure.dart';
import 'package:wizard/src/presentation/wizard_server_probe_failure_l10n.dart';
import 'package:wizard/src/wizard_localizations_context.dart';

/// What the user typed, or why it was refused.
sealed class _Parsed {
  const _Parsed();
}

final class _Accepted extends _Parsed {
  const _Accepted(this.address, this.enableSsl, this.onion);
  final String address;
  final bool enableSsl;
  final bool onion;
}

final class _Rejected extends _Parsed {
  const _Rejected(this.empty);
  final bool empty;
}

/// `w-privacy-net` → custom server: collects the address of an Electrum or
/// mempool server while the app has no database yet.
///
/// Clearnet addresses are checked before staging. Onion addresses are checked
/// only for syntax because the wizard does not start Tor.
class WizardServerSheet extends StatefulWidget {
  const WizardServerSheet({
    super.key,
    required this.title,
    required this.hint,
    required this.electrum,
    required this.network,
    required this.probe,
    this.initial,
    this.initialEnableSsl,
  });

  final String title;
  final String hint;

  /// Electrum addresses carry a `:port` and an SSL suffix convention, mempool
  /// addresses carry a scheme; each is parsed by its own runtime parser.
  final bool electrum;
  final BitcoinNetwork network;
  final WizardServerProbe probe;

  /// Address already chosen, shown when the sheet is reopened.
  ///
  /// It is the normalized address, so it no longer carries the TLS choice
  /// (`:s` / `:t` suffix or scheme): [initialEnableSsl] carries it back.
  final String? initial;
  final bool? initialEnableSsl;

  @override
  State<WizardServerSheet> createState() => _WizardServerSheetState();
}

class _WizardServerSheetState extends State<WizardServerSheet> {
  // The field is controlled: the state owns the text and the parsed form of
  // that same text, so a rebuild never falls back to the initial address.
  late String _value = widget.initial ?? '';
  late _Parsed _parsed = _parseInput(_value);

  /// A pristine empty field is not an error yet: the message only appears
  /// once the user has typed, or tried to save.
  bool _edited = false;
  bool _checking = false;
  WizardServerProbeFailure? _failure;

  // Base32 of a 32-byte key, a 2-byte checksum and the version byte 0x03.
  // Check only the spelling and encoded version; Tor verifies the address.
  static final _v3Onion = RegExp(r'^[a-z2-7]{54}[aiqy]d\.onion$');

  /// Re-parsing the stored address would re-derive TLS from a normalized form
  /// that no longer carries it, so an unchanged address keeps the flag it was
  /// saved with.
  _Parsed _parseInput(String input) {
    final initial = widget.initial;
    if (input.trim().isEmpty) return const _Rejected(true);
    final parsed = widget.electrum
        ? switch (ElectrumUrlParser.tryParse(input.trim().toLowerCase())) {
            (:final cleanUrl, :final enableSsl, sslExplicit: _) => (
              cleanUrl: cleanUrl,
              enableSsl: enableSsl,
            ),
            null => null,
          }
        : MempoolUrlParser.tryParse(input);
    if (parsed == null) return const _Rejected(false);
    final uri = Uri.tryParse('tcp://${parsed.cleanUrl}');
    if (uri == null ||
        (widget.electrum && !uri.hasPort) ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      return const _Rejected(false);
    }
    final host = uri.host.replaceFirst(RegExp(r'\.$'), '');
    final onion = ElectrumServerUrl.isOnionHost(host);
    if (onion && !_v3Onion.hasMatch(host)) return const _Rejected(false);
    final previousSsl = initial != null && input.trim() == initial.trim()
        ? widget.initialEnableSsl
        : null;
    // Keep the entered TLS choice, but normalize a trailing root dot on an
    // onion host so the owners agree on its transport after initialization.
    final address = onion
        ? (uri.hasPort ? '$host:${uri.port}' : host)
        : parsed.cleanUrl;
    // The wizard recognizes case-insensitive onion hosts after URI
    // normalization. For Electrum, only an explicit :s opts those into TLS.
    final enableSsl = widget.electrum && onion
        ? input.trim().toLowerCase().endsWith(':s')
        : parsed.enableSsl;
    return _Accepted(address, previousSsl ?? enableSsl, onion);
  }

  void _changed(String value) => setState(() {
    _value = value;
    _edited = true;
    _parsed = _parseInput(value);
    _failure = null;
  });

  Future<void> _save() async {
    if (_checking) return;
    if (_parsed case _Accepted(
      :final address,
      :final enableSsl,
      :final onion,
    )) {
      if (!onion) {
        final route = ModalRoute.of(context);
        FocusScope.of(context).unfocus();
        setState(() {
          _checking = true;
          _failure = null;
        });
        final result = await widget.probe(
          address: address,
          enableSsl: enableSsl,
          network: widget.network,
        );
        // A route is no longer current as soon as it is popped, even while
        // the reverse animation leaves its widget mounted.
        if (!mounted || route?.isCurrent != true) return;
        if (result case Err(:final failure)) {
          setState(() {
            _checking = false;
            _failure = failure;
          });
          return;
        }
      }
      Navigator.of(context).pop((url: address, enableSsl: enableSsl));
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = context.loc;
    final colors = context.bull;
    final error = switch (_parsed) {
      _Accepted() => _failure?.toTranslated(context, electrum: widget.electrum),
      _Rejected() when !_edited => null,
      _Rejected(:final empty) =>
        empty ? loc.wizardServerUrlEmpty : loc.wizardServerUrlInvalid,
    };
    return BullSheetContent(
      title: widget.title,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Gap(BullSpacing.xs),
          BullInputText(
            semanticLabel: loc.wizardServerSheetHint,
            hint: widget.hint,
            value: _value,
            onChanged: _changed,
            disabled: _checking,
            autocorrect: false,
            enableSuggestions: false,
          ),
          if (error != null) ...[
            const Gap(BullSpacing.xs),
            // Announce the error without moving focus from the field.
            Semantics(
              liveRegion: true,
              child: BullText(
                error,
                role: BullTextRole.caption,
                color: colors.primaryText,
              ),
            ),
          ],
        ],
      ),
      footer: Padding(
        padding: const EdgeInsets.only(top: BullSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_checking) ...[
              const BullFadingLinearProgress(trigger: true),
              const Gap(BullSpacing.xs),
            ],
            Semantics(
              liveRegion: _checking,
              child: BullButton.primary(
                label: _checking
                    ? loc.wizardServerChecking
                    : loc.wizardSaveButton,
                uppercase: true,
                onPressed: _parsed is _Accepted && !_checking ? _save : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
