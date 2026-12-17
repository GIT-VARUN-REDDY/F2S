import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import '../../theme/pairzee_theme.dart';
import 'remote_voice_ring.dart';
import 'ringing_avatar_waves.dart';

enum PairzeeCallPhase {
  idle,
  outgoing,
  incoming,
  preparing,
  connecting,
  active,
  reconnecting,
}

/// The same foreground screen is used for voice and video calls.
class PairzeeCallScreen extends StatefulWidget {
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
    this.onShareScreen,
    this.screenSharing = false,
    this.screenShareBusy = false,
    this.onMinimize,
    this.micOn = true,
    this.cameraOn = true,
    this.speakerOn = true,
    this.remoteAudioStats,
    this.remoteVideo,
    this.localVideo,
    this.partnerCameraOn = true,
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
      onShareScreen,
      onMinimize;
  final bool screenSharing, screenShareBusy;
  final bool micOn, cameraOn, speakerOn, partnerCameraOn;
  final Widget? remoteVideo, localVideo;
  final RemoteAudioStats? remoteAudioStats;

  @override
  State<PairzeeCallScreen> createState() => _PairzeeCallScreenState();
}

class _PairzeeCallScreenState extends State<PairzeeCallScreen> {
  bool _controlsHidden = false;

  bool get _canHideControls =>
      widget.video &&
      widget.remoteVideo != null &&
      (widget.phase == PairzeeCallPhase.active ||
          widget.phase == PairzeeCallPhase.reconnecting);

