import 'dart:async';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_state.dart';
import '../../core/youtube_share_intake.dart';
import '../../theme/pairzee_theme.dart';
import 'watch_mini_controls.dart';

/// A transparent overlay above the Navigator, so the same Watch surface can
/// follow app tabs and sheets without moving or recreating the WebView.
class PairzeeWatchLayer extends StatefulWidget {
  const PairzeeWatchLayer({super.key, required this.child});
  final Widget child;

  @override
  State<PairzeeWatchLayer> createState() => _PairzeeWatchLayerState();
}

class _PairzeeWatchLayerState extends State<PairzeeWatchLayer> {
  final _key = GlobalKey<OverlayState>();

  @override
  Widget build(BuildContext context) => _WatchOverlayScope(
    overlayKey: _key,
    child: Stack(fit: StackFit.expand, children: [
      widget.child,
      Overlay(key: _key),
    ]),
  );
}

class _WatchOverlayScope extends InheritedWidget {
  const _WatchOverlayScope({required this.overlayKey, required super.child});
  final GlobalKey<OverlayState> overlayKey;

  @override
  bool updateShouldNotify(_WatchOverlayScope oldWidget) =>
      oldWidget.overlayKey != overlayKey;
}

/// Keeps the same YouTube surface attached when changing in-app tabs.
class WatchNavigationHost extends StatefulWidget {
  const WatchNavigationHost({
    super.key,
    required this.appState,
    required this.page,
    this.obscuresWatch,
    this.nativePip,
    this.onFullscreenChanged,
    this.playerPlaceholderBuilder,
  });

  final AppState appState;
  final Widget page;
  final ValueListenable<bool>? obscuresWatch;
  final ValueListenable<bool>? nativePip;
  final ValueChanged<bool>? onFullscreenChanged;
  final Widget Function(BuildContext, String)? playerPlaceholderBuilder;

  @override
  State<WatchNavigationHost> createState() => _WatchNavigationHostState();
}

class _WatchNavigationHostState extends State<WatchNavigationHost> with WidgetsBindingObserver {
  String? _joinedPair;
  String? _shareDraft;
  bool _taking = false;
  bool _draftRoutePending = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    YouTubeShareIntake.instance.setOnAvailable(_takeShare);
    widget.appState.addListener(_showDraftIfReady);
    WidgetsBinding.instance.addPostFrameCallback((_) => _takeShare());
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    YouTubeShareIntake.instance.setOnAvailable(null);
    widget.appState.removeListener(_showDraftIfReady);
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_takeShare());
  }
  Future<void> _takeShare() async {
    if (!mounted || _taking) return;
    _taking = true;
    try {
      final link = await YouTubeShareIntake.instance.takePending();
      if (link == null || !mounted) return;
      if (widget.appState.user?.pairId == null && widget.appState.pair == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Pair with someone to watch together.')),
        );
        return;
      }
      setState(() => _shareDraft = link);
      _draftRoutePending = true;
      _showDraftIfReady();
    } on PlatformException {
      // Paste link remains available if the Android handoff fails.
    } finally {
      _taking = false;
    }
  }

  void _showDraftIfReady() {
    if (!_draftRoutePending || widget.appState.pair == null) return;
    _draftRoutePending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.appState.pair == null) return;
      widget.appState.setPairSubTab(3);
      widget.appState.setTab(1);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.appState,
    builder: (context, _) {
      final app = widget.appState;
      final pairId = app.pair?.id;
      final full = pairId != null && app.activeTab == 1 && app.pairSubTab == 3;
      if (_joinedPair != pairId) _joinedPair = null;
      if (full) _joinedPair = pairId;

      Widget host(bool obscured, bool nativePip) => WatchTab(
        appState: app,
        page: widget.page,
        fullControls: full,
        dockPairId: _joinedPair,
        obscured: obscured,
        nativePip: nativePip,
        sharedLinkDraft: _shareDraft,
        onFullscreenChanged: widget.onFullscreenChanged,
        playerPlaceholderBuilder: widget.playerPlaceholderBuilder,
      );
      return ListenableBuilder(
        listenable: Listenable.merge([widget.obscuresWatch, widget.nativePip]),
        builder: (_, __) => host(
          widget.obscuresWatch?.value ?? false,
          widget.nativePip?.value ?? false,
        ),
      );
    },
  );
}

/// Places Watch controls in Pair Space's scroll content without mounting
/// another player or creating another socket subscription.
class WatchControlsSlot extends StatelessWidget {
  const WatchControlsSlot({super.key});

  @override
  Widget build(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_WatchControlsScope>()
          ?.controls ??
      const SizedBox.shrink();
}

class _WatchControlsScope extends InheritedWidget {
  const _WatchControlsScope({required this.controls, required super.child});

  final Widget? controls;

  @override
  bool updateShouldNotify(_WatchControlsScope oldWidget) =>
      controls != oldWidget.controls;
}

class WatchTab extends StatefulWidget {
  const WatchTab({
    super.key,
    required this.appState,
    this.playerPlaceholderBuilder,
    this.page,
    this.fullControls = true,
    this.dockPairId,
    this.obscured = false,
    this.nativePip = false,
    this.sharedLinkDraft,
    this.onFullscreenChanged,
  });
  final AppState appState;
  final Widget? page;
  final bool fullControls;
  final String? dockPairId;
  final bool obscured;
  final bool nativePip;
  final String? sharedLinkDraft;
  final ValueChanged<bool>? onFullscreenChanged;

  /// Widget-test seam for rendering a loaded state without a platform view.
  final Widget Function(BuildContext, String)? playerPlaceholderBuilder;

  @override
  State<WatchTab> createState() => _WatchTabState();
}

class _WatchTabState extends State<WatchTab> with WidgetsBindingObserver {
  static const _identityChannel = MethodChannel('app.pairzee/security');
  static final _appIdPattern = RegExp(
    r'^[a-zA-Z][a-zA-Z0-9_]*(\.[a-zA-Z][a-zA-Z0-9_]*)+$',
  );
  String? _resolvedOrigin;
  static final _idPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
  final _url = TextEditingController();
  final _clock = Stopwatch()..start();
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _timeout;
  Timer? _tick;
  WebViewController? _web;
  Object? _socket;
  String? _pairId, _video, _error, _playerError;
  bool _connected = false, _playing = false, _ready = false;
  bool _sending = false, _blocked = false;
  int _roomEpoch = 0, _playerEpoch = 0, _sample = 0;
  int _playerSyncGeneration = 0;
  int _lifecycleEpoch = 0;
  int? _updated;
  bool _foreground = false;
  bool _awaitingSnapshot = false;
  bool _viewportVisible = false;
  bool _visibilityUpdateQueued = false;
  bool _nextViewportVisible = false;
  bool _dismissed = false;
  bool _fullscreen = false, _miniShown = false;
  bool _miniControlsVisible = false;
  Timer? _miniIdle;
  Timer? _miniReturn;
  bool _miniReturning = false;
  bool? _miniParkedLeft;
  bool _miniDragWasLive = false;
  Route<void>? _nativeYouTubeFullscreen;
  bool get _nativeYouTubeVisible => _nativeYouTubeFullscreen?.isCurrent == true;
  bool _miniLiveRequested = false;
  Offset? _miniOffset;
  Offset? _miniDragOrigin;
  Offset? _miniDragAnchor;
  double? _miniDragWantedX;
  int? _miniVideoPointer;
  Offset? _miniVideoDown;
  int? _miniVideoDownAt;
  bool _miniDragging = false;
  bool _miniDropReady = false;
  bool _floatingFullscreen = false;
  final _followDeviceRotation = ValueNotifier(false);
  bool _landscapeRequested = false;
  bool _wantFullscreenOrientation = false;
  bool _orientationUpdateQueued = false;

  Route<void>? _floatingFullRoute;
  final _inlineLink = LayerLink();
  final _watchPageBounds = GlobalKey();
  final _inlineVideoBounds = GlobalKey();
  bool _trackInlineVideo = false;
  bool _measureInlineQueued = false;
  final _floatingLink = LayerLink();
  OverlayEntry? _watchEntry;
  WidgetBuilder? _watchLayerBuilder;
  bool _layerUpdateQueued = false;
  String? _locallyPausedVideo;
  double? _localPausePosition;

  bool? _pendingTransport;
  bool _playedBeforePreview = false;

  bool get _playingHere =>
      _video != null && _video != _locallyPausedVideo &&
      (_pendingTransport ?? _playing);
  bool _actuallyPlaying = false;
  (String, String)? _reportedActivity;
  double _position = 0;
  double? _duration;

