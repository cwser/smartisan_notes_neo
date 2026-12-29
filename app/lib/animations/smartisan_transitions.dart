import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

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
    if (nav == null || !isCurrent || isFirst || controller == null) return false;
    nav.didStartUserGesture();
    return true;
  }

  void _updatePopGesture(double deltaFraction) {
    final ctrl = controller;
    if (ctrl == null) return;
    ctrl.value = (ctrl.value - deltaFraction).clamp(0.0, 1.0);
  }

  void _endPopGesture({required double velocity}) {
    final nav = navigator;
    final ctrl = controller;
    if (nav == null || ctrl == null) return;
    final shouldPop = ctrl.value < 0.65 || velocity > 380;
    if (shouldPop) {
      if (isCurrent) {
        nav.pop();
      }
      if (ctrl.isAnimating) {
        ctrl.animateBack(
          0.0,
          duration: SmartisanMotion.pageReverse,
          curve: SmartisanMotion.decelerateQuint,
        );
      }
    } else {
      ctrl.animateTo(
        1.0,
        duration: SmartisanMotion.pageReverse,
        curve: SmartisanMotion.decelerateQuint,
      );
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
    final enter = userGesture
        ? animation
        : CurvedAnimation(
            parent: animation,
            curve: SmartisanMotion.decelerateQuint,
            reverseCurve: SmartisanMotion.decelerateQuint,
          );
    final exit = userGesture
        ? secondaryAnimation
        : CurvedAnimation(
            parent: secondaryAnimation,
            curve: SmartisanMotion.decelerateQuint,
            reverseCurve: SmartisanMotion.decelerateQuint,
          );

    return SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(1.0, 0.0),
        end: Offset.zero,
      ).animate(enter),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: Offset.zero,
          end: const Offset(-0.26, 0.0),
        ).animate(exit),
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
  final void Function({required double velocity}) onEnd;
  final Widget child;

  @override
  State<_InteractivePopEdge> createState() => _InteractivePopEdgeState();
}

class _InteractivePopEdgeState extends State<_InteractivePopEdge> {
  bool _dragging = false;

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
            onHorizontalDragCancel: () {
              if (!_dragging) return;
              _dragging = false;
              widget.onEnd(velocity: 0);
            },
          ),
        ),
      ],
    );
  }
}
