import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/auth_redirect.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/screens/register_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:sheetal_driver_app/widgets/sheetal_mart_logo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum AuthMode { signIn, forgotPassword, resetPassword }

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    this.initialMode = AuthMode.signIn,
  });

  final AuthMode initialMode;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late AuthMode _mode;
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _otp = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _localBusy = false;
  bool _loginOtpSent = false;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  String? _error;
  String? _info;
  StreamSubscription<AuthState>? _authSub;

  bool get _isForgot => _mode == AuthMode.forgotPassword;
  bool get _isReset => _mode == AuthMode.resetPassword;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    if (_isReset) {
      _info = 'Choose a new password for your partner account.';
    }
    try {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (!mounted) return;
        if (data.event == AuthChangeEvent.passwordRecovery &&
            PasswordRecoveryGate.shouldOpenReset) {
          PasswordRecoveryGate.activate();
          setState(() {
            _mode = AuthMode.resetPassword;
            _error = null;
            _info = 'Choose a new password for your partner account.';
            _password.clear();
            _confirmPassword.clear();
          });
        }
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _resendTimer?.cancel();
    _email.dispose();
    _phone.dispose();
    _otp.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  String? _normalizePhone(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 10 && RegExp(r'^[6-9]').hasMatch(digits)) {
      return digits;
    }
    return null;
  }

  void _startResendTimer() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 30);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        t.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  Future<void> _sendLoginOtp() async {
    final phone = _normalizePhone(_phone.text);
    if (phone == null) {
      setState(() {
        _error = 'Enter a valid 10-digit mobile number.';
        _info = null;
      });
      return;
    }
    setState(() {
      _localBusy = true;
      _error = null;
      _info = null;
    });
    try {
      await DriverScope.of(context).sendPhoneOtp(phone, purpose: 'login');
      if (!mounted) return;
      setState(() {
        _loginOtpSent = true;
        _info = 'OTP sent to +91 $phone';
        _otp.clear();
      });
      _startResendTimer();
    } catch (failure) {
      if (!mounted) return;
      setState(() => _error = explainError(failure));
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _loginWithPhoneOtp() async {
    final phone = _normalizePhone(_phone.text);
    final code = _otp.text.trim();
    if (phone == null) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (code.length != 4) {
      setState(() => _error = 'Enter the 4-digit OTP.');
      return;
    }
    setState(() {
      _error = null;
      _info = null;
    });
    try {
      await DriverScope.of(context).loginWithPhoneOtp(phone: phone, code: code);
      PasswordRecoveryGate.markHandled();
    } catch (failure) {
      if (!mounted) return;
      setState(() => _error = explainError(failure));
    }
  }

  void _setMode(AuthMode mode) {
    setState(() {
      _mode = mode;
      _error = null;
      _info = null;
      if (mode != AuthMode.resetPassword) {
        _password.clear();
        _confirmPassword.clear();
      }
    });
  }

  bool _validEmail(String email) =>
      email.contains('@') && email.contains('.') && email.length >= 5;

  Future<void> _submit() async {
    if (_isForgot) {
      await _sendResetEmail();
      return;
    }
    if (_isReset) {
      await _saveNewPassword();
      return;
    }
    if (!_loginOtpSent) {
      await _sendLoginOtp();
    } else {
      await _loginWithPhoneOtp();
    }
  }

  Future<void> _sendResetEmail() async {
    final email = _email.text.trim();
    if (!_validEmail(email)) {
      setState(() {
        _error = 'Please enter a valid email address.';
        _info = null;
      });
      return;
    }

    setState(() {
      _localBusy = true;
      _error = null;
      _info = null;
    });

    try {
      PasswordRecoveryGate.clear();
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email,
        redirectTo: AuthRedirect.url,
      );
      if (!mounted) return;
      setState(() {
        _info =
            'If an account exists for $email, we sent a reset link. '
            'Open that email on this phone to set a new password.';
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  Future<void> _saveNewPassword() async {
    final password = _password.text;
    final confirm = _confirmPassword.text;
    if (password.length < 6) {
      setState(() {
        _error = 'Password must be at least 6 characters.';
        _info = null;
      });
      return;
    }
    if (password != confirm) {
      setState(() {
        _error = 'Passwords do not match.';
        _info = null;
      });
      return;
    }

    setState(() {
      _localBusy = true;
      _error = null;
      _info = null;
    });

    try {
      await Supabase.instance.client.auth.updateUser(
        UserAttributes(password: password),
      );
      if (!mounted) return;
      final session = DriverScope.of(context);
      final messenger = ScaffoldMessenger.of(context);
      await session.endPasswordRecovery();

      if (!mounted) return;
      _password.clear();
      _confirmPassword.clear();
      setState(() {
        _mode = AuthMode.signIn;
        _localBusy = false;
        _info =
            'Password updated. Sign in with your email and new password.';
      });
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Password updated. Please sign in.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = explainError(e));
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  String get _title => switch (_mode) {
        AuthMode.forgotPassword => 'Forgot password',
        AuthMode.resetPassword => 'Set new password',
        AuthMode.signIn => 'Partner Sign In',
      };

  String get _subtitle => switch (_mode) {
        AuthMode.forgotPassword =>
          'We will email a reset link. Open it on this phone.',
        AuthMode.resetPassword =>
          'Enter a new password for your partner account',
        AuthMode.signIn =>
          _loginOtpSent
              ? 'Enter the OTP we sent to your mobile'
              : 'Enter your registered mobile number',
      };

  String get _buttonLabel => switch (_mode) {
        AuthMode.forgotPassword => 'Send reset link',
        AuthMode.resetPassword => 'Save new password',
        AuthMode.signIn => _loginOtpSent ? 'Log In' : 'Send OTP',
      };

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final busy = session.busy || _localBusy;
    final topPad = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFF2F9),
        body: Stack(
          fit: StackFit.expand,
          children: [
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 150,
              child: IgnorePointer(
                child: CustomPaint(painter: _BottomWavesPainter()),
              ),
            ),
            SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      ClipPath(
                        clipper: _HeroWaveClipper(),
                        child: Container(
                          width: double.infinity,
                          height: topPad + 310,
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              stops: [0.0, 0.55, 1.0],
                              colors: [
                                Color(0xFFF32C9A),
                                Color(0xFFD61E88),
                                Color(0xFFAA2294),
                              ],
                            ),
                          ),
                          child: Stack(
                            children: [
                              Positioned(
                                top: topPad - 20,
                                right: -30,
                                child: Container(
                                  width: 220,
                                  height: 220,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Colors.white.withValues(alpha: 0.08),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: topPad + 36,
                                bottom: 18,
                                child: Image.asset(
                                  'assets/images/delivery_rider_hero.png',
                                  fit: BoxFit.contain,
                                  alignment: Alignment.bottomRight,
                                  filterQuality: FilterQuality.high,
                                  isAntiAlias: true,
                                  errorBuilder: (_, _, _) => const SizedBox(),
                                ),
                              ),
                              Positioned(
                                left: 22,
                                top: topPad + 16,
                                right: 175,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const SheetalMartLogo(size: 48),
                                        const SizedBox(width: 10),
                                        Flexible(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'Sheetal Mart',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 20,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: -0.3,
                                                ),
                                              ),
                                              Text(
                                                'DELIVERY PARTNER',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.90),
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w700,
                                                  letterSpacing: 1.2,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 26),
                                    const Text(
                                      'Welcome,',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 27,
                                        fontWeight: FontWeight.w800,
                                        height: 1.15,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                    Text(
                                      'Delivery Partner!',
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.94),
                                        fontSize: 23,
                                        fontWeight: FontWeight.w400,
                                        height: 1.2,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Text(
                                      'Deliver happiness.\nEarn more together.',
                                      style: TextStyle(
                                        color: Colors.white
                                            .withValues(alpha: 0.88),
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w500,
                                        height: 1.38,
                                      ),
                                    ),
                                    const SizedBox(height: 14),
                                    Container(
                                      width: 42,
                                      height: 3.5,
                                      decoration: BoxDecoration(
                                        color: Colors.white
                                            .withValues(alpha: 0.92),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  Transform.translate(
                    offset: const Offset(0, -24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: AppColors.primary.withValues(alpha: 0.12),
                              blurRadius: 28,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              _title,
                              style: const TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                color: AppColors.plum,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _subtitle,
                              style: const TextStyle(
                                color: AppColors.muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 22),
                            if (_isForgot) ...[
                              _AuthInputField(
                                controller: _email,
                                hintText: 'Email address',
                                icon: Icons.mail_outline_rounded,
                                keyboardType: TextInputType.emailAddress,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submit(),
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (_isReset) ...[
                              _AuthInputField(
                                controller: _password,
                                hintText: 'New password',
                                icon: Icons.lock_outline_rounded,
                                obscure: _hidePassword,
                                textInputAction: TextInputAction.next,
                                suffix: IconButton(
                                  onPressed: () => setState(
                                    () => _hidePassword = !_hidePassword,
                                  ),
                                  icon: Icon(
                                    _hidePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color:
                                        AppColors.plum.withValues(alpha: 0.72),
                                    size: 22,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              _AuthInputField(
                                controller: _confirmPassword,
                                hintText: 'Confirm new password',
                                icon: Icons.lock_outline_rounded,
                                obscure: _hideConfirmPassword,
                                textInputAction: TextInputAction.done,
                                onSubmitted: (_) => _submit(),
                                suffix: IconButton(
                                  onPressed: () => setState(
                                    () => _hideConfirmPassword =
                                        !_hideConfirmPassword,
                                  ),
                                  icon: Icon(
                                    _hideConfirmPassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    color: AppColors.plum
                                        .withValues(alpha: 0.72),
                                    size: 22,
                                  ),
                                ),
                              ),
                            ],
                            if (!_isForgot && !_isReset) ...[
                              _AuthInputField(
                                controller: _phone,
                                hintText: '10-digit mobile number',
                                icon: Icons.phone_android_rounded,
                                keyboardType: TextInputType.phone,
                                textInputAction: _loginOtpSent
                                    ? TextInputAction.next
                                    : TextInputAction.done,
                                onSubmitted:
                                    _loginOtpSent ? null : (_) => _submit(),
                                inputFormatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(10),
                                ],
                                enabled: !_loginOtpSent,
                              ),
                              if (_loginOtpSent) ...[
                                const SizedBox(height: 14),
                                _AuthInputField(
                                  controller: _otp,
                                  hintText: '4-digit OTP',
                                  icon: Icons.sms_outlined,
                                  keyboardType: TextInputType.number,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _submit(),
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                    LengthLimitingTextInputFormatter(4),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    TextButton(
                                      onPressed: busy || _resendSeconds > 0
                                          ? null
                                          : () => _sendLoginOtp(),
                                      child: Text(
                                        _resendSeconds > 0
                                            ? 'Resend OTP in ${_resendSeconds}s'
                                            : 'Resend OTP',
                                        style: const TextStyle(
                                          color: Color(0xFFC91E7C),
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                    const Spacer(),
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => setState(() {
                                                _loginOtpSent = false;
                                                _otp.clear();
                                                _error = null;
                                                _info = null;
                                                _resendTimer?.cancel();
                                                _resendSeconds = 0;
                                              }),
                                      child: const Text(
                                        'Change number',
                                        style: TextStyle(
                                          color: AppColors.muted,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: AppColors.danger,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ],
                            if (_info != null) ...[
                              const SizedBox(height: 10),
                              Text(
                                _info!,
                                style: const TextStyle(
                                  color: Color(0xFF2E7D32),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  height: 1.35,
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            Container(
                              height: 54,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    Color(0xFFF33099),
                                    Color(0xFFD01E85),
                                    Color(0xFF7B2192),
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(28),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFD01E85)
                                        .withValues(alpha: 0.32),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: Material(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(28),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(28),
                                  onTap: busy ? null : _submit,
                                  child: Center(
                                    child: busy
                                        ? const DeliveryLoader.compact()
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                _buttonLabel,
                                                style: const TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              if (!_isForgot && !_isReset) ...[
                                                const SizedBox(width: 6),
                                                const Icon(
                                                  Icons.chevron_right_rounded,
                                                  color: Colors.white,
                                                  size: 22,
                                                ),
                                              ],
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            if (_isForgot || _isReset) ...[
                              const SizedBox(height: 8),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () async {
                                        if (_isReset) {
                                          await DriverScope.of(context)
                                              .endPasswordRecovery();
                                        }
                                        if (!mounted) return;
                                        _setMode(AuthMode.signIn);
                                      },
                                child: const Text(
                                  'Back to Sign In',
                                  style: TextStyle(
                                    color: Color(0xFFC91E7C),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ] else ...[
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 54,
                                child: OutlinedButton(
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => const RegisterScreen(),
                                      ),
                                    );
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFC91E7C),
                                    side: const BorderSide(
                                      color: Color(0xFFD84B96),
                                      width: 1.4,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(28),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(
                                        Icons.person_add_alt_1_outlined,
                                        size: 20,
                                        color: Color(0xFFC91E7C),
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        'Register as Delivery Partner',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AuthInputField extends StatelessWidget {
  const _AuthInputField({
    required this.controller,
    required this.hintText,
    required this.icon,
    this.keyboardType,
    this.obscure = false,
    this.suffix,
    this.textInputAction,
    this.onSubmitted,
    this.inputFormatters,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String hintText;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool obscure;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final List<TextInputFormatter>? inputFormatters;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
      enabled: enabled,
      inputFormatters: inputFormatters,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      style: const TextStyle(
        color: AppColors.plum,
        fontWeight: FontWeight.w600,
        fontSize: 15,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(
          color: AppColors.muted.withValues(alpha: 0.85),
          fontWeight: FontWeight.w500,
          fontSize: 14.5,
        ),
        filled: true,
        fillColor: const Color(0xFFFAF3F8),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 17,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 10),
          child: Icon(icon, size: 22, color: const Color(0xFFC91E7C)),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 46),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFD61E88), width: 1.5),
        ),
      ),
    );
  }
}

class _HeroWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..lineTo(0, h - 18)
      ..quadraticBezierTo(w * 0.25, h - 56, w * 0.56, h - 22)
      ..quadraticBezierTo(w * 0.80, h + 2, w, h - 28)
      ..lineTo(w, 0)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant CustomClipper<Path> oldClipper) => false;
}

class _BottomWavesPainter extends CustomPainter {
  const _BottomWavesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final backPath = Path()
      ..moveTo(0, h * 0.52)
      ..quadraticBezierTo(w * 0.28, h * 0.20, w * 0.62, h * 0.48)
      ..quadraticBezierTo(w * 0.85, h * 0.66, w, h * 0.34)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      backPath,
      Paint()..color = const Color(0xFFF6A8D6).withValues(alpha: 0.42),
    );

    final frontPath = Path()
      ..moveTo(0, h * 0.72)
      ..quadraticBezierTo(w * 0.30, h * 0.92, w * 0.62, h * 0.55)
      ..quadraticBezierTo(w * 0.82, h * 0.30, w, h * 0.22)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    final frontShader = const LinearGradient(
      begin: Alignment.bottomLeft,
      end: Alignment.topRight,
      colors: [
        Color(0xFFF49AD0),
        Color(0xFFEA4FA4),
      ],
    ).createShader(Rect.fromLTWH(0, 0, w, h));
    canvas.drawPath(frontPath, Paint()..shader = frontShader);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
