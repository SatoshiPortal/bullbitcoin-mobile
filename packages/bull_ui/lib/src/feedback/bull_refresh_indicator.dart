import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:bull_ui/src/animations/bull_refresh_mark.dart';
import 'package:bull_ui/src/feedback/bull_fading_linear_progress.dart';
import 'package:bull_ui/src/feedback/bull_refresh_scope.dart';
import 'package:bull_ui/src/theme/bull_tokens.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

part 'bull_pullable_body.dart';

enum _RefreshPresentation { gap, line, none }

const _refreshLineHeight = BullFadingLinearProgress.defaultHeight;

/// Anchors a descendant indicator's line to the bottom of its separate chrome.
class BullRefreshLineAnchor extends StatefulWidget {
  final Widget Function(Widget line) builder;

  const BullRefreshLineAnchor({super.key, required this.builder});

  /// Places [line] just below [bar] without extending the bar's layout.
  static Widget below(Widget bar, Widget line) => Stack(
    clipBehavior: Clip.none,
    children: [
      bar,
      Positioned(bottom: -_refreshLineHeight, left: 0, right: 0, child: line),
    ],
  );

  @override
  State<BullRefreshLineAnchor> createState() => _BullRefreshLineAnchorState();
}

class _BullRefreshLineAnchorState extends State<BullRefreshLineAnchor> {
  final _dock = _RefreshLineDock();

  @override
  void dispose() {
    _dock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _RefreshLineAnchor(
    dock: _dock,
    child: widget.builder(
      ValueListenableBuilder(
        valueListenable: _dock,
        builder: (_, entry, _) => entry == null
            ? const SizedBox.shrink()
            : SizedBox(
                key: const ValueKey('bull-refresh-progress'),
                child: entry.line,
              ),
      ),
    ),
  );
}

class _RefreshLineAnchor extends InheritedWidget {
  final _RefreshLineDock dock;

  const _RefreshLineAnchor({required this.dock, required super.child});

  @override
  bool updateShouldNotify(_RefreshLineAnchor oldWidget) =>
      dock != oldWidget.dock;
}

class _RefreshLineDock extends ValueNotifier<({Object owner, Widget line})?> {
  var _disposed = false;

  _RefreshLineDock() : super(null);

  void place(Object owner, Widget line) {
    if (!_disposed) value = (owner: owner, line: line);
  }

