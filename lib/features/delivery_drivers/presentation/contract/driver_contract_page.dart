import 'dart:ui' as ui;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../../core/theme/app_theme.dart';
import '../../data/driver_contract_repository.dart';
import '../../domain/driver_contract.dart';

/// Shows the driver's contract, already filled in, and lets them sign it
/// with their finger. Once signed it is shown read-only with the
/// signature, the date and the document fingerprint.
class DriverContractPage extends StatefulWidget {
  const DriverContractPage({
    super.key,
    required this.repository,
    this.onSigned,
    this.onLogout,
    this.clock,
    this.exportSignature,
  });

  final DriverContractRepository repository;

  /// Turns the drawing into a JPEG; replaced in tests.
  final Future<Uint8List> Function(SignaturePadController pad)? exportSignature;

  /// Called after a successful signature (opens the driver space).
  final VoidCallback? onSigned;

  /// Shown while the contract still has to be signed.
  final VoidCallback? onLogout;
  final DateTime Function()? clock;

  @override
  State<DriverContractPage> createState() => _DriverContractPageState();
}

class _DriverContractPageState extends State<DriverContractPage> {
  final _signature = SignaturePadController();
  ContractState? _state;
  String? _loadError;
  bool _accepted = false;
  bool _signing = false;
  String? _signError;

  @override
  void initState() {
    super.initState();
    _signature.addListener(_refresh);
    _load();
  }

