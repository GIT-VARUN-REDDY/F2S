import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pairzee_heart_mark.dart';

class PairzeeOpeningScreen extends StatelessWidget {
  const PairzeeOpeningScreen({super.key});

  static const motionDuration = Duration(milliseconds: 520);

  @override
  Widget build(BuildContext context) {
    // Native Android uses system brightness until Flutter loads the saved mode.
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final bg = dark ? const Color(0xFF101015) : const Color(0xFFF6F7FC);
    final icons = dark ? Brightness.light : Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarBrightness: dark ? Brightness.dark : Brightness.light,
        statusBarIconBrightness: icons,
        systemNavigationBarColor: bg,
        systemNavigationBarIconBrightness: icons,
      ),
      child: Scaffold(
        backgroundColor: bg,
        body: Semantics(
          label: 'Opening Pairzee',
          child: Center(
            child: TweenAnimationBuilder<double>(
              key: const ValueKey('opening-logo-pop'),
              tween: Tween<double>(begin: 1, end: 1.16),
              duration: reduceMotion ? Duration.zero : motionDuration,
              curve: Curves.easeOutBack,
              builder: (context, scale, child) => Transform.scale(
                scale: reduceMotion ? 1 : scale,
                child: child,
              ),
              child: const PairzeeHeartMark(size: 80),
            ),
          ),
        ),
      ),
    );
  }
}
