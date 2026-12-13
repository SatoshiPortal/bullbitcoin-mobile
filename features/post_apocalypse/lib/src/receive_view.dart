import 'dart:async';

import 'package:bull_ui/bull_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:primitives/primitives.dart';

import 'domain/post_apocalypse_failure.dart';
import 'post_apocalypse.dart';
import 'post_apocalypse_l10n.dart';
import 'post_apocalypse_scaffold.dart';

/// Receive screen showing a fresh Post-Apocalypse address and QR code.
class PostApocalypseReceiveView extends StatefulWidget {
  const PostApocalypseReceiveView({super.key, required this.facade});

  final PostApocalypse facade;

  @override
  State<PostApocalypseReceiveView> createState() =>
      _PostApocalypseReceiveViewState();
}

class _PostApocalypseReceiveViewState extends State<PostApocalypseReceiveView> {
  String? _address;
  PostApocalypseFailure? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAddress());
  }

  Future<void> _loadAddress() async {
    final result = await widget.facade.wallet();
    if (!mounted) return;
    switch (result) {
      case Err(:final failure):
        setState(() => _error = failure);
      case Ok(:final value):
        try {
          final addr = await value.nextAddress();
          if (!mounted) return;
          setState(() {
            _address = addr;
            _error = null;
          });
        } on Exception {
          if (!mounted) return;
          setState(() => _error = const PostApocalypseStorageFailure());
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.paLoc;
    final addr = _address;
    final error = _error;
    final Widget body;
    if (addr != null) {
      body = SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: .stretch,
          children: [
            Center(
              child: BullQrCode(
                data: addr,
                size: 220,
                semanticsLabel: l.receiveTitle,
              ),
            ),
            const Gap(24),
            BullCopyField(
              text: addr,
              copyLabel: l.copyAddress,
              copiedMessage: l.copiedMessage,
            ),
          ],
        ),
      );
    } else if (error != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: PostApocalypseErrorText(context.errText(error)),
        ),
      );
    } else {
      body = const Center(child: CircularProgressIndicator());
    }
    return PostApocalypseScaffold(title: l.receiveTitle, body: body);
  }
}