  @override
  void initState() {
    super.initState();
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _url.text = widget.sharedLinkDraft ?? '';
    widget.appState.addListener(_connectionChanged);
    _sub = widget.appState.onWatchState.listen(_receiveWatchState);
    _connectionChanged();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_connected && !_blocked && _foreground && _viewportVisible) {
        _syncPlayer();
        _updateLiveActivity(heartbeat: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = state == AppLifecycleState.resumed;
    if (!mounted || _foreground == next) return;
    _lifecycleEpoch++;
    setState(() {
      _foreground = next;
      if (!next) {
        _miniDragging = _miniDropReady = _miniDragWasLive = false;
        _miniControlsVisible = _miniReturning = false;
        _miniIdle?.cancel();
        _miniReturn?.cancel();
      }
    });
    if (next) {
      _awaitingSnapshot = true;
      _syncPlayer();
      if (_connected) unawaited(_sync());
    } else {
      _syncPlayer();
    }
  }

  @override
  void didUpdateWidget(covariant WatchTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sharedLinkDraft != null && widget.sharedLinkDraft != oldWidget.sharedLinkDraft) {
      _url.text = widget.sharedLinkDraft!;
    }
    if (widget.fullControls && !oldWidget.fullControls) {
      _dismissed = false;
      _miniShown = _miniControlsVisible = _miniLiveRequested = false;
      _miniParkedLeft = null;
      _miniReturning = false;
      _miniIdle?.cancel();
      _miniReturn?.cancel();
    } else if (!widget.fullControls && oldWidget.fullControls) {
      _miniShown = _video != null && !_dismissed;
      _miniControlsVisible = _miniDragging = _miniDropReady = false;
      if (_fullscreen) {
        _fullscreen = false;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_fullscreen) widget.onFullscreenChanged?.call(false);
        });
      }
    }
    if (oldWidget.dockPairId != widget.dockPairId) _connectionChanged();
    if (oldWidget.obscured != widget.obscured || oldWidget.nativePip != widget.nativePip) {
      _miniControlsVisible = false;
      _miniIdle?.cancel();
      _syncPlayer();
      if ((widget.obscured || widget.nativePip) && _nativeYouTubeFullscreen != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final r = _nativeYouTubeFullscreen;
          if (mounted && r?.isCurrent == true) r?.navigator?.pop();
        });
      }
      if ((widget.obscured || widget.nativePip) && _floatingFullscreen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _closeFloatingFullscreen();
        });
      }
    }
  }

  void _updateViewportVisibility(bool visible) {
    _nextViewportVisible = visible;
    if (_viewportVisible == visible || _visibilityUpdateQueued) return;
    _visibilityUpdateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityUpdateQueued = false;
      if (!mounted || _viewportVisible == _nextViewportVisible) return;
      _viewportVisible = _nextViewportVisible;
      _syncPlayer();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _measureInlineVideo() {
    if (!_trackInlineVideo || _measureInlineQueued) return;
    _measureInlineQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureInlineQueued = false;
      if (!mounted || !_trackInlineVideo) return;
      final video = _inlineVideoBounds.currentContext?.findRenderObject();
      final page = _watchPageBounds.currentContext?.findRenderObject();
      if (video is! RenderBox || page is! RenderBox ||
          !video.attached || !page.attached || !video.hasSize || !page.hasSize) {
        _updateViewportVisibility(false);
        return;
      }
      final videoRect = video.localToGlobal(Offset.zero) & video.size;
      final pageRect = page.localToGlobal(Offset.zero) & page.size;
      final visible = videoRect.intersect(pageRect);
      _updateViewportVisibility(!visible.isEmpty &&
          visible.width * visible.height >= videoRect.width * videoRect.height / 2);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.appState.removeListener(_connectionChanged);
    _timeout?.cancel();
    _tick?.cancel();
    _miniIdle?.cancel();
    _miniReturn?.cancel();
    _setLandscapeRequest(false);
    _followDeviceRotation.dispose();
    final floatingRoute = _floatingFullRoute;
    if (floatingRoute != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (floatingRoute.isCurrent) floatingRoute.navigator?.pop();
      });
    }
    final nativeRoute = _nativeYouTubeFullscreen;
    if (nativeRoute != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (nativeRoute.isCurrent) nativeRoute.navigator?.pop();
      });
    }
    _sub?.cancel();
    _watchEntry?.remove();
    _watchEntry?.dispose();
    _watchEntry = null;
    _stopLiveActivity();
    _url.dispose();
    super.dispose();
  }

  void _resetPlayer() {
    _miniLiveRequested = false;
    _playedBeforePreview = _actuallyPlaying = false;
    _pendingTransport = null;
    _playerEpoch++;
    _timeout?.cancel();
    _ready = _blocked = false;
    _duration = null;
    _web = null;
    _playerError = null;
  }

  void _connectionChanged() {
    if (!mounted) return;
    final app = widget.appState;
    final currentId = app.pair?.id;
    final pairId = widget.page == null || currentId == widget.dockPairId
        ? currentId
        : null;
    final connected = app.socketConnected && pairId != null;
    final pairChanged = pairId != _pairId;
    if (!pairChanged && connected == _connected && app.socket == _socket) {
      return;
    }
    setState(() {
      _roomEpoch++;
      _pairId = pairId;
      _socket = app.socket;
      _connected = connected;
      _sending = false;
      _pendingTransport = null;
      _error = null;
      if (pairChanged) {
        _resetPlayer();
        _video = null;
        _playing = false;
        _locallyPausedVideo = null;
        _localPausePosition = null;
        _miniOffset = _miniDragOrigin = _miniDragAnchor = null;
        _miniParkedLeft = null;
        _miniIdle?.cancel();
        _dismissed = _fullscreen = _miniShown = _miniControlsVisible = false;
      }
    });
    if (pairChanged || !connected) _stopLiveActivity();
    if (pairChanged && _floatingFullscreen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeFloatingFullscreen();
      });
    }
    if (pairChanged && _nativeYouTubeFullscreen != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final route = _nativeYouTubeFullscreen;
        if (mounted && route?.isCurrent == true) route?.navigator?.pop();
      });
    }
    if (connected) {
      // A reconnect may land on a fresh realtime process.
      _updated = null;
      _awaitingSnapshot = true;
      _syncPlayer();
      _sync();
    } else {
      _syncPlayer();
    }
  }

  Future<void> _sync() => _send('watch:sync', null, background: true);

  Future<void> _send(
    String event,
    Map<String, dynamic>? payload, {
    bool background = false,
  }) async {
    final socket = widget.appState.socket;
    final transport = event == 'watch:play' || event == 'watch:pause';
    if (socket == null || !_connected || (!background && _sending)) return;
    final epoch = _roomEpoch;
    final lifecycleEpoch = _lifecycleEpoch;
    final previous = _updated;
    if (!background) {
      setState(() {
        _sending = true;
        _error = null;
      });
    }
    try {
      final raw = await socket.timeout(7000).emitWithAckAsync(event, payload);
      if (!mounted ||
          epoch != _roomEpoch ||
          (background && (_updated != previous || lifecycleEpoch != _lifecycleEpoch))) {
        return;
      }
      if (raw is Map && raw['ok'] == true && raw['data'] is Map) {
        _apply(Map<String, dynamic>.from(raw['data'] as Map), transportAck: transport);
      } else {
        setState(
          () => _error = raw is Map && raw['error'] is String
              ? raw['error'] as String
              : 'Could not sync playback. Try again.',
        );
      }
    } catch (_) {
      if (mounted &&
          epoch == _roomEpoch &&
          (!background || (_updated == previous && lifecycleEpoch == _lifecycleEpoch))) {
        setState(() => _error = 'The watch room did not respond. Try again.');
      }
    } finally {
      if (mounted && epoch == _roomEpoch && !background) {
        setState(() {
          _sending = false;
          if (transport) _pendingTransport = null;
        });
        if (transport) _syncPlayer();
      }
    }
  }

  double get _now {
    final elapsed = _playing
        ? (_clock.elapsedMilliseconds - _sample) / 1000
        : 0;
    return (_position + elapsed).clamp(0, _duration ?? 86400.0).toDouble();
  }

  void _receiveWatchState(Map<String, dynamic> state) => _apply(state);

  void _apply(Map<String, dynamic> state, {bool transportAck = false}) {
    if (!mounted || !_connected) return;
    final rawId = state['videoId'];
    if (rawId != null && (rawId is! String || !_idPattern.hasMatch(rawId))) {
      return;
    }
    final id = rawId as String?;
    final stamp = (state['updatedAt'] as num?)?.toInt();
    if (stamp == null || (_updated != null && stamp < _updated!)) return;
    // A broadcast and its acknowledgment carry the same monotonic room stamp.
    // Neither duplicates nor old snapshot replies should rewind position or
    // unset a newer local intent.
    if (stamp == _updated) {
      if (_awaitingSnapshot || transportAck) {
        setState(() {
          _awaitingSnapshot = false;
          if (transportAck) _pendingTransport = null;
        });
        _syncPlayer();
      }
      return;
    }
    final changed = _video != id;
    if (changed) {
      _miniIdle?.cancel();
      _miniReturn?.cancel();
      _miniControlsVisible = _miniReturning = false;
      _miniParkedLeft = null;
    }
    final lag = ((state['serverTime'] as num? ?? stamp) - stamp).clamp(
      0,
      86400000,
    );
    setState(() {
      _updated = stamp;
      _awaitingSnapshot = false;
      if (changed) _resetPlayer();
      _video = id;
      _playing = id != null && state['playing'] == true;
      if (transportAck) _pendingTransport = null;
      if (changed || (!_playing && _pendingTransport != true)) {
        _locallyPausedVideo = null;
        _localPausePosition = null;
        _playedBeforePreview = false;
        if (changed) _miniControlsVisible = _miniLiveRequested = false;
      }
      _position =
          ((state['position'] as num?) ?? 0).toDouble() +
          (_playing ? lag / 1000 : 0);
      _sample = _clock.elapsedMilliseconds;
      _error = null;
    });
    _updateLiveActivity();
    if (changed && id != null) {
      _open(id);
    } else {
      _syncPlayer();
    }
  }

  // The embed's Referer host must be the actual Android application ID.
  // In particular the sideloaded Push QA app has a distinct install ID.
  Future<String> _embedOrigin() async {
    final cached = _resolvedOrigin;
    if (cached != null) return cached;
    final info = await _identityChannel.invokeMapMethod<String, dynamic>(
      'getAppVersion',
    );
    final id = info?['packageName'];
    if (id is! String || !_appIdPattern.hasMatch(id)) {
      throw StateError('Missing Android application ID');
    }
    return _resolvedOrigin = 'https://${id.toLowerCase()}';
  }

  Future<void> _open(String id) async {
    if (widget.playerPlaceholderBuilder != null) return;
    final epoch = ++_playerEpoch;
    try {
      final origin = await _embedOrigin();
      if (!mounted || epoch != _playerEpoch) return;
      final ctrl = WebViewController();
      setState(() {
        _web = ctrl;
        _ready = _blocked = false;
        _playerError = null;
      });
      _timeout?.cancel();
      _timeout = Timer(const Duration(seconds: 20), () {
        _failed(
          epoch,
          'YouTube did not load. Check your connection and retry.',
        );
      });
      await ctrl.setJavaScriptMode(JavaScriptMode.unrestricted);
      await ctrl.setBackgroundColor(Colors.black);
      final android = ctrl.platform;
      if (android is AndroidWebViewController) {
        await android.setCustomWidgetCallbacks(
          onShowCustomWidget: (view, hide) {
            if (!mounted || epoch != _playerEpoch || !_localPlaybackAllowed ||
                _nativeYouTubeFullscreen != null) {
              hide();
              return;
            }
            final route = MaterialPageRoute<void>(
              fullscreenDialog: true,
              builder: (context) => ColoredBox(
                color: Colors.black,
                child: SafeArea(
                  child: Column(children: [
                    _fullscreenActions(() => Navigator.of(context).maybePop()),
                    Expanded(child: view),
                  ]),
                ),
              ),
            );
            if (!_fullscreen && !_floatingFullscreen) {
              _followDeviceRotation.value = false;
            }
            setState(() => _nativeYouTubeFullscreen = route);
            unawaited(Navigator.of(context, rootNavigator: true)
                .push(route).whenComplete(() {
              if (_nativeYouTubeFullscreen == route) {
                if (mounted) setState(() => _nativeYouTubeFullscreen = null);
                hide();
              }
            }));
          },
          onHideCustomWidget: () {
            final route = _nativeYouTubeFullscreen;
            if (mounted && route != null) {
              setState(() => _nativeYouTubeFullscreen = null);
              if (route.isCurrent) route.navigator?.pop();
            }
          },
        );
      }
      await ctrl.addJavaScriptChannel(
        'PairzeeWatch',
        onMessageReceived: (m) => _message(epoch, m.message),
      );
      await ctrl.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) =>
              !r.isMainFrame ||
                  r.url == 'about:blank' ||
                  r.url == origin ||
                  r.url == '$origin/'
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onWebResourceError: (e) {
            if (e.isForMainFrame == true) {
              _failed(
                epoch,
                'YouTube could not load. Check your connection and retry.',
              );
            }
          },
        ),
      );
      if (!mounted || epoch != _playerEpoch) return;
      await ctrl.loadHtmlString(_html(id, origin), baseUrl: '$origin/');
    } catch (_) {
      _failed(epoch, 'Could not open the YouTube player. Try again.');
    }
  }

  void _failed(int epoch, String error) {
    if (!mounted || epoch != _playerEpoch) return;
    _timeout?.cancel();
    _actuallyPlaying = false;
    _stopLiveActivity();
    setState(() {
      _ready = _blocked = false;
      _playedBeforePreview = false;
      _playerError = error;
    });
  }

  void _message(int epoch, String message) {
    if (!mounted || epoch != _playerEpoch) return;
    try {
      final data = jsonDecode(message);
      if (data is! Map) return;
      final duration = data['duration'];
      if (duration is num && duration.isFinite && duration > 0) {
        _duration = duration.toDouble();
      }
      switch (data['type']) {
        case 'ready':
          _timeout?.cancel();
          setState(() {
            _ready = true;
            _playerError = null;
          });
          _syncPlayer();
        case 'autoplayBlocked':
          if (!_shouldPlayLocally) break;
          _actuallyPlaying = false;
          _stopLiveActivity();
          setState(() {
            _playedBeforePreview = false;
            _blocked = true;
          });
        case 'nativePlay':
          // The IFrame can report a user-initiated center Play before the
          // room has been told to play. Don't reverse a visible user action.
          if (!_localPlaybackAllowed || !_connected || _sending) {
            _syncPlayer();
            break;
          }
          if (!_playingHere) _setRoomPlayback(true, _localPausePosition ?? _now);
          if (_shouldPlayLocally) {
            setState(() {
              _playedBeforePreview = _actuallyPlaying = true;
              _blocked = false;
            });
            _updateLiveActivity();
          }
        case 'playing':
          if (!_shouldPlayLocally) {
            _syncPlayer();
            break;
          }
          setState(() {
            _playedBeforePreview = _actuallyPlaying = true;
            _blocked = false;
          });
          _updateLiveActivity();
        case 'buffering':
          // Do not refresh while buffering; a short seek needn't flash the notch.
          setState(() => _actuallyPlaying = false);
        case 'idle':
          setState(() {
            _actuallyPlaying = false;
            // The preview has no WebView and is not background playback.
            if (_shouldPlayLocally) _playedBeforePreview = false;
          });
          _stopLiveActivity();
        case 'ended':
          setState(() => _playedBeforePreview = _actuallyPlaying = false);
          _stopLiveActivity();
          if (_connected &&
              _playingHere &&
              _foreground &&
              _viewportVisible &&
              _duration != null) {
            _setRoomPlayback(false, _duration!);
          }
        case 'error':
          _failed(epoch, switch (data['code']) {
            100 => 'This YouTube video is private or unavailable.',
            101 || 150 =>
              'The owner blocks playback outside YouTube. Try another video.',
            153 =>
              'YouTube could not verify the embedded player. Retry or try another video.',
            _ =>
              'YouTube could not play this video. Retry or try another video.',
          });
      }
    } catch (_) {
      // Ignore malformed page messages.
    }
  }

  void _stopLiveActivity() {
    final previous = _reportedActivity;
    _reportedActivity = null;
    if (previous == null) return;
    widget.appState.sendDrawEvent('watch:activity', {
      'pairId': previous.$1,
      'videoId': previous.$2,
      'active': false,
    });
  }

  void _updateLiveActivity({bool heartbeat = false}) {
    final pair = _pairId;
    final video = _video;
    if (!_foreground ||
        widget.obscured || widget.nativePip ||
        !_viewportVisible || _dismissed ||
        !_connected ||
        !_ready ||
        _blocked ||
        !_playingHere ||
        pair == null ||
        video == null ||
        widget.appState.user?.pairId != pair) {
      _stopLiveActivity();
      return;
    }
    final key = (pair, video);
    if (_reportedActivity != null && _reportedActivity != key) {
      _stopLiveActivity();
    }
    if (!_actuallyPlaying || (_reportedActivity == key && !heartbeat)) return;
    if (widget.appState.sendDrawEvent('watch:activity', {
      'pairId': pair,
      'videoId': video,
      'active': true,
    })) {
      _reportedActivity = key;
    }
  }

  bool get _localPlaybackAllowed => _foreground && _viewportVisible &&
      !_dismissed && !_awaitingSnapshot && !widget.obscured && !widget.nativePip;

  bool get _shouldPlayLocally =>
      _localPlaybackAllowed && _connected && _playingHere;

  void _syncPlayer() {
    if (!_shouldPlayLocally && (_actuallyPlaying || _blocked)) {
      setState(() {
        _actuallyPlaying = false;
        _blocked = false;
      });
    }
    _updateLiveActivity();
    final ctrl = _web;
    if (ctrl == null || !_ready) return;
    final epoch = _playerEpoch;
    final sync = ++_playerSyncGeneration;
    final localPosition = _localPausePosition ?? _now;
    final allowNativePlay = _connected && _pendingTransport != false;
    final command = _localPlaybackAllowed
        ? 'syncPlayer($_shouldPlayLocally, $localPosition, $allowNativePlay);'
        : 'pauseLocalPlayer();';
    final android = ctrl.platform;
    final explicitMiniPlay = _miniLiveRequested && _shouldPlayLocally;
    bool current() => mounted && epoch == _playerEpoch &&
        sync == _playerSyncGeneration;
    Future<void> apply() async {
      try {
        if (android is AndroidWebViewController && explicitMiniPlay) {
          // The user tapped a Flutter Play button, not inside this Android
          // WebView. Transfer only that visible mini-player intent. The
          // iframe still handles YouTube's own playback restrictions.
          try {
            await android.setMediaPlaybackRequiresUserGesture(false);
          } catch (_) {
            // Leave the native play control available.
          }
        }
        if (!current()) return;
        await ctrl.runJavaScript(command);
        if (android is AndroidWebViewController && !explicitMiniPlay && current()) {
          try {
            await android.setMediaPlaybackRequiresUserGesture(true);
          } catch (_) {
            // The JS transport already enforces visibility.
          }
        }
      } catch (_) {
        if (current()) {
          _failed(epoch, 'Lost the YouTube player. Retry to rejoin playback.');
        }
      }
    }
    unawaited(apply());
  }

  void _armIframePlay() {
    final ctrl = _web;
    if (ctrl == null || !_ready || !_localPlaybackAllowed ||
        !_connected || _sending || _playingHere) {
      return;
    }
    unawaited(ctrl.runJavaScript('armNativePlay();').catchError((Object _) {}));
  }

  void _load() {
    final link = _url.text.trim();
    if (link.isEmpty) {
      setState(() => _error = 'Paste a YouTube video link or ID first.');
      return;
    }
    FocusScope.of(context).unfocus();
    _send('watch:load', {'videoId': link});
  }

  void _toggle() => _setRoomPlayback(!_playingHere, _localPausePosition ?? _now);

  void _setRoomPlayback(bool play, double position) {
    final id = _video;
    if (id == null || !_connected || _sending) return;
    if (widget.appState.socket == null) return;
    setState(() {
      _pendingTransport = play;
      _locallyPausedVideo = play ? null : id;
      _localPausePosition = play ? null : position;
      if (!play) _playedBeforePreview = false;
    });
    _syncPlayer();
    _send(play ? 'watch:play' : 'watch:pause', {
      'videoId': id,
      if (!play) 'position': position,
      if (play && _duration != null && position >= _duration! - 0.25)
        'position': 0,
    });
  }

  void _seek(double offset) {
    _send('watch:seek', {
      'videoId': _video,
      'position': (_now + offset).clamp(0.0, _duration ?? 86400.0),
    });
  }

  String _html(String id, String origin) =>
      '''
<!doctype html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body,#player{margin:0;width:100%;height:100%;background:#000;overflow:hidden}</style>
</head>
<body>
<div id="player"></div>
<script>
let player, ready=false, wantsPlay=false, attemptedPlay=false;
let acceptsNativePlay=false, nativePlayUntil=0;
function armNativePlay() {
  if (ready && acceptsNativePlay && !wantsPlay) nativePlayUntil=Date.now()+8000;
}
function send(type,code) {
  let duration;
  try { duration=player&&player.getDuration&&player.getDuration(); } catch (_) {}
  PairzeeWatch.postMessage(JSON.stringify({type,code,duration}));
}
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    videoId: ${jsonEncode(id)},
    playerVars: {origin: ${jsonEncode(origin)}, playsinline:1, controls:1, fs:1, disablekb:1, rel:0},
    events: {
      onReady() { ready=true; send('ready'); },
      onAutoplayBlocked() {
        if (wantsPlay && player.getPlayerState()!==YT.PlayerState.PLAYING) send('autoplayBlocked');
      },
      onError(event) { send('error',event.data); },
      onStateChange(event) {
        if (event.data===YT.PlayerState.PLAYING) {
          if (player.getPlayerState()!==YT.PlayerState.PLAYING) return;
          if (!wantsPlay) {
            if (!acceptsNativePlay || !nativePlayUntil || Date.now()>nativePlayUntil) {
              player.pauseVideo();
              return;
            }
            nativePlayUntil=0;
            wantsPlay=true;
            attemptedPlay=true;
            send('nativePlay');
            return;
          }
          attemptedPlay=true;
          send('playing');
        }
        else if (event.data===YT.PlayerState.ENDED) send('ended');
        else if (event.data===YT.PlayerState.BUFFERING) send('buffering');
        else if (event.data===YT.PlayerState.PAUSED || event.data===YT.PlayerState.UNSTARTED ||
                 event.data===YT.PlayerState.CUED) {
          // Some YouTube transitions deliver the old PAUSED event after a
          // newer play request. Only publish an idle event still true in the
          // player. Explicit onAutoplayBlocked handles real browser denial.
          if (event.data===player.getPlayerState()) send('idle');
        }
      }
    }
  });
}
function pauseLocalPlayer() {
  acceptsNativePlay=false;
  nativePlayUntil=0;
  pausePlayback();
}
function pausePlayback() {
  wantsPlay=false;
  attemptedPlay=false;
  if (!ready || !player) return;
  const state=player.getPlayerState();
  if (state===YT.PlayerState.PLAYING || state===YT.PlayerState.BUFFERING) {
    player.pauseVideo();
  }
}
function syncPlayer(playing,position,allowNativePlay=false) {
  acceptsNativePlay=allowNativePlay;
  if (playing || wantsPlay || !allowNativePlay) nativePlayUntil=0;
  wantsPlay=playing;
  if (!ready || !player) return;
  const duration=player.getDuration();
  const target=duration>0 ? Math.min(duration,position) : position;
  if (!playing) {
    // Pause before seeking. A late PLAYING event (including one caused by
    // seekTo) must not override the desired shared state.
    if (nativePlayUntil && Date.now()<=nativePlayUntil) return;
    pausePlayback();
    if (Math.abs(player.getCurrentTime()-target)>0.25) {
      player.seekTo(target,true);
      player.pauseVideo();
    }
    return;
  }
  const state=player.getPlayerState();
  if (!attemptedPlay) {
    attemptedPlay=true;
    if (Math.abs(player.getCurrentTime()-target)>1.2) player.seekTo(target,true);
    // seekTo can synchronously enter BUFFERING without starting playback.
    if (state!==YT.PlayerState.PLAYING) player.playVideo();
  } else if (state===YT.PlayerState.PLAYING && Math.abs(player.getCurrentTime()-target)>1.2) {
    player.seekTo(target,true);
  }
}
</script>
<script async src="https://www.youtube.com/iframe_api" onerror="send('error')"></script>
</body>
</html>
''';

  Future<void> _findOnYoutube() async {
    final opened = await launchUrl(
      Uri.https('www.youtube.com', '/'),
      mode: LaunchMode.externalApplication,
    );
    if (mounted && !opened) {
      setState(() => _error = 'Could not open YouTube. You can still paste a link.');
    }
  }

  Future<void> _openCurrentInYouTube() async {
    final id = _video;
    if (id == null) return;
    final opened = await launchUrl(
      Uri.https('www.youtube.com', '/watch', {'v': id}),
      mode: LaunchMode.externalApplication,
    );
    if (mounted && !opened) {
      setState(() => _error = 'Could not open this video in YouTube.');
    }
  }

  String get _roomLabel {
    if (!_connected) return 'Connecting to your pair';
    if (_error != null) return 'Sync interrupted';
    if (_sending || _awaitingSnapshot) return 'Syncing with partner';
    return 'Room connected';
  }

  Widget _loadControls(bool enabled) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextField(
        controller: _url,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.go,
        onSubmitted: enabled ? (_) => _load() : null,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.link_rounded),
          labelText: 'YouTube link',
          hintText: 'Paste a YouTube link',
        ),
      ),
      const SizedBox(height: 10),
      PairzeeGradientButton(
        height: 48,
        label: _sending ? 'Loading…' : 'Load for both',
        onPressed: enabled ? _load : null,
      ),
    ],
  );

  Widget _roomStatus(BuildContext context) {
    final c = PairzeeColors.of(context);
    final synced = _connected && !_awaitingSnapshot && !_sending && _error == null;
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          Icon(synced ? Icons.check_circle_outline_rounded : Icons.sync_rounded,
              size: 16, color: synced ? c.ink : c.ink2),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _roomLabel,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c.ink2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _watchHero(BuildContext context, {required bool idle}) {
    final c = PairzeeColors.of(context);
    final theme = Theme.of(context);
    return ClipRRect(
      key: const ValueKey('watch-cinema-hero'),
      borderRadius: BorderRadius.circular(23),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: c.isDark
                ? const [Color(0xFF261537), Color(0xFF3D2455)]
                : const [Color(0xFFFFEEF7), Color(0xFFEADDFD)],
          ),
        ),
        child: Stack(
          children: [
            if (idle)
              const PositionedDirectional(
                end: -26,
                top: -30,
                child: ExcludeSemantics(child: _WatchProjectionArt()),
              ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(16, idle ? 18 : 10, 16, idle ? 18 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (idle) ...[
                    Text(
                      'YOUTUBE  /  SHARED ROOM',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: c.ink2, fontWeight: FontWeight.w800, letterSpacing: 1.25,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Watch Together',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: c.ink, height: 1.04, fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('One video, two seats.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: c.ink2)),
                    const SizedBox(height: 14),
                  ] else ...[
                    Text('Watch Together',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: c.ink, fontWeight: FontWeight.w800,
                        )),
                    const SizedBox(height: 3),
                  ],
                  _roomStatus(context),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _watchControls(BuildContext context) {
    final c = PairzeeColors.of(context);
    final theme = Theme.of(context);
    final idle = _video == null;
    final enabled = _connected && !_sending;
    return Column(
      key: const ValueKey('watch-controls-card'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (idle) ...[
          _watchHero(context, idle: true),
          const SizedBox(height: 10),
        ] else ...[
          _roomStatus(context),
          const SizedBox(height: 6),
        ],
        LiquidGlassCard(
          padding: const EdgeInsets.all(14),
          strong: false,
          radius: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(idle ? 'Choose a video' : 'Change video',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: c.ink, fontWeight: FontWeight.w800,
                  )),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _findOnYoutube,
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: const Text('Find on YouTube', textAlign: TextAlign.center),
              ),
              const SizedBox(height: 4),
              Text('In YouTube, tap Share, then Pairzee.',
                  style: theme.textTheme.bodySmall?.copyWith(color: c.ink2)),
              if (!idle) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _openCurrentInYouTube,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Open this video in YouTube'),
                ),
                Text(
                  'Opens outside your shared room.',
                  style: theme.textTheme.bodySmall?.copyWith(color: c.ink2),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: 14),
              _loadControls(enabled),
              if (idle && _error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                TextButton(
                  onPressed: enabled ? _sync : null,
                  child: const Text('Retry sync'),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _playerFrame(BuildContext context) {
    final c = PairzeeColors.of(context);
    final id = _video;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: c.glass2,
        border: Border.all(color: c.edge),
      ),
      child: id == null
          ? Center(
              child: Icon(
                Icons.play_circle_outline_rounded,
                size: 48,
                color: c.ember,
              ),
            )
          : widget.playerPlaceholderBuilder?.call(context, id) ??
              (_web == null
                  ? const Center(child: PairzeeDotLoader(label: 'Opening video'))
                  : Listener(
                      onPointerDown: (_) => _armIframePlay(),
                      child: WebViewWidget(
                        key: ValueKey(_playerEpoch),
                        controller: _web!,
                      ),
                    )),
    );
  }

  void _setLandscapeRequest(bool lock) {
    if (_landscapeRequested == lock) return;
    _landscapeRequested = lock;
    if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS)) {
      return;
    }
    unawaited(SystemChrome.setPreferredOrientations(
      lock ? const [DeviceOrientation.landscapeLeft] : const [],
    ).catchError((Object _) {
      // The OS can reject orientation changes in multi-window or on tablets.
    }));
  }

  void _syncFullscreenOrientation(bool active) {
    _wantFullscreenOrientation = active;
    if (_orientationUpdateQueued) return;
    _orientationUpdateQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _orientationUpdateQueued = false;
      if (mounted) {
        _setLandscapeRequest(_wantFullscreenOrientation && !_followDeviceRotation.value);
      }
    });
  }

  Widget _fullscreenActions(VoidCallback onExit, {bool sharedControls = false}) => Material(
    color: Colors.black,
    child: ValueListenableBuilder<bool>(
      valueListenable: _followDeviceRotation,
      builder: (context, followsDevice, _) => Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (sharedControls)
            IconButton(
              tooltip: _playingHere ? 'Pause for both' : 'Play for both',
              color: Colors.white,
              onPressed: _connected && !_sending ? _toggle : null,
              icon: Icon(_playingHere ? Icons.pause_rounded : Icons.play_arrow_rounded),
            ),
          IconButton(
            tooltip: followsDevice ? 'Auto-rotate on' : 'Auto-rotate off',
            isSelected: followsDevice,
            color: Colors.white,
            onPressed: () {
              _followDeviceRotation.value = !followsDevice;
              _setLandscapeRequest(followsDevice);
            },
            icon: Icon(followsDevice
                ? Icons.screen_rotation_rounded
                : Icons.screen_lock_landscape_rounded),
          ),
          IconButton(
            tooltip: 'Exit full screen',
            color: Colors.white,
            onPressed: onExit,
            icon: const Icon(Icons.fullscreen_exit_rounded),
          ),
        ],
      ),
    ),
  );

  void _setFullscreen(bool expanded) {
    if (expanded && !_fullscreen) {
      FocusManager.instance.primaryFocus?.unfocus();
      _followDeviceRotation.value = false;
    }
    setState(() {
      _fullscreen = expanded;
      if (expanded) _miniShown = false;
    });
    widget.onFullscreenChanged?.call(expanded);
  }

  void _startMiniIdleTimer() {
    _miniIdle?.cancel();
    if (!_miniControlsVisible || _miniDragging || _miniParkedLeft != null) return;
    _miniIdle = Timer(const Duration(seconds: 3), () {
      if (mounted && _miniControlsVisible) {
        setState(() => _miniControlsVisible = false);
      }
    });
  }

  void _revealMiniControls() {
    if (_miniReturning) return;
    final returning = _miniParkedLeft != null && _miniLiveRequested &&
        !MediaQuery.disableAnimationsOf(context);
    _miniReturn?.cancel();
    setState(() {
      if (_miniParkedLeft != null) {
        _miniOffset = Offset(
          _miniParkedLeft! ? 12 : double.maxFinite,
          _miniOffset?.dy ?? 0,
        );
        _miniParkedLeft = null;
      }
      _miniReturning = returning;
      _miniControlsVisible = !returning;
    });
    if (returning) {
      // Do not put YouTube on screen until the parked tile is fully visible.
      _miniReturn = Timer(const Duration(milliseconds: 250), () {
        if (mounted) setState(() => _miniReturning = false);
      });
    }
    _startMiniIdleTimer();
  }

  Widget _previewArtwork(String? video) => Stack(fit: StackFit.expand, children: [
      DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [Color(0xff262032), Color(0xff101017)],
      ))),
      if (video != null && widget.playerPlaceholderBuilder == null)
        Image.network(
          'https://i.ytimg.com/vi/$video/mqdefault.jpg',
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          errorBuilder: (_, error, stack) => const SizedBox.shrink(),
        ),
    ]);

  Widget _watchPreview(
    BuildContext context, {
    required bool enabled,
    required bool canPlay,
    required VoidCallback onExpand,
    required bool fullscreen,
  }) {
    final id = _video;
    return WatchTapControls(
      key: ValueKey((id, fullscreen)),
      artwork: _previewArtwork(id),
      controls: WatchMiniControls(
        playing: _playingHere,
        onPlayPause: enabled && canPlay ? () {
          if (!_playingHere && id != null && (_web == null || _playerError != null)) {
            unawaited(_open(id));
          }
          _toggle();
        } : null,
        onBack: enabled ? () => _seek(-10) : null,
        onForward: enabled ? () => _seek(10) : null,
        onMaximize: onExpand,
        expanded: fullscreen,
        maximizeTooltip: fullscreen ? 'Return to Watch' : 'Full screen',
        timeline: _previewTimeline(context, enabled),
      ),
    );
  }

  Widget _previewTimeline(BuildContext context, bool seekEnabled) => SliderTheme(
    data: SliderTheme.of(context).copyWith(
      activeTrackColor: Colors.white,
      inactiveTrackColor: Colors.white38,
      thumbColor: Colors.white,
      disabledActiveTrackColor: Colors.white54,
      disabledInactiveTrackColor: Colors.white24,
      disabledThumbColor: Colors.white54,
      trackHeight: 2,
    ),
    child: _WatchTimeline(
      key: ValueKey(_video),
      position: () => _now,
      duration: _duration,
      onSeek: seekEnabled ? (value) => _seek(value - _now) : null,
    ),
  );

  void _observeMiniTapDown(PointerDownEvent event) {
    if (_miniVideoPointer != null) return;
    _miniVideoPointer = event.pointer;
    _miniVideoDown = event.position;
    _miniVideoDownAt = _clock.elapsedMilliseconds;
    _miniIdle?.cancel();
  }

  void _observeMiniTapMove(PointerMoveEvent event) {
    if (_miniVideoPointer == event.pointer &&
        _miniVideoDown != null &&
        (event.position - _miniVideoDown!).distance > 12) {
      _miniVideoDown = null;
    }
  }

  void _observeMiniTapEnd(PointerEvent event) {
    if (_miniVideoPointer != event.pointer) return;
    final down = _miniVideoDown;
    final started = _miniVideoDownAt;
    _miniVideoPointer = null;
    _miniVideoDown = null;
    _miniVideoDownAt = null;
    if (event is PointerUpEvent && down != null && started != null &&
        !_miniDragging && (event.position - down).distance <= 12 &&
        _clock.elapsedMilliseconds - started < 450) {
      _revealMiniControls();
    } else {
      _startMiniIdleTimer();
    }
  }

  Widget _miniControlPanel(
    BuildContext context, {
    required bool seekEnabled,
    required bool canPlay,
    required bool live,
  }) {
    final playing = live && _playingHere;
    return Material(
      key: const ValueKey('watch-mini-controls'),
      color: const Color(0xff171420),
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _miniIdle?.cancel(),
        onPointerUp: (_) => _startMiniIdleTimer(),
        onPointerCancel: (_) => _startMiniIdleTimer(),
        child: WatchMiniControls(
          playing: playing,
          onPlayPause: seekEnabled && (live || canPlay) ? () {
            _startMiniIdleTimer();
            if (live) {
              _toggle();
            } else {
              _playMini();
              _revealMiniControls();
            }
          } : null,
          onBack: seekEnabled ? () {
            _startMiniIdleTimer();
            _seek(-10);
          } : null,
          onForward: seekEnabled ? () {
            _startMiniIdleTimer();
            _seek(10);
          } : null,
          onMaximize: !widget.obscured && !widget.nativePip
              ? _openFloatingFullscreen : null,
          timeline: _previewTimeline(context, seekEnabled),
        ),
      ),
    );
  }

  String _dockLabel() {
    if (_playerError != null) return _playerError!;
    if (_error != null) return _error!;
    if (!_connected) return 'Reconnecting';
    if (_awaitingSnapshot) return 'Syncing room';
    if (_blocked && _playingHere) return 'Tap Play in the video';
    if (!_ready && widget.playerPlaceholderBuilder == null) return 'Opening video';
    if (_locallyPausedVideo != null) return 'Paused here';
    if (!_playingHere) return 'Paused for both';
    return _actuallyPlaying ? 'Playing together' : 'Starting on this device';
  }

  void _publishWatchLayer(BuildContext context, WidgetBuilder builder) {
    _watchLayerBuilder = builder;
    if (_layerUpdateQueued) return;
    _layerUpdateQueued = true;
    final root = context.dependOnInheritedWidgetOfExactType<_WatchOverlayScope>()?.overlayKey;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layerUpdateQueued = false;
      if (!mounted) return;
      if (_watchEntry != null) {
        _watchEntry!.markNeedsBuild();
        return;
      }
      final overlay = root?.currentState ?? Overlay.maybeOf(context, rootOverlay: true);
      if (overlay == null) return;
      final entry = OverlayEntry(
        maintainState: true,
        builder: (context) => _watchLayerBuilder?.call(context) ?? const SizedBox.shrink(),
      );
      _watchEntry = entry;
      overlay.insert(entry);
    });
  }

  void _playMini() {
    final id = _video;
    if (id == null || !_connected || _sending ||
        widget.obscured || widget.nativePip) {
      return;
    }
    _miniIdle?.cancel();
    setState(() {
      _miniLiveRequested = true;
      _miniControlsVisible = false;
      _locallyPausedVideo = null;
      _localPausePosition = null;
    });
    if (_playerError != null) {
      unawaited(_open(id));
    }
    if (!_playing) _setRoomPlayback(true, _now);
    // Playback is requested by the visibility update after the actual
    // on-screen WebView has room. Never play behind the preview.
  }

  Future<void> _openFloatingFullscreen() async {
    if (_floatingFullscreen || widget.obscured || widget.nativePip) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = PageRouteBuilder<void>(
      opaque: false,
      barrierDismissible: false,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, __, ___) => const SizedBox.expand(),
    );
    _floatingFullRoute = route;
    _followDeviceRotation.value = false;
    setState(() {
      _floatingFullscreen = true;
      _miniControlsVisible = false;
    });
    try {
      await navigator.push(route);
    } finally {
      _floatingFullRoute = null;
      if (mounted) {
        setState(() {
          _floatingFullscreen = false;
        });
      }
    }
  }

  void _closeFloatingFullscreen() {
    final route = _floatingFullRoute;
    if (route?.isCurrent == true) route?.navigator?.pop();
  }

  Widget _buildDock(BuildContext context, Widget page, bool routeCurrent) {
    final nativeYouTube = _nativeYouTubeVisible;
    final inWatch = widget.fullControls;
    final hasBottomNav = Scaffold.maybeOf(context)?.widget.bottomNavigationBar != null;
    final chatOpen = widget.appState.chatSheetOpen;
    final actionSurface = chatOpen || widget.obscured;
    final floatingFull = _floatingFullscreen && !widget.obscured;
    final expanded = inWatch && _fullscreen && !actionSurface && !floatingFull;
    _syncFullscreenOrientation(
      _foreground && !widget.nativePip && !widget.obscured &&
      (expanded || floatingFull || _nativeYouTubeFullscreen != null),
    );
    final fullscreen = expanded || floatingFull;
    final mini = !floatingFull && !expanded && _video != null && !_dismissed &&
        ((!inWatch && _miniShown) || actionSurface &&
          (_miniShown || inWatch && (_playingHere || _playedBeforePreview)));
    final inline = !mini && !floatingFull && inWatch;
    final wantPlayer = _foreground && !widget.nativePip && !_dismissed && _video != null &&
        (nativeYouTube || mini || floatingFull || inline && routeCurrent);
    const controlHeight = 48.0;
    final bar = fullscreen ? controlHeight : 0.0;
    const minSize = 200.0;
    final loading = _playerError != null;
    final enabled = _connected && !_sending && !widget.obscured;

    Widget dragSurface(BuildContext context, {
      required Rect bounds,
      required Offset position,
      required Offset dropCenter,
      required Size tile,
      required Offset Function(Offset) toOverlay,
      required Widget child,
      required bool liveDock,
      required bool controlsOpen,
    }) {
      const parkedFraction = .8;
      final mayTuck = !(_miniLiveRequested && _playingHere &&
          (liveDock || _miniDragWasLive));
      final minX = bounds.left - (mayTuck ? tile.width * parkedFraction : 0);
      final maxX = bounds.right + (mayTuck ? tile.width * parkedFraction : 0);
      const edgeThreshold = 24.0;
      void startDrag(Offset globalPoint) {
        if (_miniDragging || _miniReturning || controlsOpen) return;
        _miniIdle?.cancel();
        _miniVideoDown = null;
        _miniReturn?.cancel();
        setState(() {
          _miniReturning = false;
          _miniDragOrigin = position;
          _miniDragWantedX = null;
          _miniDragAnchor = toOverlay(globalPoint);
          _miniDragging = true;
          _miniDragWasLive = liveDock;
          _miniControlsVisible = false;
          _miniDropReady = false;
          _miniParkedLeft = null;
          _miniOffset = position;
        });
      }

      void updateDrag(Offset globalPoint) {
        final origin = _miniDragOrigin;
        final anchor = _miniDragAnchor;
        if (origin == null || anchor == null) return;
        final point = toOverlay(globalPoint);
        final target = origin + point - anchor;
        final tileBottom = target + Offset(tile.width / 2, tile.height);
        setState(() {
          _miniDragWantedX = target.dx;
          _miniOffset = Offset(
            target.dx.clamp(minX, maxX).toDouble(),
            target.dy.clamp(bounds.top, bounds.bottom).toDouble(),
          );
          final pointerOnDrop = (point - dropCenter).distance <= 62;
          final tileOnDrop = (tileBottom.dx - dropCenter.dx).abs() <= 60 &&
              tileBottom.dy >= dropCenter.dy - 12 && point.dy > anchor.dy + 30;
          _miniDropReady = pointerOnDrop || tileOnDrop;
        });
      }

      void finishDrag(Offset? globalPoint, [Offset velocity = Offset.zero]) {
        if (!_miniDragging) return;
        final dismiss = globalPoint != null &&
            (_miniDropReady || (toOverlay(globalPoint) - dropCenter).distance <= 65);
        // The pointer must actually move past the edge to park, not just flick
        // when near it. Inertial motion applies only inside the viewport.
        final current = _miniOffset ?? position;
        final attemptedX = _miniDragWantedX ?? current.dx;
        final pulledLeft = globalPoint != null && attemptedX < bounds.left - edgeThreshold;
        final pulledRight = globalPoint != null && attemptedX > bounds.right + edgeThreshold;
        final parkLeft = mayTuck && pulledLeft;
        final parkRight = mayTuck && pulledRight;
        setState(() {
          _miniDragging = _miniDropReady = _miniDragWasLive = false;
          _miniDragOrigin = _miniDragAnchor = null;
          _miniDragWantedX = null;
          if (dismiss) {
            _locallyPausedVideo = _video;
            _localPausePosition = _now;
            _miniShown = _miniControlsVisible = _miniLiveRequested = false;
            _dismissed = true;
            _miniOffset = null;
            _miniParkedLeft = null;
            _playedBeforePreview = false;
          } else if (parkLeft || parkRight) {
            // A partially hidden tile is only a thumbnail, never an IFrame.
            _miniParkedLeft = parkLeft;
            _miniControlsVisible = false;
            _miniOffset = current;
          } else if (!mayTuck && (pulledLeft || pulledRight)) {
            // A playing video stays entirely in view. Pulling it toward a
            // wall settles it at the nearest fully visible corner.
            _miniOffset = Offset(
              pulledLeft ? bounds.left : bounds.right,
              current.dy < bounds.center.dy ? bounds.top : bounds.bottom,
            );
          } else {
            final motion = MediaQuery.disableAnimationsOf(context)
                ? Offset.zero
                : Offset(
                    (velocity.dx * .085).clamp(-64.0, 64.0).toDouble(),
                    (velocity.dy * .085).clamp(-64.0, 64.0).toDouble(),
                  );
            final projected = current + motion;
            _miniOffset = Offset(
              projected.dx.clamp(bounds.left, bounds.right).toDouble(),
              projected.dy.clamp(bounds.top, bounds.bottom).toDouble(),
            );
          }
        });
        if (dismiss || parkLeft || parkRight) _syncPlayer();
      }

      // Touch-and-hold moves either surface. The preview also accepts a direct
      // pan; leave native taps and scrubbing to YouTube when it is on screen.
      final liveGesture = liveDock || _miniDragWasLive;
      return GestureDetector(
        key: const ValueKey('watch-mini-drag-surface'),
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: liveGesture ? null : _revealMiniControls,
        onPanStart: liveGesture || controlsOpen ? null : (d) => startDrag(d.globalPosition),
        onPanUpdate: liveGesture || controlsOpen ? null : (d) => updateDrag(d.globalPosition),
        onPanEnd: liveGesture || controlsOpen ? null : (d) => finishDrag(d.globalPosition, d.velocity.pixelsPerSecond),
        onPanCancel: liveGesture || controlsOpen ? null : () => finishDrag(null),
        onLongPressStart: controlsOpen ? null : (d) => startDrag(d.globalPosition),
        onLongPressMoveUpdate: controlsOpen ? null : (d) => updateDrag(d.globalPosition),
        onLongPressEnd: controlsOpen ? null : (d) => finishDrag(d.globalPosition, d.velocity.pixelsPerSecond),
        onLongPressCancel: controlsOpen ? null : () => finishDrag(null),
        child: Semantics(
          button: !liveGesture,
          label: _miniParkedLeft != null ? 'Bring video back'
              : liveGesture ? 'Mini video' : 'Show video controls',
          hint: liveGesture
              ? 'Touch and hold to move.'
              : 'Drag to move. Slide past a side to tuck away or to bottom center to dismiss.',
          child: liveGesture ? Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _observeMiniTapDown,
            onPointerMove: _observeMiniTapMove,
            onPointerUp: _observeMiniTapEnd,
            onPointerCancel: _observeMiniTapEnd,
            child: child,
          ) : child,
        ),
      );
    }

    Widget roomActions(BuildContext context) {
      final c = PairzeeColors.of(context);
      return Row(children: [
        Expanded(
          child: Text(
            _dockLabel(),
            key: const ValueKey('watch-playback-status'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: c.ink2,
              decoration: TextDecoration.none,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (loading && _video != null)
          IconButton(tooltip: 'Retry player', onPressed: () => _open(_video!),
              icon: const Icon(Icons.refresh_rounded))
        else if (_error != null)
          IconButton(tooltip: 'Retry sync', onPressed: enabled ? _sync : null,
              icon: const Icon(Icons.refresh_rounded)),
        IconButton(
          tooltip: _playingHere ? 'Pause for both' : 'Play for both',
          onPressed: enabled ? _toggle : null,
          icon: Icon(_playingHere ? Icons.pause_rounded : Icons.play_arrow_rounded),
        ),
        IconButton(
          tooltip: 'Full screen',
          onPressed: widget.obscured ? null : () => _setFullscreen(true),
          icon: const Icon(Icons.fullscreen_rounded),
        ),
      ]);
    }

    return PopScope(
      canPop: !inWatch || !routeCurrent || actionSurface,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !inWatch || !routeCurrent || actionSurface) return;
        if (expanded) {
          _setFullscreen(false);
        } else {
          widget.appState.setPairSubTab(0);
        }
      },
      child: LayoutBuilder(builder: (context, constraints) {
        final localWidth = constraints.maxWidth;
        final localW = (localWidth - 32).clamp(0.0, double.infinity).toDouble();
        final localH = (localW * 9 / 16).clamp(minSize, double.infinity).toDouble();
        final localVisible = inline && wantPlayer && localW >= minSize &&
            localH >= minSize;
        final controlsInPage = inWatch ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_video != null && !expanded)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: roomActions(context),
              ),
            if (localVisible && !expanded) ...[
              CompositedTransformTarget(
                link: _inlineLink,
                child: SizedBox(
                  key: const ValueKey('watch-inline-scroll-slot'),
                  height: localH + bar,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(key: _inlineVideoBounds, width: localW, height: localH),
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            _watchControls(context),
          ],
        ) : null;

        _publishWatchLayer(context, (overlayContext) => LayoutBuilder(
          builder: (context, screen) {
            final media = MediaQuery.of(context);
            final safe = media.padding.top + 8;
            // Leave the lower chat sheet and call action buttons unobstructed.
            final bottom = media.padding.bottom + media.viewInsets.bottom +
                (widget.obscured ? 180 : chatOpen
                    ? (screen.maxHeight * 0.42).clamp(160.0, 260.0).toDouble()
                    : hasBottomNav ? 78 : 16);
            final viewBottom = (screen.maxHeight - bottom).clamp(0.0, screen.maxHeight).toDouble();
            final room = viewBottom - safe;
            const sideMargin = 12.0;
            final previewW = (screen.maxWidth - sideMargin * 2)
                .clamp(minSize, 244.0).toDouble();
            final previewH = previewW * 9 / 16;
            // A 16:9 live YouTube IFrame needs at least 200px of height.
            final liveW = (minSize * 16 / 9).ceilToDouble();
            final liveH = liveW * 9 / 16;
            // Match the artwork and live view: no size jump when playback changes.
            // Keep the thumbnail on windows too small for the live iframe.
            final fitsLive = screen.maxWidth >= liveW && room >= liveH;
            final crossedEdge = _miniDragging && _miniOffset != null &&
                (_miniOffset!.dx < 0 || _miniOffset!.dx + liveW > screen.maxWidth);
            final canPlayMini = !widget.obscured && fitsLive &&
                _miniParkedLeft == null && !_miniReturning;
            final liveMini = mini && _miniLiveRequested && canPlayMini &&
                (!_miniDragging || _miniDragWasLive && !crossedEdge);
            final miniWidth = fitsLive ? liveW : previewW;
            final miniHeight = fitsLive ? liveH : previewH;
            final globalMini = mini && screen.maxWidth >= miniWidth &&
                room >= miniHeight;
            final fullArea = Rect.fromLTRB(
              media.padding.left + 8,
              safe + bar,
              (screen.maxWidth - media.padding.right - 8)
                  .clamp(media.padding.left + 8, double.infinity).toDouble(),
              (screen.maxHeight - media.padding.bottom - 8)
                  .clamp(safe + bar, double.infinity).toDouble(),
            );
            final fullW = fullArea.width.clamp(0.0, fullArea.height * 16 / 9).toDouble();
            final fullH = fullW * 9 / 16;
            // Never put a live iframe in a viewport below YouTube's minimum.
            final fullCanPlay = fullW >= minSize && fullH >= minSize;
            final globalFull = fullscreen && fullW >= minSize && fullH >= 110;
            final visible = wantPlayer &&
                (nativeYouTube || localVisible && !expanded || globalMini || globalFull);
            _trackInlineVideo = !nativeYouTube && localVisible && !expanded;
            if (_trackInlineVideo) {
              _measureInlineVideo();
            } else {
              _updateViewportVisibility(nativeYouTube || globalFull && fullCanPlay ||
                  (visible && globalMini && liveMini));
            }
            final w = mini ? miniWidth : fullscreen ? fullW : localW;
            final h = mini ? miniHeight : fullscreen ? fullH : localH;
            final fullscreenPosition = fullArea.center - Offset(w / 2, h / 2);
            final minX = ((screen.maxWidth - w) / 2)
                .clamp(0.0, sideMargin).toDouble();
            final maxX = (screen.maxWidth - w - minX)
                .clamp(minX, double.infinity).toDouble();
            final maxY = (viewBottom - h - bar).clamp(safe, double.infinity).toDouble();
            final saved = _miniOffset ?? Offset(maxX, actionSurface ? safe : maxY);
            final slip = _miniDragging ? w * .8 : 0.0;
            final x = _miniParkedLeft == true
                ? -w * .8
                : _miniParkedLeft == false
                    ? screen.maxWidth - w * .2
                    : saved.dx.clamp(minX - slip, maxX + slip).toDouble();
            final position = Offset(x, saved.dy.clamp(safe, maxY).toDouble());
            const panelHeight = 106.0;
            const panelGap = 4.0;
            final canPlacePanel = room >= miniHeight + panelHeight + panelGap;
            final expandMini = mini && canPlacePanel && _miniControlsVisible &&
                !_miniDragging && _miniParkedLeft == null;
            final panelAbove = expandMini &&
                position.dy + h + panelHeight + panelGap > viewBottom &&
                position.dy - safe >= panelHeight + panelGap;
            final panelExtent = expandMini ? panelHeight + panelGap : 0.0;
            final miniTop = panelAbove
                ? position.dy - panelExtent
                : expandMini
                    ? position.dy.clamp(safe, (viewBottom - h - panelExtent)
                        .clamp(safe, double.infinity)).toDouble()
                    : position.dy;
            final surfacePosition = Offset(position.dx, miniTop);
            final dropCenter = Offset(screen.maxWidth / 2, viewBottom - 26);
            final colors = PairzeeColors.of(context);
            final viewport = _watchPageBounds.currentContext?.findRenderObject();
            final overlayBox = overlayContext.findRenderObject();
            final pageRect = viewport is RenderBox && viewport.hasSize &&
                overlayBox is RenderBox && overlayBox.hasSize
                ? (overlayBox.globalToLocal(viewport.localToGlobal(Offset.zero)) &
                    viewport.size) : null;
            Widget wrapMiniDrag(Widget child) => dragSurface(
              context,
              child: child,
              bounds: Rect.fromLTRB(minX, safe, maxX, maxY),
              position: position,
              dropCenter: dropCenter,
              tile: Size(w, h),
              liveDock: liveMini,
              controlsOpen: expandMini,
              toOverlay: (point) => overlayBox is RenderBox && overlayBox.hasSize
                  ? overlayBox.globalToLocal(point) : point,
            );
            return Stack(children: [
              Positioned(
                key: const ValueKey('watch-overlay-anchor'),
                left: 0, top: 0,
                child: CompositedTransformTarget(link: _floatingLink, child: const SizedBox.shrink()),
              ),
              if (fullscreen && !nativeYouTube)
                const Positioned.fill(
                  key: ValueKey('watch-fullscreen-scrim'),
                  child: ColoredBox(color: Colors.black),
                ),
              Positioned.fill(
                key: const ValueKey('watch-single-player-surface'),
                child: ClipRect(
                  clipper: inline && !expanded && pageRect != null
                      ? _WatchViewportClip(pageRect) : null,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: TweenAnimationBuilder<Offset>(
                      tween: Tween<Offset>(end: mini ? surfacePosition
                          : fullscreen ? fullscreenPosition : Offset.zero),
                      duration: !mini || _miniDragging ||
                          MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero : const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      builder: (_, offset, child) => CompositedTransformFollower(
                        link: mini || fullscreen ? _floatingLink : _inlineLink,
                        showWhenUnlinked: false,
                        offset: liveMini
                            ? Offset(offset.dx.clamp(minX, maxX).toDouble(),
                                offset.dy.clamp(safe, maxY).toDouble())
                            : offset,
                        child: child,
                      ),
                      child: Offstage(
                      offstage: !visible || nativeYouTube,
                      child: SizedBox(
                        width: w,
                        child: Material(
                          color: Colors.black,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            if (mini) ...[
                              // Keep the video at the same element index even
                              // when the adjacent controls move above or below.
                              SizedBox(height: panelAbove ? panelExtent : 0,
                                child: panelAbove ? Padding(
                                  padding: const EdgeInsets.only(bottom: panelGap),
                                  child: _miniControlPanel(context,
                                    seekEnabled: enabled,
                                    canPlay: canPlayMini,
                                    live: liveMini,
                                  ),
                                ) : null,
                              ),
                              wrapMiniDrag(ClipRRect(
                                key: const ValueKey('watch-rounded-player'),
                                borderRadius: BorderRadius.circular(22),
                                child: SizedBox(
                                  key: ValueKey(liveMini ? 'watch-live-mini-viewport'
                                      : 'watch-mini-preview'),
                                  width: w,
                                  height: h,
                                  child: liveMini
                                      ? _playerFrame(context) : _previewArtwork(_video),
                                ),
                              )),
                              if (expandMini && !panelAbove)
                                Padding(
                                  padding: const EdgeInsets.only(top: panelGap),
                                  child: SizedBox(height: panelHeight,
                                    child: _miniControlPanel(context,
                                      seekEnabled: enabled,
                                      canPlay: canPlayMini,
                                      live: liveMini,
                                    ),
                                  ),
                                ),
                            ] else ...[
                              ClipRRect(
                                key: const ValueKey('watch-rounded-player'),
                                borderRadius: BorderRadius.circular(24),
                                child: SizedBox(
                                  width: w,
                                  height: h,
                                  child: !visible ? null :
                                      (fullscreen && !fullCanPlay ||
                                       widget.playerPlaceholderBuilder == null &&
                                       (_web == null || _playerError != null))
                                          ? _watchPreview(
                                              context,
                                              enabled: enabled,
                                              canPlay: !fullscreen || fullCanPlay,
                                              onExpand: fullscreen
                                                  ? floatingFull ? _closeFloatingFullscreen
                                                      : () => _setFullscreen(false)
                                                  : () => _setFullscreen(true),
                                              fullscreen: fullscreen,
                                            )
                                          : _playerFrame(context),
                                ),
                              ),
                            ],
                          ]),
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ),
              if (fullscreen && !nativeYouTube)
                Positioned(
                  left: fullArea.left,
                  right: screen.maxWidth - fullArea.right,
                  top: safe,
                  height: controlHeight,
                  child: _fullscreenActions(
                    floatingFull ? _closeFloatingFullscreen : () => _setFullscreen(false),
                    sharedControls: fullCanPlay &&
                        (widget.playerPlaceholderBuilder != null ||
                        _web != null && _playerError == null),
                  ),
                ),
              if (visible && mini && _miniDragging)
                Positioned(
                  key: const ValueKey('watch-dismiss-placement'),
                  left: dropCenter.dx - 28, top: dropCenter.dy - 26,
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      key: const ValueKey('watch-dismiss-target'),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero : const Duration(milliseconds: 130),
                      width: 56, height: 52,
                      decoration: BoxDecoration(
                        color: _miniDropReady ? colors.danger : colors.ink,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      alignment: Alignment.center,
                      child: Icon(Icons.close_rounded,
                        color: _miniDropReady ? Colors.white
                            : colors.isDark ? Colors.black : Colors.white),
                    ),
                  ),
                ),
            ]);
          },
        ));
        return Stack(children: [
          Positioned.fill(
            child: Offstage(
              offstage: expanded,
              child: SizedBox.expand(
                key: _watchPageBounds,
                child: NotificationListener<ScrollNotification>(
                  onNotification: (_) {
                    _measureInlineVideo();
                    return false;
                  },
                  child: _WatchControlsScope(controls: controlsInPage, child: page),
                ),
              ),
            ),
          ),
        ]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final page = widget.page;
    final routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    if (page != null) return _buildDock(context, page, routeCurrent);
    _updateViewportVisibility(routeCurrent);
    final id = _video;
    final enabled = _connected && !_sending;
    final errorStyle = TextStyle(color: Theme.of(context).colorScheme.error);
    return LiquidGlassCard(
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _watchControls(context),
          if (id != null) const SizedBox(height: 12),
          if (id != null)
          LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              height: (constraints.maxWidth * 9 / 16).clamp(
                200.0,
                double.infinity,
              ),
              child: _playerFrame(context),
            ),
          ),
          if (_playerError != null && id != null) ...[
            const SizedBox(height: 8),
            Text(_playerError!, style: errorStyle),
            TextButton(
              onPressed: () => _open(id),
              child: const Text('Retry player'),
            ),
          ] else if (_blocked && _playing) ...[
            const SizedBox(height: 8),
            Text(
              'Tap play inside the video to enable playback on this device.',
              style: TextStyle(color: c.ink3),
            ),
          ],
          if (id != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton.outlined(
                  tooltip: 'Back 15 seconds',
                  onPressed: enabled ? () => _seek(-15) : null,
                  icon: const Icon(Icons.replay_rounded),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: enabled ? _toggle : null,
                    child: Text(_playingHere ? 'Pause for both' : 'Play for both',
                        textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.outlined(
                  tooltip: 'Forward 15 seconds',
                  onPressed: enabled ? () => _seek(15) : null,
                  icon: const Icon(Icons.forward_rounded),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Subtle screen and projection motif. Decorative, not player chrome.
class _WatchProjectionArt extends StatelessWidget {
  const _WatchProjectionArt();

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Opacity(
      opacity: c.isDark ? .18 : .14,
      child: Transform.rotate(
        angle: -.16,
        child: SizedBox(
          width: 162,
          height: 148,
          child: Stack(
            children: [
              Positioned(
                top: 18,
                right: 8,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(27),
                    border: Border.all(color: c.ink2, width: 2),
                  ),
                  child: const SizedBox(width: 140, height: 106),
                ),
              ),
              Positioned(
                top: 30,
                right: 20,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.ink2.withValues(alpha: .21),
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: SizedBox(
                    width: 116,
                    height: 82,
                    child: Icon(Icons.play_arrow_rounded, color: c.ink2, size: 58),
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

class _WatchViewportClip extends CustomClipper<Rect> {
  const _WatchViewportClip(this.viewport);
  final Rect viewport;

  @override
  Rect getClip(Size size) => viewport.intersect(Offset.zero & size);

  @override
  bool shouldReclip(_WatchViewportClip oldClipper) =>
      viewport != oldClipper.viewport;
}

class _WatchTimeline extends StatefulWidget {
  const _WatchTimeline({
    super.key, required this.position, required this.duration, required this.onSeek,
  });

  final double Function() position;
  final double? duration;
  final ValueChanged<double>? onSeek;

  @override
  State<_WatchTimeline> createState() => _WatchTimelineState();
}

class _WatchTimelineState extends State<_WatchTimeline> {
  Timer? _tick;
  double? _drag;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (_drag == null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String _time(double seconds) {
    final whole = seconds.floor();
    final minute = whole ~/ 60;
    final second = (whole % 60).toString().padLeft(2, '0');
    return '$minute:$second';
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.duration;
    final max = duration ?? 1.0;
    final onSeek = widget.onSeek;
    final seekable = duration != null && onSeek != null;
    final value = (_drag ?? widget.position()).clamp(0.0, max).toDouble();
    return Semantics(
      label: 'Video progress',
      child: Slider(
        key: const ValueKey('watch-mini-seek'),
        value: value,
        max: max,
        semanticFormatterCallback: (value) => '${_time(value)} of ${_time(max)}',
        onChanged: seekable ? (value) => setState(() => _drag = value) : null,
        onChangeEnd: seekable ? (value) {
          setState(() => _drag = null);
          onSeek(value);
        } : null,
      ),
    );
  }
}
