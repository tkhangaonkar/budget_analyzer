// First-run welcome (docs/PLAN.md B2, WP7). Shown by the shell while `AppState.onboarded` is false and there
// is no data; "Import statement" and "Skip" both set the flag.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

class WelcomeScreen extends StatefulWidget {
  final VoidCallback onImport;
  final VoidCallback onSkip;
  const WelcomeScreen({super.key, required this.onImport, required this.onSkip});

  /// The three short pages: icon, title, text.
  static const pages = [
    (
      Icons.picture_as_pdf_outlined,
      'Import a statement PDF',
      'Bank (SBI…) and UPI app (POP, PhonePe…) statements become a clear list of payments.',
    ),
    (
      Icons.sell_outlined,
      'Notes become categories',
      'Add a short note like "groc" or "fuel" when you pay by UPI, and the app files it for you.',
    ),
    (
      Icons.lock_outline,
      'Private on this phone',
      'No account and no servers. The app has no internet permission at all.',
    ),
  ];

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      body: SafeArea(
        // At normal sizes the content fills the screen and the glow takes the spare height. With little room
        // (small phones, large text) it scrolls instead of overflowing. The intrinsic pass is cheap here:
        // every child has a fixed or text height (the PageView sits in a fixed-height box).
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.s6),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: IntrinsicHeight(child: _content(context, t)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, AppTokens t) {
    return Column(
      children: [
        const SizedBox(height: AppTokens.s4),
        GlassPill(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text('Budget Analyzer', style: t.caption.copyWith(color: t.textMid)),
        ),
        const SizedBox(height: AppTokens.s6),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) =>
              LinearGradient(colors: [t.textHi, t.chart[1], t.primary]).createShader(Offset.zero & r.size),
          child: Text('Know where your\nmoney went', textAlign: TextAlign.center, style: t.display),
        ),
        Expanded(
          child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 96), child: const _GlowArt()),
        ),
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(116),
          child: PageView(
            controller: _pages,
            onPageChanged: (i) => setState(() => _page = i),
            children: [
              for (final (icon, title, text) in WelcomeScreen.pages)
                // Scrolls (never by the user) instead of overflowing with very large text.
                SingleChildScrollView(
                  physics: const NeverScrollableScrollPhysics(),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 18, color: t.primary),
                          const SizedBox(width: AppTokens.s2),
                          Flexible(child: Text(title, style: t.title.copyWith(fontSize: 17))),
                        ],
                      ),
                      const SizedBox(height: AppTokens.s2),
                      Text(text, textAlign: TextAlign.center, style: t.body),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _Dots(count: WelcomeScreen.pages.length, index: _page),
        const SizedBox(height: AppTokens.s6),
        GradientButton(label: 'Import statement', icon: Icons.picture_as_pdf_outlined, onPressed: widget.onImport),
        const SizedBox(height: AppTokens.s2),
        TextButton(
          onPressed: widget.onSkip,
          style: TextButton.styleFrom(foregroundColor: t.textMid, minimumSize: const Size(120, 48)),
          child: Text('Skip', style: t.label.copyWith(color: t.textMid)),
        ),
        const SizedBox(height: AppTokens.s2),
      ],
    );
  }
}

class _Dots extends StatelessWidget {
  final int count, index;
  const _Dots({required this.count, required this.index});
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Semantics(
      label: 'Page ${index + 1} of $count',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 18 : 6,
              height: 6,
              decoration: BoxDecoration(
                color: i == index ? t.primary : t.textLo,
                borderRadius: BorderRadius.circular(AppTokens.rPill),
              ),
            ),
        ],
      ),
    );
  }
}

/// The glow graphic: thin orbit arcs, a light beam and a bright point, drawn with gradients only
/// (test renders draw no blur).
class _GlowArt extends StatelessWidget {
  const _GlowArt();
  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return ExcludeSemantics(
      child: CustomPaint(painter: _GlowPainter(t), size: Size.infinite),
    );
  }
}

class _GlowPainter extends CustomPainter {
  final AppTokens t;
  _GlowPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.52);
    final r = math.min(size.width, size.height);
    // Soft halo behind everything.
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()
        ..shader = RadialGradient(
          colors: [
            t.primary.withValues(alpha: t.isDark ? 0.45 : 0.22),
            t.primary.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.62)),
    );
    // Two crossing orbits.
    final orbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final (dx, a) in [(-0.34, 0.55), (0.34, 0.55)]) {
      final oc = c.translate(r * dx, r * 0.42);
      final rect = Rect.fromCircle(center: oc, radius: r * 0.62);
      orbit.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          t.chart[1].withValues(alpha: a),
          t.primary.withValues(alpha: 0),
        ],
        stops: const [0, 0.5],
      ).createShader(rect);
      canvas.drawCircle(oc, r * 0.62, orbit);
    }
    // A beam falling to the right of the point.
    final beam = Path()
      ..moveTo(c.dx, c.dy)
      ..lineTo(c.dx + r * 0.42, c.dy + r * 0.3)
      ..lineTo(c.dx + r * 0.02, c.dy + r * 0.36)
      ..close();
    canvas.drawPath(
      beam,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [t.chart[1].withValues(alpha: 0.9), t.gradient[1].withValues(alpha: 0.15)],
        ).createShader(beam.getBounds()),
    );
    // The bright point.
    canvas.drawCircle(
      c,
      r * 0.09,
      Paint()
        ..shader = RadialGradient(
          colors: [t.isDark ? t.textHi : t.sheet, t.accent.withValues(alpha: 0.7), t.accent.withValues(alpha: 0)],
          stops: const [0, 0.25, 1],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.09)),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.t != t;
}
