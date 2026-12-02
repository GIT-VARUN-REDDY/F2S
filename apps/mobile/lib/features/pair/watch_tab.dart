
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

class WatchTab extends StatefulWidget {
  const WatchTab({super.key, required this.appState});
  final AppState appState;

  @override
  State<WatchTab> createState() => _WatchTabState();
}

class _WatchTabState extends State<WatchTab> {
  final _urlCtrl = TextEditingController();
  String? _videoId;
  bool _playing = false;
  double _position = 0;
  WebViewController? _web;
  bool _playerReady = false;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _sync();
    _sub = widget.appState.onWatchState.listen((s) {
      if (!mounted) return;
      _applyWatchState(s);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _urlCtrl.dispose();
    super.dispose();
  }

  void _sync() {
    widget.appState.socket?.emitWithAck('watch:sync', null, ack: (resp) {
      if (mounted && resp is Map && resp['ok'] == true && resp['data'] is Map<String, dynamic>) {
        _applyWatchState(resp['data'] as Map<String, dynamic>);
      }
    });
  }

  String _ytHtml(String videoId, double start, bool autoplay) => '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width,initial-scale=1.0,maximum-scale=1.0,user-scalable=no">
<style>html,body,#player{margin:0;padding:0;width:100%;height:100%;background:#000;overflow:hidden;}</style>
</head>
<body>
<div id="player"></div>
<script src="https://www.youtube.com/iframe_api"></script>
<script>
var player;
function onYouTubeIframeAPIReady() {
  player = new YT.Player('player', {
    videoId: '$videoId',
    playerVars: { autoplay: ${autoplay ? 1 : 0}, start: ${start.round()}, playsinline: 1, rel: 0 },
    events: {
      onReady: function() { window.PairzeeWatchReady = true; }
    }
  });
}
function syncPlayer(playing, pos) {
  if (!player || !player.seekTo) return;
  try {
    var cur = player.getCurrentTime ? player.getCurrentTime() : 0;
    if (Math.abs(cur - pos) > 2.2) player.seekTo(pos, true);
    if (playing) player.playVideo();
    else player.pauseVideo();
  } catch (e) {}
}
</script>
</body>
</html>
''';

  void _applyWatchState(Map<String, dynamic> s) {
    final nextId = s['videoId'] as String?;
    final nextPlaying = s['playing'] == true;
    final nextPos = ((s['position'] as num?) ?? 0).toDouble();
    final changedVideo = nextId != _videoId;

    setState(() {
      _videoId = nextId;
      _playing = nextPlaying;
      _position = nextPos;
    });

    if (nextId != null && changedVideo) {
      _playerReady = false;
      final ctrl = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setNavigationDelegate(
          NavigationDelegate(
            onPageFinished: (_) {
              _playerReady = true;
            },
          ),
        )
        ..loadHtmlString(_ytHtml(nextId, nextPos, nextPlaying), baseUrl: 'https://www.youtube.com');
      _web = ctrl;
    } else if (nextId != null && _web != null && _playerReady) {
      _web!.runJavaScript('syncPlayer(${nextPlaying ? 'true' : 'false'}, $nextPos);').catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return LiquidGlassCard(
      strong: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(hintText: 'Paste YouTube link...'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 88,
                child: PairzeeGradientButton(
                  height: 46,
                  label: 'Load',
                  onPressed: () {
                    final raw = _urlCtrl.text.trim();
                    if (raw.isEmpty) return;
                    widget.appState.socket?.emit('watch:load', {'url': raw});
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_videoId == null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: c.glass2, border: Border.all(color: c.edge)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.play_circle_outline_rounded, size: 48, color: c.ember),
                    const SizedBox(height: 8),
                    Text('Paste any YouTube link to watch in sync.', style: TextStyle(color: c.ink3)),
                  ],
                ),
              ),
            )
          else ...[
            AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: _web != null ? WebViewWidget(controller: _web!) : const SizedBox.shrink(),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () {
                    final target = (_position - 15).clamp(0.0, double.infinity);
                    widget.appState.socket?.emit('watch:seek', {'position': target});
                  },
                  icon: const Icon(Icons.replay_10_rounded),
                  label: const Text('-15s'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: () => widget.appState.socket?.emit(_playing ? 'watch:pause' : 'watch:play', {'position': _position}),
                  icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  label: Text(_playing ? 'Pause sync' : 'Play sync'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => widget.appState.socket?.emit('watch:seek', {'position': (_position + 15)}),
                  icon: const Icon(Icons.forward_10_rounded),
                  label: const Text('+15s'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
