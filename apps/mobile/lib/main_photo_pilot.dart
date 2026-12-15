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
import 'core/api_client.dart' show ApiError, CancelTokenSource, SelfieStatus;
import 'core/models.dart' show UserMe;
import 'features/profile/live_selfie_screen.dart';

const _host = 'pairzee-selfie-return-pilot.onrender.com';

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
  String? _photoStage;
  static const _matchedKey = 'selfie-test.matched';
  static const _matchedText = 'Face matched in this test. Your Pairzee account was not changed.';
  bool _matched = false;
  String? _result;

  @override
  void initState() {
    super.initState();
    unawaited(_loadResult());
    unawaited(_warmTestServer());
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

  Future<void> _checkSaved() async {
    final token = _code.text.trim();
    if (!RegExp(r'^[A-Za-z0-9_-]{43,64}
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
      _photoStage = null;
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
      setState(() => _photoStage = 'Preparing your photo');
      final bytes = await picked.readAsBytes();
      original = bytes;
      final profile = await _normalizeGalleryPhoto(bytes).timeout(const Duration(seconds: 12));
      photo = profile;
      if (!mounted) return;
      setState(() => _photoStage = 'Checking for one clear face');
      final cancel = CancelTokenSource();
      try {
        final checked = await _post(
          'profile-check',
          token,
          cancel,
          profile,
          profileCheck: true,
        ).timeout(const Duration(seconds: 45));
        if (checked['ready'] != true) {
          throw ApiError('The photo check did not finish. Please try again.');
        }
      } finally {
        cancel.cancel();
      }
      if (!mounted) return;
      setState(() => _photoStage = null);
      final result = await Navigator.of(context).push<UserMe>(
        PageRouteBuilder<UserMe>(
          transitionDuration: selfieMotionDuration(context),
          reverseTransitionDuration: selfieMotionDuration(context),
          transitionsBuilder: (context, animation, secondary, child) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: animation.drive(Tween(begin: const Offset(0, .05), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic))),
              child: child,
            ),
          ),
          pageBuilder: (_, animation, secondary) => LiveSelfieScreen(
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
            loadStatus: (cancel, {id}) => _fixtureStatus(token, cancel, id: id),
            onBackgroundSubmit: (id, first, second, cancel) async {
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
                  'return-submit',
                  token,
                  cancel,
                  packet,
                  challenge: id,
                );
                return _asStatus(response);
              } finally {
                packet.fillRange(0, packet.length, 0);
              }
            },
          ),
        ),
      );
      if (mounted && result?.photoVerified == true) {
        await _recordMatch();
        if (mounted) setState(() => _result = _matchedText);
      }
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
  Widget build(BuildContext context) {
    final processing = _working ? _photoStage : null;
    final headline = _matched ? 'Test completed' : processing ?? 'Verify your photo';
    return Theme(
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xffe9a4ce), brightness: Brightness.dark,
        ),
      ),
      child: Scaffold(
        body: SelfieStageSurface(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('P A I R Z E E   /   P R I V A T E   T E S T', textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xffefb4d3), fontWeight: FontWeight.w700, fontSize: 11)),
                    const SizedBox(height: 28),
                    AnimatedSwitcher(
                      duration: selfieMotionDuration(context),
                      child: SelfieStageArt(
                        key: ValueKey((_matched, processing != null)),
                        icon: _matched ? Icons.verified_rounded : Icons.face_retouching_natural_rounded,
                        working: processing != null,
                      ),
                    ),
                    const SizedBox(height: 24),
                    AnimatedSwitcher(
                      duration: selfieMotionDuration(context),
                      child: Text(headline, key: ValueKey(headline), textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _matched ? _matchedText
                        : processing != null ? 'Keep this screen open. Next: a guided selfie.'
                        : 'A clear photo, then a guided selfie. This private test won’t change your Pairzee account.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xffefd5e4), fontSize: 15, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    if (_matched) OutlinedButton(
                      onPressed: _working ? null : _testAgain,
                      child: const Text('Run another test'),
                    ) else if (processing == null) ...[
                      TextField(
                        controller: _code,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          filled: true, fillColor: Color(0xff422943),
                          prefixIcon: Icon(Icons.key_rounded),
                          labelText: 'Private test code',
                          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _working ? null : _begin,
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('Choose test photo'),
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      ),
                      TextButton(
                        onPressed: _working ? null : _checkSaved,
                        style: TextButton.styleFrom(foregroundColor: const Color(0xffffd4e9)),
                        child: const Text('Check saved result'),
                      ),
                      if (_result case final result?) ...[
                        const SizedBox(height: 16),
                        Semantics(liveRegion: true, child: Text(result,
                          textAlign: TextAlign.center, style: const TextStyle(color: Color(0xfffbd0e7)))),
                      ],
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

SelfieStatus _asStatus(Map<String, dynamic> data) {
  final state = data['state'] as String? ?? 'none';
  final deadline = data['deadline'];
  return (
    state: state, id: data['id'] as String?,
    deadline: deadline is int ? DateTime.fromMillisecondsSinceEpoch(deadline, isUtc: true) : null,
    message: data['message'] as String?,
    user: state == 'verified' ? UserMe.fromJson({'id': 'private-selfie-test', 'photoVerified': true}) : null,
  );
}

Future<SelfieStatus> _fixtureStatus(String token, CancelTokenSource cancel, {String? id}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final timeout = Timer(const Duration(seconds: 10), () => client.close(force: true));
  unawaited(cancel.whenCanceled.then((_) => client.close(force: true)));
  try {
    final request = await client.getUrl(Uri.https(_host, '/status'));
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    final response = await request.close();
    if (response.statusCode == 404) throw ApiError('The private test code is incorrect or has expired.');
    if (response.statusCode != 200) throw ApiError('Couldn’t load the test result.');
    final buffer = BytesBuilder(copy: false);
    await for (final part in response) {
      if (buffer.length + part.length > 2048) throw const FormatException();
      buffer.add(part);
    }
    final status = _asStatus(jsonDecode(utf8.decode(buffer.takeBytes())) as Map<String, dynamic>);
    if (id != null && status.id != id) return _asStatus(const {'state': 'none'});
    return status;
  } finally {
    timeout.cancel();
    client.close(force: true);
  }
}

Future<void> _warmTestServer() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(Uri.https(_host, '/healthz'));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 45));
    await response.drain<void>().timeout(const Duration(seconds: 5));
  } catch (_) {
    // Warming does not block consent, gallery interaction or the actual check.
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _post(
  String path,
  String token,
  CancelTokenSource cancel,
  Uint8List bytes, {
  String? challenge,
  bool profileCheck = false,
}) async {
  final isFinal = challenge != null;
  final budget = isFinal ? const Duration(seconds: 25) : const Duration(seconds: 16);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final watchdog = Timer(budget, () => client.close(force: true));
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
    final response = await req.close().timeout(budget);
    if (response.statusCode != 200 && response.statusCode != 202) {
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
  } on IOException {
    throw ApiError(isFinal
      ? 'No match result came back. This isn’t a rejection. Check your connection and try again.'
      : 'The test service didn’t respond. Check your connection and try again.');
  } on TimeoutException {
    throw ApiError(isFinal
      ? 'No match result came back. This isn’t a rejection. Check your connection and try again.'
      : 'The test service didn’t respond. Check your connection and try again.');
  } finally {
    watchdog.cancel();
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
).hasMatch(token)) {
      setState(() => _result = 'Enter the private test code first.');
      return;
    }
    final cancel = CancelTokenSource();
    setState(() => _working = true);
    try {
      final status = await _fixtureStatus(token, cancel);
      if (!mounted) return;
      if (status.state == 'verified') await _recordMatch();
      if (!mounted) return;
      setState(() => _result = switch (status.state) {
        'verified' => _matchedText,
        'pending' => 'The check is still running. You can close the app and check again.',
        'none' => 'No saved test result yet. Start by choosing a photo.',
        _ => status.message ?? 'No result came back. This isn’t a rejection.',
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _result = e.message);
    } catch (_) {
      if (mounted) setState(() => _result = 'Couldn’t load the result. Check your connection.');
    } finally {
      cancel.cancel();
      if (mounted) setState(() => _working = false);
    }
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
      _photoStage = null;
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
      setState(() => _photoStage = 'Preparing your photo');
      final bytes = await picked.readAsBytes();
      original = bytes;
      final profile = await _normalizeGalleryPhoto(bytes).timeout(const Duration(seconds: 12));
      photo = profile;
      if (!mounted) return;
      setState(() => _photoStage = 'Checking for one clear face');
      final cancel = CancelTokenSource();
      try {
        final checked = await _post(
          'profile-check',
          token,
          cancel,
          profile,
          profileCheck: true,
        ).timeout(const Duration(seconds: 45));
        if (checked['ready'] != true) {
          throw ApiError('The photo check did not finish. Please try again.');
        }
      } finally {
        cancel.cancel();
      }
      if (!mounted) return;
      setState(() => _photoStage = null);
      final result = await Navigator.of(context).push<UserMe>(
        PageRouteBuilder<UserMe>(
          transitionDuration: selfieMotionDuration(context),
          reverseTransitionDuration: selfieMotionDuration(context),
          transitionsBuilder: (context, animation, secondary, child) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: animation.drive(Tween(begin: const Offset(0, .05), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic))),
              child: child,
            ),
          ),
          pageBuilder: (_, animation, secondary) => LiveSelfieScreen(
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
            loadStatus: (cancel, {id}) => _fixtureStatus(token, cancel, id: id),
            onBackgroundSubmit: (id, first, second, cancel) async {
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
                  'return-submit',
                  token,
                  cancel,
                  packet,
                  challenge: id,
                );
                return _asStatus(response);
              } finally {
                packet.fillRange(0, packet.length, 0);
              }
            },
          ),
        ),
      );
      if (mounted && result?.photoVerified == true) {
        await _recordMatch();
        if (mounted) setState(() => _result = _matchedText);
      }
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
  Widget build(BuildContext context) {
    final processing = _working ? _photoStage : null;
    final headline = _matched ? 'Test completed' : processing ?? 'Verify your photo';
    return Theme(
      data: ThemeData.dark(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xffe9a4ce), brightness: Brightness.dark,
        ),
      ),
      child: Scaffold(
        body: SelfieStageSurface(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('P A I R Z E E   /   P R I V A T E   T E S T', textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xffefb4d3), fontWeight: FontWeight.w700, fontSize: 11)),
                    const SizedBox(height: 28),
                    AnimatedSwitcher(
                      duration: selfieMotionDuration(context),
                      child: SelfieStageArt(
                        key: ValueKey((_matched, processing != null)),
                        icon: _matched ? Icons.verified_rounded : Icons.face_retouching_natural_rounded,
                        working: processing != null,
                      ),
                    ),
                    const SizedBox(height: 24),
                    AnimatedSwitcher(
                      duration: selfieMotionDuration(context),
                      child: Text(headline, key: ValueKey(headline), textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _matched ? _matchedText
                        : processing != null ? 'Keep this screen open. Next: a guided selfie.'
                        : 'A clear photo, then a guided selfie. This private test won’t change your Pairzee account.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Color(0xffefd5e4), fontSize: 15, height: 1.45),
                    ),
                    const SizedBox(height: 24),
                    if (_matched) OutlinedButton(
                      onPressed: _working ? null : _testAgain,
                      child: const Text('Run another test'),
                    ) else if (processing == null) ...[
                      TextField(
                        controller: _code,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          filled: true, fillColor: Color(0xff422943),
                          prefixIcon: Icon(Icons.key_rounded),
                          labelText: 'Private test code',
                          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(18)), borderSide: BorderSide.none),
                        ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: _working ? null : _begin,
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('Choose test photo'),
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                      ),
                      if (_result case final result?) ...[
                        const SizedBox(height: 16),
                        Semantics(liveRegion: true, child: Text(result,
                          textAlign: TextAlign.center, style: const TextStyle(color: Color(0xfffbd0e7)))),
                      ],
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _warmTestServer() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(Uri.https(_host, '/healthz'));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 45));
    await response.drain<void>().timeout(const Duration(seconds: 5));
  } catch (_) {
    // Warming does not block consent, gallery interaction or the actual check.
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _post(
  String path,
  String token,
  CancelTokenSource cancel,
  Uint8List bytes, {
  String? challenge,
  bool profileCheck = false,
}) async {
  final isFinal = challenge != null;
  final budget = isFinal ? const Duration(seconds: 25) : const Duration(seconds: 16);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  final watchdog = Timer(budget, () => client.close(force: true));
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
    final response = await req.close().timeout(budget);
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
  } on IOException {
    throw ApiError(isFinal
      ? 'No match result came back. This isn’t a rejection. Check your connection and try again.'
      : 'The test service didn’t respond. Check your connection and try again.');
  } on TimeoutException {
    throw ApiError(isFinal
      ? 'No match result came back. This isn’t a rejection. Check your connection and try again.'
      : 'The test service didn’t respond. Check your connection and try again.');
  } finally {
    watchdog.cancel();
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
