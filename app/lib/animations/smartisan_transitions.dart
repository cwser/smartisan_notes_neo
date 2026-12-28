import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

class SmartisanPaperRoute<T> extends PageRouteBuilder<T> {
  SmartisanPaperRoute({required WidgetBuilder builder})
      : super(
          transitionDuration: SmartisanMotion.pageTransit3D,
          reverseTransitionDuration: const Duration(milliseconds: 260),
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: SmartisanMotion.decelerateExpo,
              reverseCurve: Curves.easeInCubic,
            );
            final secondaryCurved = CurvedAnimation(
              parent: secondaryAnimation,
              curve: SmartisanMotion.decelerateExpo,
            );

            return AnimatedBuilder(
              animation: Listenable.merge([curved, secondaryCurved]),
              builder: (context, _) {
                final enter = curved.value;
                final exit = secondaryCurved.value;

                final angleY = (1.0 - enter) * (-0.11 * math.pi);
                final scale = (0.94 + 0.06 * enter) * (1.0 - 0.03 * exit);
                final dx = (1.0 - enter) * MediaQuery.sizeOf(context).width * 0.28 -
                    exit * MediaQuery.sizeOf(context).width * 0.08;

                final matrix = Matrix4.identity()
                  ..setEntry(3, 2, 0.0011)
                  ..translateByDouble(dx, 0, 0, 1)
                  ..rotateY(angleY)
                  ..scaleByDouble(scale, scale, 1, 1);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (enter < 1.0)
                      IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.28 * enter),
                        ),
                      ),
                    Transform(
                      alignment: Alignment.center,
                      transform: matrix,
                      child: Opacity(
                        opacity: enter.clamp(0.0, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: enter < 0.99
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: 0.28 * (1.0 - enter * 0.5)),
                                      blurRadius: 24,
                                      offset: const Offset(-8, 0),
                                    ),
                                  ]
                                : const [],
                          ),
                          child: child,
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
}
