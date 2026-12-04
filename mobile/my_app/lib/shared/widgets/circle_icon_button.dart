import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Outlined round button used in the Settings and Verification app bars.
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        icon: Icon(icon, size: 20),
        style: IconButton.styleFrom(
          backgroundColor: dark ? const Color(0xFF2C2C2C) : Colors.white,
          foregroundColor: dark ? const Color(0xFFF3F3F3) : AppTheme.ink,
          side: BorderSide(
            color: dark ? const Color(0xFF494949) : AppTheme.line,
          ),
          shape: const CircleBorder(),
          fixedSize: const Size.square(40),
        ),
      ),
    );
  }
}
