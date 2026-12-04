import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../../shared/models/app_user.dart';

class AccountSuspendedScreen extends StatefulWidget {
  const AccountSuspendedScreen({super.key, required this.profile});
  final AppUser profile;

  @override
  State<AccountSuspendedScreen> createState() => _AccountSuspendedScreenState();
}

class _AccountSuspendedScreenState extends State<AccountSuspendedScreen>
    with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  String _date(DateTime? value) => value == null
      ? 'Not available'
      : '${MaterialLocalizations.of(context).formatFullDate(value.toLocal())} at ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(value.toLocal()))}';

  String _remaining(DateTime end) {
    final duration = end.difference(DateTime.now());
    if (duration.isNegative) return 'Restoring access…';
    final days = duration.inDays;
    final hours = duration.inHours.remainder(24);
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);
    return '${days}d ${hours}h ${minutes}m ${seconds}s remaining';
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final permanent = profile.suspensionPermanent || profile.suspensionRecoveryAt == null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.block_rounded, size: 56, color: Colors.redAccent),
                      const SizedBox(height: 20),
                      Text('Your Account Has Been Suspended',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 14),
                      const Text('Your access to SwiftServe has been temporarily restricted due to a violation of our platform guidelines.', textAlign: TextAlign.center),
                      const SizedBox(height: 24),
                      _Detail(label: 'Suspension Reason', value: profile.suspensionReason.isEmpty ? 'Account restriction' : profile.suspensionReason),
                      if (profile.suspensionNote.isNotEmpty)
                        _Detail(label: 'Additional Information', value: profile.suspensionNote),
                      _Detail(label: 'Suspension Date', value: _date(profile.suspensionStartedAt)),
                      if (permanent)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: Text('Your account has been permanently suspended. Please contact our support team if you believe this decision was made in error.'),
                        )
                      else ...[
                        _Detail(label: 'Account Recovery', value: _date(profile.suspensionRecoveryAt)),
                        Text(_remaining(profile.suspensionRecoveryAt!), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
                      ],
                      const SizedBox(height: 24),
                      OutlinedButton.icon(
                        onPressed: () => FirebaseAuth.instance.signOut(),
                        icon: const Icon(Icons.logout),
                        label: const Text('Log out'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4), Text(value),
    ]),
  );
}
