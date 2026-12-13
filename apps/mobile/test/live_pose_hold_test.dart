import 'package:flutter_test/flutter_test.dart';
import 'package:pairzee/features/profile/live_pose_hold.dart';

void main() {
  test('turn must be in the issued direction relative to the first frame', () {
    expect(LivePoseHold.qualifies(.10), isTrue);
    expect(LivePoseHold.qualifies(.18), isFalse);
    expect(LivePoseHold.qualifies(.21, direction: 1, neutral: .03), isTrue);
    expect(LivePoseHold.qualifies(.21, direction: -1, neutral: .03), isFalse);
    expect(LivePoseHold.qualifies(-.18, direction: -1, neutral: -.04), isFalse);
    expect(LivePoseHold.qualifies(-.26, direction: -1, neutral: -.04), isTrue);
    expect(LivePoseHold.qualifies(.42, direction: 1), isFalse);
    expect(LivePoseHold.qualifies(null), isFalse);
  });

  test('single frame, gap and intermittent face never trigger capture', () {
    final hold = LivePoseHold();
    expect(hold.observe(true, 0), isFalse);
    expect(hold.observe(true, 150), isFalse);
    expect(hold.observe(false, 250), isFalse);
    expect(hold.observe(true, 300), isFalse);
    expect(hold.observe(true, 1100), isFalse);
    expect(hold.observe(true, 1250), isFalse);
    expect(hold.observe(true, 1400), isTrue);
    hold.clear();
    expect(hold.observe(true, 1600), isFalse);
  });
}
