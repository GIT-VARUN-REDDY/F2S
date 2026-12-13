/// Requires consecutive samples, not a single lucky reading. Pose is the
/// nose projection along the eye line in the unmirrored camera image.
class LivePoseHold {
  int _samples = 0;
  int _firstMs = 0;
  int _lastMs = 0;

  static bool qualifies(double? pose, {int direction = 0, double neutral = 0}) {
    if (pose == null || !pose.isFinite) return false;
    if (direction == 0) return pose.abs() <= .11;
    if (direction != -1 && direction != 1) return false;
    return (pose - neutral) * direction >= .17 && pose.abs() <= .36;
  }

  bool observe(bool qualifies, int elapsedMs) {
    if (!qualifies || elapsedMs - _lastMs > 650) clear();
    if (!qualifies) return false;
    if (_samples++ == 0) _firstMs = elapsedMs;
    _lastMs = elapsedMs;
    return _samples >= 3 && elapsedMs - _firstMs >= 300;
  }

  void clear() => _samples = 0;
}
