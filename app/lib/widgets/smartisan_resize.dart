import 'package:flutter/material.dart';

Duration _duration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 240);

/// Keeps a closing section laid out until the last frame, including on reversal.
class SmartisanReveal extends StatelessWidget {
  const SmartisanReveal({super.key, required this.visible, required this.child});
  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: visible ? 1.0 : 0.0),
    duration: _duration(context),
    curve: Curves.easeInOutCubic,
    child: child,
    builder: (_, fraction, content) {
      if (fraction == 0) return const SizedBox.shrink();
      return ExcludeFocus(
        excluding: !visible,
        child: IgnorePointer(
          ignoring: !visible || fraction < 1,
          child: ClipRect(
            child: Align(alignment: Alignment.topCenter, heightFactor: fraction, child: content),
          ),
        ),
      );
    },
  );
}

/// For content whose intrinsic height changes, e.g. a wrapping status message.
class SmartisanResize extends StatelessWidget {
  const SmartisanResize({super.key, required this.child, this.alignment = Alignment.topCenter});
  final Widget child;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    alignment: alignment,
    duration: _duration(context),
    curve: Curves.easeInOutCubic,
    child: child,
  );
}
