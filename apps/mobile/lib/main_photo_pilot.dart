import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/api_client.dart' show ApiError, CancelTokenSource;
import 'features/profile/live_selfie_screen.dart';

const _host = 'pairzee-photo-first-pilot.onrender.com';

void main() => runApp(
  MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xffcf7296)),
    home: const _Start(),
  ),
);

class _Start extends StatefulWidget {
  const _Start();
  @override
  State<_Start> createState() => _StartState();
}

class _StartState extends State<_Start> {
  final _code = TextEditingController();
  bool _working = false;
  static const _matchedKey = 'selfie-test.matched';
  static const _matchedText = 'Face matched in this test. Your Pairzee account was not changed.';
  bool _matched = false;
  String? _result;

  @override
  void initState() {
    super.initState();
    unawaited(_loadResult());
  }

  Future<void> _loadResult() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && !_working && (prefs.getBool(_matchedKey) ?? false)) {
        setState(() => _matched = true);
      }
    } catch (_) {
      // If local preferences are unavailable, the private test is still usable.
    }
  }

  Future<void> _recordMatch() async {
    if (mounted) setState(() => _matched = true);
    try {
      final prefs = await SharedPreferences.getInstance().timeout(const Duration(seconds: 2));
      await prefs.setBool(_matchedKey, true).timeout(const Duration(seconds: 2));
    } catch (_) {
      // The confirmed result can still be shown even if it can't be saved.
    }
  }

  Future<void> _testAgain() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_matchedKey);
    } catch (_) {}
    if (mounted) {
      setState(() {
        _matched = false;
        _result = null;
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _begin() async {
    final token = _code.text.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{43,64}$').hasMatch(token)) {
      setState(() => _result = 'Enter the private test code first.');
      return;
    }
    final agreed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Check your test photo'),
        content: const Text(
          'The test server checks the photo for one clear face and calculates a face pattern in memory. It does not save the photo or the pattern. The camera will open for a separate live-selfie check only if the photo passes. Use an unedited camera photo. Drawings, anime, and screenshots are not acceptable profile photos.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Agree and choose photo'),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted || _working) return;
    setState(() {
      _working = true;
      _result = null;
    });
    Uint8List? photo;
    Uint8List? original;
    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;
      if (await picked.length() > 24 * 1024 * 1024) {
        throw ApiError('That file is over 24 MB. Choose a smaller copy.');
      }
      final bytes = await picked.readAsBytes();
      original = bytes;
      final profile = await _normalizeGalleryPhoto(bytes);
      if (!mounted) return;
      setState(() => _result = 'Checking for one clear face…');
      final cancel = CancelTokenSource();
      try {
        final checked = await _post(
          'profile-check',
          token,
          cancel,
          profile,
          profileCheck: true,
        );
        if (checked['ready'] != true) {
          throw ApiError('The photo check did not finish. Please try again.');
        }
      } finally {
        cancel.cancel();
      }
      photo = profile;
      if (!mounted) return;
      final result = await Navigator.of(context).push<String>(
        MaterialPageRoute<String>(
          builder: (_) => LiveSelfieScreen(
            onStart: (digest, cancel) async {
              final response = await _post(
                'challenge',
                token,
                cancel,
                Uint8List.fromList(
                  utf8.encode(
                    jsonEncode({
                      'consent': 'fixture-selfie-v1',
                      'profileDigest': sha256.convert(profile).toString(),
                      'frontDigest': digest,
                    }),
                  ),
                ),
              );
              final id = response['challenge'];
              final direction = response['direction'];
              if (id is! String ||
                  !RegExp(r'^[\w-]{24}$').hasMatch(id) ||
                  (direction != 1 && direction != -1)) {
                throw ApiError('The test could not start. Try again.');
              }
              return (id: id, direction: direction as int);
            },
            onSubmit: (id, first, second, cancel) async {
              final packet = Uint8List(
                8 + profile.length + first.length + second.length,
              );
              final head = ByteData.sublistView(packet);
              head.setUint32(0, profile.length);
              packet.setRange(4, 4 + profile.length, profile);
              head.setUint32(4 + profile.length, first.length);
              final offset = 8 + profile.length;
              packet.setRange(offset, offset + first.length, first);
              packet.setRange(offset + first.length, packet.length, second);
              try {
                final response = await _post(
                  'submit',
                  token,
                  cancel,
                  packet,
                  challenge: id,
                );
                if (response['verdict'] == 'match') {
                  await _recordMatch();
                  return _matchedText;
                }
                return switch (response['verdict']) {
                  'mismatch' => throw ApiError('The live selfie did not match the selected photo. Choose a recent photo of yourself and retry.'),
                  'capture' => throw ApiError('The server couldn’t confirm the live capture. Try steady light and follow the arrow slowly.'),
                  _ => throw ApiError(
                    'The test server did not return a result.',
                  ),
                };
              } finally {
                packet.fillRange(0, packet.length, 0);
              }
            },
          ),
        ),
      );
      if (mounted && result != null) setState(() => _result = result);
    } on ApiError catch (e) {
      if (mounted) setState(() => _result = e.message);
    } on FormatException {
      if (mounted) {
        setState(
          () => _result =
              'Android could not read this photo format. Try a JPG or PNG copy on your phone.',
        );
      }
    } on PlatformException {
      if (mounted) {
        setState(
          () => _result =
              'Could not open the photo picker. Check that the photo is saved on this phone.',
        );
      }
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _result =
              'The test server took too long. Check your connection and try again.',
        );
      }
    } on SocketException {
      if (mounted) {
        setState(
          () => _result =
              'Could not reach the test server. Check your connection and try again.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _result =
              'Could not prepare this test. Try selecting the photo again.',
        );
      }
    } finally {
      original?.fillRange(0, original.length, 0);
      photo?.fillRange(0, photo.length, 0);
      if (picked != null) {
        try {
          final cache = await (await getTemporaryDirectory())
              .resolveSymbolicLinks();
          final file = File(picked.path);
          final resolved = await file.resolveSymbolicLinks();
          if (resolved.startsWith('$cache${Platform.pathSeparator}')) {
            await file.delete();
          }
        } on FileSystemException {
          // Never delete a gallery file outside this app's cache.
        }
      }
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Pairzee Selfie Test 2')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Text(
            'Private Android test. It does not sign you into Pairzee or change any profile. Choose a photo you have permission to test.',
          ),
          const SizedBox(height: 16),
          if (_matched) ...[
            const Icon(Icons.verified_rounded, size: 60),
            const SizedBox(height: 12),
            const Text('Test completed', textAlign: TextAlign.center),
            const SizedBox(height: 8),
            const Text(_matchedText, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _working ? null : _testAgain, child: const Text('Run another test')),
          ] else ...[
          TextField(
            controller: _code,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(labelText: 'Private test code'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _working ? null : _begin,
            child: const Text('Choose test photo'),
          ),
          if (_result case final result?) ...[
            const SizedBox(height: 16),
            Text(result),
          ],
          ],
        ],
      ),
    ),
  );
}