  @override
  void didUpdateWidget(covariant PairzeeCallScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_canHideControls) _controlsHidden = false;
  }

  Widget _avatar(PairzeeColors colors, {double size = 96}) {
    final PairzeeCallScreen(:partnerName, :photo, :phase, :remoteAudioStats) =
        widget;
    final hero = size > 54;
    final avatar = DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(
          startAngle: -1.6,
          endAngle: 4.683185307,
          colors: colors.isDark
              ? const [
                  Color(0xFFFFDFFF),
                  Color(0xFF8B73CD),
                  Color(0xFF614872),
                  Color(0xFFF0A9D5),
                  Color(0xFFFFDFFF),
                ]
              : const [
                  Color(0xFFFFFFFF),
                  Color(0xFFDBAADE),
                  Color(0xFFB897ED),
                  Color(0xFFFFDAF0),
                  Color(0xFFFFFFFF),
                ],
          stops: const [0, .26, .52, .78, 1],
        ),
        boxShadow: hero && colors.isDark
            ? [
                BoxShadow(
                  color: colors.cross.withValues(alpha: .24),
                  blurRadius: 27,
                  spreadRadius: 4,
                ),
                BoxShadow(
                  color: colors.ember.withValues(alpha: .20),
                  blurRadius: 22,
                  offset: const Offset(0, -5),
                ),
              ]
            : null,
      ),
      child: Padding(
        padding: EdgeInsets.all(hero ? 2 : 1),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: colors.isDark
                  ? const [
                      Color(0xFF6A4C74),
                      Color(0xFF2A1D3B),
                      Color(0xFF44305B),
                    ]
                  : const [
                      Color(0xFFFFFBFE),
                      Color(0xFFFFE4F3),
                      Color(0xFFE8D8FF),
                    ],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.all(hero ? 7 : 2),
            child: AvatarBadge(name: partnerName, photoUrl: photo, size: size),
          ),
        ),
      ),
    );
    final ringColors = colors.isDark
        ? [colors.cross, colors.ember, colors.cross]
        : const [Color(0xFFBB69A3), Color(0xFF9167CF), Color(0xFFBB69A3)];
    if (phase == PairzeeCallPhase.outgoing ||
        phase == PairzeeCallPhase.incoming) {
      return RingingAvatarWaves(colors: ringColors, child: avatar);
    }
    final readStats = remoteAudioStats;
    if (phase != PairzeeCallPhase.active || readStats == null) return avatar;
    return RemoteVoiceRing(
      readStats: readStats,
      colors: ringColors,
      child: avatar,
    );
  }

  @override
  Widget build(BuildContext context) {
    final PairzeeCallScreen(
      :video,
      :phase,
      :elapsed,
      :remoteVideo,
      :localVideo,
      :partnerName,
      :cameraOn,
      :micOn,
      :speakerOn,
      :onMinimize,
      :onEnd,
      :onAccept,
      :onMute,
      :onCamera,
      :onSwitchCamera,
      :onSpeaker,
      :onShareScreen,
      :screenSharing,
      :screenShareBusy,
    ) = widget;
    final controlsVisible = !_controlsHidden;
    void toggleControls() => setState(() => _controlsHidden = !_controlsHidden);
    final colors = PairzeeColors.of(context);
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
    final useHeaderTimer = video && phase == PairzeeCallPhase.active;
    final ink = colors.isDark || showRemote ? Colors.white : colors.ink;
    const videoTint = Color(0xAE171121);
    Widget hud(String region, Widget child) {
      final radius = BorderRadius.circular(19);
      final stops = showRemote
          ? const [Color(0x13FADEFF), Color(0x00201B31), Color(0x1B7B5BC1)]
          : colors.isDark
              ? const [Color(0x44DBB7EE), Color(0x0B130A29), Color(0x397D5BBE)]
              : const [Color(0xFFFFFFFF), Color(0x5FFFEAF7), Color(0x75DFCDFA)];
      return DecoratedBox(
        key: showRemote && !colors.isDark
            ? ValueKey('light-call-video-glass-$region')
            : null,
        decoration: BoxDecoration(
          color: showRemote ? videoTint : colors.glass2,
          borderRadius: radius,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: stops,
              stops: const [0, .49, 1],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: child,
          ),
        ),
      );
    }

    final elapsedLabel = Semantics(
      liveRegion: phase != PairzeeCallPhase.active,
      child: Text(
        phase == PairzeeCallPhase.connecting && !video
            ? 'Connecting audio…'
            : status,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: phase == PairzeeCallPhase.active && colors.isDark
              ? colors.tide
              : ink,
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      ),
    );
    return Material(
      color: colors.isDark ? const Color(0xFF100D21) : colors.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!showRemote)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -.25),
                  radius: .95,
                  colors: colors.isDark
                      ? const [
                          Color(0xFF573057),
                          Color(0xFF2C1D42),
                          Color(0xFF110D1D),
                        ]
                      : [
                          const Color(0xFFF5CFEA),
                          const Color(0xFFF0E6FA),
                          colors.bg,
                        ],
                ),
              ),
            ),
          if (_canHideControls)
            Semantics(
              key: const ValueKey('call-video-canvas'),
              label: controlsVisible
                  ? 'Hide video call controls'
                  : 'Show video call controls',
              button: true,
              onTap: toggleControls,
              child: GestureDetector(
                excludeFromSemantics: true,
                behavior: HitTestBehavior.opaque,
                onTap: toggleControls,
              ),
            ),
          if (showRemote || (cameraOn && video && localVideo != null))
            _CallVideoStage(
              local: cameraOn && video ? localVideo : null,
              remote: showRemote ? remoteVideo : null,
              partnerName: partnerName,
              controlsVisible: controlsVisible,
            ),
          _CallHudFade(
            key: const ValueKey('call-control-chrome'),
            visible: controlsVisible,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hud(
                      'header',
                      Row(
                        children: [
                          if (showRemote)
                            _avatar(colors, size: 38)
                          else
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: colors.brandGrad,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: Icon(
                                  video
                                      ? Icons.videocam_outlined
                                      : Icons.call_outlined,
                                  size: 18,
                                  color: colors.onAccent,
                                ),
                              ),
                            ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    showRemote
                                        ? partnerName
                                        : 'Pairzee  /  $type call',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (showRemote)
                                    Text(
                                      '$type call',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          if ((live && onMinimize != null) || useHeaderTimer)
                            Column(
                              key: const ValueKey('call-header-trailing'),
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                if (live && onMinimize != null)
                                  IconButton(
                                    tooltip: 'Minimize call',
                                    onPressed: onMinimize,
                                    icon: Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      color: ink,
                                    ),
                                  ),
                                if (useHeaderTimer)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      right: 6,
                                      bottom: 3,
                                    ),
                                    child: Text(
                                      elapsed,
                                      key: const ValueKey('video-call-header-timer'),
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 11,
                                        height: 1.12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                        ],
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
                                    _avatar(colors),
                                    const SizedBox(height: 15),
                                    Text(
                                      partnerName,
                                      textAlign: TextAlign.center,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 27,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (video && live) ...[
                                      const SizedBox(height: 8),
                                      Text(
                                        widget.partnerCameraOn
                                            ? 'Waiting for video…'
                                            : 'Their camera is off',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: colors.isDark
                                              ? Colors.white70
                                              : colors.ink2,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                    ),
                    if (!useHeaderTimer)
                      Center(
                        child: showRemote
                            ? hud('elapsed', elapsedLabel)
                            : elapsedLabel,
                      ),
                    const SizedBox(height: 8),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Wrap(
                          key: const ValueKey('call-actions-row'),
                          alignment: WrapAlignment.center,
                          spacing: 4,
                          runSpacing: 5,
                          children: [
                            if (phase == PairzeeCallPhase.incoming) ...[
                              _CallAction(
                                label: 'Decline',
                                icon: Icons.call_end_rounded,
                                color: colors.danger,
                                onPressed: onEnd,
                              ),
                              _CallAction(
                                label: 'Accept',
                                icon: video
                                    ? Icons.videocam_rounded
                                    : Icons.call_rounded,
                                color: colors.ok,
                                foreground: const Color(0xFF112422),
                                onPressed: onAccept,
                              ),
                            ] else ...[
                              if (live) ...[
                                _CallAction(
                                  onVideo: showRemote,
                                  label: micOn ? 'Mute' : 'Unmute',
                                  icon: micOn
                                      ? Icons.mic_rounded
                                      : Icons.mic_off_rounded,
                                  onPressed: onMute,
                                ),
                                if (video)
                                  _CallAction(
                                    onVideo: showRemote,
                                    label:
                                        cameraOn ? 'Camera off' : 'Camera on',
                                    icon: cameraOn
                                        ? Icons.videocam_rounded
                                        : Icons.videocam_off_rounded,
                                    onPressed: screenSharing || screenShareBusy
                                        ? null
                                        : onCamera,
                                  ),
                                if (video && cameraOn)
                                  _CallAction(
                                    onVideo: showRemote,
                                    label: 'Flip camera',
                                    icon: Icons.flip_camera_android_rounded,
                                    onPressed: screenSharing || screenShareBusy
                                        ? null
                                        : onSwitchCamera,
                                  ),
                                if (video)
                                  _CallAction(
                                    onVideo: showRemote,
                                    label: screenShareBusy
                                        ? 'Please wait'
                                        : screenSharing
                                            ? 'Stop sharing'
                                            : 'Share screen',
                                    icon: screenSharing
                                        ? Icons.stop_screen_share_rounded
                                        : Icons.screen_share_rounded,
                                    color: screenSharing
                                        ? const Color(0xFF573568)
                                        : null,
                                    foreground:
                                        screenSharing ? Colors.white : null,
                                    onPressed: screenShareBusy
                                        ? null
                                        : onShareScreen,
                                  )
                                else
                                  _CallAction(
                                    label: speakerOn ? 'Earpiece' : 'Speaker',
                                    icon: speakerOn
                                        ? Icons.hearing_rounded
                                        : Icons.volume_up_rounded,
                                    onPressed: onSpeaker,
                                  ),
                              ],
                              _CallAction(
                                onVideo: showRemote,
                                label: live ? 'End call' : 'Cancel call',
                                icon: Icons.call_end_rounded,
                                color: colors.danger,
                                onPressed: onEnd,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

bool _reduceCallMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ||
    MediaQuery.accessibleNavigationOf(context);

class _CallHudFade extends StatelessWidget {
  const _CallHudFade({super.key, required this.visible, required this.child});

  final bool visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: _reduceCallMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        child: TickerMode(
          enabled: visible,
          child: ExcludeFocus(
            excluding: !visible,
            child: ExcludeSemantics(
              excluding: !visible,
              child: IgnorePointer(ignoring: !visible, child: child),
            ),
          ),
        ),
      );
}

enum _PreviewCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Moves the two live textures between the same two rectangles. Stable keys
/// keep each renderer mounted once even while the video sizes are changing.
class _CallVideoStage extends StatefulWidget {
  const _CallVideoStage({
    required this.local,
    required this.remote,
    required this.partnerName,
    required this.controlsVisible,
  });

  final Widget? local;
  final Widget? remote;
  final String partnerName;
  final bool controlsVisible;

  @override
  State<_CallVideoStage> createState() => _CallVideoStageState();
}

class _CallVideoStageState extends State<_CallVideoStage> {
  bool _selfFocused = false;
  _PreviewCorner _corner = _PreviewCorner.topRight;
  Offset? _dragPosition;
  Offset? _lastPointer;
  bool _chromeGlide = false;

  @override
  void didUpdateWidget(covariant _CallVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controlsVisible != oldWidget.controlsVisible) {
      _chromeGlide = true;
      _dragPosition = null;
      _lastPointer = null;
    }
    if (widget.local == null || widget.remote == null) {
      _selfFocused = false;
      _dragPosition = null;
      _lastPointer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final dark = PairzeeColors.of(context).isDark;
    final both = widget.local != null && widget.remote != null;
    final selfFocused = both && _selfFocused;
    final duration = _reduceCallMotion(context)
        ? Duration.zero
        : Duration(milliseconds: _chromeGlide ? 470 : 240);
    return LayoutBuilder(
      builder: (context, limits) {
        final full = Offset.zero & limits.biggest;
        final localOnly = widget.remote == null;
        final usableHeight =
            (full.height - safe.vertical).clamp(0.0, full.height).toDouble();
        final usableWidth =
            (full.width - safe.horizontal).clamp(0.0, full.width).toDouble();
        // Size and drag bounds are based on the visible HUD. The same
        // corner gets a tighter safe-area dock when the HUD is hidden.
        final topGap =
            (localOnly ? 68.0 : 109.0).clamp(0.0, usableHeight / 3).toDouble();
        final bottomGap = (usableWidth >= 420 ? 130.0 : 200.0)
            .clamp(0.0, usableHeight * .42)
            .toDouble();
        final hMargin = (usableWidth * .15).clamp(0.0, 16.0).toDouble();
        final spaceH = usableHeight - topGap - bottomGap;
        // Reserve some vertical travel even in landscape when the top and
        // bottom control bars take up most of the screen.
        final previewH = (spaceH * .72).clamp(0.0, 128.0).toDouble();
        final previewW =
            (previewH * .75).clamp(0.0, usableWidth - 2 * hMargin).toDouble();
        final left = safe.left + hMargin;
        final right = full.width - safe.right - hMargin - previewW;
        final top = safe.top + topGap;
        final bottom = top + spaceH - previewH;
        final corners = <_PreviewCorner, Offset>{
          _PreviewCorner.topLeft: Offset(left, top),
          _PreviewCorner.topRight: Offset(right, top),
          _PreviewCorner.bottomLeft: Offset(left, bottom),
          _PreviewCorner.bottomRight: Offset(right, bottom),
        };

        Offset clampPosition(Offset p) => Offset(
              p.dx.clamp(left, right < left ? left : right).toDouble(),
              p.dy.clamp(top, bottom < top ? top : bottom).toDouble(),
            );
        final corner = corners[_corner]!;
        final dockInset = (usableHeight * .1).clamp(0.0, 10.0).toDouble();
        final onTop = _corner == _PreviewCorner.topLeft ||
            _corner == _PreviewCorner.topRight;
        final dockY = onTop
            ? safe.top + dockInset
            : full.height - safe.bottom - dockInset - previewH;
        final previewPosition = widget.controlsVisible
            ? clampPosition(_dragPosition ?? corner)
            : Offset(corner.dx, dockY);
        final preview = previewPosition & Size(previewW, previewH);

        void selectCorner(_PreviewCorner corner) => setState(() {
              _corner = corner;
              _chromeGlide = false;
              _dragPosition = null;
              _lastPointer = null;
            });

        void settlePreview() {
          final position = _dragPosition;
          if (position == null) return;
          final nearest = Offset(
            position.dx < (left + right) / 2 ? left : right,
            position.dy < (top + bottom) / 2 ? top : bottom,
          );
          // In a degenerate layout preserve the side selected by the user.
          final onLeft = left == right
              ? _corner == _PreviewCorner.topLeft ||
                  _corner == _PreviewCorner.bottomLeft
              : nearest.dx == left;
          final onTop = top == bottom
              ? _corner == _PreviewCorner.topLeft ||
                  _corner == _PreviewCorner.topRight
              : nearest.dy == top;
          selectCorner(
            onLeft
                ? (onTop ? _PreviewCorner.topLeft : _PreviewCorner.bottomLeft)
                : (onTop
                    ? _PreviewCorner.topRight
                    : _PreviewCorner.bottomRight),
          );
        }

        Widget feed({required bool self, required Widget texture}) {
          final large = self ? selfFocused : !selfFocused;
          final rect = large ? full : preview;
          final radius = BorderRadius.circular(large ? 0 : 20);
          final label = self
              ? 'Show yourself full screen'
              : 'Show ${widget.partnerName} full screen';
          final canSwap = !large && both;
          final swap = canSwap && widget.controlsVisible
              ? () {
                  setState(() {
                    _chromeGlide = false;
                    _selfFocused = !_selfFocused;
                  });
                }
              : null;
          final contents = Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(child: texture),
              if (!large)
                Positioned(
                  left: 4,
                  right: 4,
                  bottom: 4,
                  child: _CallHudFade(
                    visible: widget.controlsVisible,
                    child: Align(
                      alignment: AlignmentDirectional.bottomStart,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0xBB171121),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  self ? 'You' : widget.partnerName,
                                  overflow: TextOverflow.ellipsis,
                                  maxLines: 1,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                              if (canSwap) ...[
                                const SizedBox(width: 3),
                                const Icon(
                                  Icons.open_in_full_rounded,
                                  color: Colors.white,
                                  size: 10,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              // Keep the texture's ancestor structure identical in both
              // layouts; the tap surface alone is activated for the preview.
              if (swap != null)
                Positioned.fill(
                  child: Builder(
                    builder: (gestureContext) => Semantics(
                      button: true,
                      label: label,
                      onTap: swap,
                      customSemanticsActions: {
                        const CustomSemanticsAction(
                          label: 'Move to top left',
                        ): () => selectCorner(_PreviewCorner.topLeft),
                        const CustomSemanticsAction(
                          label: 'Move to top right',
                        ): () => selectCorner(_PreviewCorner.topRight),
                        const CustomSemanticsAction(
                          label: 'Move to bottom left',
                        ): () => selectCorner(_PreviewCorner.bottomLeft),
                        const CustomSemanticsAction(
                          label: 'Move to bottom right',
                        ): () => selectCorner(_PreviewCorner.bottomRight),
                      },
                      child: Tooltip(
                        message: label,
                        excludeFromSemantics: true,
                        child: GestureDetector(
                          key: const ValueKey('call-video-preview-drag'),
                          excludeFromSemantics: true,
                          behavior: HitTestBehavior.opaque,
                          dragStartBehavior: DragStartBehavior.down,
                          onTap: swap,
                          onPanStart: (details) {
                            // Start from the visible position if the previous
                            // snap or focus swap is still animating.
                            final stage = context.findRenderObject();
                            final handle = gestureContext.findRenderObject();
                            final actual =
                                stage is RenderBox && handle is RenderBox
                                    ? handle.localToGlobal(
                                        Offset.zero,
                                        ancestor: stage,
                                      )
                                    : preview.topLeft;
                            setState(() {
                              _dragPosition = clampPosition(actual);
                              _lastPointer = details.globalPosition;
                            });
                          },
                          onPanUpdate: (details) {
                            final last = _lastPointer;
                            final position = _dragPosition;
                            if (last == null || position == null) return;
                            setState(() {
                              _dragPosition = clampPosition(
                                position + details.globalPosition - last,
                              );
                              _lastPointer = details.globalPosition;
                            });
                          },
                          onPanEnd: (_) => settlePreview(),
                          onPanCancel: settlePreview,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
          return AnimatedPositioned(
            key: ValueKey(self ? 'call-local-feed' : 'call-remote-feed'),
            left: rect.left,
            top: rect.top,
            width: rect.width,
            height: rect.height,
            duration:
                !large && _dragPosition != null ? Duration.zero : duration,
            curve: Curves.easeInOutCubic,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (!large && dark)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        boxShadow: const [
                          BoxShadow(color: Colors.black38, blurRadius: 9, offset: Offset(0, 3)),
                        ],
                      ),
                    ),
                  ),
                ClipRRect(
                  key: const ValueKey('call-video-texture-clip'),
                  borderRadius: radius,
                  child: contents,
                ),
              ],
            ),
          );
        }

        return Stack(
          children: [
            if (selfFocused) ...[
              feed(self: true, texture: widget.local!),
              feed(self: false, texture: widget.remote!),
            ] else ...[
              if (widget.remote case final remote?)
                feed(self: false, texture: remote),
              if (widget.local case final local?)
                feed(self: true, texture: local),
            ],
          ],
        );
      },
    );
  }
}

/// In-app call overlay. The live session and renderers belong to CallOverlay,
/// so moving or reopening this card does not restart the call.
class PairzeeMinimizedCall extends StatefulWidget {
  const PairzeeMinimizedCall({
    super.key,
    required this.partnerName,
    this.photo,
    required this.status,
    required this.video,
    this.preview,
    required this.onRestore,
  });

  final String partnerName, status;
  final String? photo;
  final bool video;
  final Widget? preview;
  final VoidCallback onRestore;

  @override
  State<PairzeeMinimizedCall> createState() => _PairzeeMinimizedCallState();
}

class _PairzeeMinimizedCallState extends State<PairzeeMinimizedCall> {
  Offset _anchor = const Offset(1, 0);
  bool _dragging = false;
  bool _dismissed = false;

  void _dismissPreview() {
    setState(() {
      _dragging = false;
      _dismissed = true;
    });
  }

  void _settle({bool dismiss = false}) {
    if (!_dragging) return;
    if (dismiss) {
      _dismissPreview();
      return;
    }
    setState(() {
      _dragging = false;
      _anchor = Offset(_anchor.dx < .5 ? 0 : 1, _anchor.dy);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final safe = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final video = widget.video && widget.preview != null;
    final reduceMotion = _reduceCallMotion(context);
    return LayoutBuilder(
      builder: (context, limits) {
        final top = safe.top + 10;
        final bottom = (keyboard > safe.bottom ? keyboard : safe.bottom) + 12;
        final left = safe.left + 12;
        final right = safe.right + 12;
        final availableWidth = limits.maxWidth - left - right;
        final availableHeight = limits.maxHeight - top - bottom;
        if (availableWidth < 48 || availableHeight < 48) {
          return const SizedBox.shrink();
        }
        // Keep a portrait silhouette even when the phone is landscape.
        // When a keyboard leaves little space, keep a small restore control.
        final targetWidth = widget.video ? 120.0 : 100.0;
        final width = targetWidth
            .clamp(
              0.0,
              availableWidth < availableHeight * .75
                  ? availableWidth
                  : availableHeight * .75,
            )
            .toDouble();
        final height = (width * (widget.video ? 1.5 : 1.35))
            .clamp(0.0, availableHeight)
            .toDouble();
        final renderVideo = video && width >= 66 && height >= 90;
        final showAvatar = !renderVideo && height >= 122;
        final showStatus = height >= 65;
        final rangeX = availableWidth - width;
        final rangeY = availableHeight - height;
        final shape = BorderRadius.circular(20);
        final openLabel =
            widget.video ? 'Return to video call' : 'Return to call';
        if (_dismissed) {
          return Stack(
            children: [
              Positioned(
                top: top,
                right: right,
                child: Material(
                  color: c.glassSolid,
                  elevation: c.isDark ? 3 : 0,
                  borderRadius: BorderRadius.circular(24),
                  child: TextButton.icon(
                    key: const ValueKey('restore-dismissed-call'),
                    onPressed: widget.onRestore,
                    icon: Icon(widget.video
                        ? Icons.videocam_outlined
                        : Icons.call_outlined),
                    label: const Text('Return to call'),
                  ),
                ),
              ),
            ],
          );
        }
        // The target uses the tile center, not the touch point. It is only
        // active near the bottom middle, leaving both lower corners draggable.
        bool isAtDropTarget() {
          final tileCenterX = left + rangeX * _anchor.dx + width / 2;
          return rangeY >= 72 &&
              _anchor.dy >= .86 &&
              (tileCenterX - limits.maxWidth / 2).abs() <= 46;
        }

        final nearDropTarget = isAtDropTarget();
        final info = Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.partnerName,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.ink,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (showStatus)
              Text(
                widget.status,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.ink2,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        );
        return Stack(
          children: [
            AnimatedPositioned(
              left: left + rangeX * _anchor.dx,
              top: top + rangeY * _anchor.dy,
              width: width,
              height: height,
              duration: _dragging || reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              child: Semantics(
                customSemanticsActions: {
                  const CustomSemanticsAction(label: 'Hide floating call tile'):
                      _dismissPreview,
                },
                child: GestureDetector(
                  key: const ValueKey('minimized-call-drag'),
                  excludeFromSemantics: true,
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onPanStart: (_) => setState(() => _dragging = true),
                  onPanUpdate: (step) => setState(() {
                    // Recover the gesture delta consumed while the pan wins
                    // the arena and continue moving in safe normalized bounds.
                    _anchor = Offset(
                      rangeX <= 0
                          ? _anchor.dx
                          : (_anchor.dx + step.delta.dx / rangeX)
                              .clamp(0.0, 1.0)
                              .toDouble(),
                      rangeY <= 0
                          ? _anchor.dy
                          : (_anchor.dy + step.delta.dy / rangeY)
                              .clamp(0.0, 1.0)
                              .toDouble(),
                    );
                  }),
                  onPanEnd: (_) => _settle(dismiss: isAtDropTarget()),
                  onPanCancel: () => _settle(),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: reduceMotion ? 1.0 : .88, end: 1.0),
                    duration: reduceMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    builder: (context, scale, child) =>
                        Transform.scale(scale: scale, child: child),
                    child: Material(
                      color: c.glassSolid,
                      elevation: c.isDark ? 8 : 0,
                      shadowColor: c.isDark ? const Color(0x66302340) : Colors.transparent,
                      borderRadius: shape,
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (renderVideo)
                            IgnorePointer(child: widget.preview!)
                          else
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: c.isDark
                                      ? const [
                                          Color(0xFF4A3455),
                                          Color(0xFF291D38),
                                          Color(0xFF47325F),
                                        ]
                                      : const [
                                          Color(0xFFFFFBFE),
                                          Color(0xFFFBE3F4),
                                          Color(0xFFEBD8FC),
                                        ],
                                ),
                              ),
                            ),
                          if (!renderVideo)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 5,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (showAvatar) ...[
                                      AvatarBadge(
                                        name: widget.partnerName,
                                        photoUrl: widget.photo,
                                        size: 38,
                                      ),
                                      const SizedBox(height: 8),
                                    ],
                                    info,
                                  ],
                                ),
                              ),
                            ),
                          if (!renderVideo && height >= 114)
                            Positioned(
                              top: 4,
                              left: 0,
                              right: 0,
                              child: Icon(
                                Icons.drag_handle_rounded,
                                size: 16,
                                color: c.ink2,
                              ),
                            ),
                          Positioned.fill(
                            child: Tooltip(
                              message: openLabel,
                              child: InkWell(onTap: widget.onRestore),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_dragging && rangeY >= 72)
              Positioned(
                left: left,
                right: right,
                bottom: bottom,
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedContainer(
                      key: const ValueKey('minimized-call-dismiss-zone'),
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 130),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        color: nearDropTarget ? c.activePillInk : c.glassSolid,
                      ),
                      child: Text(
                        nearDropTarget
                            ? 'Release to hide'
                            : 'Drag here to hide',
                        style: TextStyle(
                          color: nearDropTarget ? c.glassSolid : c.ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _CallAction extends StatelessWidget {
  const _CallAction({
    required this.label,
    required this.icon,
    this.color,
    this.foreground,
    this.onVideo = false,
    this.onPressed,
  });
  final String label;
  final bool onVideo;
  final IconData icon;
  final Color? color, foreground;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final isDanger = color == c.danger;
    final background = color ??
        (onVideo ? const Color(0xDE24182F) : c.glassSolid);
    final effectiveInk = foreground ??
        (isDanger
            ? const Color(0xFF330815)
            : c.isDark || onVideo
                ? Colors.white
                : c.ink);
    final pill = BorderRadius.circular(25);
    return SizedBox(
      width: 50,
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          key: ValueKey('call-action-fill-$label'),
          decoration: BoxDecoration(
            borderRadius: pill,
            color: background,
            gradient: color != null && onPressed != null
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.alphaBlend(const Color(0x42FFFFFF), background),
                      background,
                      Color.alphaBlend(const Color(0x242D194F), background),
                    ],
                  )
                : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: ValueKey('call-option-$label'),
                tooltip: label,
                style: IconButton.styleFrom(
                  foregroundColor: effectiveInk,
                  disabledForegroundColor: effectiveInk.withValues(alpha: .55),
                  minimumSize: const Size.square(48),
                  padding: EdgeInsets.zero,
                ),
                onPressed: onPressed,
                icon: Icon(icon, size: 21),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(3, 0, 3, 10),
                child: SizedBox(
                  height: MediaQuery.textScalerOf(context).scale(9) * 2.35,
                  child: Center(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        height: 1.08,
                        fontWeight: FontWeight.w700,
                        fontSize: 9,
                        color: effectiveInk.withValues(
                          alpha: onPressed == null ? .65 : 1,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
