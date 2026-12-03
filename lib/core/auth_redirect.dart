import 'package:flutter/foundation.dart';

/// Deep-link / redirect used by Supabase Auth (password reset).
///
/// Add this exact URL in Supabase Dashboard → Authentication → URL Configuration
/// → Redirect URLs (in addition to the customer app URL):
///   sheetalpartner://login-callback
class AuthRedirect {
  const AuthRedirect._();

  static const mobileScheme = 'sheetalpartner://login-callback';

  static String get url {
    if (kIsWeb) {
      return '${Uri.base.origin}/login-callback';
    }
    return mobileScheme;
  }
}

/// Tracks password-recovery so the app can show "Set new password"
/// and avoid reopening that screen after a successful reset / sign-in.
class PasswordRecoveryGate {
  PasswordRecoveryGate._();

  static bool _handled = false;
  static bool _active = false;

  /// True while a recovery deep-link session is waiting for a new password.
  static bool get isActive => _active && !_handled;

  /// True when the next [AuthChangeEvent.passwordRecovery] should open reset UI.
  static bool get shouldOpenReset => !_handled;

  /// Call before sending a reset email so a new link can open reset UI again.
  static void clear() {
    _handled = false;
    _active = false;
  }

  /// Call when Supabase emits [AuthChangeEvent.passwordRecovery].
  static void activate() {
    if (!_handled) {
      _active = true;
    }
  }

  /// Call after password is saved (or after a normal successful login).
  static void markHandled() {
    _handled = true;
    _active = false;
  }
}
