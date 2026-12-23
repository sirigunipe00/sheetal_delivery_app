import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:sheetal_driver_app/core/app_responsive.dart';
import 'package:sheetal_driver_app/core/app_theme.dart';
import 'package:sheetal_driver_app/core/auth_redirect.dart';
import 'package:sheetal_driver_app/screens/auth_screen.dart';
import 'package:sheetal_driver_app/screens/shell_screen.dart';
import 'package:sheetal_driver_app/screens/splash_screen.dart';
import 'package:sheetal_driver_app/screens/verification_status_screen.dart';
import 'package:sheetal_driver_app/services/location_disclosure.dart';
import 'package:sheetal_driver_app/state/driver_scope.dart';
import 'package:sheetal_driver_app/state/driver_session.dart';
import 'package:sheetal_driver_app/widgets/delivery_loader.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SheetalDriverApp extends StatefulWidget {
  const SheetalDriverApp({super.key, required this.session});

  final DriverSession session;

  @override
  State<SheetalDriverApp> createState() => _SheetalDriverAppState();
}

class _SheetalDriverAppState extends State<SheetalDriverApp> {
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
    _attachAuthListener();
  }

  void _onSessionChanged() {
    // Supabase may finish initializing after first frame — attach then.
    if (_authSub == null) {
      _attachAuthListener();
    }
  }

  void _attachAuthListener() {
    if (_authSub != null) return;
    try {
      _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
        if (data.event == AuthChangeEvent.passwordRecovery &&
            PasswordRecoveryGate.shouldOpenReset) {
          PasswordRecoveryGate.activate();
          // Force RootScreen to rebuild onto the reset password UI.
          widget.session.refreshUi();
        }
      });
    } catch (_) {
      // Supabase not ready yet; retry when session notifies after boot.
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _authSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DriverScope(
      session: widget.session,
      child: MaterialApp(
        navigatorKey: LocationDisclosure.navigatorKey,
        title: 'Sheetal DeliveryPartner',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        builder: (context, child) => DecoratedBox(
          decoration: const BoxDecoration(gradient: AppColors.pageGradient),
          child: AppResponsive.wrapApp(context, child),
        ),
        home: const RootScreen(),
      ),
    );
  }
}

class RootScreen extends StatefulWidget {
  const RootScreen({super.key});

  @override
  State<RootScreen> createState() => _RootScreenState();
}

class _RootScreenState extends State<RootScreen> {
  static const _minSplashDuration = Duration(milliseconds: 1800);

  bool _minSplashElapsed = false;
  bool _disclosureRequested = false;
  Timer? _splashTimer;

  @override
  void initState() {
    super.initState();
    _splashTimer = Timer(_minSplashDuration, () {
      if (!mounted) return;
      setState(() => _minSplashElapsed = true);
    });
  }

  @override
  void dispose() {
    _splashTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);

    final Widget screen;
    if (session.booting || !_minSplashElapsed) {
      screen = const SplashScreen(key: ValueKey('splash'));
    } else if (!_disclosureRequested) {
      _disclosureRequested = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(LocationDisclosure.ensureAccepted());
      });
      screen = _screenFor(session);
    } else {
      screen = _screenFor(session);
    }

    if (session.booting || !_minSplashElapsed) {
      return const AnimatedSwitcher(
        duration: Duration(milliseconds: 350),
        child: SplashScreen(key: ValueKey('splash')),
      );
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 350),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: screen,
    );
  }

  Widget _screenFor(DriverSession session) {
    if (PasswordRecoveryGate.isActive) {
      // Recovery deep-link creates a temporary session — keep reset UI on top.
      return const AuthScreen(
        key: ValueKey('auth-reset'),
        initialMode: AuthMode.resetPassword,
      );
    }
    if (session.userId == null) {
      return const AuthScreen(key: ValueKey('auth'));
    }
    if (session.profile == null) {
      return const SetupScreen(key: ValueKey('setup'));
    }
    if (!session.profile!.isApproved) {
      // Block home until admin approves the partner.
      return const VerificationStatusScreen(key: ValueKey('verification'));
    }
    return const ShellScreen(key: ValueKey('shell'));
  }
}

class SetupScreen extends StatelessWidget {
  const SetupScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = DriverScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Finish delivery setup',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: AppColors.plum,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                session.error ??
                    'Could not load your partner account. Check internet and tap Retry, or log out and sign in again.',
                style: const TextStyle(
                  color: AppColors.muted,
                  height: 1.4,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              FilledButton(
                onPressed: session.busy ? null : session.reloadProfile,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(52),
                ),
                child: session.busy
                    ? const DeliveryLoader.compact()
                    : const Text('Retry'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: session.logout,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text('Log out'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
