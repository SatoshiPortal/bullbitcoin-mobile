import 'dart:async';

import 'package:ark/ark.dart';
import 'package:flutter/widgets.dart';

import 'ark_foreground_host.dart';
import 'presentation/ark_home_cubit.dart';

/// Rebuilds with what [host] observes of its open account, without opening one; null when there is none.
class ArkHomeObservation extends StatefulWidget {
  final ArkForegroundHost host;
  final Widget Function(BuildContext context, ArkSnapshot? snapshot) builder;
  const ArkHomeObservation({
    super.key,
    required this.host,
    required this.builder,
  });

  @override
  State<ArkHomeObservation> createState() => _ArkHomeObservationState();
}

class _ArkHomeObservationState extends State<ArkHomeObservation> {
  late ArkHomeCubit _owner;
  late StreamSubscription<Object?> _states;
  late StreamSubscription<void> _changes;

  void _listen() {
    final seen = widget.host.lastHomeObservation;
    final owner = ArkHomeCubit(widget.host.homeObservation, seen: seen);
    _owner = owner;
    _states = owner.stream.listen((_) {
      if (mounted) setState(() {});
    });
    _changes = widget.host.homeChanges.listen(
      (_) => unawaited(owner.load(keep: true)),
    );
    unawaited(owner.load(keep: seen != null));
  }

  void _stop() {
    unawaited(_states.cancel());
    unawaited(_changes.cancel());
    unawaited(_owner.close());
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(ArkHomeObservation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.host, widget.host)) {
      _stop();
      _listen();
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _owner.state);
}
