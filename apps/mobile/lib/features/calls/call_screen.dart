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
      onMinimize;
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
    final avatar = Container(
      padding: EdgeInsets.all(size > 32 ? 9 : 3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.isDark
            ? Colors.white.withValues(alpha: 0.07)
            : colors.glassSolid,
        border: Border.all(color: colors.isDark ? Colors.white30 : colors.edge),
      ),
      child: AvatarBadge(name: partnerName, photoUrl: photo, size: size),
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
    final ink = colors.isDark || showRemote ? Colors.white : colors.ink;
    // Video luminance can change every frame. A translucent dark scrim gives
    // the white foreground a readable floor without hiding the footage.
    Widget hud(String region, Widget child) => !colors.isDark && showRemote
        ? DecoratedBox(
            key: ValueKey('light-call-video-glass-$region'),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: .59),
              border: Border.all(color: Colors.white24),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: child,
            ),
          )
        : child;
    return Material(
      color: colors.isDark ? const Color(0xFF100D21) : colors.bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!showRemote && colors.isDark)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0, -0.3),
                  radius: 0.9,
                  colors: [
                    Color(0xFF332445),
                    Color(0xFF171328),
                    Color(0xFF0D0B1A),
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
              dark: colors.isDark,
              controlsVisible: controlsVisible,
            ),
          _CallHudFade(
            key: const ValueKey('call-control-chrome'),
            visible: controlsVisible,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hud(
                      'header',
                      Row(
                        children: [
                          Icon(
                            video
                                ? Icons.videocam_outlined
                                : Icons.call_outlined,
                            size: 18,
                            color: colors.isDark
                                ? colors.tide
                                : colors.activePillInk,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Pairzee  /  $type call',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (live && onMinimize != null)
                            IconButton(
                              tooltip: 'Minimize call',
                              onPressed: onMinimize,
                              icon: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: ink,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (showRemote)
                      hud(
                        'person',
                        Row(
                          children: [
                            _avatar(colors, size: 24),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                partnerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 22,
                                ),
                              ),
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
                                        style: TextStyle(color: colors.isDark
                                            ? Colors.white70
                                            : colors.ink2),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                    ),
                    Center(
                      child: hud(
                        'elapsed',
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            phase == PairzeeCallPhase.connecting && !video
                                ? 'Connecting audio…'
                                : status,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: phase == PairzeeCallPhase.active &&
                                      colors.isDark
                                  ? colors.tide
                                  : ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: hud(
                        'actions',
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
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
                                    onPressed: onCamera,
                                  ),
                                if (video && cameraOn)
                                  _CallAction(
                                  onVideo: showRemote,
                                    label: 'Flip camera',
                                    icon: Icons.flip_camera_android_rounded,
                                    onPressed: onSwitchCamera,
                                  ),
                                _CallAction(
                                  onVideo: showRemote,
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
    required this.dark,
    required this.controlsVisible,
  });

  final Widget? local;
  final Widget? remote;
  final String partnerName;
  final bool dark;
  final bool controlsVisible;

  @override
  State<_CallVideoStage> createState() => _CallVideoStageState();
}

class _CallVideoStageState extends State<_CallVideoStage> {
  bool _selfFocused = false;
  _PreviewCorner _corner = _PreviewCorner.topRight;
  Offset? _dragPosition;
  Offset? _lastPointer;

  @override
  void didUpdateWidget(covariant _CallVideoStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.local == null || widget.remote == null) {
      _selfFocused = false;
      _dragPosition = null;
      _lastPointer = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final both = widget.local != null && widget.remote != null;
    final selfFocused = both && _selfFocused;
    final duration = _reduceCallMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return LayoutBuilder(
      builder: (context, limits) {
        final full = Offset.zero & limits.biggest;
        final localOnly = widget.remote == null;
        final usableHeight =
            (full.height - safe.vertical).clamp(0.0, full.height).toDouble();
        final usableWidth =
            (full.width - safe.horizontal).clamp(0.0, full.width).toDouble();
        // Keep clear of the top controls and bottom action row(s), including
        // when hidden, so tapping the canvas never moves the preview.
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
        final previewPosition = clampPosition(
          _dragPosition ?? corners[_corner]!,
        );
        final preview = previewPosition & Size(previewW, previewH);

        void selectCorner(_PreviewCorner corner) => setState(() {
              _corner = corner;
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
          final radius = BorderRadius.circular(large ? 0 : 18);
          final label = self
              ? 'Show yourself full screen'
              : 'Show ${widget.partnerName} full screen';
          final swap = !large && both
              ? () {
                  setState(() => _selfFocused = !_selfFocused);
                }
              : null;
          final contents = Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(child: texture),
              if (large && widget.dark)
                IgnorePointer(
                  child: _CallHudFade(
                    visible: widget.controlsVisible,
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black54,
                            Colors.transparent,
                            Colors.transparent,
                            Colors.black87,
                          ],
                          stops: [0, .24, .62, 1],
                        ),
                      ),
                    ),
                  ),
                ),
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
                          color: Colors.black.withValues(alpha: .72),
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
                              if (swap != null) ...[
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
              Positioned.fill(
                child: IgnorePointer(
                  child: _CallHudFade(
                    visible: widget.controlsVisible,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border:
                            large ? null : Border.all(color: Colors.white54),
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
            child: ClipRRect(borderRadius: radius, child: contents),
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

  void _settle() {
    if (!_dragging) return;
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
            .clamp(0.0, availableWidth < availableHeight * .75
                ? availableWidth : availableHeight * .75)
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
                color: renderVideo ? Colors.white : c.ink,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (showStatus) Text(
              widget.status,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: renderVideo ? Colors.white70 : c.ink2,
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
                onPanEnd: (_) => _settle(),
                onPanCancel: _settle,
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
                    elevation: 6,
                    borderRadius: shape,
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (renderVideo) IgnorePointer(child: widget.preview!),
                        if (renderVideo)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.black.withValues(alpha: .55), Colors.black87],
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                                child: info,
                              ),
                            ),
                          )
                        else
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 5),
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
                        if (height >= 114)
                          Positioned(
                            top: 4,
                            left: 0,
                            right: 0,
                            child: Icon(Icons.drag_handle_rounded, size: 17,
                              color: renderVideo ? Colors.white : c.ink2),
                          ),
                        if (!renderVideo)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: shape,
                                  border: Border.all(color: c.edge),
                                ),
                              ),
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
    return SizedBox(
      width: 62,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (c.isDark)
            IconButton.filled(
              tooltip: label,
              style: IconButton.styleFrom(
                backgroundColor: color ?? const Color(0xFF332947),
                foregroundColor: foreground ?? Colors.white,
                minimumSize: const Size.square(50),
              ),
              onPressed: onPressed,
              icon: Icon(icon, size: 22),
            )
          else
            Material(
              type: MaterialType.transparency,
              child: Ink(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: onPressed == null ? null : c.brandGrad,
                  color: onPressed == null ? c.bg2 : null,
                ),
                child: IconButton(
                  tooltip: label,
                  style: IconButton.styleFrom(
                    foregroundColor:
                        isDanger ? const Color(0xFF982247) : c.onAccent,
                    minimumSize: const Size.square(50),
                  ),
                  onPressed: onPressed,
                  icon: Icon(icon, size: 22),
                ),
              ),
            ),
          const SizedBox(height: 4),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 10,
              color: c.isDark || onVideo ? Colors.white : c.ink2,
            ),
          ),
        ],
      ),
    );
  }
}
