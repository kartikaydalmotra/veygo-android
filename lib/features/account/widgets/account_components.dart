import 'package:flutter/material.dart';

class AccountColors {
  static const green = Color(0xFF02CA51);
  static const greenDark = Color(0xFF00A943);
  static const background = Color(0xFFF2FAF5);
  static const dark = Color(0xFF111820);
  static const secondary = Color(0xFF64748B);
  static const border = Color(0xFFE5EEE8);
  static const iconBackground = Color(0xFFEAF8EF);
}

class AccountBrand extends StatelessWidget {
  const AccountBrand({super.key});

  @override
  Widget build(BuildContext context) {
    return const Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w900,
          color: AccountColors.dark,
          letterSpacing: -0.8,
        ),
        children: [
          TextSpan(text: 'VEY'),
          TextSpan(
            text: 'GO',
            style: TextStyle(color: AccountColors.green),
          ),
        ],
      ),
    );
  }
}

class AccountPanel extends StatelessWidget {
  final Widget child;
  final bool dark;
  final EdgeInsetsGeometry padding;

  const AccountPanel({
    super.key,
    required this.child,
    this.dark = false,
    this.padding = const EdgeInsets.all(16),
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, value, animatedChild) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 8 * (1 - value)),
            child: animatedChild,
          ),
        );
      },
      child: Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: dark ? AccountColors.dark : Colors.white,
          borderRadius: BorderRadius.circular(22),
          border: dark ? null : Border.all(color: AccountColors.border),
        ),
        child: child,
      ),
    );
  }
}

class AccountAction extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const AccountAction({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      enabled: onTap != null,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AccountColors.iconBackground,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, color: AccountColors.greenDark),
      ),
      title: Text(
        title,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: AccountColors.secondary, fontSize: 12),
      ),
      trailing: onTap == null
          ? const Icon(Icons.lock_outline, size: 17)
          : const Icon(Icons.chevron_right, color: AccountColors.secondary),
      onTap: onTap,
    );
  }
}

class AccountSection extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const AccountSection({
    super.key,
    required this.title,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Text(
              title.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                letterSpacing: 1.1,
                fontWeight: FontWeight.w800,
                color: AccountColors.secondary,
              ),
            ),
          ),
          AccountPanel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    const Divider(
                      height: 1,
                      indent: 68,
                      endIndent: 12,
                      color: AccountColors.border,
                    ),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AccountMetric extends StatelessWidget {
  final String label;
  final String value;
  final bool dark;

  const AccountMetric({
    super.key,
    required this.label,
    required this.value,
    this.dark = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          value,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: dark ? Colors.white : AccountColors.dark,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            color: dark ? const Color(0xFFCBD5E1) : AccountColors.secondary,
          ),
        ),
      ],
    );
  }
}

class AccountQuickAction extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback? onTap;

  const AccountQuickAction({
    super.key,
    required this.icon,
    required this.title,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 18),
          child: Column(
            children: [
              Icon(icon, color: AccountColors.greenDark, size: 27),
              const SizedBox(height: 9),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AccountProfileCard extends StatelessWidget {
  final String name;
  final String subtitle;
  final bool driver;
  final VoidCallback? onManage;
  final List<AccountMetric> metrics;

  const AccountProfileCard({
    super.key,
    required this.name,
    required this.subtitle,
    required this.metrics,
    required this.onManage,
    this.driver = false,
  });

  @override
  Widget build(BuildContext context) {
    final foreground = driver ? Colors.white : AccountColors.dark;

    return AccountPanel(
      dark: driver,
      child: Column(
        children: [
          InkWell(
            onTap: onManage,
            borderRadius: BorderRadius.circular(16),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 31,
                  backgroundColor: driver
                      ? const Color(0xFF263D31)
                      : AccountColors.iconBackground,
                  child: const Icon(
                    Icons.person_outline,
                    color: AccountColors.greenDark,
                    size: 34,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: driver
                              ? const Color(0xFFCBD5E1)
                              : AccountColors.secondary,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        driver ? 'Manage driver profile' : 'Manage profile',
                        style: const TextStyle(
                          color: AccountColors.greenDark,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: foreground),
              ],
            ),
          ),
          if (metrics.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(color: driver ? Colors.white24 : AccountColors.border),
            const SizedBox(height: 12),
            Row(
              children: [for (final metric in metrics) Expanded(child: metric)],
            ),
          ],
        ],
      ),
    );
  }
}

class AccountPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;

  const AccountPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: AccountColors.green,
          foregroundColor: AccountColors.dark,
          minimumSize: const Size(0, 48),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
        ),
        onPressed: onPressed,
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
  }
}

class AccountLogoutButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const AccountLogoutButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: SizedBox(
        width: double.infinity,
        child: TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: const Color(0xFFDC2626),
            backgroundColor: Colors.white,
            minimumSize: const Size(0, 54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.logout),
          label: const Text(
            'Log out',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

class AccountFooter extends StatelessWidget {
  final bool driver;

  const AccountFooter({super.key, this.driver = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Column(
        children: [
          const AccountBrand(),
          const SizedBox(height: 6),
          Text(
            driver ? 'Driver Partner' : 'Your everyday ride partner',
            style: const TextStyle(
              color: AccountColors.secondary,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
