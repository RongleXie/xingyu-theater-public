import 'dart:math';

import 'package:material_ui/material_ui.dart';

/// Landscape print drawn at the actual tile resolution, without network art.
class Cover extends CustomPainter {
  final int index;
  const Cover(this.index);
  static const palettes = [
    [0xff082748, 0xff399ba6, 0xffffc397],
    [0xff52446d, 0xffd6797f, 0xffffd999],
    [0xff2b2565, 0xff8261b0, 0xffffae83],
    [0xff401937, 0xffac3d48, 0xffffb658],
    [0xff0a1138, 0xff274777, 0xff5cf5e5],
    [0xff732f26, 0xffca7863, 0xfffee19f],
    [0xff154954, 0xff489d91, 0xfff9e9bb],
    [0xff321e49, 0xff984d7a, 0xffffb8ae],
  ];
  @override
  void paint(Canvas c, Size size) {
    final colors = palettes[index % 8].map(Color.new).toList();
    final dark = Color.lerp(colors.first, Colors.black, .53)!;
    final seed = Random(index * 31);
    final w = size.width, h = size.height;
    final p = Paint();
    c.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: const [0, .45, .8],
        ).createShader(Offset.zero & size),
    );
    final x = w * (index.isEven ? .74 : .63), y = h * .36;
    for (int i = 0; i < 82; i++) {
      c.drawCircle(
        Offset(seed.nextDouble() * w, seed.nextDouble() * .57 * h),
        .25 + seed.nextDouble() * .9,
        p..color = Colors.white54,
      );
    }
    for (int i = 4; i >= 0; i--) {
      c.drawCircle(
        Offset(x, y),
        h * (.15 + i * .036),
        p
          ..color = i == 0
              ? const Color(0xffffefc7)
              : colors.last.withValues(alpha: .09),
      );
    }
    for (int k = 0; k < 3; k++) {
      final ridge = Path()..moveTo(0, h);
      for (double a = 0; a <= 1.011; a += .01) {
        final b =
            .47 +
            k * .095 +
            sin(a * 12 + k * 4 + index) * .064 +
            cos(a * 26 + k * 5) * .021 +
            seed.nextDouble() * .016;
        ridge.lineTo(a * w, b * h);
      }
      c.drawPath(
        ridge
          ..lineTo(w, h)
          ..close(),
        p
          ..color = Color.lerp(
            colors.first,
            dark,
            k * .36,
          )!.withValues(alpha: .5 + k * .18),
      );
    }
    void box(double a, double b, double width, double height, Color color) {
      c.drawRect(Rect.fromLTWH(a, b, width, height), p..color = color);
    }

    if ([1, 2, 3, 5, 7].contains(index)) {
      for (double a = 0; a < w; a += h * .11) {
        final height = (.22 + seed.nextDouble() * .35) * h;
        box(a, h - height, h * .12, height, dark);
        for (double b = h - height + 6; b < h; b += 10) {
          if (seed.nextBool()) box(a + 3, b, h * .025, 4, colors.last);
        }
      }
      if (index == 1) {
        box(.35 * w, .65 * h, .58 * w, .12 * h, colors.last);
        for (double a = .36 * w; a < w * .91; a += h * .09) {
          box(a, .666 * h, h * .066, .058 * h, dark);
        }
        box(0, .77 * h, w, h * .035, Colors.black87);
      }
    } else {
      box(0, h * .73, w, h * .27, colors.first);
      for (int i = 0; i < 240; i++) {
        final a = seed.nextDouble() * w, b = seed.nextDouble();
        box(
          a,
          (.73 + .27 * b) * h,
          h * .1 * seed.nextDouble(),
          .4 + seed.nextDouble(),
          (a - x).abs() < h * .16
              ? colors.last.withValues(alpha: .68)
              : Colors.white24,
        );
      }
    }
    if (index == 0 || index == 4) {
      final a = w * .84;
      c.drawPath(
        Path()
          ..moveTo(a - .044 * h, .72 * h)
          ..lineTo(a - .021 * h, .37 * h)
          ..lineTo(a + .021 * h, .37 * h)
          ..lineTo(a + .047 * h, .72 * h)
          ..close(),
        p..color = dark,
      );
      box(a - .032 * h, .31 * h, .064 * h, .06 * h, dark);
      box(a - .019 * h, .32 * h, .038 * h, .038 * h, colors.last);
      c.drawPath(
        Path()
          ..moveTo(a, .26 * h)
          ..lineTo(a - .046 * h, .31 * h)
          ..lineTo(a + .046 * h, .31 * h)
          ..close(),
        p..color = dark,
      );
      c.drawPath(
        Path()
          ..moveTo(a, .33 * h)
          ..lineTo(.38 * w, h * .14)
          ..lineTo(.38 * w, h * .43)
          ..close(),
        p..color = colors.last.withValues(alpha: .16),
      );
      c.drawOval(
        Rect.fromCenter(
          center: Offset(a, h * .72),
          width: h * .45,
          height: h * .08,
        ),
        p..color = dark,
      );
    }
  }

  @override
  bool shouldRepaint(Cover old) => old.index != index;
}
