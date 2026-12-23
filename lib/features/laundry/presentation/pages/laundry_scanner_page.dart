import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../domain/models/laundry_pass_code.dart';
import '../../localization/laundry_locale.dart';

/// Opens the camera and returns the first laundry pass it recognises.
Future<LaundryPassCode?> scanLaundryPass(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<LaundryPassCode>(
        builder: (_) => const LaundryLocalized(child: LaundryScannerPage()),
      ),
    );

class LaundryScannerPage extends StatefulWidget {
  const LaundryScannerPage({super.key});
  @override
  State<LaundryScannerPage> createState() => _LaundryScannerPageState();
}

class _LaundryScannerPageState extends State<LaundryScannerPage> {
  final _camera = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  bool _found = false, _unknown = false;

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  void _detect(BarcodeCapture capture) {
    if (_found || !mounted) return;
    for (final barcode in capture.barcodes) {
      final pass = LaundryPassCode.parse(barcode.rawValue);
      if (pass != null) {
        _found = true;
        Navigator.pop(context, pass);
        return;
      }
    }
    if (capture.barcodes.isNotEmpty && !_unknown) {
      setState(() => _unknown = true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.tr(
          fr: 'Scanner le pass',
          en: 'Scan the pass',
          ar: 'مسح البطاقة',
        ),
      ),
    ),
    body: Column(
      children: [
        Expanded(
          child: MobileScanner(
            controller: _camera,
            onDetect: _detect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  context.tr(
                    fr: 'Caméra indisponible. Autorisez-la dans les réglages du téléphone, ou confirmez la livraison sans scanner.',
                    en: 'Camera unavailable. Allow it in the phone settings, or confirm the delivery without scanning.',
                    ar: 'الكاميرا غير متاحة. اسمح بها في إعدادات الهاتف، أو أكد التسليم دون مسح.',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              _unknown
                  ? context.tr(
                      fr: 'Ce QR code n’est pas un pass linge.',
                      en: 'This QR code is not a laundry pass.',
                      ar: 'رمز QR هذا ليس بطاقة غسيل.',
                    )
                  : context.tr(
                      fr: 'Demandez au résident d’ouvrir « Pass » sur sa demande.',
                      en: 'Ask the resident to open “Pass” on their request.',
                      ar: 'اطلب من الساكن فتح «البطاقة» في طلبه.',
                    ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    ),
  );
}
