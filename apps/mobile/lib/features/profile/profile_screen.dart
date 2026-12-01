import 'dart:io';
import 'package:flutter/material.dart';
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

  @override
  void initState() {
    super.initState();
    final u = widget.appState.user!;
    _nameCtrl = TextEditingController(text: u.name);
    _bioCtrl = TextEditingController(text: u.bio);
    _cityCtrl = TextEditingController(text: u.city);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveBasics() async {
    final u = widget.appState.user!;
    setState(() => _busy = true);
    try {
      final updated = await ApiClient.saveProfile({
        'name': _nameCtrl.text.trim(),
        'bio': _bioCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'gender': u.gender,
        'lookingFor': u.lookingFor,
        'interests': u.interests,
        'photos': u.photos.map((p) => p.toInput()).toList(),
      });
      widget.appState.setUser(updated);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile saved')));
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
      final next = await ApiClient.saveProfile({
        'photos': [...u.photos, p].map((e) => e.toInput()).toList(),
      });
      widget.appState.setUser(next);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final u = widget.appState.user!;
    final sec = widget.appState.securityReport;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        Text('Profile & Settings', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 12),

        // Interactive Mood Orb & Invite Card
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
                            Text(u.name, style: Theme.of(context).textTheme.titleLarge),
                            if (u.verificationStatus == 'verified') ...[
                              const SizedBox(width: 6),
                              Icon(Icons.verified_rounded, color: c.tide, size: 18),
                            ],
                          ],
                        ),
                        Text(u.email, style: TextStyle(color: c.ink3, fontSize: 13)),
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
                      await ApiClient.setMood(m.id);
                      await widget.appState.refreshSession();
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
                  ...u.photos.map(
                    (p) => ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.network(p.thumb, width: 78, height: 98, fit: BoxFit.cover),
                    ),
                  ),
                  if (u.photos.length < 6)
                    GestureDetector(
                      onTap: _busy ? null : _addPhoto,
                      child: Container(
                        width: 78,
                        height: 98,
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.edge), color: c.glass2),
                        child: const Icon(Icons.add_photo_alternate_outlined),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Edit details
        LiquidGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('About you', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 10),
              TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 10),
              TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City')),
              const SizedBox(height: 10),
              TextField(controller: _bioCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Bio')),
              const SizedBox(height: 12),
              PairzeeGradientButton(label: 'Save profile', loading: _busy, onPressed: _saveBasics),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Preferences, Push & Integrity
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
                title: const Text('Do Not Disturb'),
                subtitle: const Text('Pause push alerts while resting'),
                value: u.dnd,
                onChanged: (v) async {
                  await ApiClient.setSettings(dnd: v);
                  await widget.appState.refreshSession();
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_active_outlined),
                title: const Text('Push Notifications'),
                subtitle: Text(PushService.fcmReady ? 'FCM Push connected & registered' : 'Live alerts active (add google-services.json for FCM wakeup)'),
              ),
              if (u.verificationStatus != 'verified')
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.verified_user_outlined),
                  title: const Text('Selfie verification'),
                  subtitle: Text('Status: ${u.verificationStatus}'),
                  trailing: TextButton(onPressed: _busy ? null : _submitSelfie, child: const Text('Verify')),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.share_outlined),
                title: Text('Invite code: ${u.inviteCode}'),
                trailing: IconButton(
                  icon: const Icon(Icons.ios_share_rounded),
                  onPressed: () => Share.share('Join me on Pairzee with invite code ${u.inviteCode}: https://pairzee.vercel.app/signup?ref=${u.inviteCode}'),
                ),
              ),
              if (sec != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(sec.passed ? Icons.shield_outlined : Icons.warning_amber_rounded, color: sec.passed ? c.ok : c.warn),
                  title: const Text('App Integrity & Keystore'),
                  subtitle: Text(sec.passed ? 'Signature verified & Keystore encryption active' : 'Integrity warning detected'),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: widget.appState.logout,
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign out'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