  void clear(Object owner) {
    if (!_disposed && identical(value?.owner, owner)) value = null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Pull-to-refresh feedback for a single scrollable filling the viewport.
///
/// The mark occupies temporary space above the content, or below the header
/// when a slow plane is supplied by `BullPullableBody`.
class BullRefreshIndicator extends StatefulWidget {
  final RefreshCallback onRefresh;

  /// Whether to draw the thin progress line alongside the animated mark.
  final bool showProgress;

  /// Whether the progress line fades in when a refresh starts.
  final bool fadeInProgress;

  final Widget child;

  /// Overrides the default contrasting ink when the gap has a custom backdrop.
  final Color? markColor;

  final Widget? _slowPlane;

  /// Selects scroll notifications, matching the outer viewport by default.
  final ScrollNotificationPredicate notificationPredicate;

  /// Reports each transition, including `null` when the indicator is idle.
  final ValueChanged<RefreshIndicatorStatus?>? onStatusChange;

  const BullRefreshIndicator({
    super.key,
    required this.onRefresh,
    this.showProgress = true,
    this.fadeInProgress = true,
    required this.child,
    this.markColor,
    this.notificationPredicate = defaultScrollNotificationPredicate,
    this.onStatusChange,
  }) : _slowPlane = null;

  const BullRefreshIndicator._forPullableBody(
    this._slowPlane, {
    super.key,
    required this.onRefresh,
    required this.showProgress,
    required this.child,
    required this.markColor,
  }) : notificationPredicate = defaultScrollNotificationPredicate,
       fadeInProgress = true,
       onStatusChange = null;

  /// Lets the pull line take precedence over sibling fading progress bars.
  static Widget shareProgress({required Widget child}) =>
      BullRefreshScope.share(child: child);

  @override
  BullRefreshIndicatorState createState() => BullRefreshIndicatorState();
}

class BullRefreshIndicatorState extends State<BullRefreshIndicator>
    with SingleTickerProviderStateMixin {
  /// The minimum visual refresh period, separate from the callback's lifetime.
  static const minimumVisibleDuration = BullRefreshMark.loopDuration;

  static const _armDistance = 80.0;
  static const _disarmDistance = 64.0;
  static const _holdDistance = 60.0;
  static const _rubber = .55;
  static const _snapTime = Duration(milliseconds: 72);
  static const _recomposeTime = Duration(milliseconds: 100);
  static const _lineFadeTime = Duration(milliseconds: 1000);
  static const _lineSpacing = 8.0;
  static final _springDescription = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 380,
    ratio: .9,
  );

  late final Ticker _ticker;
  final _markFrame = ValueNotifier(0);
  late ScrollBehavior _scrollBehavior;
  RefreshIndicatorStatus? _status;
  Completer<void>? _pending;
  BullRefreshActivity? _sharedActivity;
  _RefreshLineDock? _lineDock;
  late String _lineLabel;
  SpringSimulation? _spring;
  Duration _lastTick = Duration.zero;
  Duration _phaseAge = Duration.zero;
  Duration _springAge = Duration.zero;
  var _reducedMotion = false;
  var _closing = false;
  var _lineFading = false;
  var _lineBuiltActive = false;
  bool? _atLeadingEdge;
  var _presentation = _RefreshPresentation.gap;
  var _offset = 0.0;
  var _raw = 0.0;
  var _viewport = 1.0;
  var _nativePull = 0.0;
  var _springTarget = 0.0;
  var _velocity = 0.0;
  var _dragGeneration = 0;
  Duration? _dragTime;
  BuildContext? _pullSource;
  AxisDirection _direction = AxisDirection.down;
  BullRefreshInk _terminalInk = BullRefreshMark.solid;

  bool get _pulling =>
      _status == RefreshIndicatorStatus.drag ||
      _status == RefreshIndicatorStatus.armed;

  bool get _markAtRefresh =>
      _status == RefreshIndicatorStatus.snap ||
      _status == RefreshIndicatorStatus.refresh;

  bool get _lineTriggered =>
      _pending != null && _presentation != _RefreshPresentation.none;

  bool get _showGap => _presentation == _RefreshPresentation.gap;

  bool get _ownsProgress =>
      widget.showProgress && (_lineTriggered || _lineFading);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lineLabel = MaterialLocalizations.of(context)
        .refreshIndicatorSemanticLabel;
    final dock = context
        .dependOnInheritedWidgetOfExactType<_RefreshLineAnchor>()
        ?.dock;
    if (_lineDock != dock) {
      final previous = _lineDock;
      _lineDock = dock;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (previous != _lineDock) previous?.clear(this);
        if (mounted) _publishLine();
      });
    }
    final shared = BullRefreshScope.of(context)?.sharedActivity;
    if (_sharedActivity != shared) {
      final previous = _sharedActivity;
      _sharedActivity = shared;
      if (_ownsProgress) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (previous != _sharedActivity) previous?.setActive(this, false);
          if (mounted) _sharedActivity?.setActive(this, _ownsProgress);
        });
      }
    }
    final behavior = ScrollConfiguration.of(context);
    _scrollBehavior = behavior.copyWith(
      dragDevices: {
        ...behavior.dragDevices,
        PointerDeviceKind.mouse,
        PointerDeviceKind.unknown,
      },
      physics: const AlwaysScrollableScrollPhysics().applyTo(
        behavior.getScrollPhysics(context),
      ),
    );
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion != _reducedMotion) {
      _reducedMotion = reducedMotion;
      _syncTicker();
    }
  }

  @override
  void didUpdateWidget(BullRefreshIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showProgress != oldWidget.showProgress) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _sharedActivity?.setActive(this, _ownsProgress);
          _publishLine();
        }
      });
    }
  }

  @override
  void dispose() {
    final shared = _sharedActivity;
    final dock = _lineDock;
    if (shared != null || dock != null) {
      // The page can outlive a scroll body removed during its build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        shared?.setActive(this, false);
        dock?.clear(this);
      });
    }
    _ticker.dispose();
    _markFrame.dispose();
    if (_pending case final pending? when !pending.isCompleted) {
      pending.complete();
    }
    _pending = null;
    super.dispose();
  }

  /// Starts a refresh without a gesture. Calls share the same future while
  /// work is pending, not while the completed work's visual hold plays out.
  /// Away from the leading edge, only the progress line is shown, if enabled.
  /// Set [showFeedback] to false when the screen already reports refresh work.
  /// With animations enabled, the callback waits for the entrance animation,
  /// so a disabled [TickerMode] delays the start until the ticker is unmuted.
  /// Disposing the indicator releases callers without cancelling their work.
  Future<void> show({bool showFeedback = true}) {
    if (!mounted) return Future<void>.value();
    final presentation = !showFeedback
        ? _RefreshPresentation.none
        : _atLeadingEdge != false
        ? _RefreshPresentation.gap
        : _RefreshPresentation.line;
    return _startRefresh(0, presentation);
  }

  /// Starts a programmatic refresh from a callback that does not await work.
  /// Reports refresh errors to [FlutterError] instead of returning them.
  void requestRefresh() => _reportRefreshErrors(show());

  Future<void> _startRefresh(
    double velocity,
    _RefreshPresentation presentation,
  ) {
    if (_pending case final pending?) return pending.future;
    final completion = Completer<void>();
    _pending = completion;
    _closing = false;
    _lineBuiltActive = false;
    _lineFading = false;
    _presentation = presentation;
    if (!_showGap) _offset = 0;
    _springTo(_showGap ? _holdDistance : 0, velocity);
    _setStatus(RefreshIndicatorStatus.snap);
    if (_reducedMotion) _enterRefresh();
    _syncTicker();
    return completion.future;
  }

  void _enterRefresh() {
    if (_pending case final completion?) {
      _setStatus(RefreshIndicatorStatus.refresh);
      unawaited(_performRefresh(completion));
    }
  }

  Future<void> _performRefresh(Completer<void> completion) async {
    try {
      await widget.onRefresh();
      if (!completion.isCompleted) completion.complete();
    } catch (error, stack) {
      if (!completion.isCompleted) completion.completeError(error, stack);
    } finally {
      if (mounted && identical(_pending, completion)) {
        setState(() {
          _pending = null;
          _lineFading = widget.showProgress && _lineBuiltActive;
        });
        _sharedActivity?.setActive(this, _ownsProgress);
        _publishLine();
        // The line starts fading when work completes; only the mark waits for
        // one full loop, with no wait in reduced motion.
        _finishWhenVisible();
        _syncTicker();
      }
    }
  }

  void _finishWhenVisible() {
    if (_status != RefreshIndicatorStatus.refresh || _pending != null) {
      return;
    }
    if (_presentation == _RefreshPresentation.none) {
      _setStatus(null);
      return;
    }
    if (!_reducedMotion && _phaseAge < minimumVisibleDuration) {
      return;
    }
    _terminalInk = _ink;
    _setStatus(RefreshIndicatorStatus.done);
    if (_reducedMotion && _status == RefreshIndicatorStatus.done) {
      _closeGap(0);
      if (!widget.showProgress) _setStatus(null);
    }
  }

  void _closeGap(double velocity) {
    _closing = true;
    // Preserve the mark's established exit geometry as the gap closes.
    final lineFootprint = _showGap && widget.showProgress
        ? _refreshLineHeight / (widget._slowPlane == null ? 1 : .75)
        : 0.0;
    _springTo(lineFootprint, velocity);
  }

  void _lineHidden() {
    if (!_lineFading) return;
    setState(() => _lineFading = false);
    _sharedActivity?.setActive(this, _ownsProgress);
    _publishLine();
  }

  void _reportRefreshErrors(Future<void> work) {
    unawaited(
      work.catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'bull_ui',
          ),
        );
      }),
    );
  }

  void _setStatus(RefreshIndicatorStatus? status) {
    if (_status == status) {
      setState(() {});
      return;
    }
    setState(() {
      _status = status;
      _phaseAge = Duration.zero;
    });
    _sharedActivity?.setActive(this, _ownsProgress);
    _publishLine();
    widget.onStatusChange?.call(status);
  }

  void _publishLine() {
    final dock = _lineDock;
    if (dock == null) return;
    if (_ownsProgress) {
      dock.place(this, _progressLine(_lineLabel));
    } else {
      dock.clear(this);
    }
  }

  void _springTo(double target, double velocity) {
    _springAge = Duration.zero;
    _springTarget = target;
    if (_reducedMotion || (_offset == target && velocity == 0)) {
      _offset = target;
      _spring = null;
    } else {
      _spring = SpringSimulation(
        _springDescription,
        _offset,
        target,
        velocity,
        tolerance: const Tolerance(distance: .4, velocity: 6),
        snapToEnd: true,
      );
    }
  }

  void _syncTicker() {
    final active =
        _spring != null ||
        _status == RefreshIndicatorStatus.snap ||
        _status == RefreshIndicatorStatus.done ||
        (_status == RefreshIndicatorStatus.refresh &&
            (!_reducedMotion || _pending == null));
    if (active && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    } else if (!active && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _tick(Duration elapsed) {
    final previousOffset = _offset;
    final previousInk = _ink;
    final step = elapsed - _lastTick;
    _lastTick = elapsed;
    _phaseAge += step;
    _springAge += step;
    if (_spring case final spring?) {
      final seconds = _springAge.inMicroseconds / 1e6;
      if (_reducedMotion || spring.isDone(seconds)) {
        _offset = _springTarget;
        _spring = null;
      } else {
        _offset = math.max(0, spring.x(seconds));
      }
    }
    if (_status == RefreshIndicatorStatus.snap &&
        (_reducedMotion || _phaseAge >= _snapTime)) {
      _enterRefresh();
    } else if (_status == RefreshIndicatorStatus.refresh) {
      _finishWhenVisible();
    } else if (_status == RefreshIndicatorStatus.done &&
        !_closing &&
        (_reducedMotion || _phaseAge >= _recomposeTime)) {
      final velocity = _spring?.dx(_springAge.inMicroseconds / 1e6) ?? 0;
      _closeGap(velocity);
    }
    if (_spring == null &&
        (_status == RefreshIndicatorStatus.canceled ||
            (_status == RefreshIndicatorStatus.done &&
                _closing &&
                (!widget.showProgress || _phaseAge >= _lineFadeTime)))) {
      _offset = 0;
      _setStatus(null);
    } else if (_offset != previousOffset) {
      setState(() {});
    } else if (_ink != previousInk) {
      // Facet changes only affect the mark, not the viewport or semantics.
      _markFrame.value++;
    }
    _syncTicker();
  }

  // Unlike Material's indicator, arming is based on rubber-band displacement
  // in dp and can be reversed. On bouncing scrollables the first ballistic
  // update signals release; ScrollEnd is only sent after the rebound.
  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical ||
        !widget.notificationPredicate(notification)) {
      return false;
    }
    final down = metrics.axisDirection == AxisDirection.down;
    final directionSign = down ? -1.0 : 1.0;
    final atLeadingEdge = _recordLeadingEdge(metrics);
    final outside = math.max(
      0.0,
      down
          ? metrics.minScrollExtent - metrics.pixels
          : metrics.pixels - metrics.maxScrollExtent,
    );
    if (_pending == null && !_pulling && atLeadingEdge) {
      switch (notification) {
        case ScrollStartNotification(dragDetails: final details?):
          _beginPull(notification, details.sourceTimeStamp, outside);
          return false;
        case ScrollUpdateNotification(
              dragDetails: final details?,
              :final scrollDelta,
            )
            when (scrollDelta ?? 0) * directionSign > 0:
          // The drag crossed the edge; the update below counts only the
          // bounce portion, relative to zero prior overscroll.
          _beginPull(notification, details.sourceTimeStamp, 0);
        case OverscrollNotification(
              dragDetails: final details?,
              :final overscroll,
            )
            when overscroll * directionSign > 0:
          _beginPull(notification, details.sourceTimeStamp, outside);
        default:
          break;
      }
    }
    if (!identical(_pullSource, notification.context) ||
        metrics.axisDirection != _direction ||
        _pullSource == null) {
      return false;
    }

    switch (notification) {
      case OverscrollNotification(:final dragDetails, :final overscroll):
        if (_pulling) {
          if (dragDetails case final details?) {
            _move(directionSign * overscroll, details);
          } else {
            _releaseAfterPointerDispatch();
          }
        }
      case ScrollUpdateNotification(:final dragDetails, :final scrollDelta):
        final previousOutside = _nativePull;
        _nativePull = outside;
        if (_pulling && dragDetails != null) {
          if (outside > 0 || previousOutside > 0) {
            // Bouncing physics has already applied friction to scrollDelta.
            // Use the input delta, restricted to the portion outside the edge.
            final moved = (scrollDelta ?? 0).abs();
            final edgeDelta = outside - previousOutside;
            final portion = moved == 0
                ? 0.0
                : (edgeDelta.abs() / moved).clamp(0.0, 1.0);
            final input = dragDetails.primaryDelta ?? dragDetails.delta.dy;
            _move(input == 0 ? edgeDelta : input * portion, dragDetails);
            if (outside == 0) {
              _raw = 0;
              _move(0, dragDetails);
            }
          } else {
            // With clamping physics an in-list update cannot add pull. Only
            // overscroll can do that. Movement away from the edge can still
            // spend existing pull so reversing disarms the gesture smoothly.
            final distance = directionSign * (scrollDelta ?? 0);
            if (distance < 0 && _raw > 0) _move(distance, dragDetails);
          }
        } else if (_pulling) {
          _releaseAfterPointerDispatch();
        } else if (outside != previousOutside) {
          setState(() {});
        }
      case ScrollEndNotification(:final dragDetails):
        _nativePull = outside;
        if (_pulling) {
          if (dragDetails case final details?) {
            _release(details.primaryVelocity ?? _velocity);
          } else {
            _releaseAfterPointerDispatch();
          }
        }
        if (outside == 0) _pullSource = null;
      default:
        break;
    }
    return false;
  }

  void _beginPull(
    ScrollNotification notification,
    Duration? timestamp,
    double outside,
  ) {
    _pullSource = notification.context;
    _presentation = _RefreshPresentation.gap;
    _dragGeneration++;
    _direction = notification.metrics.axisDirection;
    _nativePull = outside;
    _viewport = math.max(1, notification.metrics.viewportDimension);
    final visibleRatio = (_offset / _viewport).clamp(0.0, .998);
    _raw = _viewport * visibleRatio / (_rubber * (1 - visibleRatio));
    _spring = null;
    _closing = false;
    _velocity = 0;
    _dragTime = timestamp;
    _setStatus(RefreshIndicatorStatus.drag);
    _syncTicker();
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        widget.notificationPredicate(notification.asScrollUpdate())) {
      _recordLeadingEdge(notification.metrics);
    }
    return false;
  }

  bool _recordLeadingEdge(ScrollMetrics metrics) {
    final atEdge =
        (metrics.axisDirection == AxisDirection.down
            ? metrics.extentBefore
            : metrics.extentAfter) ==
        0;
    final firstReport = _atLeadingEdge == null;
    _atLeadingEdge = atEdge;
    if (firstReport && !atEdge && _showGap && _markAtRefresh) {
      // show() can run in the first post-frame callback, before the
      // scrollable reports its initial or restored offset. Correct the
      // feedback before the next frame can draw it.
      _presentation = _RefreshPresentation.line;
      _offset = 0;
      _springTo(0, 0);
      setState(() {});
      _syncTicker();
    }
    return atEdge;
  }

  void _move(double distance, DragUpdateDetails details) {
    final time = details.sourceTimeStamp;
    if (_dragTime case final previous? when time != null) {
      final seconds = (time - previous).inMicroseconds / 1e6;
      if (seconds > 0) _velocity = (distance / seconds).clamp(-8000.0, 8000.0);
    }
    _dragTime = time;
    _raw = math.max(0, _raw + distance);
    _offset = _viewport * (1 - 1 / (1 + _rubber * _raw / _viewport));
    final threshold = _status == RefreshIndicatorStatus.armed
        ? _disarmDistance
        : _armDistance;
    _setStatus(
      _offset >= threshold
          ? RefreshIndicatorStatus.armed
          : RefreshIndicatorStatus.drag,
    );
  }

  void _release(double velocity) {
    final denominator = 1 + _rubber * _raw / _viewport;
    final handoff =
        _rubber * velocity.clamp(-8000.0, 8000.0) / (denominator * denominator);
    if (_status == RefreshIndicatorStatus.armed) {
      _reportRefreshErrors(_startRefresh(handoff, _RefreshPresentation.gap));
    } else {
      _cancelPull(handoff);
    }
  }

  void _releaseAfterPointerDispatch() {
    final generation = _dragGeneration;
    // A descendant scrollable can announce ScrollEnd before the enclosing
    // pointer listener sees the cancellation that caused it.
    scheduleMicrotask(() {
      if (mounted && _pulling && _dragGeneration == generation) {
        _release(_velocity);
      }
    });
  }

  void _cancelPull([double velocity = 0]) {
    if (!_pulling) return;
    _springTo(0, velocity);
    _setStatus(RefreshIndicatorStatus.canceled);
    if (_spring == null) _setStatus(null);
    _syncTicker();
  }

  bool _onOverscrollIndicator(OverscrollIndicatorNotification notification) {
    if (_pulling &&
        notification.depth == 0 &&
        notification.leading == (_direction == AxisDirection.down)) {
      notification.disallowIndicator();
      return true;
    }
    return false;
  }

  double get _progress => _status == RefreshIndicatorStatus.armed
      ? 1
      : (_offset / _armDistance).clamp(0.0, 1.0);

  BullRefreshInk get _ink {
    if (_reducedMotion) return BullRefreshMark.solid;
    return switch (_status) {
      RefreshIndicatorStatus.drag ||
      RefreshIndicatorStatus.armed ||
      RefreshIndicatorStatus.canceled => BullRefreshMark.pullInk(_progress),
      RefreshIndicatorStatus.refresh => BullRefreshMark.loopInk(_phaseAge),
      RefreshIndicatorStatus.done => BullRefreshMark.recompose(
        _terminalInk,
        (_phaseAge.inMicroseconds / _recomposeTime.inMicroseconds).clamp(
          0.0,
          1.0,
        ),
      ),
      _ => BullRefreshMark.solid,
    };
  }

  Widget _feedback(Color markColor, double gap, String label) {
    final reveal =
        !_reducedMotion &&
        (_pulling || _status == RefreshIndicatorStatus.canceled);
    final width = 42 * (reveal ? .88 + .12 * _progress : 1.0);
    final height = width / BullRefreshMark.aspectRatio;
    // Keep the existing mark fit and parallax geometry when a line is enabled.
    final lineHeight = widget.showProgress ? _refreshLineHeight : 0.0;
    final spacing = widget.showProgress ? _lineSpacing : 0.0;
    // A card's shadow can extend past the slow plane's layout bounds.
    final clearance = widget._slowPlane == null || _closing
        ? 0.0
        : math.min(BullSpacing.xs, gap * .25);
    final available = gap - clearance;
    final fixedLineHeight =
        _markAtRefresh || _status == RefreshIndicatorStatus.done
        ? math.min(lineHeight, available)
        : 0.0;
    final fixedSpacing = _markAtRefresh
        ? math.min(spacing, available - fixedLineHeight)
        : 0.0;
    final flexibleSpacing = spacing - fixedSpacing;
    final flexibleLineHeight = lineHeight - fixedLineHeight;
    final fit =
        ((available - fixedLineHeight - fixedSpacing) /
                (height + flexibleSpacing + flexibleLineHeight))
            .clamp(0.0, 1.0);
    final paintHeight = height * fit;
    final lineSpacing = fixedSpacing + flexibleSpacing * fit;
    final top =
        clearance +
        (available -
                paintHeight -
                lineSpacing -
                fixedLineHeight -
                flexibleLineHeight * fit) /
            2;
    return _feedbackSemantics(
      gap > .1 ? label : null,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (gap > .1 && paintHeight > 0)
              Positioned(
                top: top,
                left: 0,
                right: 0,
                height: paintHeight,
                child: Center(
                  child: SizedBox(
                    width: width * fit,
                    height: paintHeight,
                    child: RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _markFrame,
                        builder: (_, _) => CustomPaint(
                          key: const ValueKey('bull-refresh-mark'),
                          painter: BullRefreshMark(
                            color: markColor.withValues(
                              alpha: markColor.a * fit,
                            ),
                            ink: _ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _feedbackSemantics(String? label, {required Widget child}) {
    final announce = _status == RefreshIndicatorStatus.refresh && label != null;
    return IgnorePointer(
      child: Semantics(
        container: announce,
        excludeSemantics: true,
        label: announce ? label : null,
        liveRegion: announce,
        role: announce ? SemanticsRole.loadingSpinner : null,
        child: child,
      ),
    );
  }

  Widget _progressLine(String label) {
    final triggered = _lineTriggered;
    return _feedbackSemantics(
      _showGap || !triggered ? null : label,
      child: BullRefreshScope(
        suppressProgress: false,
        child: Builder(
          builder: (_) {
            if (triggered && _lineTriggered) _lineBuiltActive = true;
            return BullFadingLinearProgress(
              trigger: triggered,
              height: _refreshLineHeight,
              duration: _lineFadeTime,
              fadeIn: widget.fadeInProgress,
              onHidden: _lineHidden,
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final label = MaterialLocalizations.of(context)
        .refreshIndicatorSemanticLabel;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final background =
        Scaffold.maybeOf(context)?.widget.backgroundColor ??
        theme.scaffoldBackgroundColor;
    final markColor =
        widget.markColor ??
        (ThemeData.estimateBrightnessForColor(background) ==
                ThemeData.estimateBrightnessForColor(colors.surface)
            ? colors.onSurface
            : colors.onInverseSurface);
    final slowPlane = widget._slowPlane;
    final inset = slowPlane == null
        ? math.min(_offset, MediaQuery.paddingOf(context).top)
        : 0.0;
    final slowOffset = slowPlane == null ? 0.0 : _offset * .25;
    final gap = _offset - slowOffset - inset;
    final feedback = _feedback(markColor, gap, label);
    final scrollable = BullRefreshScope(
      suppressProgress:
          _ownsProgress ||
          (BullRefreshScope.of(context)?.suppressProgress ?? false),
      child: widget.child,
    );
    final progress = widget.showProgress && _lineDock == null
        ? _progressLine(label)
        : null;

    final body = NotificationListener<Notification>(
      onNotification: (notification) => switch (notification) {
        ScrollNotification() => _onScroll(notification),
        ScrollMetricsNotification() => _onMetrics(notification),
        _ => false,
      },
      child: NotificationListener<OverscrollIndicatorNotification>(
        onNotification: _onOverscrollIndicator,
        child: ScrollConfiguration(
          behavior: _scrollBehavior,
          child: Listener(
            onPointerCancel: (_) => _cancelPull(),
            child: ClipRect(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    // Compensate native bouncing in layout, not paint. Keep
                    // the lower edge inside the viewport's hit-test bounds.
                    top: (slowPlane == null ? _offset : 0) - _nativePull,
                    child: _RefreshPlanes(
                      header: slowPlane,
                      offset: slowPlane == null ? 0 : _offset,
                      nativePull: _nativePull,
                      mark: slowPlane == null || _status == null || !_showGap
                          ? null
                          : feedback,
                      child: scrollable,
                    ),
                  ),
                  if (slowPlane == null && _showGap)
                    Positioned(
                      top: inset,
                      left: 0,
                      right: 0,
                      height: gap,
                      child: feedback,
                    ),
                  if (progress != null)
                    Positioned(
                      key: const ValueKey('bull-refresh-progress'),
                      top: MediaQuery.paddingOf(context).top,
                      left: 0,
                      right: 0,
                      child: progress,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      customSemanticsActions: {
        CustomSemanticsAction(label: label): requestRefresh,
      },
      child: body,
    );
  }
}

/// Places the slow plane inside the viewport while keeping sliver geometry
/// independent of the visual translation.
class _RefreshHeaderSliver extends StatelessWidget {
  final bool pinned;
  final Widget? child;

  const _RefreshHeaderSliver({required this.pinned, this.child, super.key});

  @override
  Widget build(BuildContext context) {
    final planes = context.dependOnInheritedWidgetOfExactType<_RefreshPlanes>();
    final content = child ?? planes?.header;
    if (content == null) return const SliverToBoxAdapter();
    final slowOffset = child == null ? (planes?.offset ?? 0) * .25 : 0.0;
    final nativePull = pinned ? planes?.nativePull ?? 0 : 0.0;
    final header = Transform.translate(
      // Unlike ordinary slivers, a pinned header does not receive the native
      // top displacement. Undo the viewport's compensation for this header.
      offset: Offset(0, slowOffset + nativePull),
      child: content,
    );
    return pinned
        ? PinnedHeaderSliver(child: header)
        : SliverToBoxAdapter(child: header);
  }
}

/// Reserves the pull gap after the slow plane without changing its pin extent.
class _RefreshGapSliver extends StatelessWidget {
  const _RefreshGapSliver();

  @override
  Widget build(BuildContext context) {
    final planes = context.dependOnInheritedWidgetOfExactType<_RefreshPlanes>();
    if (planes == null) return const SliverToBoxAdapter();
    return SliverToBoxAdapter(
      child: SizedBox(
        height: planes.offset,
        child: Padding(
          padding: EdgeInsets.only(top: planes.offset * .25),
          child: planes.mark,
        ),
      ),
    );
  }
}

/// Keeps the end of a fill-remaining footer in view during native bounce.
class _RefreshFooter extends StatelessWidget {
  final Widget child;

  const _RefreshFooter({required this.child});

  @override
  Widget build(BuildContext context) {
    final planes = context.dependOnInheritedWidgetOfExactType<_RefreshPlanes>();
    return Padding(
      padding: EdgeInsets.only(bottom: planes?.nativePull ?? 0),
      child: Column(children: [const Spacer(), child]),
    );
  }
}

class _RefreshPlanes extends InheritedWidget {
  final Widget? header;
  final double offset;
  final double nativePull;
  final Widget? mark;

  const _RefreshPlanes({
    required this.header,
    required this.offset,
    required this.nativePull,
    required this.mark,
    required super.child,
  });

  @override
  bool updateShouldNotify(_RefreshPlanes oldWidget) =>
      header != oldWidget.header ||
      offset != oldWidget.offset ||
      nativePull != oldWidget.nativePull ||
      mark != oldWidget.mark;
}