Future<Map<String, dynamic>> _post(
  String path,
  String token,
  CancelTokenSource cancel,
  Uint8List bytes, {
  String? challenge,
  bool profileCheck = false,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  unawaited(cancel.whenCanceled.then((_) => client.close(force: true)));
  try {
    final req = await client.postUrl(Uri.https(_host, '/$path'));
    req.followRedirects = false;
    req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    req.headers.set(
      HttpHeaders.contentTypeHeader,
      challenge == null && !profileCheck
          ? 'application/json'
          : 'application/octet-stream',
    );
    if (challenge != null) req.headers.set('x-selfie-challenge', challenge);
    if (profileCheck) req.headers.set('x-photo-consent', 'fixture-profile-v2');
    req.contentLength = bytes.length;
    req.add(bytes);
    final response = await req.close().timeout(const Duration(seconds: 38));
    if (response.statusCode != 200) {
      throw ApiError(switch (response.statusCode) {
        404 => 'Check the test code or ask for a fresh one.',
        409 => 'The photo check expired. Choose the photo again.',
        422 when profileCheck =>
          'No single clear face was found. Choose a front-facing photo with only you in it.',
        400 when profileCheck =>
          'The server could not read the prepared photo. Try a different file.',
        429 => 'Too many quick attempts. Wait a few minutes and try again.',
        _ =>
          'The test service could not complete the check. Try again shortly.',
      });
    }
    final body = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 8))) {
      if (body.length + chunk.length > 2048) throw const FormatException();
      body.add(chunk);
    }
    return jsonDecode(utf8.decode(body.takeBytes())) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

Future<Uint8List> _normalizeGalleryPhoto(Uint8List bytes) async {
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  Uint8List? pixels;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    if (descriptor.width < 48 || descriptor.height < 48) {
      throw ApiError('This photo is too small. Choose a larger photo.');
    }
    final longest = descriptor.width > descriptor.height
        ? descriptor.width
        : descriptor.height;
    final scale = longest > 640 ? 640 / longest : 1.0;
    codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * scale).round(),
      targetHeight: (descriptor.height * scale).round(),
    );
    image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw const FormatException();
    pixels = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    return await compute(makePilotPhotoJpeg, pixels);
  } on ApiError {
    rethrow;
  } catch (_) {
    throw const FormatException();
  } finally {
    pixels?.fillRange(0, pixels.length, 0);
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}
