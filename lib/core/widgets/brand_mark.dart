import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme/app_colors.dart';

/// The MediaPro symbol: a rounded play-triangle ring around a solid play
/// glyph. Drawn as vector paths so it is crisp at any size and adds no image
/// bytes to the APK. Readable down to 24 dp (no thin strokes, no glow).
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 32, this.monochrome});

  final double size;

  /// When set, the mark is drawn in this single colour (for monochrome use).
  final Color? monochrome;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'MediaPro logo',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _BrandMarkPainter(monochrome)),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  _BrandMarkPainter(this.monochrome);

  final Color? monochrome;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    Offset p(double x, double y) => Offset(x * s, y * s);

    final outer = roundedTriangle([
      p(0.14, 0.08),
      p(0.14, 0.92),
      p(0.94, 0.50),
    ], 0.13 * s);
    final inner = roundedTriangle([
      p(0.32, 0.33),
      p(0.32, 0.67),
      p(0.64, 0.50),
    ], 0.045 * s);
    final ring = Path.combine(PathOperation.difference, outer, inner);

    final ringPaint = Paint()..isAntiAlias = true;
    if (monochrome != null) {
      ringPaint.color = monochrome!;
    } else {
      ringPaint.shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.primaryBright, AppColors.primary, Color(0xFF1A4FD8)],
      ).createShader(Offset.zero & size);
    }
    canvas.drawPath(ring, ringPaint);

    final glyph = roundedTriangle([
      p(0.39, 0.415),
      p(0.39, 0.585),
      p(0.55, 0.50),
    ], 0.02 * s);
    canvas.drawPath(
      glyph,
      Paint()
        ..isAntiAlias = true
        ..color = monochrome ?? Colors.white,
    );
  }

  @override
  bool shouldRepaint(_BrandMarkPainter oldDelegate) =>
      oldDelegate.monochrome != monochrome;
}

/// Builds a closed polygon path whose corners are rounded with [radius].
Path roundedTriangle(List<Offset> points, double radius) {
  final path = Path();
  final n = points.length;
  for (var i = 0; i < n; i++) {
    final prev = points[(i - 1 + n) % n];
    final curr = points[i];
    final next = points[(i + 1) % n];
    final toPrev = prev - curr;
    final toNext = next - curr;
    final r = math.min(radius, math.min(toPrev.distance, toNext.distance) / 2);
    final start = curr + toPrev / toPrev.distance * r;
    final end = curr + toNext / toNext.distance * r;
    if (i == 0) {
      path.moveTo(start.dx, start.dy);
    } else {
      path.lineTo(start.dx, start.dy);
    }
    path.quadraticBezierTo(curr.dx, curr.dy, end.dx, end.dy);
  }
  return path..close();
}

/// Horizontal lockup: mark + "Media" (text colour) + "Pro" (primary blue).
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key, this.markSize = 30, this.fontSize = 22});

  final double markSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: theme.colorScheme.onSurface,
    );
    return Semantics(
      label: 'MediaPro',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          BrandMark(size: markSize),
          SizedBox(width: markSize * 0.3),
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Media'),
                TextSpan(
                  text: 'Pro',
                  style: TextStyle(color: theme.colorScheme.primary),
                ),
              ],
            ),
            style: style,
          ),
        ],
      ),
    );
  }
}
