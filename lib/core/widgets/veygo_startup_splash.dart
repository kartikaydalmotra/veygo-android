import 'package:flutter/material.dart';

/// A one-time decorative startup overlay.
///
/// The existing application remains mounted underneath.
/// This widget does not own authentication, routing,
/// permissions or application initialization.
class VeygoStartupSplash extends StatefulWidget {
  final Widget child;

  const VeygoStartupSplash({super.key, required this.child});

  @override
  State<VeygoStartupSplash> createState() => _VeygoStartupSplashState();
}

class _VeygoStartupSplashState extends State<VeygoStartupSplash>
    with SingleTickerProviderStateMixin {
  static const Color _green = Color(0xFF02CA51);
  static const Color _heading = Color(0xFF111820);
  static const Color _secondary = Color(0xFF64748B);

  late final AnimationController _controller;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _logoScale;
  late final Animation<double> _taglineOpacity;
  late final Animation<double> _progress;
  late final Animation<double> _exitOpacity;

  bool _started = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    _logoOpacity = Tween<double>(begin: 1, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0, 0.30, curve: Curves.easeOut),
      ),
    );

    _logoScale = Tween<double>(begin: 0.96, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0, 0.40, curve: Curves.easeOutCubic),
      ),
    );

    _taglineOpacity = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.20, 0.48, curve: Curves.easeOut),
      ),
    );

    _progress = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.10, 0.78, curve: Curves.easeInOutCubic),
    );

    _exitOpacity = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.80, 1, curve: Curves.easeInOut),
      ),
    );

    _controller.addStatusListener(_onAnimationStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();

    if (MediaQuery.disableAnimationsOf(context)) {
      _started = true;
      _visible = false;
      _controller.stop();
      return;
    }

    if (_started) return;

    _started = true;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_visible) return;
      _controller.forward();
    });
  }

  void _onAnimationStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted || !_visible) {
      return;
    }

    setState(() {
      _visible = false;
    });
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onAnimationStatus);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildLogo(double width) {
    return Image.asset(
      'assets/images/veygo_wordmark.png',
      width: width,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stackTrace) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            const TextSpan(
              children: [
                TextSpan(
                  text: 'VEY',
                  style: TextStyle(color: Color(0xFF040403)),
                ),
                TextSpan(
                  text: 'GO',
                  style: TextStyle(color: _green),
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: 54,
              fontWeight: FontWeight.w900,
              letterSpacing: -3,
            ),
          ),
        );
      },
    );
  }

  Widget _buildSplash(BuildContext context) {
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final logoWidth = (constraints.maxWidth * 0.65)
                .clamp(120.0, 300.0)
                .toDouble();

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FadeTransition(
                        opacity: _logoOpacity,
                        child: ScaleTransition(
                          scale: _logoScale,
                          child: _buildLogo(logoWidth),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FadeTransition(
                        opacity: _taglineOpacity,
                        child: const Text(
                          'YOUR CAMPUS. YOUR RIDE.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: _secondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: 112,
                        child: AnimatedBuilder(
                          animation: _progress,
                          builder: (context, child) {
                            return ClipRRect(
                              borderRadius: BorderRadius.circular(20),
                              child: LinearProgressIndicator(
                                value: _progress.value,
                                minHeight: 3,
                                color: _green,
                                backgroundColor: const Color(0xFFE5EEE8),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'VEYGO',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _heading,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 3,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // Keep the original application mounted
        // throughout the decorative animation.
        ExcludeSemantics(
          excluding: _visible,
          child: IgnorePointer(ignoring: _visible, child: widget.child),
        ),
        if (_visible)
          Positioned.fill(
            child: AbsorbPointer(
              child: Semantics(
                container: true,
                label: 'Welcome to Veygo',
                child: ExcludeSemantics(
                  child: FadeTransition(
                    opacity: _exitOpacity,
                    child: _buildSplash(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
