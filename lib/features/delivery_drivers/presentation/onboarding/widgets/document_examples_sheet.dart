import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../../../core/theme/app_theme.dart';

const _good = Color(0xFF10B981);
const _bad = Color(0xFFEF4444);

/// "Exemples" bottom sheet: one correct photo and the five usual mistakes,
/// drawn in code on a fictitious licence (no real document ships with the
/// app).
///
/// With [withActions], the sheet ends with "Prendre une photo" and a
/// gallery button and returns the chosen [ImageSource].
class DocumentExamplesSheet extends StatelessWidget {
  const DocumentExamplesSheet({
    super.key,
    this.subtitle,
    this.withActions = false,
  });

  final String? subtitle;
  final bool withActions;

  static Future<ImageSource?> show(
    BuildContext context, {
    String? subtitle,
    bool withActions = false,
  }) {
    return showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) =>
          DocumentExamplesSheet(subtitle: subtitle, withActions: withActions),
    );
  }

  @override
  Widget build(BuildContext context) {
    const examples = [
      (_Flaw.none, 'Correct'),
      (_Flaw.photocopy, 'Photocopie'),
      (_Flaw.blurry, 'Floue'),
      (_Flaw.glare, 'Reflet'),
      (_Flaw.incomplete, 'Incomplète'),
      (_Flaw.tooSmall, 'Trop petite'),
    ];
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 4),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Column(
                    children: [
                      const Text(
                        'Exemples',
                        style: TextStyle(
                          color: Colors.black,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle!,
                            style: const TextStyle(color: AppColors.muted),
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton.filledTonal(
                      tooltip: 'Fermer',
                      style: IconButton.styleFrom(
                        backgroundColor: const Color(0xFFF1F1F1),
                        foregroundColor: Colors.black87,
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 16,
                  childAspectRatio: 1.05,
                  children: [
                    for (final (flaw, label) in examples)
                      _ExampleTile(flaw: flaw, label: label),
                  ],
                ),
              ),
            ),
            if (withActions)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Row(
                  children: [
                    Tooltip(
                      message: 'Choisir dans la galerie',
                      child: InkWell(
                        onTap: () =>
                            Navigator.of(context).pop(ImageSource.gallery),
                        customBorder: const CircleBorder(),
                        child: Container(
                          width: 58,
                          height: 58,
                          decoration: const BoxDecoration(
                            color: Color(0xFFF1F1F1),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.photo_library_outlined,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text(
                          'Prendre une photo',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          minimumSize: const Size.fromHeight(58),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

enum _Flaw { none, photocopy, blurry, glare, incomplete, tooSmall }

class _ExampleTile extends StatelessWidget {
  const _ExampleTile({required this.flaw, required this.label});

  final _Flaw flaw;
  final String label;

  @override
  Widget build(BuildContext context) {
    final ok = flaw == _Flaw.none;
    return Column(
      children: [
        Expanded(
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _ExampleImage(flaw: flaw),
                ),
              ),
              Positioned(
                bottom: -14,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: ok ? _good : _bad,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2.5),
                  ),
                  child: Icon(
                    ok ? Icons.check_rounded : Icons.close_rounded,
                    size: 18,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF8A8A8A),
            fontSize: 15,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// One example photo: the sample licence with the given flaw applied.
class _ExampleImage extends StatelessWidget {
  const _ExampleImage({required this.flaw});

  final _Flaw flaw;

  @override
  Widget build(BuildContext context) {
    const card = _SampleLicence();
    return switch (flaw) {
      _Flaw.none => const _Fill(child: card),
      _Flaw.photocopy => _Fill(
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColorFiltered(
              colorFilter: const ColorFilter.matrix(<double>[
                0.45, 0.45, 0.45, 0, -40, //
                0.45, 0.45, 0.45, 0, -40, //
                0.45, 0.45, 0.45, 0, -40, //
                0, 0, 0, 1, 0,
              ]),
              child: card,
            ),
            const CustomPaint(painter: _StainPainter()),
            const CustomPaint(painter: _FoldPainter()),
          ],
        ),
      ),
      _Flaw.blurry => _Fill(
        child: ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 3.2, sigmaY: 3.2),
          child: card,
        ),
      ),
      _Flaw.glare => const _Fill(
        child: Stack(
          fit: StackFit.expand,
          children: [
            card,
            CustomPaint(painter: _GlarePainter()),
          ],
        ),
      ),
      _Flaw.incomplete => ColoredBox(
        color: const Color(0xFF8C7B70),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.rotate(
              angle: -0.05,
              child: Transform.scale(scale: 1.12, child: card),
            ),
            const CustomPaint(painter: _ThumbPainter()),
          ],
        ),
      ),
      _Flaw.tooSmall => const ColoredBox(
        color: Color(0xFFF4F4F4),
        child: Center(
          child: FractionallySizedBox(widthFactor: 0.42, child: card),
        ),
      ),
    };
  }
}

/// Makes the card fill the tile like a close-up photo.
class _Fill extends StatelessWidget {
  const _Fill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.cover,
    clipBehavior: Clip.hardEdge,
    child: SizedBox(width: 316, height: 200, child: child),
  );
}

/// A fictitious licence, laid out at a fixed 316 × 200 size then scaled.
class _SampleLicence extends StatelessWidget {
  const _SampleLicence();

  static const _ink = Color(0xFF2E5A63);

  @override
  Widget build(BuildContext context) {
    Widget text(
      String value, {
      double size = 10,
      FontWeight weight = FontWeight.w600,
      Color color = _ink,
      FontStyle style = FontStyle.normal,
    }) => Text(
      value,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.clip,
      style: TextStyle(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontStyle: style,
        height: 1.1,
      ),
    );

    return AspectRatio(
      aspectRatio: 316 / 200,
      child: FittedBox(
        child: SizedBox(
          width: 316,
          height: 200,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFE4F5F7), Color(0xFFC9E9EE)],
              ),
            ),
            child: Stack(
              children: [
                const Positioned.fill(
                  child: CustomPaint(painter: _GuillochePainter()),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 36,
                  child: Container(
                    decoration: const BoxDecoration(
                      color: Color(0xFF7DBFC9),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: text(
                      'PERMIS DE CONDUIRE',
                      size: 17,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                // Photo
                Positioned(
                  left: 16,
                  top: 48,
                  width: 80,
                  height: 98,
                  child: Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFF7FAFB8),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: const FittedBox(
                      fit: BoxFit.cover,
                      alignment: Alignment.bottomCenter,
                      child: Icon(Icons.person, color: Color(0xFF2F5961)),
                    ),
                  ),
                ),
                // Hologram
                Positioned(
                  right: 14,
                  top: 46,
                  width: 50,
                  height: 32,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(3),
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF9FD8C8),
                          Color(0xFFB9D7F0),
                          Color(0xFFD8C6EE),
                        ],
                      ),
                    ),
                    child: const CustomPaint(painter: _GridPainter()),
                  ),
                ),
                Positioned(
                  left: 108,
                  right: 70,
                  top: 50,
                  child: text('N° 987654321-100', size: 11),
                ),
                Positioned(
                  left: 108,
                  right: 14,
                  top: 70,
                  child: text('NOM  ALEX MARTIN', size: 11.5),
                ),
                Positioned(
                  left: 108,
                  right: 14,
                  top: 92,
                  child: text('NÉ LE  15.09.1989    DÉL.  01.07.2016'),
                ),
                Positioned(
                  left: 108,
                  right: 14,
                  top: 108,
                  child: text('SEXE  M                  EXP.  01.07.2034'),
                ),
                Positioned(
                  left: 108,
                  right: 14,
                  top: 128,
                  child: text('CATÉGORIE  B', size: 9.5),
                ),
                Positioned(
                  left: 14,
                  width: 92,
                  bottom: 14,
                  child: text(
                    'A. Martin',
                    size: 19,
                    weight: FontWeight.w400,
                    style: FontStyle.italic,
                    color: const Color(0xFF34494D),
                  ),
                ),
                const Positioned(
                  left: 112,
                  right: 14,
                  bottom: 12,
                  height: 30,
                  child: CustomPaint(painter: _BarcodePainter()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GuillochePainter extends CustomPainter {
  const _GuillochePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0xFF8CC5CE).withValues(alpha: 0.35);
    for (var i = 0; i < 9; i++) {
      final path = Path();
      for (var x = 0.0; x <= size.width; x += 4) {
        final y =
            60 + i * 16 + math.sin(x / 22 + i) * 6 + math.cos(x / 9) * 1.5;
        x == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 0.7;
    for (var x = 3.0; x < size.width; x += 4) {
      canvas.drawLine(Offset(x, 0), Offset(x - 6, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _BarcodePainter extends CustomPainter {
  const _BarcodePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF1F2F33);
    final random = math.Random(42);
    var x = 0.0;
    while (x < size.width) {
      final width = 1.0 + random.nextInt(3);
      if (x + width > size.width) break;
      canvas.drawRect(Rect.fromLTWH(x, 0, width, size.height), paint);
      x += width + 1 + random.nextInt(3);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Toner stains and specks of a bad photocopy.
class _StainPainter extends CustomPainter {
  const _StainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(7);
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.75);
    for (var i = 0; i < 70; i++) {
      final center = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      canvas.drawCircle(center, random.nextDouble() * 1.3 + 0.3, paint);
    }
    for (var i = 0; i < 5; i++) {
      final center = Offset(
        size.width * (0.45 + random.nextDouble() * 0.5),
        size.height * (0.1 + random.nextDouble() * 0.6),
      );
      canvas.drawCircle(center, size.shortestSide * 0.035, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Curled corner of a paper copy.
class _FoldPainter extends CustomPainter {
  const _FoldPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide * 0.16;
    final corner = Path()
      ..moveTo(size.width - s, 0)
      ..lineTo(size.width, s)
      ..lineTo(size.width - s, s)
      ..close();
    canvas.drawPath(
      Path()
        ..moveTo(size.width - s, 0)
        ..lineTo(size.width, 0)
        ..lineTo(size.width, s)
        ..close(),
      Paint()..color = Colors.white,
    );
    canvas.drawPath(corner, Paint()..color = const Color(0xFFDADADA));
    canvas.drawPath(
      corner,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.black26,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Light reflections that wash out part of the card.
class _GlarePainter extends CustomPainter {
  const _GlarePainter();

  @override
  void paint(Canvas canvas, Size size) {
    void flare(Offset center, double radius, double strength) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = ui.Gradient.radial(center, radius, [
            Colors.white.withValues(alpha: strength),
            Colors.white.withValues(alpha: 0),
          ]),
      );
    }

    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.white.withValues(alpha: 0.18),
    );
    flare(Offset(size.width * 0.38, size.height * 0.08), size.width * 0.5, 1);
    flare(Offset(size.width * 0.86, size.height * 0.22), size.width * 0.3, 1);
    flare(
      Offset(size.width * 0.55, size.height * 0.45),
      size.width * 0.25,
      0.6,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// A thumb holding the card and hiding part of it.
class _ThumbPainter extends CustomPainter {
  const _ThumbPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width * 0.24;
    final left = size.width * 0.44;
    final top = size.height * 0.46;
    final thumb = RRect.fromRectAndCorners(
      Rect.fromLTWH(left, top, width, size.height - top + 20),
      topLeft: Radius.circular(width / 2),
      topRight: Radius.circular(width / 2),
    );
    canvas.drawRRect(
      thumb.shift(const Offset(3, 4)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRRect(
      thumb,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(left, 0),
          Offset(left + width, 0),
          const [Color(0xFFC98E72), Color(0xFFEDBFA4), Color(0xFFCC9277)],
          const [0, 0.5, 1],
        ),
    );
    final nail = RRect.fromRectAndCorners(
      Rect.fromLTWH(
        left + width * 0.2,
        top + width * 0.12,
        width * 0.6,
        width * 0.72,
      ),
      topLeft: Radius.circular(width * 0.3),
      topRight: Radius.circular(width * 0.3),
      bottomLeft: Radius.circular(width * 0.12),
      bottomRight: Radius.circular(width * 0.12),
    );
    canvas.drawRRect(nail, Paint()..color = const Color(0xFFF4D3C4));
    canvas.drawRRect(
      nail,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFFB98068),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
