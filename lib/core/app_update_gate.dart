import 'dart:io';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sheetal_driver_app/core/app_colors.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shows a required Play Store update when Supabase reports a newer version.
class AppUpdateGate {
  AppUpdateGate._();

  static const appKey = 'driver';
  static const packageName = 'in.easycloud.sheetal_partner';
  static const appName = 'Sheetal Delivery Partner';

  static bool _dialogOpen = false;

  /// Call after partner login, on the home shell.
  /// A failed version check does not block the existing delivery flow.
  static Future<void> check(BuildContext context) async {
    if (_dialogOpen || !context.mounted) return;
    try {
      if (Supabase.instance.client.auth.currentUser == null) return;
    } catch (_) {
      return;
    }

    try {
      final info = await PackageInfo.fromPlatform();
      final row = await Supabase.instance.client
          .from('app_versions')
          .select('latest_version, play_store_url')
          .eq('app_key', appKey)
          .maybeSingle();
      if (row == null || !context.mounted) return;

      final latest = row['latest_version']?.toString().trim() ?? '';
      final storeUrl = row['play_store_url']?.toString().trim() ?? '';
      if (latest.isEmpty || !_isNewer(latest, info.version)) return;

      _dialogOpen = true;
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AppUpdateDialog(
          appName: appName,
          packageName: packageName,
          playStoreUrl: storeUrl,
        ),
      );
    } catch (e) {
      debugPrint('[AppUpdate] check skipped: $e');
    } finally {
      _dialogOpen = false;
    }
  }

  static bool _isNewer(String server, String installed) {
    final a = _parts(server);
    final b = _parts(installed);
    final len = a.length > b.length ? a.length : b.length;
    for (var i = 0; i < len; i++) {
      final left = i < a.length ? a[i] : 0;
      final right = i < b.length ? b[i] : 0;
      if (left != right) return left > right;
    }
    return false;
  }

  static List<int> _parts(String version) {
    return version
        .split('+')
        .first
        .split('.')
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }
}

class AppUpdateDialog extends StatelessWidget {
  const AppUpdateDialog({
    required this.appName,
    required this.packageName,
    required this.playStoreUrl,
    super.key,
  });

  final String appName;
  final String packageName;
  final String playStoreUrl;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Update Required'),
        content: Text(
          'A newer $appName build is available.\n\n'
          'Please update now from the Play Store to keep using the app.',
          textAlign: TextAlign.center,
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          FilledButton.icon(
            onPressed: () => AppUpdateDialog.launchPlayStore(
              packageName,
              playStoreUrl,
            ),
            icon: const Icon(Icons.open_in_new_rounded),
            label: Text(Platform.isAndroid ? 'Open Play Store' : 'Update'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> launchPlayStore(String appId, String playStoreUrl) async {
    final market = Uri.parse('market://details?id=$appId');
    final web = Uri.parse(
      playStoreUrl.isNotEmpty
          ? playStoreUrl
          : 'https://play.google.com/store/apps/details?id=$appId&hl=en',
    );

    try {
      if (await canLaunchUrl(market)) {
        await launchUrl(market, mode: LaunchMode.externalApplication);
        return;
      }
    } catch (_) {}

    await launchUrl(web, mode: LaunchMode.externalApplication);
  }
}
