import 'package:flutter/widgets.dart';

/// Size decoded raster images for their actual display width, without changing
/// source URLs or their aspect ratios. Bucket targets to reuse cache entries
/// across nearby avatars or slightly different display densities.
int mediaDecodeWidth(BuildContext context, double logicalWidth) {
  final physical = logicalWidth * MediaQuery.devicePixelRatioOf(context);
  const quantum = 32;
  return ((physical / quantum).ceil() * quantum).clamp(quantum, 1024);
}
