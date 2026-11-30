import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/format.dart';
import 'package:sheetal_driver_app/models/driver_profile.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _cityArea = TextEditingController();

  bool _hidePassword = true;
  bool _hideConfirmPassword = true;
  bool _acceptedTerms = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _cityArea.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final phone = _phone.text.replaceAll(RegExp(r'[^0-9]'), '');
    final email = _email.text.trim();
    final password = _password.text;
    final confirmPassword = _confirmPassword.text;
    final cityArea = _cityArea.text.trim();

    String? error;
    if (name.length < 2) {
      error = 'Enter your full name.';
    } else if (phone.length < 10) {
      error = 'Enter a valid 10-digit mobile number.';
    } else if (!email.contains('@') || !email.contains('.')) {
      error = 'Enter a valid email address.';
    } else if (password.length < 6) {
      error = 'Password must be at least 6 characters.';
    } else if (password != confirmPassword) {
      error = 'Passwords do not match.';
    } else if (cityArea.length < 2) {
      error = 'Enter your city or delivery area.';
    } else if (!_acceptedTerms) {
      error = 'Please agree to the Terms & Conditions and Privacy Policy.';
    }

    setState(() => _error = error);
    if (error != null) return;

    final draft = DriverRegistrationDraft()
      ..fullName = name
      ..phone = phone
      ..email = email
      ..password = password
      ..address = cityArea;

    try {
      await DriverScope.of(context).registerPartner(draft);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (failure) {
      if (!mounted) return;
      setState(() => _error = explainError(failure));
    }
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

            SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                children: [
                  // Curved magenta hero header with 3D thumbs-up delivery partner.
                  ClipPath(
                    clipper: _HeroWaveClipper(),
                    child: Container(
                      width: double.infinity,
                      height: topPad + 305,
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
                            right: -28,
                            child: Container(
                              width: 220,
                              height: 220,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(alpha: 0.08),
                              ),
                            ),
                          ),

                          // 3D thumbs-up delivery partner artwork on the right.
                          Positioned(
                            right: 0,
                            top: topPad + 28,
                            bottom: 14,
                            child: Image.asset(
                              'assets/images/delivery_rider_register.png',
                              fit: BoxFit.contain,
                              alignment: Alignment.bottomRight,
                              errorBuilder: (_, _, _) => const SizedBox(),
                            ),
                          ),

                          // Left back button, brand lockup & registration copy.
                          Positioned(
                            left: 20,
                            top: topPad + 10,
                            right: 170,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Material(
                                  color: Colors.white.withValues(alpha: 0.90),
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () => Navigator.of(context).pop(),
                                    child: const SizedBox(
                                      width: 38,
                                      height: 38,
                                      child: Icon(
                                        Icons.arrow_back_rounded,
                                        color: Color(0xFFC91E7C),
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.white.withValues(alpha: 0.28),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: Colors.white
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.two_wheeler_rounded,
                                        color: Colors.white,
                                        size: 26,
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
                                              fontSize: 19,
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
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 1.2,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                const Text(
                                  'Register as\nDelivery Partner',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 23,
                                    fontWeight: FontWeight.w800,
                                    height: 1.18,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Join our delivery team\nand grow with us!',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.90),
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    height: 1.35,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  width: 56,
                                  height: 3.2,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.90),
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

                  // Elevated Create Your Account card overlapping the wave.
                  Transform.translate(
                    offset: const Offset(0, -24),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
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
                              'Create Your Account',
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w800,
                                color: AppColors.plum,
                                letterSpacing: -0.3,
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Fill in the details to get started.',
                              style: TextStyle(
                                color: AppColors.muted,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 18),
                            _RegisterInputField(
                              controller: _name,
                              hintText: 'Full Name',
                              icon: Icons.person_outline_rounded,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 12),
                            _RegisterInputField(
                              controller: _phone,
                              hintText: 'Mobile Number',
                              icon: Icons.phone_outlined,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 12),
                            _RegisterInputField(
                              controller: _email,
                              hintText: 'Email Address',
                              icon: Icons.mail_outline_rounded,
                              keyboardType: TextInputType.emailAddress,
                              textInputAction: TextInputAction.next,
                            ),
                            const SizedBox(height: 12),
                            _RegisterInputField(
                              controller: _password,
                              hintText: 'Password',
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
                                  color: AppColors.plum.withValues(alpha: 0.72),
                                  size: 21,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _RegisterInputField(
                              controller: _confirmPassword,
                              hintText: 'Confirm Password',
                              icon: Icons.lock_outline_rounded,
                              obscure: _hideConfirmPassword,
                              textInputAction: TextInputAction.next,
                              suffix: IconButton(
                                onPressed: () => setState(
                                  () => _hideConfirmPassword =
                                      !_hideConfirmPassword,
                                ),
                                icon: Icon(
                                  _hideConfirmPassword
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                  color: AppColors.plum.withValues(alpha: 0.72),
                                  size: 21,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            _RegisterInputField(
                              controller: _cityArea,
                              hintText: 'City / Area',
                              icon: Icons.location_on_rounded,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: 14),

                            // Terms & Conditions + Privacy Policy checkbox.
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => setState(
                                () => _acceptedTerms = !_acceptedTerms,
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: _acceptedTerms,
                                      activeColor: const Color(0xFFC91E7C),
                                      side: const BorderSide(
                                        color: Color(0xFFC91E7C),
                                        width: 1.5,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(5),
                                      ),
                                      onChanged: (v) => setState(
                                        () => _acceptedTerms = v ?? false,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Padding(
                                      padding: EdgeInsets.only(top: 2),
                                      child: Text.rich(
                                        TextSpan(
                                          text: 'I agree to the ',
                                          style: TextStyle(
                                            color: AppColors.muted,
                                            fontSize: 12.5,
                                            height: 1.35,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: 'Terms & Conditions',
                                              style: TextStyle(
                                                color: Color(0xFFC91E7C),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            TextSpan(text: ' and '),
                                            TextSpan(
                                              text: 'Privacy Policy',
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
                                ],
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
                            const SizedBox(height: 16),

                            // Primary gradient pill CTA: "Register >"
                            Container(
                              height: 52,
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
                                        .withValues(alpha: 0.30),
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
                                  onTap: session.busy ? null : _submit,
                                  child: Center(
                                    child: session.busy
                                        ? const DeliveryLoader.compact()
                                        : const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Register',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 16,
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
                            const SizedBox(height: 18),

                            // Footer: "─── Already have an account? Log In ───"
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
                                    onTap: () => Navigator.of(context).pop(),
                                    child: const Text.rich(
                                      TextSpan(
                                        text: 'Already have an account?  ',
                                        style: TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                        children: [
                                          TextSpan(
                                            text: 'Log In',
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
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RegisterInputField extends StatelessWidget {
  const _RegisterInputField({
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
        fontSize: 14.5,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: TextStyle(
          color: AppColors.muted.withValues(alpha: 0.85),
          fontWeight: FontWeight.w500,
          fontSize: 14,
        ),
        filled: true,
        fillColor: const Color(0xFFFAF3F8),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 16, right: 10),
          child: Icon(icon, size: 21, color: const Color(0xFFC91E7C)),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 46),
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: const BorderSide(color: Color(0xFFEBDCE7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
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
      ..quadraticBezierTo(w * 0.26, h - 54, w * 0.56, h - 22)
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
