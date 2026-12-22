part of 'main.dart';

class _HeaderLights extends CustomPainter {
  const _HeaderLights();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 1264, size.height / 681);
    void glow(double x, double y, double rx, double ry, Color tint) {
      canvas.save();
      canvas.translate(x, y);
      canvas.scale(rx, ry);
      final paint = Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            tint,
            tint.withValues(alpha: tint.a * .73),
            tint.withValues(alpha: 0),
          ],
          [0, .47, 1],
        );
      canvas.drawCircle(Offset.zero, 1, paint);
      canvas.restore();
    }

    glow(92, 55, 181, 99, const Color(0xb28b8d8e));
    glow(902, 44, 526, 94, const Color(0xac8c9090));
    glow(651, 129, 265, 105, const Color(0x9d898b8c));
    glow(1060, 128, 197, 69, const Color(0x8a14110e));
    glow(625, 287, 141, 196, const Color(0x293f8b9f));
    glow(1214, 68, 85, 106, const Color(0x4d919495));
  }

  @override
  bool shouldRepaint(_HeaderLights oldDelegate) => false;
}

class _PosterArt extends StatelessWidget {
  const _PosterArt(this.drama, {this.proxySettings = const ProxySettings()});
  final Drama drama;
  final ProxySettings proxySettings;
  @override
  Widget build(BuildContext context) {
    final id = drama.id;
    final vertical = id == 'lantern' || id == 'bakery';
    final top = id == 'roof';
    final gold = id == 'radio' || id == 'train' || top || id == 'bakery';
    final tone = switch (id) {
      'lantern' => const Color(0xe5de6623),
      'train' => const Color(0xda512815),
      'tide' => const Color(0xe82b0608),
      'radio' => const Color(0xc034113b),
      'bakery' => const Color(0xcd1b241a),
      _ => const Color(0xdf151218),
    };
    final lines = switch (id) {
      'train' => ['末班车', '开往春天'],
      'roof' => ['天台放映室'],
      _ => vertical ? drama.title.split('') : [drama.title],
    };
    return ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        child: SizedBox(
          width: 160,
          height: 213,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Transform.scale(
                scale: switch (id) {
                  'tide' => 1.55,
                  'lantern' => 1.26,
                  'train' => 1.2,
                  _ => 1.0,
                },
                alignment: id == 'lantern'
                    ? Alignment.topCenter
                    : Alignment.center,
                child: ColorFiltered(
                  colorFilter: const ColorFilter.matrix([
                    1.18,
                    -.06,
                    -.02,
                    0,
                    -6,
                    -.03,
                    1.12,
                    -.04,
                    0,
                    -5,
                    -.02,
                    -.04,
                    1.14,
                    0,
                    -7,
                    0,
                    0,
                    0,
                    1,
                    0,
                  ]),
                  child: _photo(
                    drama,
                    width: 720,
                    proxySettings: proxySettings,
                  ),
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: top ? Alignment.bottomCenter : Alignment.topCenter,
                    end: top ? Alignment.topCenter : Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      tone.withValues(alpha: .14),
                      tone,
                    ],
                    stops: const [0, .38, 1],
                  ),
                ),
              ),
              Positioned(
                left: vertical ? null : 5,
                right: vertical ? (id == 'lantern' ? 50 : 6) : 5,
                top: top ? 5 : null,
                bottom: top
                    ? null
                    : vertical
                    ? 7
                    : 26,
                child: Transform.rotate(
                  angle: vertical ? 0.075 : -.085,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final line in lines)
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            line,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontFamily: 'MaShanZheng',
                              fontSize: vertical
                                  ? 28
                                  : lines.length > 1
                                  ? 28
                                  : 38,
                              height: .99,
                              letterSpacing: -1,
                              foreground: Paint()
                                ..shader =
                                    LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: gold
                                          ? const [
                                              Color(0xfffff6c6),
                                              Color(0xffffcf6b),
                                              Color(0xffffedbd),
                                            ]
                                          : const [
                                              Colors.white,
                                              Color(0xffffe7c0),
                                              Colors.white,
                                            ],
                                    ).createShader(
                                      Rect.fromLTWH(
                                        0,
                                        0,
                                        vertical ? 28 : 145,
                                        36,
                                      ),
                                    ),
                              shadows: const [
                                Shadow(
                                  color: Colors.black87,
                                  blurRadius: 4,
                                  offset: Offset(1.5, 2),
                                ),
                                Shadow(color: Colors.black87, blurRadius: 9),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
