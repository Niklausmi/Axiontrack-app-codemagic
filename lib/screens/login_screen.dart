// lib/screens/login_screen.dart  — v5 (glassmorphism + Remember Me + Biometric)
// NOTE: The splash screen (_SplashRouter in main.dart) already performs the
// one-and-only auto-login attempt — including the biometric gate — before
// ever navigating here. This screen intentionally does NOT re-run
// tryAutoLogin() itself: doing so would bypass the biometric prompt the
// splash screen just gated behind.
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../utils/theme.dart';
import '../utils/tv.dart';
import '../widgets/glass_widgets.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with TickerProviderStateMixin {
  // Fix 8: hardcoded to Axion Track server — not user-editable
  static const _serverUrl = 'https://track.axiontrack.com';
  final _emailCtrl  = TextEditingController();
  final _passCtrl   = TextEditingController();
  bool _obscure = true;
  bool _rememberMe = true;
  bool _biometricTried = false;

  late final AnimationController _shakeCtrl;
  late final Animation<double> _shake;
  late final AnimationController _logoCtrl;
  late final Animation<double> _logoAnim;

  @override
  void initState() {
    super.initState();

    // Shake animation configs
    _shakeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 400));
    _shake = Tween<double>(begin: 0, end: 1).animate(
        CurvedAnimation(parent: _shakeCtrl, curve: Curves.elasticIn));

    // Logo entrance configs
    _logoCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
    _logoAnim = CurvedAnimation(parent: _logoCtrl, curve: Curves.easeOutBack);
    _logoCtrl.forward();

    // Prefill from whatever the splash screen already loaded.
    final state = context.read<AppState>();
    _rememberMe = state.rememberMe;
    if (state.savedEmail != null) _emailCtrl.text = state.savedEmail!;
  }

  @override
  void dispose() {
    _emailCtrl.dispose(); _passCtrl.dispose();
    _shakeCtrl.dispose(); _logoCtrl.dispose();
    super.dispose();
  }

  Future<void> _handlePostLogin(AppState state) async {
    if (state.shouldPromptBiometricSetup) {
      state.dismissBiometricSetupPrompt();
      if (mounted) {
        final enable = await showModalBottomSheet<bool>(
          context: context,
          backgroundColor: Colors.transparent,
          isDismissible: false,
          enableDrag: false,
          builder: (ctx) => Padding(
            padding: const EdgeInsets.all(16),
            child: GlassCard(
              level: GlassLevel.sheet,
              radius: AppRadius.sheet,
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.electricBlue.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.fingerprint_rounded, color: AppColors.electricBlue, size: 26),
                    ),
                    const SizedBox(width: 14),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Enable Biometric Login?',
                          style: AppText.subheading(context).copyWith(fontSize: 16)),
                        const SizedBox(height: 4),
                        Text('Unlock Axion Track securely with Face ID or fingerprint on next launch.',
                          style: AppText.body(context).copyWith(fontSize: 12.5, color: AppColors.text3Of(context))),
                      ],
                    )),
                  ]),
                  const SizedBox(height: 20),
                  Row(children: [
                    Expanded(child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.text3Of(context),
                        side: BorderSide(color: AppColors.dividerOf(context)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      child: const Text('Not Now', style: TextStyle(fontWeight: FontWeight.w600)),
                    )),
                    const SizedBox(width: 12),
                    Expanded(child: ElevatedButton.icon(
                      onPressed: () => Navigator.pop(ctx, true),
                      icon: const Icon(Icons.fingerprint_rounded, size: 18),
                      label: const Text('Enable Now'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.electricBlue,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    )),
                  ]),
                ],
              ),
            ),
          ),
        );

        if (enable == true && mounted) {
          await state.setBiometricEnabled(true);
        }
      }
    }
    if (mounted) {
      Navigator.pushReplacementNamed(context, '/home');
    }
  }

  Future<void> _login() async {
    FocusScope.of(context).unfocus();
    if (_emailCtrl.text.isEmpty || _passCtrl.text.isEmpty) {
      _shakeCtrl.forward(from: 0);
      return;
    }
    final state = context.read<AppState>();
    await state.login(
      serverUrl: _serverUrl,
      email:     _emailCtrl.text.trim(),
      password:  _passCtrl.text,
      remember:  _rememberMe,
    );
    if (mounted) {
      if (state.isLoggedIn) {
        await _handlePostLogin(state);
      } else {
        _shakeCtrl.forward(from: 0);
      }
    }
  }

  // Reached here because either there's a saved-but-locked session (the
  // splash screen's biometric prompt was cancelled/failed) or the person
  // manually signed out. Either way, a fresh biometric unlock can resume
  // the still-valid stored token without re-typing the password.
  Future<void> _unlockWithBiometrics() async {
    setState(() => _biometricTried = true);
    final state = context.read<AppState>();
    final ok = await state.authenticateWithBiometrics(reason: 'Unlock Axion Track');
    if (!ok) { setState(() => _biometricTried = false); return; }
    final loggedIn = await state.tryAutoLogin();
    if (!mounted) return;
    if (loggedIn) {
      Navigator.pushReplacementNamed(context, '/home');
    } else {
      setState(() => _biometricTried = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Only offer the biometric shortcut when there's actually a stored
    // session it could unlock. TV has no fingerprint hardware, so it is
    // hidden there regardless of what the platform reports.
    final showBiometricOption =
        state.biometricEnabled && state.biometricAvailable && state.rememberMe && !state.tvMode;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // The fixed hero + form stack is ~550px tall. A 1080p TV at 320dpi
        // only offers ~540 logical px, and the TV type scale takes more, so
        // this has to be scrollable or it overflows on every TV. Scrolls
        // nothing on a phone because the content fits.
        body: SafeArea(child: LayoutBuilder(builder: (context, c) {
          final isTv = TvPlatform.isTv;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: c.maxHeight),
              child: IntrinsicHeight(
                // Centres the narrower TV column; a no-op at full width.
                child: Center(
                  child: ConstrainedBox(
                    // Stop the login card from stretching to 1280dp on a
                    // low-density TV panel.
                    constraints: BoxConstraints(maxWidth: isTv ? 620 : double.infinity),
                    child: Column(children: [
          // Hero Header Area
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            ScaleTransition(scale: _logoAnim, child: Container(
              width: 76, height: 76,
              decoration: BoxDecoration(
                gradient: AppGradients.heroBlue,
                borderRadius: BorderRadius.circular(22),
                boxShadow: [BoxShadow(color: AppColors.electricBlue.withOpacity(0.4), blurRadius: 28, offset: const Offset(0, 10))],
              ),
              child: const Icon(Icons.satellite_alt_rounded, color: Colors.white, size: 40),
            )),
            const SizedBox(height: 20),
            RichText(text: TextSpan(children: [
              TextSpan(text: 'Axion',   style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.text1Of(context), fontFamily: 'Inter')),
              const TextSpan(text: ' Track', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w900, color: AppColors.electricBlue, fontFamily: 'Inter')),
            ])),
            const SizedBox(height: 6),
            Text('Welcome Back', style: AppText.subheading(context)),
            const SizedBox(height: 4),
            Text('GPS · IoT · Real-time Analytics',
              style: AppText.label(context).copyWith(letterSpacing: 0.6)),

            if (showBiometricOption) ...[
              const SizedBox(height: 20),
              GlassCard(
                level: GlassLevel.nav,
                radius: AppRadius.pill,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                onTap: _biometricTried ? null : _unlockWithBiometrics,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _biometricTried
                    ? const SizedBox(width: 16, height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.electricBlue))
                    : const Icon(Icons.fingerprint_rounded, color: AppColors.electricBlue, size: 20),
                  const SizedBox(width: 8),
                  const Text('Unlock with Biometrics',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.electricBlue)),
                ]),
              ),
            ],
          ])),

          // Input Console Area with Shaker Translation bindings
          AnimatedBuilder(
            animation: _shake,
            builder: (_, child) {
              final offset = sin(_shake.value * pi * 5) * 8;
              return Transform.translate(offset: Offset(offset, 0), child: child);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: GlassCard(
                level: GlassLevel.sheet,
                radius: AppRadius.sheet,
                padding: const EdgeInsets.fromLTRB(24, 26, 24, 26),
                child: Column(children: [
                  // Error Alert Notification Banner
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    child: state.error != null ? Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.criticalRed.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.criticalRed.withOpacity(0.25)),
                      ),
                      child: Row(children: [
                        const Icon(Icons.error_outline_rounded, color: AppColors.criticalRed, size: 18),
                        const SizedBox(width: 8),
                        Expanded(child: Text(state.error!, style: const TextStyle(fontSize: 13, color: AppColors.criticalRed, fontWeight: FontWeight.w600))),
                      ]),
                    ) : const SizedBox.shrink(),
                  ),

                  _label(context, 'Email Address'),
                  // TvTextField opens the bundled on-screen keyboard on TV
                  // (Android TV images ship no IME) and is a plain TextField
                  // everywhere else.
                  TvTextField(
                    controller: _emailCtrl,
                    hintText: 'name@company.com',
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.text1Of(context)),
                    prefixIcon: Icon(Icons.email_outlined, color: AppColors.text3Of(context), size: 20),
                    decoration: InputDecoration(
                      hintText: 'name@company.com',
                      prefixIcon: Icon(Icons.email_outlined, color: AppColors.text3Of(context), size: 20),
                    ),
                  ),
                  const SizedBox(height: 16),

                  _label(context, 'Password'),
                  TvTextField(
                    controller: _passCtrl,
                    obscureText: _obscure,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _login(),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: AppColors.text1Of(context)),
                    decoration: InputDecoration(
                      hintText: '••••••••',
                      prefixIcon: Icon(Icons.lock_outline_rounded, color: AppColors.text3Of(context), size: 20),
                      suffixIcon: IconButton(
                        icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: AppColors.text3Of(context), size: 20),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Remember me / Forgot password
                  Row(children: [
                    TvFocusable(
                      ringRadius: AppRadius.pill,
                      onActivate: () => setState(() => _rememberMe = !_rememberMe),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          AnimatedContainer(
                            duration: AppMotion.fast,
                            width: 20, height: 20,
                            decoration: BoxDecoration(
                              color: _rememberMe ? AppColors.electricBlue : Colors.transparent,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _rememberMe ? AppColors.electricBlue : AppColors.text4Of(context),
                                width: 1.5),
                            ),
                            child: _rememberMe
                              ? const Icon(Icons.check_rounded, size: 14, color: Colors.white)
                              : null,
                          ),
                          const SizedBox(width: 8),
                          Text('Remember me', style: TextStyle(fontSize: 13, color: AppColors.text2Of(context), fontWeight: FontWeight.w500)),
                        ]),
                      ),
                    ),
                    const Spacer(),
                    TvFocusable(
                      ringRadius: AppRadius.pill,
                      // No self-service reset exists on the backend (the API
                      // only exposes login + session), so point the person at
                      // the real path instead of silently doing nothing.
                      onActivate: () => showDialog(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Forgot your password?'),
                          content: const Text(
                            'Password resets are handled by your fleet '
                            'administrator. Contact them to have your Axion '
                            'Track account password reset.',
                            textAlign: TextAlign.center,
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Got it'),
                            ),
                          ],
                        ),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                        child: Text('Forgot password?',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.electricBlue)),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 20),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: state.isLoading ? null : _login,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.small)),
                      ),
                      child: state.isLoading
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2.5))
                        : const Text('Login', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
                ]),
              ),
            ),
          ),
        ),
        );
      }),
      ),
      ),
    );
  }

  Widget _label(BuildContext context, String text) => Align(
    alignment: Alignment.centerLeft,
    child: Padding(padding: const EdgeInsets.only(bottom: 6),
      child: Text(text, style: AppText.label(context).copyWith(color: AppColors.text2Of(context)))));
}
