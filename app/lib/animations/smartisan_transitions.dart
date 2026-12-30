import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

// MyNoteTableViewController.showAboutView presents a full-screen navigation
// controller. Only subsequent settings screens are pushed horizontally.
class SmartisanSettingsRoute<T> extends CupertinoPageRoute<T> {
  SmartisanSettingsRoute({required super.builder}) : super(fullscreenDialog: true);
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

  void _updatePopGesture(double deltaFraction) {
    final ctrl = controller;
    if (ctrl == null || !isCurrent) return;
    ctrl.value = (ctrl.value - deltaFraction).clamp(0.0, 1.0);
  }

  void _endPopGesture({required double? velocity}) {
    final nav = navigator;
    final ctrl = controller;
    if (nav == null || ctrl == null) return;
    final shouldPop =
        isCurrent &&
        popDisposition != RoutePopDisposition.doNotPop &&
        velocity != null &&
        ctrl.value < 0.5;
    if (shouldPop) {
      nav.pop();
      if (ctrl.isAnimating) {
        ctrl.animateBack(
          0.0,
          duration: SmartisanMotion.pageReverse,
          curve: SmartisanMotion.pageCurve,
        );
      }
    } else {
      ctrl.animateTo(1.0, duration: SmartisanMotion.pageReverse, curve: SmartisanMotion.pageCurve);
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
    return _InteractivePopEdge(
      onStart: _startPopGesture,
      onUpdate: _updatePopGesture,
      onEnd: _endPopGesture,
      child: builder(context),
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

class _InteractivePopEdge extends StatefulWidget {
  const _InteractivePopEdge({
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
    required this.child,
  });

  final bool Function() onStart;
  final ValueChanged<double> onUpdate;
  final void Function({required double? velocity}) onEnd;
  final Widget child;

  @override
  State<_InteractivePopEdge> createState() => _InteractivePopEdgeState();
}

class _InteractivePopEdgeState extends State<_InteractivePopEdge> {
  bool _dragging = false;

  void _cancelDrag() {
    if (!_dragging) return;
    _dragging = false;
    widget.onEnd(velocity: null);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 22,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerCancel: (_) => _cancelDrag(),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) {
                _dragging = widget.onStart();
              },
              onHorizontalDragUpdate: (details) {
                if (!_dragging) return;
                final w = MediaQuery.sizeOf(context).width;
                if (w > 0) widget.onUpdate(details.delta.dx / w);
              },
              onHorizontalDragEnd: (details) {
                if (!_dragging) return;
                _dragging = false;
                widget.onEnd(velocity: details.primaryVelocity ?? 0);
              },
              onHorizontalDragCancel: _cancelDrag,
            ),
          ),
        ),
      ],
    );
  }
}
