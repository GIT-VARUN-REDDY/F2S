import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/device_city.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/media_decode.dart';
import '../../core/models.dart';
import '../../core/push_service.dart';
import '../../core/security_guard.dart';
import '../../core/update_service.dart';
import '../../theme/pairzee_theme.dart';
import '../admin/admin_screen.dart';
import 'mood_card.dart';
import 'appearance_studio.dart';
import '../pair/pair_pill_studio.dart';
import 'primary_profile_photo.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  int _tab = 0; // 0 = Edit profile, 1 = Settings
  bool _busy = false;
  late TextEditingController _nameCtrl;
  late TextEditingController _bioCtrl;
  late TextEditingController _cityCtrl;
  late String _gender;
  late String _dob;
  bool _pushOn = PushService.fcmReady;
  late Set<String> _lookingFor;
  late Set<String> _interests;
  double? _pendingLat;
  double? _pendingLng;
  List<({String id, String name, String? photo})>? _blocked;
  ({String code, String url, int joined})? _inviteInfo;

  @override
  void initState() {
    super.initState();
    final u = widget.appState.user!;
    _nameCtrl = TextEditingController(text: u.name)
      ..addListener(() => setState(() {}));
    _bioCtrl = TextEditingController(text: u.bio)
      ..addListener(() => setState(() {}));
    _cityCtrl = TextEditingController(text: u.city)
      ..addListener(() => setState(() {}));
    _gender = u.gender ?? 'other';
    _dob = (u.dob != null && u.dob!.length >= 10)
        ? u.dob!.substring(0, 10)
        : '2000-01-01';
    _lookingFor = Set<String>.from(u.lookingFor);
    _interests = Set<String>.from(u.interests);
    _loadBlocked();
    _loadInvite();
  }

  Future<void> _loadInvite() async {
    try {
      final info = await ApiClient.inviteInfo();
      if (mounted) setState(() => _inviteInfo = info);
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  bool _dirty(UserMe u) {
    final baseDob = (u.dob != null && u.dob!.length >= 10)
        ? u.dob!.substring(0, 10)
        : '2000-01-01';
    return _nameCtrl.text.trim() != u.name ||
        _bioCtrl.text.trim() != u.bio ||
        _cityCtrl.text.trim() != u.city ||
        _gender != (u.gender ?? 'other') ||
        _dob != baseDob ||
        _pendingLat != null ||
        _lookingFor.length != u.lookingFor.length ||
        !_lookingFor.containsAll(u.lookingFor) ||
        _interests.length != u.interests.length ||
        !_interests.containsAll(u.interests);
  }

  Future<void> _loadBlocked() async {
    try {
      final list = await ApiClient.blockedUsers();
      if (mounted) setState(() => _blocked = list);
    } catch (_) {
      if (mounted) setState(() => _blocked = const []);
    }
  }

  Map<String, dynamic> _fullPayload(
    UserMe u, {
    List<PhotoDto>? photos,
    bool? discoverable,
  }) {
    return {
      'name': _nameCtrl.text.trim().isEmpty ? u.name : _nameCtrl.text.trim(),
      'dob': _dob,
      'gender': _gender,
      'lookingFor': _lookingFor.isEmpty ? u.lookingFor : _lookingFor.toList(),
      'interests': _interests.length >= 3 ? _interests.toList() : u.interests,
      'bio': _bioCtrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'photos': (photos ?? u.photos).map((p) => p.toInput()).toList(),
      'discoverable': discoverable ?? u.discoverable,
      if (_pendingLat != null && _pendingLng != null)
        'location': {'lat': _pendingLat, 'lng': _pendingLng},
    };
  }

  Future<void> _saveBasics() async {
    final u = widget.appState.user!;
    if (_interests.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick at least 3 interests.')),
      );
      return;
    }
    if (_lookingFor.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick who you want to meet.')),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final updated = await ApiClient.saveProfile(_fullPayload(u));
      _pendingLat = null;
      _pendingLng = null;
      widget.appState.setUser(updated);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile saved.')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _detectGps() async {
    setState(() => _busy = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }
      final priorCity = _cityCtrl.text;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 12)),
      );
      final city = await DeviceCity.lookup(pos.latitude, pos.longitude);
      if (!mounted) return;
      final fill = city != null && _cityCtrl.text == priorCity;
      if (fill) _cityCtrl.text = city;
      setState(() {
        _pendingLat = pos.latitude;
        _pendingLng = pos.longitude;
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(fill
            ? 'City found. Save changes to update your profile.'
            : 'GPS pinned. Check your city, then save changes.'),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitSelfie() async {
    await SecurityGuard.setSecureScreen(true);
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.front,
        maxWidth: 1600,
      );
      if (x == null) return;
      setState(() => _busy = true);
      final media = await ApiClient.uploadMedia(File(x.path), 'selfie');
      await ApiClient.submitVerification(media.publicId);
      await widget.appState.refreshSession();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Selfie submitted for verification.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      await SecurityGuard.setSecureScreen(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _replacePrimaryPhoto() async {
    final app = widget.appState;
    final accountId = app.user?.id;
    if (_busy || accountId == null) return;
    setState(() => _busy = true);
    try {
      final updated = await pickAndReplacePrimaryPhoto(
        accountId: accountId,
        currentUser: () => app.user,
        pickPath: () async => (await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 2000,
          imageQuality: 85,
        ))
            ?.path,
        upload: (path) => ApiClient.uploadMedia(File(path), 'profile'),
        save: ApiClient.saveProfile,
      );
      if (updated == null || app.user?.id != accountId) return;
      app.setUser(updated);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Profile photo updated.')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not change your profile photo. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPhoto() async {
    final u = widget.appState.user!;
    if (u.photos.length >= 6) return;
    final x = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      imageQuality: 85,
    );
    if (x == null) return;
    setState(() => _busy = true);
    try {
      final p = await ApiClient.uploadMedia(File(x.path), 'profile');
      final next = await ApiClient.saveProfile(
        _fullPayload(u, photos: [...u.photos, p]),
      );
      widget.appState.setUser(next);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto(int idx) async {
    final u = widget.appState.user!;
    if (u.photos.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Keep at least 1 profile photo.')),
      );
      return;
    }
    final nextPhotos = List<PhotoDto>.from(u.photos)..removeAt(idx);
    setState(() => _busy = true);
    try {
      final next = await ApiClient.saveProfile(
        _fullPayload(u, photos: nextPhotos),
      );
      widget.appState.setUser(next);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDeleteDialog() async {
    final u = widget.appState.user!;
    final confirmCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? err;
    bool deleting = false;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (ctx, setS) {
                final c = PairzeeColors.of(ctx);
                final canDelete = confirmCtrl.text.trim() == 'DELETE' &&
                    (!u.hasPassword || passCtrl.text.isNotEmpty);
                return LiquidGlassCard(
                  solid: true,
                  radius: 28,
                  margin: const EdgeInsets.all(12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Delete your account?',
                        style: Theme.of(ctx).textTheme.headlineMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'This permanently deletes your profile, photos, pair, and messages.',
                        style: TextStyle(color: c.ink2),
                      ),
                      if (err != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          err!,
                          style: TextStyle(
                            color: c.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (u.hasPassword) ...[
                        TextField(
                          controller: passCtrl,
                          obscureText: true,
                          onChanged: (_) => setS(() {}),
                          decoration: const InputDecoration(
                            labelText: 'Your password',
                          ),
                        ),
                        const SizedBox(height: 10),
                      ],
                      TextField(
                        controller: confirmCtrl,
                        onChanged: (_) => setS(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Type DELETE to confirm',
                        ),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.danger,
                          foregroundColor: Colors.white,
                          minimumSize: const Size.fromHeight(48),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: (!canDelete || deleting)
                            ? null
                            : () async {
                                setS(() {
                                  deleting = true;
                                  err = null;
                                });
                                try {
                                  await widget.appState.deleteAccount(
                                    u.hasPassword ? passCtrl.text : null,
                                  );
                                  if (ctx.mounted) Navigator.pop(ctx);
                                } catch (e) {
                                  setS(() {
                                    deleting = false;
                                    err = e.toString();
                                  });
                                }
                              },
                        child: deleting
                            ? const PairzeeDotLoader(compact: true)
                            : const Text(
                                'Delete forever',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Keep my account'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );

    confirmCtrl.dispose();
    passCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final u = widget.appState.user!;
    final isDirty = _tab == 0 && _dirty(u);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(16, 6, 16, isDirty ? 96 : 28),
          children: [
            DecoratedBox(
              key: const ValueKey('profile-editorial-hero'),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(27),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: c.isDark
                      ? const [Color(0xFF3B2546), Color(0xFF1D192D)]
                      : const [Color(0xFFFFE5F3), Color(0xFFEDE3FF)],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(17, 19, 16, 20),
                child: Row(
                  children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'THE PROFILE',
                          style:
                              Theme.of(context).textTheme.labelSmall?.copyWith(
                                    color: c.ink2,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.2,
                                  ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                u.name,
                                style: Theme.of(context).textTheme.headlineLarge,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (u.verificationStatus == 'verified') ...[
                              const SizedBox(width: 6),
                              Icon(
                                Icons.verified_rounded,
                                color: c.ember,
                                size: 18,
                              ),
                            ],
                          ],
                        ),
                        Text(
                          u.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.ink3, fontSize: 13),
                        ),
                        if (u.city.isNotEmpty || u.lat != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.location_on_rounded,
                                  size: 14,
                                  color: c.ember,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    u.city.isNotEmpty
                                        ? '${u.city}${u.lat != null ? ' · GPS enabled' : ''}'
                                        : 'GPS location active',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.ink2,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Tooltip(
                    message: 'Change profile photo',
                    child: InkWell(
                      key: const ValueKey('change-primary-profile-photo'),
                      onTap: _busy ? null : _replacePrimaryPhoto,
                      customBorder: const CircleBorder(),
                      child: Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          AvatarBadge(
                            name: u.name,
                            photoUrl: u.photos.firstOrNull?.thumb,
                            size: 84,
                          ),
                          ExcludeSemantics(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: c.glass2,
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.edit_rounded,
                                  size: 13,
                                  color: c.ink2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: AnimatedAlign(
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: const Cubic(.22, 1, .36, 1),
                      alignment: _tab == 0
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: FractionallySizedBox(
                        widthFactor: .5,
                        heightFactor: 1,
                        child: LiquidPill(
                          selection: _tab,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(21),
                              gradient: c.activePillGrad,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      for (final entry in [
                        (0, Icons.person_outline_rounded, 'Edit profile'),
                        (1, Icons.settings_outlined, 'Settings'),
                      ])
                        Expanded(
                          child: Semantics(
                            selected: _tab == entry.$1,
                            child: TextButton(
                              onPressed: () {
                                if (_tab == entry.$1) return;
                                FocusScope.of(context).unfocus();
                                setState(() => _tab = entry.$1);
                              },
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 10,
                                ),
                                shape: const StadiumBorder(),
                                foregroundColor:
                                    _tab == entry.$1 ? c.activePillInk : c.ink2,
                                minimumSize: const Size(48, 48),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(entry.$2, size: 16),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      entry.$3,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 190),
              switchInCurve: Curves.easeOutCubic,
              transitionBuilder: (child, progress) => FadeTransition(
                opacity: progress,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, .025),
                    end: Offset.zero,
                  ).animate(progress),
                  child: child,
                ),
              ),
              child: _tab == 0
                  ? Column(
                      key: const ValueKey('edit'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        MoodCard(appState: widget.appState),
                        const SizedBox(height: 12),

                        // Verification
                        if (u.verificationStatus != 'verified')
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: LiquidGlassCard(
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.verified_user_outlined,
                                  color: c.ember,
                                ),
                                title: const Text(
                                  'Selfie verification',
                                  style: TextStyle(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'Status: ${u.verificationStatus}',
                                ),
                                trailing: TextButton(
                                  onPressed: _busy ? null : _submitSelfie,
                                  child: const Text('Verify'),
                                ),
                              ),
                            ),
                          ),

                        // Photos
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Photos (${u.photos.length}/6)',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Your first photo appears on your profile.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  ...u.photos.asMap().entries.map(
                                        (e) => Stack(
                                          children: [
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(
                                                14,
                                              ),
                                              child: Image.network(
                                                e.value.thumb,
                                                width: 78,
                                                height: 98,
                                                cacheWidth: mediaDecodeWidth(
                                                  context,
                                                  110,
                                                ),
                                                fit: BoxFit.cover,
                                                errorBuilder: (_, __, ___) =>
                                                    Container(
                                                  width: 78,
                                                  height: 98,
                                                  color: c.bg2,
                                                  alignment: Alignment.center,
                                                  child: Icon(
                                                    Icons.broken_image_outlined,
                                                    color: c.ink2,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (u.photos.length > 1)
                                              Positioned(
                                                top: 4,
                                                right: 4,
                                                child: IconButton(
                                                  tooltip:
                                                      'Remove photo ${e.key + 1}',
                                                  onPressed: _busy
                                                      ? null
                                                      : () =>
                                                          _removePhoto(e.key),
                                                  style: IconButton.styleFrom(
                                                    backgroundColor:
                                                        Colors.black87,
                                                    foregroundColor:
                                                        Colors.white,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.close_rounded,
                                                    size: 18,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                  if (u.photos.length < 6)
                                    Tooltip(
                                      message: 'Add photo',
                                      child: SpringTap(
                                        onTap: _busy ? null : _addPhoto,
                                        child: Container(
                                          width: 78,
                                          height: 98,
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              14,
                                            ),
                                            color: c.glass2,
                                          ),
                                          child: Icon(
                                            Icons.add_photo_alternate_outlined,
                                            color: c.ember,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Basics, DOB, Gender, Location, LookingFor, Interests
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'The basics',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'First name',
                                ),
                              ),
                              const SizedBox(height: 8),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Date of birth'),
                                subtitle: Text(_dob),
                                trailing: const Icon(
                                  Icons.calendar_today_rounded,
                                  size: 18,
                                ),
                                onTap: () async {
                                  final now = DateTime.now();
                                  final initial = DateTime.tryParse(_dob) ??
                                      DateTime(
                                        now.year - 22,
                                        now.month,
                                        now.day,
                                      );
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: initial,
                                    firstDate: DateTime(now.year - 90),
                                    lastDate: DateTime(
                                      now.year - 18,
                                      now.month,
                                      now.day,
                                    ),
                                  );
                                  if (picked != null && mounted) {
                                    setState(() {
                                      _dob =
                                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                                    });
                                  }
                                },
                              ),
                              const Text(
                                'I am',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: kGenders
                                    .map(
                                      (g) => PairzeeChip(
                                        label: g.$2,
                                        selected: _gender == g.$1,
                                        onTap: () =>
                                            setState(() => _gender = g.$1),
                                      ),
                                    )
                                    .toList(),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _cityCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'City',
                                ),
                              ),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _detectGps,
                                icon: Icon(
                                  Icons.my_location_rounded,
                                  color: c.ember,
                                ),
                                label: Text(
                                  u.lat != null
                                      ? 'Update my location'
                                      : 'Use my location',
                                ),
                              ),
                              const SizedBox(height: 10),
                              TextField(
                                controller: _bioCtrl,
                                maxLines: 3,
                                decoration: const InputDecoration(
                                  labelText: 'About you',
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'I want to meet',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: kGenders
                                    .map(
                                      (g) => PairzeeChip(
                                        label: g.$2,
                                        selected: _lookingFor.contains(g.$1),
                                        onTap: () => setState(
                                          () => _lookingFor.contains(g.$1)
                                              ? _lookingFor.remove(g.$1)
                                              : _lookingFor.add(g.$1),
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'Interests (${_interests.length}/10)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: kInterests
                                    .map(
                                      (i) => PairzeeChip(
                                        label: '${i.emoji} ${i.label}',
                                        fontSize: 12,
                                        selected: _interests.contains(i.id),
                                        onTap: () => setState(() {
                                          if (_interests.contains(i.id)) {
                                            _interests.remove(i.id);
                                          } else if (_interests.length < 10) {
                                            _interests.add(i.id);
                                          }
                                        }),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      key: const ValueKey('settings'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Appearance & alerts',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 6),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Light theme'),
                                subtitle: const Text(
                                  'Switch between light and dark.',
                                ),
                                value: widget.appState.themeMode ==
                                    ThemeMode.light,
                                onChanged: (v) => widget.appState.setThemeMode(
                                  v ? ThemeMode.light : ThemeMode.dark,
                                ),
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.palette_outlined),
                                title: const Text('Customize appearance'),
                                subtitle: const Text('Preview app and chat colors before saving.'),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push<void>(
                                  MaterialPageRoute<void>(
                                    builder: (_) => AppearanceStudio(
                                      initial: widget.appState.appearance,
                                      initialBrightness: Theme.of(context).brightness,
                                      onSave: widget.appState.saveAppearance,
                                    ),
                                  ),
                                ),
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.dashboard_customize_outlined),
                                title: const Text('Customize PairSpace pills'),
                                subtitle: const Text('Preview colors and order before saving.'),
                                trailing: const Icon(Icons.chevron_right_rounded),
                                onTap: () => Navigator.of(context).push<void>(
                                  MaterialPageRoute<void>(builder: (_) => const PairPillStudio()),
                                ),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Do Not Disturb'),
                                subtitle: const Text(
                                  'Mutes sounds and push notifications.',
                                ),
                                value: u.dnd,
                                onChanged: (v) async {
                                  try {
                                    final next = await ApiClient.setSettings(
                                      dnd: v,
                                    );
                                    if (mounted) widget.appState.setUser(next);
                                  } catch (_) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Couldn’t update Do Not Disturb. Try again.',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Push notifications'),
                                subtitle: Text(
                                  PushService.fcmReady
                                      ? 'Get requests and messages when closed.'
                                      : 'Live in-app alerts active.',
                                ),
                                value: _pushOn,
                                onChanged: (v) async {
                                  setState(() => _pushOn = v);
                                  if (v) {
                                    await PushService.init();
                                    await PushService.syncTokenWithApi();
                                  } else if (PushService.currentToken != null) {
                                    await ApiClient.unregisterFcmToken(
                                      PushService.currentToken!,
                                    ).catchError((_) {});
                                  }
                                },
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Privacy & invites',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 6),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Show me in Discover'),
                                subtitle: const Text(
                                  'Turn off to pause appearing to new people.',
                                ),
                                value: u.discoverable,
                                onChanged: (v) async {
                                  try {
                                    final next = await ApiClient.saveProfile(
                                      _fullPayload(u, discoverable: v),
                                    );
                                    if (mounted) widget.appState.setUser(next);
                                  } catch (_) {
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Couldn’t update discovery. Try again.',
                                          ),
                                        ),
                                      );
                                    }
                                  }
                                },
                              ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.share_outlined,
                                  color: c.ember,
                                ),
                                title: Text(
                                  'Invite code: ${_inviteInfo?.code.isNotEmpty == true ? _inviteInfo!.code : u.inviteCode}',
                                ),
                                subtitle: _inviteInfo == null
                                    ? null
                                    : Text(
                                        '${_inviteInfo!.joined} ${_inviteInfo!.joined == 1 ? 'friend' : 'friends'} joined',
                                      ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.ios_share_rounded),
                                  onPressed: () {
                                    final code =
                                        _inviteInfo?.code.isNotEmpty == true
                                            ? _inviteInfo!.code
                                            : u.inviteCode;
                                    final link = _inviteInfo?.url.isNotEmpty ==
                                            true
                                        ? _inviteInfo!.url
                                        : 'https://pairzee.vercel.app/signup?ref=$code';
                                    Share.share(
                                      'Join me on Pairzee with invite code $code: $link',
                                    );
                                  },
                                ),
                              ),
                              if (_blocked != null && _blocked!.isNotEmpty) ...[
                                const Divider(height: 16),
                                const Text(
                                  'Blocked people',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                ..._blocked!.map(
                                  (b) => ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: AvatarBadge(
                                      name: b.name,
                                      photoUrl: b.photo,
                                      size: 36,
                                    ),
                                    title: Text(b.name),
                                    trailing: TextButton(
                                      onPressed: () async {
                                        await ApiClient.unblockUser(b.id);
                                        await _loadBlocked();
                                      },
                                      child: const Text('Unblock'),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'App tools',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                              const SizedBox(height: 10),
                              if (u.role == 'admin')
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.shield_outlined,
                                    color: c.ember,
                                  ),
                                  title: const Text('Moderator'),
                                  subtitle: const Text(
                                    'Analytics, verifications, and safety reports',
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => AdminScreen(
                                        appState: widget.appState,
                                      ),
                                    ),
                                  ),
                                ),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  Icons.system_update_rounded,
                                  color: c.ember,
                                ),
                                title: const Text('App updates'),
                                subtitle: const Text(
                                  'Check for a newer Pairzee release',
                                ),
                                trailing: TextButton(
                                  onPressed: () => UpdateService.checkAndPrompt(
                                    context,
                                    manual: true,
                                  ),
                                  child: const Text('Check'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 10, 6, 15),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Semantics(
                                header: true,
                                child: Text(
                                  'Account access',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                              ),
                              const SizedBox(height: 6),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.logout_rounded),
                                title: const Text('Sign out'),
                                subtitle: const Text('Keep your account and sign out on this device.'),
                                onTap: widget.appState.logout,
                              ),
                              const Divider(height: 16),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                iconColor: c.danger,
                                textColor: c.danger,
                                leading: const Icon(Icons.delete_forever_rounded),
                                title: const Text('Delete my account'),
                                subtitle: Text(
                                  'Review what will be removed before confirming.',
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                onTap: _openDeleteDialog,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),

        // Sticky floating Save bar matching web .savebar
        Positioned(
          left: 14,
          right: 14,
          bottom: 10,
          child: IgnorePointer(
            ignoring: !isDirty,
            child: ExcludeSemantics(
              excluding: !isDirty,
              child: AnimatedSlide(
                offset: isDirty ? Offset.zero : const Offset(0, 1.4),
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                child: AnimatedOpacity(
                  opacity: isDirty ? 1 : 0,
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  child: LiquidGlassCard(
                    solid: true,
                    radius: 99,
                    padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Unsaved changes',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: PairzeeGradientButton(
                            height: 48,
                            label: 'Save changes',
                            loading: _busy,
                            onPressed: _saveBasics,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
