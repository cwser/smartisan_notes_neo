import 'package:flutter/cupertino.dart' show CupertinoFullscreenDialogTransition;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

// MyNoteTableViewController.showAboutView presents a full-screen navigation
// controller. Only subsequent settings screens are pushed horizontally.
class SmartisanSettingsRoute<T> extends SmartisanPaperRoute<T> {
  SmartisanSettingsRoute({required super.builder});

  @override
  Duration get transitionDuration => const Duration(milliseconds: 500);

  @override
  Duration get reverseTransitionDuration => transitionDuration;

  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) => false;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final swipe = navigator?.userGestureInProgress ?? false;
    return CupertinoFullscreenDialogTransition(
      primaryRouteAnimation: swipe ? kAlwaysCompleteAnimation : animation,
      secondaryRouteAnimation: kAlwaysDismissedAnimation,
      linearTransition: swipe,
      child: super.buildTransitions(
        context,
        swipe ? animation : kAlwaysCompleteAnimation,
        secondaryAnimation,
        child,
      ),
    );
  }
}

// AddNoteViewController scales only the paper, once per newly opened note.
// Back swipes keep the settled paper at full size, even when cancelled.
class SmartisanPaperEntrance extends StatefulWidget {
  const SmartisanPaperEntrance({super.key, required this.page, required this.child});

  final Animation<double> page;
  final Widget child;

  @override
  State<SmartisanPaperEntrance> createState() => _SmartisanPaperEntranceState();
}

class _SmartisanPaperEntranceState extends State<SmartisanPaperEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _appear = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<double> _scale = _appear
      .drive(CurveTween(curve: const Interval(150 / 320, 1, curve: Curves.easeOut)))
      .drive(Tween<double>(begin: .933, end: 1));

  @override
  void initState() {
    super.initState();
    _listenForEntrance();
  }

  void _listenForEntrance() {
    if (widget.page.isCompleted) {
      _appear.forward();
    } else {
      widget.page.addStatusListener(_onPageStatus);
    }
  }

  void _onPageStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    widget.page.removeStatusListener(_onPageStatus);
    _appear.forward();
  }

  @override
  void didUpdateWidget(covariant SmartisanPaperEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page) {
      oldWidget.page.removeStatusListener(_onPageStatus);
      if (_appear.isDismissed) _listenForEntrance();
    }
  }

  @override
  void dispose() {
    widget.page.removeStatusListener(_onPageStatus);
    _appear.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return ScaleTransition(scale: _scale, child: widget.child);
  }
}

class SmartisanPaperRoute<T> extends PageRoute<T> {
  SmartisanPaperRoute({required this.builder});

  final WidgetBuilder builder;

  @override
  bool get opaque => true;

  @override
  bool get maintainState => true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => SmartisanMotion.pageTransit;

  @override
  Duration get reverseTransitionDuration => SmartisanMotion.pageTransit;

  bool _startPopGesture() {
    final nav = navigator;
    if (nav == null || !isCurrent || nav.userGestureInProgress || !popGestureEnabled) return false;
    nav.didStartUserGesture();
    return true;
  }

  void _updatePopGesture(double progress) {
    final ctrl = controller;
    if (ctrl == null || !isCurrent) return;
    ctrl.value = 1 - progress;
  }

