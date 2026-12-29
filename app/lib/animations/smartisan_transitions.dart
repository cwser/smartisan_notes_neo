import 'package:flutter/material.dart';

import '../theme/smartisan_theme.dart';

class SmartisanPaperRoute<T> extends PageRouteBuilder<T> {
  SmartisanPaperRoute({required WidgetBuilder builder})
      : super(
          transitionDuration: SmartisanMotion.pageTransit,
          reverseTransitionDuration: SmartisanMotion.pageReverse,
          pageBuilder: (context, animation, secondaryAnimation) => builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final enter = CurvedAnimation(
              parent: animation,
              curve: SmartisanMotion.decelerateExpo,
              reverseCurve: Curves.easeInCubic,
            );
            final exit = CurvedAnimation(
              parent: secondaryAnimation,
              curve: SmartisanMotion.decelerateExpo,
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
          },
        );
}
