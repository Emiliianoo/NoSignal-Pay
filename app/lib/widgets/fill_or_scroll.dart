import 'package:material_ui/material_ui.dart';

/// Fills the screen when the content fits (so Spacer works) and scrolls when
/// it does not.
class FillOrScroll extends StatelessWidget {
  const FillOrScroll({super.key, required this.top, required this.child});

  final double top;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, top, 24, 32),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: constraints.maxHeight - top - 32,
          ),
          child: IntrinsicHeight(child: child),
        ),
      ),
    );
  }
}