  void _endPopGesture(bool commit, Duration settle) {
    final nav = navigator;
    final ctrl = controller;
    if (nav == null || ctrl == null) return;
    final shouldPop = isCurrent && popDisposition != RoutePopDisposition.doNotPop && commit;
    if (shouldPop) {
      nav.pop();
      if (ctrl.isAnimating) {
        ctrl.animateBack(0.0, duration: settle, curve: SmartisanMotion.pageCurve);
      }
    } else {
      ctrl.animateTo(1.0, duration: settle, curve: SmartisanMotion.pageCurve);
    }

    if (ctrl.isAnimating) {
      late AnimationStatusListener listener;
      listener = (_) {
        if (nav.userGestureInProgress) nav.didStopUserGesture();
        ctrl.removeStatusListener(listener);
      };
      ctrl.addStatusListener(listener);
    } else if (nav.userGestureInProgress) {
      nav.didStopUserGesture();
    }
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: builder(context)),
        SmartisanEdgeBack(
          onStart: _startPopGesture,
          onProgress: _updatePopGesture,
          onRelease: _endPopGesture,
        ),
      ],
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final userGesture = navigator?.userGestureInProgress ?? false;
    Animation<double> position(Animation<double> progress) {
      if (userGesture) return progress;
      return progress.drive(CurveTween(curve: Curves.easeInOut));
    }

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1.0, 0.0),
        end: Offset.zero,
      ).animate(position(animation)),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-1.0, 0.0),
        ).animate(position(secondaryAnimation)),
        child: child,
      ),
    );
  }
}

/// A left-edge hit target for a Stack. Position is measured in screen
/// coordinates so the translating route never moves the gesture's origin.
class SmartisanEdgeBack extends StatefulWidget {
  const SmartisanEdgeBack({
    super.key,
    required this.onStart,
    required this.onProgress,
    required this.onRelease,
    this.enabled,
  });

  final bool Function()? enabled;
  final bool Function() onStart;
  final ValueChanged<double> onProgress;
  final void Function(bool commit, Duration settle) onRelease;

  @override
  State<SmartisanEdgeBack> createState() => _SmartisanEdgeBackState();
}

class _SmartisanEdgeBackState extends State<SmartisanEdgeBack> {
  Offset? _start;
  bool _dragging = false;
  double _width = 0;
  double _offset = 0;

  void _move(DragUpdateDetails details) {
    final origin = _start;
    if (origin == null || _width <= 0) return;
    final travel = details.globalPosition - origin;
    if (!_dragging) {
      if (travel.dx.abs() < 5 && travel.dy.abs() < 5) return;
      if (travel.dx <= travel.dy.abs() || !widget.onStart()) {
        _start = null;
        return;
      }
      _dragging = true;
    }
    _offset = travel.dx.clamp(0.0, _width);
    widget.onProgress(_offset / _width);
  }

  void _finish(double? velocity) {
    _start = null;
    if (!_dragging) return;
    _dragging = false;
    // Slow drags use distance. A decisive flick wins in either direction.
    final commit =
        velocity != null &&
        velocity > -400 &&
        (_offset >= (_width * .30).clamp(0, 140) || (_offset >= 18 && velocity >= 400));
    final distance = commit ? _width - _offset : _offset;
    final speed = commit ? (velocity ?? 0) : -(velocity ?? 0);
    final limit = SmartisanMotion.pageReverse.inMilliseconds;
    final duration = (115 + (limit - 115) * distance / _width - speed.clamp(0, 1600) * .05)
        .clamp(100, limit)
        .round();
    widget.onRelease(commit, Duration(milliseconds: duration));
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: 28,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerCancel: (_) => _finish(null),
        child: RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          gestures: {
            _EdgeRecognizer: GestureRecognizerFactoryWithHandlers<_EdgeRecognizer>(
              _EdgeRecognizer.new,
              (recognizer) {
                recognizer
                  ..allowed = widget.enabled
                  ..dragStartBehavior = DragStartBehavior.down
                  ..gestureSettings = const DeviceGestureSettings(touchSlop: 5)
                  ..onStart = (details) {
                    _width = MediaQuery.sizeOf(context).width;
                    _start = details.globalPosition;
                  }
                  ..onUpdate = _move
                  ..onEnd = (details) {
                    _finish(details.primaryVelocity ?? 0);
                  }
                  ..onCancel = () => _finish(null);
              },
            ),
          },
        ),
      ),
    );
  }
}

class _EdgeRecognizer extends HorizontalDragGestureRecognizer {
  bool Function()? allowed;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      (allowed?.call() ?? true) && super.isPointerAllowed(event);
}
