import 'package:flutter/material.dart';

/// Keeps the page boundary visible inside the safe area, including on tablets.
class PlanitPageFrame extends StatelessWidget {
  const PlanitPageFrame({super.key, required this.child, this.gradient});

  final Widget child;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final tablet = MediaQuery.sizeOf(context).shortestSide >= 600;
    final radius = BorderRadius.circular(40);
    return Padding(
      padding: tablet
          ? const EdgeInsets.all(24)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: tablet ? 600 : 440,
          maxHeight: tablet ? 960 : double.infinity,
        ),
        child: Container(
          key: const ValueKey('planit-frame-surface'),
          width: double.infinity,
          height: double.infinity,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FBFD),
            gradient: gradient,
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x1829ACF0),
                blurRadius: 24,
                offset: Offset(0, 5),
              ),
            ],
          ),
          // Paint above scrolling content so it cannot cover the boundary.
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: const Color(0xFF72BCE6), width: 2),
          ),
          clipBehavior: Clip.antiAlias,
          child: child,
        ),
      ),
    );
  }
}
