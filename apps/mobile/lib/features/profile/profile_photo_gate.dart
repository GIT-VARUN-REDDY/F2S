import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

class ProfilePhotoGate extends StatefulWidget {
  const ProfilePhotoGate({
    super.key,
    required this.appState,
    this.pickPhoto,
    this.checkPhoto,
  });

  final AppState appState;
  final Future<String?> Function(ImageSource source)? pickPhoto;
  final Future<UserMe> Function(String path)? checkPhoto;

  @override
  State<ProfilePhotoGate> createState() => _ProfilePhotoGateState();
}

class _ProfilePhotoGateState extends State<ProfilePhotoGate> {
  bool _busy = false;
  String? _error;
  String _stage = 'Choosing a photo…';

  Future<String?> _pick(ImageSource source) async {
    final image = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1800,
      maxHeight: 1800,
      imageQuality: 86,
      preferredCameraDevice: CameraDevice.front,
    );
    return image?.path;
  }

  Future<UserMe> _check(String path) async {
    if (mounted) setState(() => _stage = 'Uploading your photo…');
    final upload = await ApiClient.uploadMedia(File(path), 'profile');
    if (upload.publicId.isEmpty) throw ApiError('The photo did not upload.');
    if (mounted) setState(() => _stage = 'Looking for one clear face…');
    return ApiClient.repairMainProfilePhoto(upload.publicId);
  }

  Future<void> _choose(ImageSource source) async {
    final app = widget.appState;
    final account = app.user?.id;
    if (_busy || account == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _stage = 'Choosing a photo…';
    });
    try {
      final chosen = await (widget.pickPhoto ?? _pick)(source);
      if (chosen == null || !mounted || app.user?.id != account) return;
      final approved = await (widget.checkPhoto ?? _check)(chosen);
      if (!mounted || app.user?.id != account || approved.id != account) return;
      if (approved.profilePhotoRequired) {
        setState(
            () => _error = 'Try another photo with your face clearly visible.');
        return;
      }
      app.setUser(approved);
      await app.refreshSession();
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.code) {
          'PROFILE_PHOTO_NO_CLEAR_FACE' =>
            error.message,
          'PROFILE_PHOTO_CHECK_UNAVAILABLE' =>
            'The photo check is temporarily unavailable. Try again shortly.',
          _ => 'Couldn’t update your photo. Try again.',
        };
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Couldn’t open or upload the photo. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final app = widget.appState;
    final u = app.user;
    if (_busy || u == null) return;
    var password = '';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Permanently delete your account?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
                'Your Pairzee account and profile will be deleted. This can’t be undone.'),
            if (u.hasPassword)
              TextField(
                obscureText: true,
                onChanged: (value) => password = value,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete account')),
        ],
      ),
    );
    if (confirmed != true || !mounted || app.user?.id != u.id) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await app.deleteAccount(u.hasPassword ? password : null);
    } catch (_) {
      if (mounted) {
        setState(() => _error =
            'Couldn’t delete the account. Check your password and try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PairzeeColors.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 430),
              child: LiquidGlassCard(
                strong: true,
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: PairzeeLogo(height: 28),
                    ),
                    const SizedBox(height: 22),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: colors.brandGrad,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Icon(Icons.face_rounded,
                              size: 33, color: colors.onAccent),
                        ),
                      ),
                    ),
                    const SizedBox(height: 13),
                    Text('Show your real face',
                        style: Theme.of(context).textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text(
                      'Use a recent photo of yourself, in good light, with one face clearly visible. '
                      'Your profile stays hidden from Find Pair until a photo passes the face check.',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'A face check isn’t identity verification. Your current pair won’t be removed.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (_error case final error?) ...[
                      const SizedBox(height: 10),
                      Semantics(
                        liveRegion: true,
                        child:
                            Text(error, style: TextStyle(color: colors.danger)),
                      ),
                    ],
                    const SizedBox(height: 16),
                    PairzeeGradientButton(
                      label: 'Take a photo',
                      icon: Icons.photo_camera_outlined,
                      onPressed:
                          _busy ? null : () => _choose(ImageSource.camera),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed:
                          _busy ? null : () => _choose(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Choose a photo'),
                    ),
                    if (_busy)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: PairzeeDotLoader(label: _stage),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton(
                            onPressed: _busy ? null : widget.appState.logout,
                            child: const Text('Sign out')),
                        TextButton(
                            onPressed: _busy ? null : _delete,
                            child: const Text('Delete account')),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