  @override
  void dispose() {
    _signature.removeListener(_refresh);
    _signature.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  Future<void> _load() async {
    try {
      final state = await widget.repository.load(now: widget.clock?.call());
      if (!mounted) return;
      setState(() {
        _state = state;
        _loadError = state == null ? 'Contrat introuvable.' : null;
      });
    } on FirebaseException catch (error) {
      if (mounted) {
        setState(() => _loadError = 'Lecture impossible (${error.code}).');
      }
    }
  }

  bool get _canSign => _accepted && _signature.hasSignature && !_signing;

  Future<void> _sign() async {
    final state = _state;
    if (state == null || !_canSign) return;
    setState(() {
      _signing = true;
      _signError = null;
    });
    try {
      final jpeg = await (widget.exportSignature ?? (p) => p.toJpeg())(
        _signature,
      );
      await widget.repository.sign(
        contract: state.contract,
        signatureJpeg: jpeg,
      );
      if (!mounted) return;
      setState(() => _signing = false);
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(
            Icons.verified_rounded,
            color: Color(0xFF16A34A),
            size: 40,
          ),
          title: const Text('Contrat signé'),
          content: Text(
            'Merci ${state.contract.fullName}. Votre contrat '
            '${state.contract.number} est signé : vous pouvez commencer vos '
            'missions. Il reste consultable dans votre profil.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Commencer'),
            ),
          ],
        ),
      );
      widget.onSigned?.call();
      if (widget.onSigned == null) await _load();
    } on FirebaseException catch (error) {
      debugPrint('Contract not signed: ${error.code} ${error.message}');
      setState(
        () => _signError = error.code == 'permission-denied'
            ? 'Signature refusée par Firebase : publiez les règles Firestore.'
            : 'Signature impossible (${error.code}). Réessayez.',
      );
    } catch (error) {
      debugPrint('Contract not signed: $error');
      setState(() => _signError = 'Signature impossible. Réessayez.');
    } finally {
      if (mounted) setState(() => _signing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
        automaticallyImplyLeading: widget.onSigned == null,
        title: const Text(
          'Contrat de prestation',
          style: TextStyle(color: AppColors.navy, fontWeight: FontWeight.w800),
        ),
        actions: [
          if (widget.onLogout != null)
            IconButton(
              tooltip: 'Se déconnecter',
              onPressed: widget.onLogout,
              icon: const Icon(Icons.logout_rounded),
            ),
        ],
      ),
      body: state == null
          ? Center(
              child: _loadError == null
                  ? const CircularProgressIndicator()
                  : Text(_loadError!),
            )
          : ListView(
              physics: _signature.drawing
                  ? const NeverScrollableScrollPhysics()
                  : null,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                if (!state.signed) const _Intro(),
                _SummaryCard(contract: state.contract),
                const SizedBox(height: 18),
                for (final article in state.contract.articles)
                  _ArticleView(article: article),
                const SizedBox(height: 8),
                if (state.signed)
                  _SignedCard(state: state)
                else ...[
                  CheckboxListTile(
                    key: const ValueKey('contract-accept'),
                    value: _accepted,
                    onChanged: (v) => setState(() => _accepted = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppColors.cyan,
                    title: const Text(
                      'J’ai lu le contrat et j’en accepte toutes les clauses.',
                      style: TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Signez avec votre doigt',
                          style: TextStyle(
                            color: AppColors.navy,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _signature.hasSignature
                            ? _signature.clear
                            : null,
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Effacer'),
                      ),
                    ],
                  ),
                  SignaturePad(
                    key: const ValueKey('contract-signature'),
                    controller: _signature,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Signataire : ${state.contract.fullName} · '
                    '${DriverContract.date(widget.clock?.call() ?? DateTime.now())}',
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  if (_signError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _signError!,
                      style: const TextStyle(
                        color: Color(0xFFE45858),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const ValueKey('contract-sign'),
                    onPressed: _canSign ? _sign : null,
                    icon: _signing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.draw_rounded),
                    label: Text(_signing ? 'Signature…' : 'Signer le contrat'),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.navy,
                      padding: const EdgeInsets.symmetric(vertical: 15),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    !_accepted
                        ? 'Cochez la case pour accepter le contrat.'
                        : !_signature.hasSignature
                        ? 'Dessinez votre signature dans le cadre.'
                        : 'Votre signature électronique vaut signature '
                              'manuscrite (loi n° 2000-83).',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF16A34A).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.celebration_rounded, color: Color(0xFF16A34A)),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Votre dossier est approuvé ! Dernière étape : lisez votre '
              'contrat, déjà rempli avec vos informations, puis signez-le.',
              style: TextStyle(color: AppColors.navy, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.contract});

  final DriverContract contract;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CONTRAT DE PRESTATION DE SERVICES',
            style: TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.4,
            ),
          ),
          Text(
            'Entre ${DriverContract.company} et le Livreur · '
            'version ${DriverContract.version}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const Divider(height: 22),
          for (final entry in contract.summary.entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 96,
                    child: Text(
                      entry.key,
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: const TextStyle(
                        color: AppColors.navy,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ArticleView extends StatelessWidget {
  const _ArticleView({required this.article});

  final ContractArticle article;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            article.title,
            style: const TextStyle(
              color: AppColors.navy,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            article.body,
            style: const TextStyle(color: AppColors.ink, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class _SignedCard extends StatelessWidget {
  const _SignedCard({required this.state});

  final ContractState state;

  @override
  Widget build(BuildContext context) {
    final at = state.signedAt;
    return Container(
      key: const ValueKey('contract-signed'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFF16A34A).withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.verified_rounded, color: Color(0xFF16A34A)),
              SizedBox(width: 8),
              Text(
                'Contrat signé électroniquement',
                style: TextStyle(
                  color: Color(0xFF16A34A),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (state.signature != null)
            Container(
              height: 110,
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.line),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Image.memory(state.signature!, fit: BoxFit.contain),
            ),
          const SizedBox(height: 8),
          Text(
            'Signé par ${state.signerName ?? state.contract.fullName}'
            '${at == null ? '' : ' le ${DriverContract.date(at)} à ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}'}',
            style: const TextStyle(color: AppColors.navy),
          ),
          if (state.fingerprint != null)
            Text(
              'Empreinte SHA-256 : ${state.fingerprint!.substring(0, 16)}…',
              style: const TextStyle(color: AppColors.muted, fontSize: 11),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------ Signature

/// Strokes drawn with the finger, exported as a JPEG on white.
class SignaturePadController extends ChangeNotifier {
  final List<List<Offset>> _strokes = [];
  Size _size = const Size(320, 160);

  /// True while a finger is on the pad: the page stops scrolling.
  bool drawing = false;

  List<List<Offset>> get strokes => _strokes;

  /// At least a real gesture, not a single tap.
  bool get hasSignature =>
      _strokes.fold<int>(0, (total, s) => total + s.length) >= 8;

  void start(Offset p) {
    drawing = true;
    _strokes.add([p]);
    notifyListeners();
  }

  void extend(Offset p) {
    if (_strokes.isEmpty) return start(p);
    _strokes.last.add(p);
    notifyListeners();
  }

  void end() {
    drawing = false;
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    notifyListeners();
  }

  /// The signature as a JPEG (white background, navy ink).
  Future<Uint8List> toJpeg() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & _size, Paint()..color = Colors.white);
    _SignaturePainter(_strokes).paint(canvas, _size);
    final image = await recorder.endRecording().toImage(
      _size.width.ceil(),
      _size.height.ceil(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final rgba = img.Image.fromBytes(
      width: image.width,
      height: image.height,
      bytes: data!.buffer,
      numChannels: 4,
    );
    return Uint8List.fromList(img.encodeJpg(rgba, quality: 85));
  }
}

class SignaturePad extends StatelessWidget {
  const SignaturePad({super.key, required this.controller, this.height = 170});

  final SignaturePadController controller;
  final double height;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        controller._size = Size(constraints.maxWidth, height);
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.line, width: 1.5),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            // Raw pointer events: the stroke is drawn even when the finger
            // moves vertically inside the scrolling page.
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => controller.start(e.localPosition),
              onPointerMove: (e) => controller.extend(e.localPosition),
              onPointerUp: (_) => controller.end(),
              onPointerCancel: (_) => controller.end(),
              child: ListenableBuilder(
                listenable: controller,
                builder: (context, _) => CustomPaint(
                  painter: _SignaturePainter(controller.strokes),
                  child: controller.strokes.isEmpty
                      ? const Center(
                          child: Text(
                            'Signez ici',
                            style: TextStyle(
                              color: AppColors.muted,
                              fontSize: 16,
                            ),
                          ),
                        )
                      : const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SignaturePainter extends CustomPainter {
  _SignaturePainter(this.strokes);

  final List<List<Offset>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.navy
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length == 1) {
        canvas.drawCircle(stroke.first, 1.3, paint..style = PaintingStyle.fill);
        paint.style = PaintingStyle.stroke;
        continue;
      }
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final p in stroke.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_SignaturePainter oldDelegate) => true;
}
