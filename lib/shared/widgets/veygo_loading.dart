import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

class VeygoLoading extends StatelessWidget {
  final String message;

  const VeygoLoading({super.key, this.message = 'Please wait...'});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(color: AppTheme.green),
          const SizedBox(height: 14),
          Text(message, style: const TextStyle(color: AppTheme.secondaryText)),
        ],
      ),
    );
  }
}
