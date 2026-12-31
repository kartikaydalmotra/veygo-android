import 'package:flutter/material.dart';

import '../veygo_design.dart';

enum VeygoButtonVariant { primary, secondary, danger }

// ==========================================
// BUTTON
// ==========================================

class VeygoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;
  final bool fullWidth;
  final VeygoButtonVariant variant;

  const VeygoButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.fullWidth = true,
    this.variant = VeygoButtonVariant.primary,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = loading ? null : onPressed;

    final foreground = variant == VeygoButtonVariant.danger
        ? Colors.white
        : VeygoColors.black;

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (loading)
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else if (icon != null)
          Icon(icon, size: 20),

        if (loading || icon != null) const SizedBox(width: 10),

        Flexible(
          child: Text(
            loading ? 'Please wait...' : label,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );

    final Widget button;

    if (variant == VeygoButtonVariant.secondary) {
      button = OutlinedButton(onPressed: enabled, child: child);
    } else {
      button = FilledButton(
        onPressed: enabled,
        style: FilledButton.styleFrom(
          backgroundColor: variant == VeygoButtonVariant.danger
              ? VeygoColors.error
              : VeygoColors.primary,
          foregroundColor: foreground,
        ),
        child: child,
      );
    }

    return SizedBox(width: fullWidth ? double.infinity : null, child: button);
  }
}

// ==========================================
// CARD
// ==========================================

class VeygoCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? backgroundColor;

  const VeygoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.backgroundColor,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: backgroundColor ?? VeygoColors.surface,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

// ==========================================
// SECTION HEADER
// ==========================================

class VeygoSectionHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  const VeygoSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: VeygoColors.heading,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    fontSize: 13,
                    color: VeygoColors.secondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

// ==========================================
// STATUS BADGE
// ==========================================

enum VeygoStatusTone { neutral, success, warning, error, info }

class VeygoStatusBadge extends StatelessWidget {
  final String label;
  final VeygoStatusTone tone;

  const VeygoStatusBadge({
    super.key,
    required this.label,
    this.tone = VeygoStatusTone.neutral,
  });

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = switch (tone) {
      VeygoStatusTone.success => (VeygoColors.success, VeygoColors.primarySoft),

      VeygoStatusTone.warning => (VeygoColors.warning, VeygoColors.warningSoft),

      VeygoStatusTone.error => (VeygoColors.error, VeygoColors.errorSoft),

      VeygoStatusTone.info => (VeygoColors.info, const Color(0xFFEFF6FF)),

      VeygoStatusTone.neutral => (
        VeygoColors.secondary,
        const Color(0xFFF1F5F9),
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

// ==========================================
// ICON CONTAINER
// ==========================================

class VeygoIconBox extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color backgroundColor;
  final double size;

  const VeygoIconBox({
    super.key,
    required this.icon,
    this.color = VeygoColors.success,
    this.backgroundColor = VeygoColors.primarySoft,
    this.size = 44,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

// ==========================================
// EMPTY AND ERROR STATE
// ==========================================

class VeygoEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const VeygoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          VeygoIconBox(icon: icon, size: 72),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: VeygoColors.heading,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 14,
              height: 1.5,
              color: VeygoColors.secondary,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 20),
            VeygoButton(
              label: actionLabel!,
              onPressed: onAction,
              fullWidth: false,
            ),
          ],
        ],
      ),
    );
  }
}

class VeygoErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;

  const VeygoErrorState({super.key, required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return VeygoEmptyState(
      icon: Icons.error_outline_rounded,
      title: 'Something went wrong',
      message: message,
      actionLabel: onRetry == null ? null : 'Try again',
      onAction: onRetry,
    );
  }
}

// ==========================================
// LOADING STATE
// ==========================================

class VeygoLoadingState extends StatelessWidget {
  final String message;

  const VeygoLoadingState({super.key, this.message = 'Loading...'});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: VeygoColors.secondary,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// INFORMATION TILE
// ==========================================

class VeygoInfoTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const VeygoInfoTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: VeygoIconBox(icon: icon),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: VeygoColors.heading,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: const TextStyle(
                color: VeygoColors.secondary,
                fontSize: 13,
              ),
            ),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : const Icon(
                  Icons.chevron_right_rounded,
                  color: VeygoColors.secondary,
                )),
      onTap: onTap,
    );
  }
}

// ==========================================
// METRIC CARD
// ==========================================

class VeygoMetricCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final String? description;

  const VeygoMetricCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.description,
  });

  @override
  Widget build(BuildContext context) {
    return VeygoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          VeygoIconBox(icon: icon),
          const SizedBox(height: 14),
          Text(
            label,
            style: const TextStyle(color: VeygoColors.secondary, fontSize: 13),
          ),
          const SizedBox(height: 5),
          Text(
            value,
            style: const TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              color: VeygoColors.heading,
            ),
          ),
          if (description != null) ...[
            const SizedBox(height: 6),
            Text(
              description!,
              style: const TextStyle(
                fontSize: 12,
                color: VeygoColors.secondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
