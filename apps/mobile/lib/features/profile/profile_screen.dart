import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/push_service.dart';
import '../../core/security_guard.dart';
import '../../theme/pairzee_theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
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

  @override
  void initState() {
    super.initState();
    final u = widget.appState.user!;
    _nameCtrl = TextEditingController(text: u.name);
    _bioCtrl = TextEditingController(text: u.bio);
    _cityCtrl = TextEditingController(text: u.city);
    _gender = u.gender ?? 'other';
    _dob = (u.dob != null && u.dob!.length >= 10) ? u.dob!.substring(0, 10) : '2000-01-01';
    _lookingFor = Set<String>.from(u.lookingFor);
    _interests = Set<String>.from(u.interests);
    _loadBlocked();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadBlocked() async {
    try {
      final list = await ApiClient.blockedUsers();
      if (mounted) setState(() => _blocked = list);
    } catch (_) {
      if (mounted) setState(() => _blocked = const []);
    }
  }

  Map<String, dynamic> _fullPayload(UserMe u, {List<PhotoDto>? photos, bool? discoverable}) {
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
      if (_pendingLat != null && _pendingLng != null) 'location': {'lat': _pendingLat, 'lng': _pendingLng},
    };
  }

  Future<void> _saveBasics() async {
    final u = widget.appState.user!;
    if (_interests.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick at least 3 interests.')));
      return;
    }
    if (_lookingFor.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pick who you want to meet.')));
      return;
    }
    setState(() => _busy = true);
    try {
      final updated = await ApiClient.saveProfile(_fullPayload(u));
      _pendingLat = null;
      _pendingLng = null;
      widget.appState.setUser(updated);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile saved')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _detectGps() async {
    setState(() => _busy = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        throw Exception('Location permission is required.');
      }
      final pos = await Geolocator.getCurrentPosition();
      _pendingLat = pos.latitude;
      _pendingLng = pos.longitude;
      final updated = await ApiClient.saveProfile(_fullPayload(widget.appState.user!));
      widget.appState.setUser(updated);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('GPS location updated 📍')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitSelfie() async {
    await SecurityGuard.setSecureScreen(true);
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, preferredCameraDevice: CameraDevice.front, maxWidth: 1600);
      if (x == null) return;
      setState(() => _busy = true);
      final media = await ApiClient.uploadMedia(File(x.path), 'selfie');
      await ApiClient.submitVerification(media.publicId);
      await widget.appState.refreshSession();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Selfie submitted for verification.')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      await SecurityGuard.setSecureScreen(false);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addPhoto() async {
    final u = widget.appState.user!;
    if (u.photos.length >= 6) return;
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    if (x == null) return;
    setState(() => _busy = true);
    try {
      final p = await ApiClient.uploadMedia(File(x.path), 'profile');
      final next = await ApiClient.saveProfile(_fullPayload(u, photos: [...u.photos, p]));
      widget.appState.setUser(next);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto(int idx) async {
    final u = widget.appState.user!;
    if (u.photos.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Keep at least 1 profile photo.')));
      return;
    }
    final nextPhotos = List<PhotoDto>.from(u.photos)..removeAt(idx);
    setState(() => _busy = true);
    try {
      final next = await ApiClient.saveProfile(_fullPayload(u, photos: nextPhotos));
      widget.appState.setUser(next);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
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
        child: StatefulBuilder(
          builder: (ctx, setS) {
            final c = PairzeeColors.of(ctx);
            final canDelete = confirmCtrl.text.trim() == 'DELETE' && (!u.hasPassword || passCtrl.text.isNotEmpty);
            return LiquidGlassCard(
              solid: true,
              radius: 28,
              margin: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Delete your account?', style: Theme.of(ctx).textTheme.headlineMedium),
                  const SizedBox(height: 6),
                  Text(
                    'This permanently deletes your profile, photos, pair, and messages. This cannot be undone.',
                    style: TextStyle(color: c.ink2),
                  ),
                  if (err != null) ...[
                    const SizedBox(height: 10),
                    Text(err!, style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
                  ],
                  const SizedBox(height: 12),
                  if (u.hasPassword) ...[
                    TextField(
                      controller: passCtrl,
                      obscureText: true,
                      onChanged: (_) => setS(() {}),
                      decoration: const InputDecoration(labelText: 'Current password'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: confirmCtrl,
                    onChanged: (_) => setS(() {}),
                    decoration: const InputDecoration(labelText: 'Type DELETE to confirm'),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: c.danger,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    ),
                    onPressed: (!canDelete || deleting)
                        ? null
                        : () async {
                            setS(() {
                              deleting = true;
                              err = null;
                            });
                            try {
                              await widget.appState.deleteAccount(u.hasPassword ? passCtrl.text : null);
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (e) {
                              setS(() {
                                deleting = false;
                                err = e.toString();
                              });
                            }
                          },
                    child: deleting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Delete forever', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep my account')),
                ],
              ),
            );
          },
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

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        Text('Profile & Settings', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 12),

        // Profile header, location & mood
        LiquidGlassCard(
          strong: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AvatarBadge(name: u.name, photoUrl: u.photos.firstOrNull?.thumb, size: 58, isOnline: true, showPresence: true),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(child: Text(u.name, style: Theme.of(context).textTheme.titleLarge, overflow: TextOverflow.ellipsis)),
                            if (u.verificationStatus == 'verified') ...[
                              const SizedBox(width: 6),
                              Icon(Icons.verified_rounded, color: c.ember, size: 18),
                            ],
                          ],
                        ),
                        Text(u.email, style: TextStyle(color: c.ink3, fontSize: 13)),
                        if (u.city.isNotEmpty || u.lat != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Row(
                              children: [
                                Icon(Icons.location_on_rounded, size: 14, color: c.ember),
                                const SizedBox(width: 4),
                                Text(
                                  u.city.isNotEmpty
                                      ? '${u.city}${u.lat != null ? ' · GPS enabled' : ''}'
                                      : 'GPS location enabled',
                                  style: TextStyle(color: c.ink2, fontSize: 12, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Current mood', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kMoods.map((m) {
                  final active = u.mood == m.id;
                  return ChoiceChip(
                    label: Text('${m.emoji} ${m.label}'),
                    selected: active,
                    onSelected: (_) async {
                      final next = await ApiClient.setMood(active ? null : m.id);
                      widget.appState.setUser(next);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Photos
        LiquidGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Photos (${u.photos.length}/6)', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ...u.photos.asMap().entries.map(
                        (e) => Stack(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.network(e.value.thumb, width: 78, height: 98, fit: BoxFit.cover),
                            ),
                            if (u.photos.length > 1)
                              Positioned(
                                top: 4,
                                right: 4,
                                child: GestureDetector(
                                  onTap: _busy ? null : () => _removePhoto(e.key),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                    child: const Icon(Icons.close, size: 13, color: Colors.white),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                  if (u.photos.length < 6)
                    SpringTap(
                      onTap: _busy ? null : _addPhoto,
                      child: Container(
                        width: 78,
                        height: 98,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.edgeStrong),
                          color: c.glass2,
                        ),
                        child: Icon(Icons.add_photo_alternate_outlined, color: c.ember),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Edit details, looking for, interests & location
        LiquidGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('About you', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Date of birth'),
                subtitle: Text(_dob),
                trailing: const Icon(Icons.calendar_today_rounded, size: 18),
                onTap: () async {
                  final now = DateTime.now();
                  final initial = DateTime.tryParse(_dob) ?? DateTime(now.year - 22, now.month, now.day);
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: initial,
                    firstDate: DateTime(now.year - 90),
                    lastDate: DateTime(now.year - 18, now.month, now.day),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _dob = '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                    });
                  }
                },
              ),
              const Text('I am', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kGenders
                    .map(
                      (g) => ChoiceChip(
                        label: Text(g.$2),
                        selected: _gender == g.$1,
                        onSelected: (_) => setState(() => _gender = g.$1),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City')),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _busy ? null : _detectGps,
                icon: Icon(Icons.my_location_rounded, color: c.ember),
                label: Text(u.lat != null ? 'Update GPS location' : 'Use my GPS location'),
              ),
              const SizedBox(height: 10),
              TextField(controller: _bioCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio')),
              const SizedBox(height: 14),
              const Text('Who I want to meet', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kGenders
                    .map(
                      (g) => FilterChip(
                        label: Text(g.$2),
                        selected: _lookingFor.contains(g.$1),
                        onSelected: (v) => setState(() => v ? _lookingFor.add(g.$1) : _lookingFor.remove(g.$1)),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 14),
              Text('Interests (${_interests.length}/10)', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kInterests
                    .map(
                      (i) => FilterChip(
                        label: Text('${i.emoji} ${i.label}', style: const TextStyle(fontSize: 12)),
                        selected: _interests.contains(i.id),
                        onSelected: (v) => setState(() {
                          if (v && _interests.length < 10) _interests.add(i.id);
                          if (!v) _interests.remove(i.id);
                        }),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 14),
              PairzeeGradientButton(label: 'Save profile', loading: _busy, onPressed: _saveBasics),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Preferences, Privacy & Account
        LiquidGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Dark theme'),
                value: widget.appState.themeMode == ThemeMode.dark,
                onChanged: (v) => widget.appState.setThemeMode(v ? ThemeMode.dark : ThemeMode.light),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show me in Discover'),
                subtitle: const Text('Pause appearing to new people'),
                value: u.discoverable,
                onChanged: (v) async {
                  final next = await ApiClient.saveProfile(_fullPayload(u, discoverable: v));
                  widget.appState.setUser(next);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Do Not Disturb'),
                subtitle: const Text('Pause push alerts while resting'),
                value: u.dnd,
                onChanged: (v) async {
                  final next = await ApiClient.setSettings(dnd: v);
                  widget.appState.setUser(next);
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Push Notifications'),
                subtitle: Text(PushService.fcmReady ? 'Instant alerts when app is closed' : 'Live in-app alerts active'),
                value: _pushOn,
                onChanged: (v) async {
                  setState(() => _pushOn = v);
                  if (v) {
                    await PushService.init();
                    await PushService.syncTokenWithApi();
                  } else if (PushService.currentToken != null) {
                    await ApiClient.unregisterFcmToken(PushService.currentToken!).catchError((_) {});
                  }
                },
              ),
              if (u.verificationStatus != 'verified')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.verified_user_outlined, color: c.ember),
                  title: const Text('Selfie verification'),
                  subtitle: Text('Status: ${u.verificationStatus}'),
                  trailing: TextButton(onPressed: _busy ? null : _submitSelfie, child: const Text('Verify')),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.share_outlined, color: c.ember),
                title: Text('Invite code: ${u.inviteCode}'),
                trailing: IconButton(
                  icon: const Icon(Icons.ios_share_rounded),
                  onPressed: () => Share.share('Join me on Pairzee with invite code ${u.inviteCode}: https://pairzee.vercel.app/signup?ref=${u.inviteCode}'),
                ),
              ),
              if (_blocked != null && _blocked!.isNotEmpty) ...[
                const Divider(height: 20),
                const Text('Blocked people', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 6),
                ..._blocked!.map(
                  (b) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: AvatarBadge(name: b.name, photoUrl: b.photo, size: 36),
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
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: widget.appState.logout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign out'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: c.danger,
                  side: BorderSide(color: c.danger.withValues(alpha: 0.5)),
                ),
                onPressed: _openDeleteDialog,
                icon: const Icon(Icons.delete_forever_rounded),
                label: const Text('Delete my account'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
