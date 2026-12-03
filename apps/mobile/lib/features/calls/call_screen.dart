import 'package:flutter/material.dart';
import '../../theme/pairzee_theme.dart';

enum PairzeeCallPhase {
  idle,
  outgoing,
  incoming,
  preparing,
  connecting,
  active,
  reconnecting
}

/// The same foreground screen is used for voice and video calls.
class PairzeeCallScreen extends StatelessWidget {
  const PairzeeCallScreen({
    super.key,
    required this.phase,
    required this.partnerName,
    this.photo,
    required this.video,
    required this.elapsed,
    required this.onEnd,
    this.onAccept,
    this.onMute,
    this.onCamera,
    this.onSwitchCamera,
    this.onSpeaker,
    this.onMinimize,
    this.micOn = true,
    this.cameraOn = true,
    this.speakerOn = true,
    this.remoteVideo,
    this.localVideo,
  });

  final PairzeeCallPhase phase;
  final String partnerName;
  final String? photo;
  final bool video;
  final String elapsed;
  final VoidCallback onEnd;
  final VoidCallback? onAccept,
      onMute,
      onCamera,
      onSwitchCamera,
      onSpeaker,
      onMinimize;
  final bool micOn, cameraOn, speakerOn;
  final Widget? remoteVideo, localVideo;

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.dark;
    final type = video ? 'Video' : 'Voice';
    final live = phase == PairzeeCallPhase.active ||
        phase == PairzeeCallPhase.reconnecting;
    final status = switch (phase) {
      PairzeeCallPhase.outgoing => 'Calling…',
      PairzeeCallPhase.incoming => 'Incoming ${type.toLowerCase()} call',
      PairzeeCallPhase.preparing =>
        video ? 'Starting camera and mic…' : 'Starting microphone…',
      PairzeeCallPhase.connecting => 'Connecting audio and video…',
      PairzeeCallPhase.active => elapsed,
      PairzeeCallPhase.reconnecting => 'Reconnecting…',
      _ => '',
    };
    final showRemote = remoteVideo != null && live;
    return Material(
      color: const Color(0xFF100D21),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showRemote)
            remoteVideo!
          else
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.3),
                  radius: 0.9,
                  colors: [
                    Color(0xFF332445),
                    Color(0xFF171328),
                    Color(0xFF0D0B1A)
                  ],
                ),
              ),
            ),
          if (showRemote)
            const DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black54,
                  Colors.transparent,
                  Colors.transparent,
                  Colors.black87
                ],
                stops: [0, 0.24, 0.62, 1],
              )),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(
                          video ? Icons.videocam_outlined : Icons.call_outlined,
                          size: 18,
                          color: colors.tide),
                      const SizedBox(width: 8),
                      Text('Pairzee  /  $type call',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          )),
                      const Spacer(),
                      if (live && onMinimize != null)
                        IconButton(
                          tooltip: 'Minimize call',
                          onPressed: onMinimize,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded,
                              color: Colors.white),
                        ),
                    ],
                  ),
                  if (showRemote)
                    Text(partnerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 22)),
                  if (localVideo != null && cameraOn && video)
                    Align(
                      alignment: Alignment.topRight,
                      child: Container(
                        width: 96,
                        height: 128,
                        margin: const EdgeInsets.only(top: 8),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: const Color(0xFF211B32),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white30),
                        ),
                        child: localVideo,
                      ),
                    ),
                  Expanded(
                    child: showRemote
                        ? const SizedBox.shrink()
                        : Center(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color:
                                          Colors.white.withValues(alpha: 0.07),
                                      border: Border.all(color: Colors.white30),
                                    ),
                                    child: AvatarBadge(
                                        name: partnerName,
                                        photoUrl: photo,
                                        size: 96),
                                  ),
                                  const SizedBox(height: 15),
                                  Text(partnerName,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 27,
                                        fontWeight: FontWeight.w800,
                                      )),
                                ],
                              ),
                            ),
                          ),
                  ),
                  Center(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        phase == PairzeeCallPhase.connecting && !video
                            ? 'Connecting audio…'
                            : status,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: phase == PairzeeCallPhase.active
                              ? colors.tide
                              : Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 17,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        if (phase == PairzeeCallPhase.incoming) ...[
                          _CallAction(
                              label: 'Decline',
                              icon: Icons.call_end_rounded,
                              color: colors.danger,
                              onPressed: onEnd),
                          _CallAction(
                              label: 'Accept',
                              icon: video
                                  ? Icons.videocam_rounded
                                  : Icons.call_rounded,
                              color: colors.ok,
                              foreground: const Color(0xFF112422),
                              onPressed: onAccept),
                        ] else ...[
                          if (live) ...[
                            _CallAction(
                                label: micOn ? 'Mute' : 'Unmute',
                                icon: micOn
                                    ? Icons.mic_rounded
                                    : Icons.mic_off_rounded,
                                onPressed: onMute),
                            if (video)
                              _CallAction(
                                  label: cameraOn ? 'Camera off' : 'Camera on',
                                  icon: cameraOn
                                      ? Icons.videocam_rounded
                                      : Icons.videocam_off_rounded,
                                  onPressed: onCamera),
                            if (video && cameraOn)
                              _CallAction(
                                  label: 'Flip camera',
                                  icon: Icons.flip_camera_android_rounded,
                                  onPressed: onSwitchCamera),
                            _CallAction(
                                label: speakerOn ? 'Earpiece' : 'Speaker',
                                icon: speakerOn
                                    ? Icons.hearing_rounded
                                    : Icons.volume_up_rounded,
                                onPressed: onSpeaker),
                          ],
                          _CallAction(
                              label: live ? 'End call' : 'Cancel call',
                              icon: Icons.call_end_rounded,
                              color: colors.danger,
                              onPressed: onEnd),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CallAction extends StatelessWidget {
  const _CallAction(
      {required this.label,
      required this.icon,
      this.color,
      this.foreground,
      this.onPressed});
  final String label;
  final IconData icon;
  final Color? color, foreground;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 62,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton.filled(
            tooltip: label,
            style: IconButton.styleFrom(
              backgroundColor: color ?? const Color(0xFF332947),
              foregroundColor: foreground ?? Colors.white,
              minimumSize: const Size.square(50),
            ),
            onPressed: onPressed,
            icon: Icon(icon, size: 22),
          ),
          const SizedBox(height: 4),
          Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 10, color: Colors.white70)),
        ],
      ),
    );
  }
}
