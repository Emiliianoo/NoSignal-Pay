import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'app_icon.dart';

/// 88 circle at the top of a result: accent with a check when it went well, or
/// ink with another icon when it did not.
class ResultCircle extends StatelessWidget {
  const ResultCircle.success({super.key})
    : color = AppColors.accent,
      icon = AppIcons.done,
      strokeWidth = 2.25;

  const ResultCircle.problem(this.icon, {super.key})
    : color = AppColors.ink,
      strokeWidth = 1.75;

  final Color color;
  final AppIcons icon;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      alignment: Alignment.center,
      child: AppIcon(
        icon,
        size: 44,
        color: Colors.white,
        strokeWidth: strokeWidth,
      ),
    );
  }
}

/// Scales in from 0.5 with a slight bounce (0.4 s). Off with reduced motion.
class PopIn extends StatelessWidget {
  const PopIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.5, end: 1),
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutBack,
      builder: (context, scale, child) => Opacity(
        opacity: ((scale - 0.5) * 2).clamp(0.0, 1.0),
        child: Transform.scale(scale: scale, child: child),
      ),
      child: child,
    );
  }
}

/// Fades in while rising 12 px (0.35 s, after [delay]). Off with reduced motion.
class RiseIn extends StatefulWidget {
  const RiseIn({super.key, required this.child, required this.delay});

  final Widget child;
  final Duration delay;

  @override
  State<RiseIn> createState() => _RiseInState();
}

class _RiseInState extends State<RiseIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 350),
  );

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = Curves.easeOut.transform(_controller.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}
