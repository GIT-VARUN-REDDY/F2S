import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pairzee_heart_mark.dart';

class PairzeeOpeningScreen extends StatelessWidget {
  const PairzeeOpeningScreen({super.key});

  @override
  Widget build(BuildContext context) {
    // Native Android uses system brightness until Flutter loads the saved mode.
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final bg = dark ? const Color(0xFF101015) : const Color(0xFFF6F7FC);
    final ink = dark ? const Color(0xFFF5F3FF) : const Color(0xFF242033);
    final muted = dark ? const Color(0xFFBDB8CF) : const Color(0xFF5F586F);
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
          child: LayoutBuilder(
            builder: (context, constraints) {
              const mark = PairzeeHeartMark(size: 80);
              // Leave ample room for the wordmark at large accessibility sizes.
              final top = constraints.maxHeight / 2 + 52;
              final showWordmark =
                  constraints.maxHeight - top >=
                  MediaQuery.textScalerOf(context).scale(64) + 28;
              return Stack(
                fit: StackFit.expand,
                children: [
                  const Center(child: mark),
                  if (showWordmark)
                    Positioned(
                      top: top,
                      left: 20,
                      right: 20,
                      child: ExcludeSemantics(
                        child: Column(
                          children: [
                            Text(
                              'Pairzee',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineLarge
                                  ?.copyWith(
                                    color: ink,
                                    height: 1.06,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.9,
                                  ),
                            ),
                            const SizedBox(height: 9),
                            Text(
                              'One real person. One real connection.',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium
                                  ?.copyWith(color: muted, height: 1.26),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
