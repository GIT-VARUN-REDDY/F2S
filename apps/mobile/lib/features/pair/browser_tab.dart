import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../theme/pairzee_theme.dart';

class SharedBrowserTab extends StatefulWidget {
  const SharedBrowserTab({super.key, required this.appState});
  final AppState appState;

  @override
  State<SharedBrowserTab> createState() => _SharedBrowserTabState();
}

class _SharedBrowserTabState extends State<SharedBrowserTab> {
  io.Socket? _sock;
  Uint8List? _frame;
  String _phase = 'connecting';
  String _error = '';
  String _url = '';
  String _controllerId = '';
  double _vpW = 1280;
  double _vpH = 720;
  final _addrCtrl = TextEditingController();
  final _typeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _connect();
  }

  @override
  void dispose() {
    _sock?.dispose();
    _addrCtrl.dispose();
    _typeCtrl.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    setState(() {
      _phase = 'connecting';
      _error = '';
    });
    try {
      final session = await ApiClient.browserSession();
      if (!mounted) return;
      final s = io.io(
        session.url,
        io.OptionBuilder().setTransports(['websocket']).setAuth({'token': session.token}).build(),
      );
      s.on('state', (raw) {
        if (!mounted || raw is! Map) return;
        setState(() {
          _phase = 'live';
          _url = (raw['url'] as String?) ?? '';
          _controllerId = (raw['controllerId'] as String?) ?? '';
          _vpW = ((raw['width'] as num?) ?? 1280).toDouble();
          _vpH = ((raw['height'] as num?) ?? 720).toDouble();
          _addrCtrl.text = _url;
        });
      });
      s.on('frame', (buf) {
        if (!mounted) return;
        if (buf is List<int>) {
          setState(() => _frame = Uint8List.fromList(buf));
        }
      });
      s.on('notice', (raw) {
        if (mounted && raw is Map && raw['message'] != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${raw['message']}')));
        }
      });
      s.on('closed', (raw) {
        if (!mounted) return;
        setState(() {
          _phase = 'closed';
          _error = 'Shared browser closed (${raw is Map ? raw['reason'] : 'idle'}).';
        });
      });
      s.on('connect_error', (_) {
        if (!mounted) return;
        setState(() {
          _phase = 'error';
          _error = 'Could not reach the cloud browser worker.';
        });
      });
      _sock = s;
    } catch (e) {
      if (mounted) {
        setState(() {
          _phase = 'error';
          _error = e.toString();
        });
      }
    }
  }

  bool get _driving => _controllerId == widget.appState.user?.id;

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
              IconButton(onPressed: _driving ? () => _sock?.emit('nav:back') : null, icon: const Icon(Icons.arrow_back_rounded, size: 20)),
              Expanded(
                child: TextField(
                  controller: _addrCtrl,
                  enabled: _driving,
                  onSubmitted: (v) => _sock?.emit('nav:go', {'url': v}),
                  decoration: const InputDecoration(hintText: 'Enter website or search...'),
                ),
              ),
              IconButton(onPressed: _driving ? () => _sock?.emit('nav:reload') : null, icon: const Icon(Icons.refresh_rounded, size: 20)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(_driving ? 'You are driving' : 'Watching partner', style: TextStyle(fontSize: 12, color: _driving ? c.tide : c.ink3, fontWeight: FontWeight.w700)),
              TextButton(
                onPressed: () => _sock?.emit(_driving ? 'control:pass' : 'control:request'),
                child: Text(_driving ? 'Pass control' : 'Ask to drive'),
              ),
            ],
          ),
          AspectRatio(
            aspectRatio: _vpW / _vpH,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                color: const Color(0xFF0A091B),
                child: _phase != 'live' && _frame == null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_phase == 'connecting') const PairzeeDotLoader(label: 'Starting browser...') else Text(_error, textAlign: TextAlign.center),
                            if (_phase != 'connecting') ...[
                              const SizedBox(height: 10),
                              OutlinedButton(onPressed: _connect, child: const Text('Reconnect')),
                            ],
                          ],
                        ),
                      )
                    : LayoutBuilder(
                        builder: (ctx, box) => GestureDetector(
                          onTapDown: (d) {
                            final x = (d.localPosition.dx / box.maxWidth) * _vpW;
                            final y = (d.localPosition.dy / box.maxHeight) * _vpH;
                            if (_driving) {
                              _sock?.emit('input:mouse', {'type': 'down', 'x': x, 'y': y, 'button': 'left'});
                              _sock?.emit('input:mouse', {'type': 'up', 'x': x, 'y': y, 'button': 'left'});
                            } else {
                              _sock?.emit('cursor', {'x': x, 'y': y});
                            }
                          },
                          onVerticalDragUpdate: (d) {
                            if (_driving) {
                              _sock?.emit('input:mouse', {
                                'type': 'wheel',
                                'x': _vpW / 2,
                                'y': _vpH / 2,
                                'deltaY': -d.delta.dy * 4,
                              });
                            }
                          },
                          child: _frame != null ? Image.memory(_frame!, gaplessPlayback: true, fit: BoxFit.contain) : const SizedBox.shrink(),
                        ),
                      ),
              ),
            ),
          ),
          if (_driving) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _typeCtrl,
                    decoration: const InputDecoration(hintText: 'Type into active field...'),
                    onSubmitted: (v) {
                      if (v.isNotEmpty) _sock?.emit('input:text', {'text': v});
                      _sock?.emit('input:key', {'type': 'down', 'key': 'Enter'});
                      _sock?.emit('input:key', {'type': 'up', 'key': 'Enter'});
                      _typeCtrl.clear();
                    },
                  ),
                ),
                const SizedBox(width: 6),
                PairzeeAccentIconButton(
                  tooltip: 'Send text',
                  tonal: true,
                  onPressed: () {
                    if (_typeCtrl.text.isNotEmpty) _sock?.emit('input:text', {'text': _typeCtrl.text});
                    _typeCtrl.clear();
                  },
                  icon: const Icon(Icons.keyboard_return_rounded),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

