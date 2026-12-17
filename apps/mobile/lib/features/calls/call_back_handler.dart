import 'package:flutter/material.dart';

/// Keeps Android Back and predictive-back gestures on the current call route.
/// Once the call no longer owns Back, navigation works as normal.
class CallBackHandler extends StatelessWidget {
  const CallBackHandler({super.key, this.onBack, required this.child});

  final VoidCallback? onBack;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
        canPop: onBack == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) onBack?.call();
        },
        child: child,
      );
}
