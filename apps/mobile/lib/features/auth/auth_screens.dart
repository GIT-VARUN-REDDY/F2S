import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/device_city.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api_client.dart';
import '../../core/app_state.dart';
import '../../core/config.dart';
import '../../core/models.dart';
import '../../theme/pairzee_artwork.dart';
import '../../theme/pairzee_theme.dart';

enum _AccessStep { choose, email, code }

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.appState,
    this.startEmail = ApiClient.startEmailSignIn,
    this.verifyEmail = ApiClient.verifyEmailSignIn,
    this.signInWithGoogle,
  });

  final AppState appState;
  final Future<int> Function(String email) startEmail;
  final Future<void> Function(String email, String code, String ref)
      verifyEmail;
  final Future<bool> Function(String ref)? signInWithGoogle;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  static final _validEmail = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _invite = TextEditingController();
  _AccessStep _step = _AccessStep.choose;
  bool _busy = false;
  bool _inviteOpen = false;
  bool _sessionPending = false;
  String? _error;
  String? _sentTo;
  DateTime? _resendAt;
  Timer? _countdown;

  int get _resendSeconds {
    final remaining = _resendAt?.difference(DateTime.now()).inMilliseconds ?? 0;
    return remaining > 0 ? (remaining + 999) ~/ 1000 : 0;
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _email.dispose();
    _code.dispose();
    _invite.dispose();
    super.dispose();
  }

  void _changeStep(_AccessStep step) {
    if (_busy || _sessionPending) return;
    setState(() {
      _step = step;
      _error = null;
      _code.clear();
    });
  }

  Future<void> _perform(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
    } on ApiError catch (error) {
      if (mounted) {
        setState(
          () => _error = error.statusCode == 404
              ? 'Email sign-in isn’t available on this server yet. Try Google.'
              : error.message,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Couldn’t finish signing in. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() async {
    final address = _email.text.trim();
    if (address.length > 254 || !_validEmail.hasMatch(address)) {
      setState(() => _error = 'Enter a valid email address.');
      return;
    }
    if (_sentTo == address && _resendSeconds > 0) {
      setState(() {
        _step = _AccessStep.code;
        _error = null;
      });
      return;
    }
    await _perform(() async {
      final seconds = await widget.startEmail(address);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      setState(() {
        _sentTo = address;
        _resendAt = DateTime.now().add(Duration(seconds: seconds));
        _code.clear();
        _step = _AccessStep.code;
      });
      _countdown?.cancel();
      _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || _resendSeconds == 0) timer.cancel();
        if (mounted) setState(() {});
      });
    });
  }

  Future<void> _refreshSession() async {
    await widget.appState.refreshSession();
    if (mounted && widget.appState.user == null) {
      throw ApiError(
        'You’re verified, but Pairzee couldn’t open your session. Tap Try again.',
      );
    }
  }

  Future<void> _verify() async {
    final address = _sentTo;
    if (address == null) return;
    if (_code.text.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from your email.');
      return;
    }
    await _perform(() async {
      await widget.verifyEmail(address, _code.text, _invite.text);
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      setState(() => _sessionPending = true);
      await _refreshSession();
    });
  }

  Future<bool> _google(String ref) async {
    final clientId =
        await ApiClient.googleClientId() ?? AppConfig.defaultGoogleClientId;
    if (clientId.isEmpty) {
      throw ApiError(
        'Google sign-in is unavailable right now. Try email instead.',
      );
    }
    try {
      final accounts = GoogleSignIn(
        serverClientId: clientId,
        scopes: const ['email', 'profile'],
      );
      final account = await accounts.signIn();
      if (account == null) return false;
      final id = (await account.authentication).idToken;
      if (id == null || id.isEmpty) {
        throw ApiError(
          'Google couldn’t verify this sign-in. Try again or use email.',
        );
      }
      await ApiClient.googleSignIn(id, ref: ref);
      return true;
    } on PlatformException catch (error) {
      if (error.code == 'sign_in_canceled') return false;
      throw ApiError('Google sign-in didn’t complete. Try again or use email.');
    }
  }

  Future<void> _continueGoogle() => _perform(() async {
        final approved =
            await (widget.signInWithGoogle ?? _google)(_invite.text);
        if (approved && mounted) {
          setState(() => _sessionPending = true);
          await _refreshSession();
        }
      });

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    final t = Theme.of(context).textTheme;
    final isWelcome = _step == _AccessStep.choose && !_sessionPending;
    final title = _sessionPending
        ? 'Opening Pairzee'
        : switch (_step) {
            _AccessStep.choose => 'Welcome to Pairzee',
            _AccessStep.email => 'Continue with email',
            _AccessStep.code => 'Check your inbox',
          };
    final subtitle = _sessionPending
        ? 'You’re verified. We’re opening your account.'
        : switch (_step) {
            _AccessStep.choose => 'One real person. One private space.',
            _AccessStep.email =>
              'Enter your email. We’ll send a one-time sign-in code.',
            _AccessStep.code =>
              'Enter the six-digit code sent to $_sentTo. It expires in 10 minutes.',
          };
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        if (_step != _AccessStep.choose && !_sessionPending)
                          IconButton(
                            onPressed: _busy
                                ? null
                                : () => _changeStep(
                                      _step == _AccessStep.code
                                          ? _AccessStep.email
                                          : _AccessStep.choose,
                                    ),
                            icon: const Icon(Icons.arrow_back_rounded),
                            tooltip: 'Back',
                          ),
                        const Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: PairzeeLogo(height: 26),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Toggle theme',
                          onPressed: () => widget.appState.setThemeMode(
                            c.isDark ? ThemeMode.light : ThemeMode.dark,
                          ),
                          icon: Icon(
                            c.isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (isWelcome)
                      _AuthOrbit(title: title, subtitle: subtitle)
                    else
                    TweenAnimationBuilder<double>(
                      key: ValueKey((_step, _sessionPending)),
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 290),
                      curve: Curves.easeOutCubic,
                      builder: (context, progress, child) =>
                          Transform.translate(
                        offset: Offset(0, 9 * (1 - progress)),
                        child: child,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'PRIVATE SIGN-IN',
                            style: t.labelSmall?.copyWith(
                              color: c.ink2,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.8,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Semantics(header: true, child: Text(title, style: t.headlineLarge)),
                          const SizedBox(height: 7),
                          Text(subtitle, style: t.bodyMedium),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (_error case final String error) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          error,
                          style: t.bodyMedium?.copyWith(color: c.danger),
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_sessionPending)
                      _AuthPrimaryButton(
                        label: 'Try again',
                        loading: _busy,
                        onPressed: () => _perform(_refreshSession),
                      )
                    else if (_step == _AccessStep.choose) ...[
                      OutlinedButton(
                        onPressed: _busy ? null : _continueGoogle,
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF1F1F1F),
                          disabledBackgroundColor: const Color(0xFFF0EDF2),
                          disabledForegroundColor: const Color(0xFF544C59),
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ).copyWith(
                          // Generic glass ink must not overlay the branded white
                          // surface, especially behind the dark label at night.
                          backgroundBuilder: (_, states, child) =>
                              child ?? const SizedBox.shrink(),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Image.asset(
                              'assets/google-sign-in-logo.png',
                              width: 18,
                              height: 18,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                            const SizedBox(width: 10),
                            const Flexible(
                              child: Text(
                                'Continue with Google',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: c.ink,
                          backgroundColor: c.glassSolid,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed:
                            _busy ? null : () => _changeStep(_AccessStep.email),
                        icon: const Icon(Icons.mail_outline_rounded),
                        label: const Text('Continue with email'),
                      ),
                      if (_busy) ...[
                        const SizedBox(height: 10),
                        const LinearProgressIndicator(
                          semanticsLabel: 'Signing in',
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (_inviteOpen)
                        TextField(
                          controller: _invite,
                          enabled: !_busy,
                          maxLength: 40,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'Invite code (optional)',
                            counterText: '',
                          ),
                        )
                      else
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _inviteOpen = true),
                          child: const Text('Have an invite code?'),
                        ),
                    ] else if (_step == _AccessStep.email) ...[
                      TextField(
                        key: const ValueKey('sign-in-email'),
                        controller: _email,
                        enabled: !_busy,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _sendCode(),
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                          hintText: 'you@example.com',
                          prefixIcon: Icon(Icons.alternate_email_rounded),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AuthPrimaryButton(
                        label: 'Send sign-in code',
                        loading: _busy,
                        onPressed: _sendCode,
                      ),
                    ] else ...[
                      TextField(
                        key: const ValueKey('sign-in-code'),
                        controller: _code,
                        enabled: !_busy,
                        keyboardType: TextInputType.number,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        maxLength: 6,
                        textInputAction: TextInputAction.go,
                        onSubmitted: (_) => _verify(),
                        decoration: const InputDecoration(
                          labelText: 'Sign-in code',
                          hintText: '6 digits',
                          counterText: '',
                          prefixIcon: Icon(Icons.pin_outlined),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _AuthPrimaryButton(
                        label: 'Sign in',
                        loading: _busy,
                        onPressed: _verify,
                      ),
                      const SizedBox(height: 5),
                      OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _changeStep(_AccessStep.email),
                            child: const Text('Change email'),
                          ),
                          TextButton(
                            onPressed:
                                _busy || _resendSeconds > 0 ? null : _sendCode,
                            child: Text(
                              _resendSeconds > 0
                                  ? 'Resend in ${_resendSeconds}s'
                                  : 'Resend code',
                            ),
                          ),
                        ],
                      ),
                    ],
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

/// The visual intro is the page's main heading, not a nested thumbnail.
class _AuthOrbit extends StatelessWidget {
  const _AuthOrbit({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final h = 232.0 + ((scale - 1).clamp(0.0, 2.0) * 68);
    final t = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: SizedBox(
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            TweenAnimationBuilder<double>(
              duration: reduced ? Duration.zero : const Duration(milliseconds: 620),
              curve: Curves.easeOutCubic,
              tween: Tween(begin: 1.045, end: 1),
              builder: (context, value, child) =>
                  Transform.scale(scale: value, child: child),
              child: PairzeeArtwork(
                key: const ValueKey('welcome-artwork'),
                asset: 'assets/art/welcome.webp',
                height: h,
                radius: 0,
                fallback: Icons.favorite_border_rounded,
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x071F0B23),
                    Color(0x5E250F29),
                    Color(0xFF1D0C23),
                  ],
                  stops: [0, .44, 1],
                ),
              ),
            ),
            Positioned(
              bottom: 19,
              left: 19,
              right: 19,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    header: true,
                    child: Text(title,
                        style: t.headlineLarge?.copyWith(
                          color: Colors.white,
                          height: 1.04,
                        )),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    subtitle,
                    style: t.bodyMedium?.copyWith(color: Colors.white),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthPrimaryButton extends StatelessWidget {
  const _AuthPrimaryButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final c = PairzeeColors.of(context);
    return GlassTouch(
      enabled: onPressed != null && !loading,
      child: CustomPaint(
        foregroundPainter: RoseglassRim(
          radius: 18,
          dark: c.isDark,
          bright: true,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: c.brandGrad,
            borderRadius: BorderRadius.circular(18),
          ),
          child: TextButton(
            onPressed: loading ? null : onPressed,
            style: TextButton.styleFrom(
              splashFactory: NoSplash.splashFactory,
              minimumSize: const Size.fromHeight(50),
              foregroundColor: c.onAccent,
              disabledForegroundColor: c.onAccent.withValues(alpha: .65),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            child: loading
                ? const PairzeeDotLoader(compact: true)
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(child: Text(label, textAlign: TextAlign.center)),
                    ],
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
    _nameCtrl = TextEditingController(
      text: u.name == 'New member' ? '' : u.name,
    );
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
    final x = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      imageQuality: 85,
    );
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
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        throw Exception('Location permission denied');
      }
      final priorCity = _cityCtrl.text;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 12)),
      );
      final city = await DeviceCity.lookup(pos.latitude, pos.longitude);
      if (!mounted) return;
      if (city != null && _cityCtrl.text == priorCity) _cityCtrl.text = city;
      setState(() {
        _lat = pos.latitude;
        _lng = pos.longitude;
        _error = null;
      });
      if (city == null) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('GPS pinned. Enter your city or town if you want it shown.')),
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not get your location. Check permission or enter your city.');

    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finish() async {
    if (_photos.isEmpty) {
      setState(() {
        _step = 1;
        _error = 'Add a clear photo of yourself to continue.';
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
      final dobIso =
          '${_dob.year}-${_dob.month.toString().padLeft(2, '0')}-${_dob.day.toString().padLeft(2, '0')}';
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
        if (_lat != null && _lng != null)
          'location': {'lat': _lat, 'lng': _lng},
      });
      widget.appState.needsDiscoverTutorial = true;
      widget.appState.setUser(updated);
      await widget.appState.refreshSession();
    } on ApiError catch (error) {
      if (!mounted) return;
      setState(() {
        if (error.code == 'PROFILE_PHOTO_NO_CLEAR_FACE' ||
            error.code == 'PROFILE_PHOTO_REQUIRED') {
          _step = 1;
          _error = 'Replace your first photo with a well-lit photo of just you.';
        } else if (error.code == 'PROFILE_PHOTO_CHECK_UNAVAILABLE') {
          _error = 'The photo check is temporarily unavailable. Try again shortly.';
        } else {
          _error = error.message;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'Couldn’t save your profile. Try again.');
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: SingleChildScrollView(
                        key: ValueKey(_step),
                        primary: false,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Expanded(child: PairzeeLogo(height: 24)),
                                Text(
                                  'STEP ${_step + 1} OF 4',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium
                                      ?.copyWith(
                                        color: c.ink2,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.2,
                                      ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            ExcludeSemantics(
                              child: Row(
                                children: List.generate(
                                  4,
                                  (i) => Expanded(
                                    child: Container(
                                      height: 4,
                                      margin: EdgeInsets.only(
                                        right: i < 3 ? 6 : 0,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(4),
                                        gradient:
                                            i <= _step ? c.brandGrad : null,
                                        color: i <= _step ? null : c.glass2,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            Semantics(
                              header: true,
                              child: Text(
                              [
                                'The basics',
                                'Your photos',
                                'Interests & bio',
                                'Location',
                              ][_step],
                              style: Theme.of(context).textTheme.headlineLarge,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              [
                                'Tell us how to introduce you.',
                                'Use a recent photo of yourself with one clear face. Your first photo is the one people see.',
                                'A few details make it easier to start a real conversation.',
                                'Choose what you share and how new people can find you.',
                              ][_step],
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                            const SizedBox(height: 20),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Text(
                                    _error!,
                                    style: TextStyle(
                                      color: c.danger,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            if (_step == 0) ...[
                              TextField(
                                controller: _nameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Name',
                                ),
                              ),
                              const SizedBox(height: 12),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Birthday (18+ required)'),
                                subtitle: Text(
                                  '${_dob.year}-${_dob.month.toString().padLeft(2, '0')}-${_dob.day.toString().padLeft(2, '0')}',
                                ),
                                trailing: const Icon(
                                  Icons.calendar_today_rounded,
                                  size: 18,
                                ),
                                onTap: () async {
                                  final picked = await showDatePicker(
                                    context: context,
                                    initialDate: _dob,
                                    firstDate: DateTime(1945),
                                    lastDate: DateTime.now().subtract(
                                      const Duration(days: 365 * 18 + 5),
                                    ),
                                  );
                                  if (picked != null) {
                                    setState(() => _dob = picked);
                                  }
                                },
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'I am',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 8),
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
                              const SizedBox(height: 14),
                              const Text(
                                'Looking to meet',
                                style: TextStyle(fontWeight: FontWeight.w600),
                              ),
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
                                            if (_lookingFor.length > 1) {
                                              _lookingFor.remove(g.$1);
                                            }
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
                                              borderRadius:
                                                  BorderRadius.circular(
                                                16,
                                              ),
                                              child: Image.network(
                                                e.value.url,
                                                width: 96,
                                                height: 120,
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                            Positioned(
                                              top: 4,
                                              right: 4,
                                              child: IconButton(
                                                tooltip:
                                                    'Remove photo ${e.key + 1}',
                                                style: IconButton.styleFrom(
                                                  backgroundColor:
                                                      Colors.black87,
                                                  foregroundColor: Colors.white,
                                                ),
                                                onPressed: _busy
                                                    ? null
                                                    : () => setState(
                                                          () => _photos
                                                              .removeAt(e.key),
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
                                  if (_photos.length < 6)
                                    SpringTap(
                                      onTap: _busy ? null : _pickPhoto,
                                      child: Container(
                                        width: 96,
                                        height: 120,
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                          color: c.glass2,
                                        ),
                                        child: const Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.add_a_photo_outlined),
                                            SizedBox(height: 6),
                                            Text(
                                              'Add photo',
                                              style: TextStyle(fontSize: 12),
                                            ),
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
                                decoration: const InputDecoration(
                                  labelText: 'Short bio',
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Interests (${_interests.length}/10 — pick at least 3)',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 170,
                                child: Scrollbar(
                                  child: SingleChildScrollView(
                                    primary: false,
                                    padding: const EdgeInsets.only(bottom: 5),
                                    child: Wrap(
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: kInterests
                                          .map(
                                            (i) => PairzeeChip(
                                              label: '${i.emoji} ${i.label}',
                                              selected: _interests.contains(
                                                i.id,
                                              ),
                                              onTap: () => setState(() {
                                                if (_interests.contains(i.id)) {
                                                  _interests.remove(i.id);
                                                } else if (_interests.length <
                                                    10) {
                                                  _interests.add(i.id);
                                                }
                                              }),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ),
                                ),
                              ),
                            ] else ...[
                              TextField(
                                controller: _cityCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'City (optional)',
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _busy ? null : _detectGps,
                                icon: const Icon(Icons.my_location_rounded),
                                label: Text(
                                  _lat != null
                                      ? 'Location pinned ✓'
                                      : 'Use my GPS location',
                                ),
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Show me in Discover'),
                                subtitle: const Text(
                                  'You can pause this any time in Settings.',
                                ),
                                value: _discoverable,
                                onChanged: (v) =>
                                    setState(() => _discoverable = v),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (_step > 0) ...[
                          Expanded(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: c.ink,
                                minimumSize: const Size.fromHeight(48),
                              ),
                              onPressed: _busy
                                  ? null
                                  : () {
                                      FocusScope.of(context).unfocus();
                                      setState(() => _step--);
                                    },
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
                            onPressed: _step < 3
                                ? () {
                                    FocusScope.of(context).unfocus();
                                    setState(() => _step++);
                                  }
                                : _finish,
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
