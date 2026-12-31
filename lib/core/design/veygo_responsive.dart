import 'package:flutter/material.dart';

/// Shared responsive layout values for VEYGO.
abstract final class VeygoResponsive {
  static const double compactBreakpoint = 360;
  static const double tabletBreakpoint = 600;
  static const double expandedBreakpoint = 1024;

  static const double minTouchTarget = 48;
  static const double buttonHeight = 54;
  static const double formMaxWidth = 560;
  static const double contentMaxWidth = 760;
  static const double dashboardMaxWidth = 1200;

  static double width(BuildContext context) => MediaQuery.sizeOf(context).width;

  static bool isCompact(BuildContext context) =>
      width(context) < compactBreakpoint;

  static bool isTablet(BuildContext context) =>
      width(context) >= tabletBreakpoint;

  static bool isExpanded(BuildContext context) =>
      width(context) >= expandedBreakpoint;

  static bool hasLargeText(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(16) > 20.8;

  static bool keyboardVisible(BuildContext context) =>
      MediaQuery.viewInsetsOf(context).bottom > 0;

  static bool reduceMotion(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);

  static double horizontalPadding(double width) {
    if (width < compactBreakpoint) return 12;
    if (width < tabletBreakpoint) return 16;
    if (width < expandedBreakpoint) return 24;
    return 32;
  }

  static double sectionSpacing(double width) {
    if (width < compactBreakpoint) return 16;
    if (width < tabletBreakpoint) return 20;
    return 24;
  }

  static Duration animationDuration(BuildContext context, Duration duration) {
    return reduceMotion(context) ? Duration.zero : duration;
  }
}

/// Centers content on larger displays without limiting text scaling.
class VeygoResponsiveContent extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool padded;

  const VeygoResponsiveContent({
    super.key,
    required this.child,
    this.maxWidth = VeygoResponsive.contentMaxWidth,
    this.padded = true,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : VeygoResponsive.width(context);

        final horizontal = padded
            ? VeygoResponsive.horizontalPadding(width)
            : 0.0;

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: SizedBox(
              width: double.infinity,
              height: constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : null,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Scrollable content for forms and smaller displays.
class VeygoResponsiveForm extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  final bool avoidKeyboard;

  const VeygoResponsiveForm({
    super.key,
    required this.child,
    this.maxWidth = VeygoResponsive.formMaxWidth,
    this.avoidKeyboard = false,
  });

  @override
  Widget build(BuildContext context) {
    final keyboardInset = avoidKeyboard
        ? MediaQuery.viewInsetsOf(context).bottom
        : 0.0;

    return SafeArea(
      child: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(top: 16, bottom: 24 + keyboardInset),
        child: VeygoResponsiveContent(
          maxWidth: maxWidth,
          child: FocusTraversalGroup(child: child),
        ),
      ),
    );
  }
}

/// Displays actions horizontally when space permits and vertically
/// when the available width or accessibility text size requires it.
class VeygoAdaptiveActions extends StatelessWidget {
  final List<Widget> children;
  final double spacing;
  final double minimumActionWidth;

  const VeygoAdaptiveActions({
    super.key,
    required this.children,
    this.spacing = 12,
    this.minimumActionWidth = 140,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : VeygoResponsive.width(context);

        final requiredWidth =
            children.length * minimumActionWidth +
            (children.length - 1) * spacing;

        final stacked =
            width < requiredWidth || VeygoResponsive.hasLargeText(context);

        if (stacked) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: spacing),
                children[i],
              ],
            ],
          );
        }

        return SizedBox(
          width: width,
          child: Row(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(width: spacing),
                Expanded(child: children[i]),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// Responsive section heading with optional trailing action.
class VeygoAdaptiveHeading extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;

  const VeygoAdaptiveHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(subtitle!, style: theme.textTheme.bodyMedium),
        ],
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : VeygoResponsive.width(context);

        if (action == null) return heading;

        if (width < 380 || VeygoResponsive.hasLargeText(context)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [heading, const SizedBox(height: 12), action!],
          );
        }

        return SizedBox(
          width: width,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: heading),
              const SizedBox(width: 12),
              action!,
            ],
          ),
        );
      },
    );
  }
}

/// Consistent accessible icon action.
class VeygoAccessibleIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  const VeygoAccessibleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      color: color,
      constraints: const BoxConstraints(
        minWidth: VeygoResponsive.minTouchTarget,
        minHeight: VeygoResponsive.minTouchTarget,
      ),
      visualDensity: VisualDensity.standard,
      icon: Icon(icon),
    );
  }
}

/// Responsive replacement for a screen-body SafeArea.
///
/// Preserves SafeArea arguments and existing child layout.
class VeygoResponsiveSafeArea extends StatelessWidget {
  final Widget child;
  final bool left;
  final bool top;
  final bool right;
  final bool bottom;
  final EdgeInsets minimum;
  final bool maintainBottomViewPadding;
  final double maxWidth;

  const VeygoResponsiveSafeArea({
    super.key,
    required this.child,
    this.left = true,
    this.top = true,
    this.right = true,
    this.bottom = true,
    this.minimum = EdgeInsets.zero,
    this.maintainBottomViewPadding = false,
    this.maxWidth = VeygoResponsive.contentMaxWidth,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      minimum: minimum,
      maintainBottomViewPadding: maintainBottomViewPadding,
      child: VeygoResponsiveContent(
        maxWidth: maxWidth,
        padded: false,
        child: child,
      ),
    );
  }
}

/// Centers controls on wide screens while preserving
/// their natural height and existing child layout.
class VeygoResponsiveControls extends StatelessWidget {
  final Widget child;
  final double maxWidth;

  const VeygoResponsiveControls({
    super.key,
    required this.child,
    this.maxWidth = VeygoResponsive.contentMaxWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }
}
