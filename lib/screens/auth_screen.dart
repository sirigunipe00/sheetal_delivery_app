import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/screens/register_screen.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _hidePassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final email = _email.text.trim();
    final password = _password.text;
    String? error;
    if (email.isEmpty) {
      error =
          'Enter your email (or phone@partners.sheetal.app if you skipped email).';
    } else if (password.length < 6) {
      error = 'Password must be at least 6 characters.';
    }
    setState(() => _error = error);
    if (error != null) return;

    try {
      await DriverScope.of(context).login(email: email, password: password);
    } catch (failure) {
      if (!mounted) return;
      setState(() => _error = explainError(failure));
    }
  }

  void _showForgotPasswordDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Forgot Password?',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.plum),
        ),
        content: const Text(
          'Contact your Sheetal Mart dispatch admin to reset your partner account password.',
          style: TextStyle(color: AppColors.muted, height: 1.4),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size(90, 42),
            ),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showSupportDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Partner Support',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.plum),
        ),
        content: const Text(
          'Need help logging in or verifying your delivery partner account? Reach out to your Sheetal Mart store manager or dispatch team.',
          style: TextStyle(color: AppColors.muted, height: 1.4),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              minimumSize: const Size(90, 42),
            ),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    final topPad = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFFFFF2F9),
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Bottom layered pink/purple decorative waves.
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 150,
              child: IgnorePointer(
                child: CustomPaint(painter: _BottomWavesPainter()),
              ),
            ),

            // Scrollable hero + overlapping sign-in card.
            SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                children: [
                  // Curved magenta hero header with 3D delivery partner artwork.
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
                              // Soft translucent circular highlight behind the rider.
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

                              // 3D delivery partner scooter artwork on the right.
                              Positioned(
                                right: 0,
                                top: topPad + 36,
                                bottom: 18,
                                child: Image.asset(
                                  'assets/images/delivery_rider_hero.png',
                                  fit: BoxFit.contain,
                                  alignment: Alignment.bottomRight,
                                  errorBuilder: (_, _, _) => const SizedBox(),
                                ),
                              ),

                              // Left brand lockup + welcome copy.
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
                                        Container(
                                          width: 48,
                                          height: 48,
                                          decoration: BoxDecoration(
                                            color: Colors.white
                                                .withValues(alpha: 0.28),
                                            borderRadius:
                                                BorderRadius.circular(14),
                                            border: Border.all(
                                              color: Colors.white
                                                  .withValues(alpha: 0.35),
                                            ),
                                          ),
                                          child: const Icon(
                                            Icons.two_wheeler_rounded,
                                            color: Colors.white,
                                            size: 28,
                                          ),
                                        ),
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

                  // Elevated Partner Sign In Card overlapping the wave slightly.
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
                            const Text(
                              'Partner Sign In',
                              style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                color: AppColors.plum,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Enter your registered email and password',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 22),
                            _AuthInputField(
                              controller: _email,
                              hintText: 'Email address',
                              icon: Icons.mail_outline_rounded,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 14),
                            _AuthInputField(
                              controller: _password,
                              hintText: 'Password',
                              icon: Icons.lock_outline_rounded,
                              obscure: _hidePassword,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _login(),
                              suffix: IconButton(
                                onPressed: () => setState(
                                  () => _hidePassword = !_hidePassword,
                                ),
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  color: AppColors.plum.withValues(alpha: 0.72),
                                  size: 22,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: GestureDetector(
                                onTap: _showForgotPasswordDialog,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text(
                                      'Forgot Password?',
                                      style: TextStyle(
                                        color: Color(0xFFC91E7C),
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Container(
                                      width: 96,
                                      height: 1.5,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [
                                            const Color(0xFFEC5BB0)
                                                .withValues(alpha: 0.2),
                                            const Color(0xFFC91E7C)
                                                .withValues(alpha: 0.65),
                                            const Color(0xFFEC5BB0)
                                                .withValues(alpha: 0.2),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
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
                            const SizedBox(height: 20),

                            // Primary gradient pill CTA: "Log In >"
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
                                  onTap: session.busy ? null : _login,
                                  child: Center(
                                    child: session.busy
                                        ? const DeliveryLoader.compact()
                                        : const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Log In',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16.5,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                              SizedBox(width: 6),
                                              Icon(
                                                Icons.chevron_right_rounded,
                                                color: Colors.white,
                                                size: 22,
                                              ),
                                            ],
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 14),

                            // Secondary outlined pill CTA: "Register as Delivery Partner"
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
                            const SizedBox(height: 22),

                            // Footer: "─── Need help? Contact Support ───"
                            Row(
                              children: [
                                Expanded(
                                  child: Divider(
                                    color: AppColors.muted
                                        .withValues(alpha: 0.22),
                                    thickness: 1,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: GestureDetector(
                                    onTap: _showSupportDialog,
                                    child: const Text.rich(
                                      TextSpan(
                                        text: 'Need help? ',
                                        style: TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        children: [
                                          TextSpan(
                                            text: 'Contact Support',
                                            style: TextStyle(
                                              color: Color(0xFFC91E7C),
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(
                                    color: AppColors.muted
                                        .withValues(alpha: 0.22),
                                    thickness: 1,
                                  ),
                                ),
                              ],
                            ),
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
  });

  final TextEditingController controller;
  final String hintText;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool obscure;
  final Widget? suffix;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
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

/// Smooth organic double-wave curve along the bottom edge of the hero header.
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

/// Layered translucent pink/purple waves anchored at the bottom of the screen.
class _BottomWavesPainter extends CustomPainter {
  const _BottomWavesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Back soft-pink wave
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

    // Front vibrant magenta-pink wave rising on the right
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
