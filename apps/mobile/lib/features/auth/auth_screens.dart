import 'dart:io';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';
import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../theme/pairzee_theme.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isSignup = false;
  bool _verifying = false;
  bool _busy = false;
  String? _error;
  String? _info;
  String? _googleClientId;

  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _loadGoogleConfig();
  }

  Future<void> _loadGoogleConfig() async {
    try {
      final cid = await ApiClient.googleClientId();
      if (mounted) {
        setState(() => _googleClientId = cid ?? (AppConfig.defaultGoogleClientId.isNotEmpty ? AppConfig.defaultGoogleClientId : null));
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    _refCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      if (_verifying) {
        await ApiClient.verifyEmailCode(_emailCtrl.text, _codeCtrl.text);
        await widget.appState.refreshSession();
        return;
      }
      if (_isSignup) {
        final res = await ApiClient.register(_nameCtrl.text, _emailCtrl.text, _passCtrl.text, ref: _refCtrl.text);
        if (!mounted) return;
        if (res['requiresVerification'] == true) {
          setState(() {
            _verifying = true;
            _info = (res['message'] as String?) ?? 'Enter the 6-digit code sent to your email.';
          });
        } else {
          await widget.appState.refreshSession();
        }
      } else {
        await ApiClient.login(_emailCtrl.text, _passCtrl.text);
        await widget.appState.refreshSession();
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.code == 'EMAIL_UNVERIFIED') {
        setState(() {
          _verifying = true;
          _info = e.message;
        });
      } else {
        setState(() => _error = e.message);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _googleAuth() async {
    if (_googleClientId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final gs = GoogleSignIn(serverClientId: _googleClientId, scopes: const ['email', 'profile']);
      final acc = await gs.signIn();
      final auth = await acc?.authentication;
      final idToken = auth?.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw ApiError('Google sign-in did not return an ID token.');
      }
      await ApiClient.googleSignIn(idToken, ref: _refCtrl.text);
      await widget.appState.refreshSession();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    var email = _emailCtrl.text;
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset password'),
        content: TextFormField(initialValue: email, onChanged: (value) => email = value, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, '__token__'), child: const Text('Have a token?')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, email), child: const Text('Send link')),
        ],
      ),
    );
    if (!mounted) return;
    if (res == '__token__') {
      await _resetWithTokenDialog();
      return;
    }
    if (res == null || res.trim().isEmpty) return;
    try {
      final msg = await ApiClient.forgotPassword(res);
      if (mounted) setState(() => _info = msg);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _resetWithTokenDialog() async {
    var token = '';
    var password = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Enter reset token'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(onChanged: (value) => token = value, decoration: const InputDecoration(labelText: 'Reset token')),
            const SizedBox(height: 10),
            TextField(onChanged: (value) => password = value, obscureText: true, decoration: const InputDecoration(labelText: 'New password')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Reset password')),
        ],
      ),
    );
    if (mounted && ok == true && token.trim().isNotEmpty && password.isNotEmpty) {
      try {
        final msg = await ApiClient.resetPassword(token.trim(), password);
        if (mounted) setState(() => _info = msg);
      } catch (e) {
        if (mounted) setState(() => _error = e.toString());
      }
    }
  }

  Future<void> _editServerDialog() async {
    final ctrl = TextEditingController(text: AppConfig.apiUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('API Server URL'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Default connects to the live Pairzee backend.', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            TextField(controller: ctrl, decoration: const InputDecoration(hintText: 'https://your-api.onrender.com')),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await AppConfig.resetApiUrl();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Reset'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                await AppConfig.setApiUrl(ctrl.text);
                if (ctx.mounted) Navigator.pop(ctx);
                _loadGoogleConfig();
              } catch (e) {
                if (mounted) setState(() => _error = e.toString());
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    InputDecoration field(String label, {Widget? suffix}) => InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: c.ink2, fontWeight: FontWeight.w600),
      floatingLabelStyle: TextStyle(color: c.ink),
      suffixIcon: suffix,
      suffixIconColor: c.ink2,
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: LiquidGlassCard(
                strong: true,
                radius: 30,
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const PairzeeLogo(height: 28),
                        Row(
                          children: [
                            IconButton(
                              icon: Icon(c.isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, color: c.ink2, size: 20),
                              onPressed: () => widget.appState.setThemeMode(c.isDark ? ThemeMode.light : ThemeMode.dark),
                              tooltip: 'Toggle theme',
                            ),
                            IconButton(
                              icon: Icon(Icons.dns_outlined, color: c.ink2, size: 20),
                              onPressed: _editServerDialog,
                              tooltip: 'Server endpoint',
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Text(
                      _verifying
                          ? 'Verify your email'
                          : _isSignup
                              ? 'Create your account'
                              : 'Welcome back',
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _verifying
                          ? 'Enter the 6-digit activation code from your inbox.'
                          : _isSignup
                              ? 'One real person, one private shared space.'
                              : 'Sign in to check your pair or Discover deck.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 20),
                    if (_error != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.danger.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.danger.withValues(alpha: 0.4)),
                        ),
                        child: Text(_error!, style: TextStyle(color: c.danger, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    if (_info != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: c.tide.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: c.tide.withValues(alpha: 0.4)),
                        ),
                        child: Text(_info!, style: TextStyle(color: c.tide, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    if (_verifying) ...[
                      TextField(
                        controller: _codeCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(labelText: '6-digit code', hintText: '123456', counterText: ''),
                      ),
                      const SizedBox(height: 12),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                final msg = await ApiClient.resendVerification(_emailCtrl.text);
                                if (mounted) setState(() => _info = msg);
                              },
                        child: const Text('Resend verification code'),
                      ),
                    ] else ...[
                      if (_isSignup) ...[
                        TextField(controller: _nameCtrl, decoration: field('First name')),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: field('Email'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passCtrl,
                        obscureText: _obscure,
                        decoration: field(
                          'Password',
                          suffix: IconButton(
                            tooltip: _obscure ? 'Show password' : 'Hide password',
                            icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 20, color: c.ink2),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                        ),
                      ),
                      if (_isSignup) ...[
                        const SizedBox(height: 12),
                        TextField(controller: _refCtrl, decoration: field('Invite code (optional)')),
                      ] else ...[
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(onPressed: _forgotPassword, child: const Text('Forgot password?')),
                        ),
                      ],
                    ],
                    const SizedBox(height: 16),
                    PairzeeGradientButton(
                      label: _verifying ? 'Verify & Sign In' : (_isSignup ? 'Create account' : 'Sign in'),
                      loading: _busy,
                      onPressed: _submit,
                    ),
                    if (!_verifying && _googleClientId != null) ...[
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _googleAuth,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          side: BorderSide(color: c.edge),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        icon: const Icon(Icons.g_mobiledata_rounded, size: 24),
                        label: const Text('Continue with Google'),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_isSignup ? 'Already have an account?' : 'New to Pairzee?', style: TextStyle(color: c.ink3, fontSize: 13)),
                        TextButton(
                          onPressed: () => setState(() {
                            _verifying = false;
                            _isSignup = !_isSignup;
                            _error = null;
                          }),
                          child: Text(_isSignup ? 'Sign in' : 'Get started free'),
                        ),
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

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.appState});
  final AppState appState;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  int _step = 0;
  bool _busy = false;
  String? _error;

  late final TextEditingController _nameCtrl;
  late final TextEditingController _bioCtrl;
  late final TextEditingController _cityCtrl;
  DateTime _dob = DateTime(2000, 6, 15);
  String _gender = 'man';
  final Set<String> _lookingFor = {'woman'};
  final Set<String> _interests = {'music', 'movies', 'travel'};
  final List<PhotoDto> _photos = [];
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    final u = widget.appState.user!;
    _nameCtrl = TextEditingController(text: u.name);
    _bioCtrl = TextEditingController(text: u.bio);
    _cityCtrl = TextEditingController(text: u.city);
    if (u.gender != null) _gender = u.gender!;
    if (u.lookingFor.isNotEmpty) {
      _lookingFor
        ..clear()
        ..addAll(u.lookingFor);
    }
    if (u.interests.isNotEmpty) {
      _interests
        ..clear()
        ..addAll(u.interests);
    }
    _photos.addAll(u.photos);
    _lat = u.lat;
    _lng = u.lng;
    _discoverable = u.discoverable;
  }

  bool _discoverable = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _bioCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picker = ImagePicker();
    final x = await picker.pickImage(source: ImageSource.gallery, maxWidth: 2000, imageQuality: 85);
    if (x == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dto = await ApiClient.uploadMedia(File(x.path), 'profile');
      setState(() => _photos.add(dto));
    } catch (e) {
      setState(() => _error = e.toString());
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
        throw Exception('Location permission denied');
      }
      final pos = await Geolocator.getCurrentPosition();
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    if (_photos.isEmpty) {
      setState(() {
        _step = 1;
        _error = 'Add at least 1 photo to continue.';
      });
      return;
    }
    if (_interests.length < 3) {
      setState(() {
        _step = 2;
        _error = 'Pick at least 3 interests.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dobIso = '${_dob.year}-${_dob.month.toString().padLeft(2, '0')}-${_dob.day.toString().padLeft(2, '0')}';
      final updated = await ApiClient.saveProfile({
        'name': _nameCtrl.text.trim(),
        'dob': dobIso,
        'gender': _gender,
        'lookingFor': _lookingFor.toList(),
        'interests': _interests.toList(),
        'bio': _bioCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'photos': _photos.map((p) => p.toInput()).toList(),
        'discoverable': _discoverable,
        if (_lat != null && _lng != null) 'location': {'lat': _lat, 'lng': _lng},
      });
      widget.appState.needsDiscoverTutorial = true;
      widget.appState.setUser(updated);
      await widget.appState.refreshSession();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: LiquidGlassCard(
                strong: true,
                radius: 30,
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: List.generate(
                        4,
                        (i) => Expanded(
                          child: Container(
                            height: 4,
                            margin: EdgeInsets.only(right: i < 3 ? 6 : 0),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              gradient: i <= _step ? c.brandGrad : null,
                              color: i <= _step ? null : c.glass2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      ['The basics', 'Your photos', 'Interests & bio', 'Location'][_step],
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                    const SizedBox(height: 14),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(_error!, style: TextStyle(color: c.danger, fontWeight: FontWeight.w600)),
                      ),
                    if (_step == 0) ...[
                      TextField(controller: _nameCtrl, decoration: const InputDecoration(labelText: 'Name')),
                      const SizedBox(height: 12),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Birthday (18+ required)'),
                        subtitle: Text('${_dob.year}-${_dob.month.toString().padLeft(2, '0')}-${_dob.day.toString().padLeft(2, '0')}'),
                        trailing: const Icon(Icons.calendar_today_rounded, size: 18),
                        onTap: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _dob,
                            firstDate: DateTime(1945),
                            lastDate: DateTime.now().subtract(const Duration(days: 365 * 18 + 5)),
                          );
                          if (picked != null) setState(() => _dob = picked);
                        },
                      ),
                      const SizedBox(height: 8),
                      const Text('I am', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: kGenders
                            .map(
                              (g) => PairzeeChip(
                                label: g.$2,
                                selected: _gender == g.$1,
                                onTap: () => setState(() => _gender = g.$1),
                              ),
                            )
                            .toList(),
                      ),
                      const SizedBox(height: 14),
                      const Text('Looking to meet', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: kGenders
                            .map(
                              (g) => PairzeeChip(
                                label: g.$2,
                                selected: _lookingFor.contains(g.$1),
                                onTap: () => setState(() {
                                  if (_lookingFor.contains(g.$1)) {
                                    if (_lookingFor.length > 1) _lookingFor.remove(g.$1);
                                  } else {
                                    _lookingFor.add(g.$1);
                                  }
                                }),
                              ),
                            )
                            .toList(),
                      ),
                    ] else if (_step == 1) ...[
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          ..._photos.asMap().entries.map(
                                (e) => Stack(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(16),
                                      child: Image.network(e.value.url, width: 96, height: 120, fit: BoxFit.cover),
                                    ),
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: GestureDetector(
                                        onTap: () => setState(() => _photos.removeAt(e.key)),
                                        child: Container(
                                          padding: const EdgeInsets.all(4),
                                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                                          child: const Icon(Icons.close, size: 14, color: Colors.white),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          if (_photos.length < 6)
                            GestureDetector(
                              onTap: _busy ? null : _pickPhoto,
                              child: Container(
                                width: 96,
                                height: 120,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: c.edge),
                                  color: c.glass2,
                                ),
                                child: const Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.add_a_photo_outlined),
                                    SizedBox(height: 6),
                                    Text('Add photo', style: TextStyle(fontSize: 12)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ] else if (_step == 2) ...[
                      TextField(
                        controller: _bioCtrl,
                        maxLines: 3,
                        maxLength: 300,
                        decoration: const InputDecoration(labelText: 'Short bio'),
                      ),
                      const SizedBox(height: 10),
                      Text('Interests (${_interests.length}/10 — pick at least 3)', style: const TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 220,
                        child: SingleChildScrollView(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: kInterests
                                .map(
                                  (i) => PairzeeChip(
                                    label: '${i.emoji} ${i.label}',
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
                        ),
                      ),
                    ] else ...[
                      TextField(controller: _cityCtrl, decoration: const InputDecoration(labelText: 'City (optional)')),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _busy ? null : _detectGps,
                        icon: const Icon(Icons.my_location_rounded),
                        label: Text(_lat != null ? 'Location pinned ✓' : 'Use my GPS location'),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show me in Discover'),
                        subtitle: const Text('You can pause this any time in Settings.'),
                        value: _discoverable,
                        onChanged: (v) => setState(() => _discoverable = v),
                      ),
                    ],
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        if (_step > 0) ...[
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => setState(() => _step--),
                              child: const Text('Back'),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          flex: 2,
                          child: PairzeeGradientButton(
                            label: _step < 3 ? 'Continue' : 'Finish profile',
                            loading: _busy,
                            onPressed: _step < 3 ? () => setState(() => _step++) : _finish,
                          ),
                        ),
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

