import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import 'widgets/auth_widgets.dart';

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.formMaxWidth,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const AuthHeader(
                title: 'How will you ride?',
                subtitle: 'Choose how you want to use the campus ride service.',
              ),
              const SizedBox(height: 38),
              _RoleCard(
                title: 'Passenger',
                description:
                    'Book a bike, auto or car ride around GNDU campus.',
                icon: Icons.person_pin_circle_outlined,
                onTap: () => context.go('/passenger-login'),
              ),
              const SizedBox(height: 18),
              _RoleCard(
                title: 'Driver',
                description:
                    'Accept ride requests and manage your campus rides.',
                icon: Icons.drive_eta_outlined,
                onTap: () => context.go('/driver-login'),
              ),
              const SizedBox(height: 32),
              const Center(
                child: Text(
                  'Exclusive campus mobility for GNDU',
                  style: TextStyle(color: AppTheme.secondaryText, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  final String title;
  final String description;
  final IconData icon;
  final VoidCallback onTap;

  const _RoleCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: title == 'Passenger' ? const Color(0xFFF2FAF5) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: title == 'Passenger' ? AppTheme.greenDark : AppTheme.border,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              Container(
                height: 58,
                width: 58,
                decoration: BoxDecoration(
                  color: AppTheme.green.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppTheme.greenDark, size: 30),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.heading,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      description,
                      style: const TextStyle(
                        color: AppTheme.secondaryText,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.arrow_forward_ios,
                size: 17,
                color: AppTheme.greenDark,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
