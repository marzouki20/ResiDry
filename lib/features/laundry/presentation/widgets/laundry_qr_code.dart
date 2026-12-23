import 'package:flutter/material.dart';
import 'package:pdf/widgets.dart' show Barcode, BarcodeBar;

import '../../../../core/theme/app_theme.dart';

/// Draws a standard QR code, readable by any scanner.
class LaundryQrCode extends StatelessWidget {
  const LaundryQrCode({super.key, required this.text, this.size = 200});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.line),
    ),
    child: CustomPaint(size: Size.square(size), painter: _QrPainter(text)),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.text);
  final String text;

  @override
  void paint(Canvas canvas, Size size) {
    // Dark on white without antialiasing: thin gaps would confuse cameras.
    final paint = Paint()
      ..color = const Color(0xFF0B1B45)
      ..isAntiAlias = false;
    for (final bar in Barcode.qrCode().make(
      text,
      width: size.width,
      height: size.height,
    )) {
      if (bar is BarcodeBar && bar.black) {
        canvas.drawRect(
          Rect.fromLTWH(bar.left, bar.top, bar.width, bar.height),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}
