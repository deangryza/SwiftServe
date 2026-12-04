import 'package:flutter/material.dart';
import '../models/verification_evidence.dart';
import '../theme/app_theme.dart';

class VerificationEvidencePanel extends StatelessWidget {
  const VerificationEvidencePanel({
    super.key,
    required this.evidence,
    this.qr = 'DEMO NOT SCANNED',
  });
  final VerificationEvidence evidence;
  final String qr;
  /// Chip colour for a status label: red, grey, amber or green.
  static Color _tone(String status) {
    bool has(List<String> words) => words.any(status.contains);
    if (has(const [
      'FAILED',
      'DID NOT MATCH',
      'REJECTED',
      'INVALID',
      'EXPIRED',
      'ERROR',
      'NOT INTEGRATED',
      'NOT DETECTED',
    ])) {
      return const Color(0xFFD64545);
    }
    if (has(const [
      'MOCK',
      'DEMO',
      'NOT STARTED',
      'NOT AVAILABLE',
      'UNAVAILABLE',
      'NOT SUBMITTED',
      'LEGACY',
    ])) {
      return const Color(0xFF8A8A8A);
    }
    if (has(const ['BORDERLINE', 'PENDING'])) return const Color(0xFFE0A800);
    if (has(const ['RECORDED', 'MATCHED', 'VALID', 'APPROVED'])) {
      return const Color(0xFF2E9E4F);
    }
    return const Color(0xFF8A8A8A);
  }

  /// "PSA NOT INTEGRATED" -> "PSA not integrated".
  static String _sentence(String status) {
    if (status.isEmpty) return status;
    final lower = status.toLowerCase().replaceAllMapped(
      RegExp(r'\b(psa|qr)\b'),
      (match) => match[0]!.toUpperCase(),
    );
    return lower[0].toUpperCase() + lower.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = dark ? const Color(0xFFF3F3F3) : AppTheme.ink;
    final muted = dark ? const Color(0xFFB8B8B8) : AppTheme.muted;
    final border = dark ? const Color(0xFF494949) : AppTheme.line;
    return Material(
      color: dark ? const Color(0xFF2C2C2C) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Verification checks',
              style: TextStyle(
                color: text,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (evidence.mock)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'MOCK / NOT OFFICIALLY VERIFIED',
                  style: TextStyle(color: text, fontWeight: FontWeight.bold),
                ),
              ),
            const SizedBox(height: 12),
            Divider(height: 1, color: border),
            for (final row in <(String, String)>[
              ('Face matching', evidence.face),
              ('QR scan / format', qr),
              ('Government authentication', evidence.government),
              ('Server-side liveness', evidence.liveness),
              ('Administrative review', evidence.review),
              (
                evidence.requester ? 'Account approval' : 'Worker eligibility',
                evidence.eligibility,
              ),
            ]) ...[
              const SizedBox(height: 14),
              Text(
                row.$1.toUpperCase(),
                style: TextStyle(
                  color: muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                ),
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _tone(row.$2).withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _tone(row.$2),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        _sentence(row.$2),
                        style: TextStyle(
                          color: text,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class DemoQrCheck extends StatefulWidget {
  const DemoQrCheck({super.key, required this.onResult});
  final ValueChanged<String> onResult;
  @override
  State<DemoQrCheck> createState() => _DemoQrCheckState();
}

class _DemoQrCheckState extends State<DemoQrCheck> {
  String _status = 'DEMO NOT SCANNED';
  bool _busy = false;
  Future<void> _scan(String payload) async {
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    final status = DemoIdentityQr.valid(payload)
        ? 'DEMO QR FORMAT VALID'
        : 'DEMO QR FORMAT INVALID';
    setState(() {
      _status = status;
      _busy = false;
    });
    widget.onResult(status);
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'QR scanning — DEMO',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const Text(
            'Simulated scan of synthetic sample data. No camera decoding, real ID, PSA format or authenticity check. This result is not sent as verification evidence.',
          ),
          if (_busy) const LinearProgressIndicator(),
          Semantics(liveRegion: true, child: Text(_status)),
          OutlinedButton.icon(
            key: const ValueKey('demo-qr-valid'),
            onPressed: _busy ? null : () => _scan(DemoIdentityQr.sample),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Simulate sample scan — DEMO'),
          ),
          TextButton(
            key: const ValueKey('demo-qr-invalid'),
            onPressed: _busy ? null : () => _scan('INVALID-SYNTHETIC'),
            child: const Text('Try invalid sample — DEMO'),
          ),
        ],
      ),
    ),
  );
}
