import 'package:flutter/material.dart';
import '../services/expiry_push_service.dart';
import '../theme/app_theme.dart';

class PushNotificationPreferences extends StatefulWidget {
  const PushNotificationPreferences({super.key});
  @override
  State<PushNotificationPreferences> createState() =>
      _PushNotificationPreferencesState();
}

class _PushNotificationPreferencesState
    extends State<PushNotificationPreferences> {
  Map<String, bool>? _values;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final values = await ExpiryPushService.instance.preferences();
    if (mounted) setState(() => _values = values);
  }

  Future<void> _change(String key, bool value) async {
    setState(() => _busy = true);
    try {
      await ExpiryPushService.instance.updatePreferences(context, {
        ..._values!,
        key: value,
      });
      await _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text(
              'Could not update device notifications. Try again when connected.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF2C2C2C) : Colors.white;
    final text = dark ? const Color(0xFFF3F3F3) : AppTheme.ink;
    final muted = dark ? const Color(0xFFB8B8B8) : AppTheme.muted;
    final border = dark ? const Color(0xFF494949) : AppTheme.line;
    final iconBackground = dark ? const Color(0xFF383838) : AppTheme.softYellow;

    Widget icon(IconData value) => Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: iconBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Icon(
        value,
        color: dark ? AppTheme.yellow : AppTheme.ink,
        size: 21,
      ),
    );

    Widget toggle(String key, String title, String subtitle, IconData glyph) =>
        SwitchListTile(
          contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
          secondary: icon(glyph),
          title: Text(
            title,
            style: TextStyle(color: text, fontWeight: FontWeight.w700),
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              subtitle,
              style: TextStyle(color: muted, height: 1.25),
            ),
          ),
          value: _values?[key] ?? false,
          activeThumbColor: AppTheme.ink,
          activeTrackColor: AppTheme.yellow,
          inactiveThumbColor: muted,
          inactiveTrackColor: border,
          onChanged: _busy || _values == null || !ExpiryPushService.enabled
              ? null
              : (value) => _change(key, value),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          key: const ValueKey('notification-card'),
          color: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              toggle(
                'enabled',
                'Push notifications',
                'This device only. In-app alerts always stay on.',
                Icons.notifications_outlined,
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                decoration: BoxDecoration(
                  color: dark
                      ? const Color(0xFF242424)
                      : const Color(0xFFF7F7F7),
                  border: Border.symmetric(
                    horizontal: BorderSide(color: border),
                  ),
                ),
                child: Text(
                  'ALERT ME ABOUT',
                  style: TextStyle(
                    color: muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              toggle(
                'chats',
                'Messages',
                'New chat messages',
                Icons.chat_bubble_outline_rounded,
              ),
              Divider(height: 1, color: border),
              toggle(
                'activities',
                'Jobs and account updates',
                'Bookings, approvals and status',
                Icons.work_outline_rounded,
              ),
              Divider(height: 1, color: border),
              ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                leading: icon(Icons.settings_outlined),
                title: Text(
                  'Phone notification settings',
                  style: TextStyle(color: text, fontWeight: FontWeight.w700),
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    'Open if permission was denied',
                    style: TextStyle(color: muted, height: 1.25),
                  ),
                ),
                trailing: Icon(Icons.chevron_right_rounded, color: muted),
                onTap: ExpiryPushService.instance.openSystemSettings,
              ),
            ],
          ),
        ),
        if (!ExpiryPushService.enabled)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              'Device push notifications are unavailable in this version. You can still view updates in Notifications.',
              style: TextStyle(color: muted, height: 1.4),
            ),
          ),
      ],
    );
  }
}
