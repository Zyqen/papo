import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'common.dart';

/// Formato do recorte: foto de perfil (redonda) ou capa (larga, 3 por 1).
enum CropShape { avatar, banner }

/// Resultado do recorte, pronto para enviar.
class CroppedImage {
  final Uint8List bytes;
  final String filename;
  const CroppedImage(this.bytes, this.filename);
}

bool _isGif(Uint8List b) => b.length > 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46; // "GIF"
bool _isJpeg(Uint8List b) => b.length > 3 && b[0] == 0xFF && b[1] == 0xD8;

/// Foto animada (GIF) vai do jeito que está, até este tamanho.
const maxGifBytes = 4 * 1024 * 1024;

/// Abre a tela para enquadrar a imagem (arrastar e dar zoom). null = desistiu.
Future<CroppedImage?> cropImage(BuildContext context, Uint8List bytes, {required CropShape shape}) async {
  if (shape == CropShape.avatar && _isGif(bytes)) {
    if (bytes.length > maxGifBytes) throw const FormatException('GIF grande demais (máximo 4 MB).');
    return CroppedImage(bytes, 'avatar.gif');
  }
  final image = await _decode(bytes);
  if (!context.mounted) {
    image.dispose();
    return null;
  }
  final page = _CropPage(image: image, shape: shape, jpegSource: _isJpeg(bytes));
  // A tela de enquadrar libera a imagem quando some de vez (depois da animação).
  return isWide(context)
      ? showDialog<CroppedImage>(context: context, builder: (_) => Dialog(child: SizedBox(width: 560, child: page)))
      : Navigator.of(context).push<CroppedImage>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => Scaffold(body: SafeArea(child: page))));
}

/// Decodifica limitando o tamanho (foto de 12 MP do celular não precisa de tudo isso).
/// Funciona também no navegador.
Future<ui.Image> _decode(Uint8List bytes, {int maxSide = 2048}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    final k = maxSide / math.max(w, h);
    return k < 1 ? ui.TargetImageSize(width: (w * k).round(), height: (h * k).round()) : ui.TargetImageSize(width: w, height: h);
  });
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

/// Enquadramento: zoom ([scale], pixels da tela por pixel da imagem), posição do
/// canto da imagem ([offset]) e quantos quartos de volta ela foi girada ([turns]).
class CropFrame {
  final Size view; // tamanho da janela do recorte
  final Size image; // tamanho da imagem original
  int turns;
  double scale;
  Offset offset;
  CropFrame({required this.view, required this.image, this.turns = 0, this.scale = 1, this.offset = Offset.zero});

  /// Tamanho da imagem depois de girar.
  Size get turned => turns.isOdd ? Size(image.height, image.width) : image;

  /// Menor zoom que ainda cobre a janela inteira.
  double get minScale => math.max(view.width / turned.width, view.height / turned.height);
  double get maxScale => minScale * 5;

  /// Volta ao começo: imagem cobrindo a janela, centralizada.
  void reset() {
    scale = minScale;
    offset = Offset((view.width - turned.width * scale) / 2, (view.height - turned.height * scale) / 2);
  }

  /// Não deixa aparecer buraco na janela.
  void clamp() {
    scale = scale.clamp(minScale, maxScale);
    final w = turned.width * scale, h = turned.height * scale;
    offset = Offset(offset.dx.clamp(view.width - w, 0.0), offset.dy.clamp(view.height - h, 0.0));
  }

  /// Zoom mantendo parado o ponto [focus] (coordenadas da janela).
  void zoomTo(double newScale, Offset focus) {
    final s = newScale.clamp(minScale, maxScale);
    final p = (focus - offset) / scale; // ponto da imagem sob o dedo
    scale = s;
    offset = focus - p * s;
    clamp();
  }

  void rotate() {
    final center = Offset(view.width / 2, view.height / 2);
    final p = (center - offset) / scale; // ponto da imagem no centro
    final t = turned;
    // o mesmo ponto depois de girar 90° no sentido horário
    final rotated = Offset(t.height - p.dy, p.dx);
    turns = (turns + 1) % 4;
    scale = math.max(scale, minScale);
    offset = center - rotated * scale;
    clamp();
  }

  /// Desenha a imagem como está na janela (o canvas começa no canto da janela).
  void paint(Canvas canvas, ui.Image img, {FilterQuality quality = FilterQuality.medium}) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.scale(scale);
    switch (turns) {
      case 1:
        canvas.translate(image.height, 0);
        canvas.rotate(math.pi / 2);
      case 2:
        canvas.translate(image.width, image.height);
        canvas.rotate(math.pi);
      case 3:
        canvas.translate(0, image.width);
        canvas.rotate(-math.pi / 2);
    }
    canvas.drawImage(img, Offset.zero, Paint()..filterQuality = quality);
    canvas.restore();
  }
}

/// Gera a imagem final do recorte.
Future<CroppedImage> renderCrop(ui.Image image, CropFrame frame, CropShape shape, {bool jpegSource = true}) async {
  final out = shape == CropShape.avatar ? const Size(384, 384) : const Size(1200, 400);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & out, Paint()..color = P.bg2);
  canvas.scale(out.width / frame.view.width, out.height / frame.view.height);
  frame.paint(canvas, image, quality: FilterQuality.high);
  final pic = await recorder.endRecording().toImage(out.width.round(), out.height.round());
  try {
    // Capa e fotos tiradas com câmera viram JPEG (bem mais leve); o resto, PNG.
    if (shape == CropShape.banner || jpegSource) {
      final raw = await pic.toByteData(format: ui.ImageByteFormat.rawRgba);
      final im = img.Image.fromBytes(width: pic.width, height: pic.height, bytes: raw!.buffer, numChannels: 4, order: img.ChannelOrder.rgba);
      final jpg = img.encodeJpg(im, quality: 86);
      return CroppedImage(jpg, shape == CropShape.banner ? 'capa.jpg' : 'avatar.jpg');
    }
    final png = await pic.toByteData(format: ui.ImageByteFormat.png);
    return CroppedImage(png!.buffer.asUint8List(), 'avatar.png');
  } finally {
    pic.dispose();
  }
}

class _CropPage extends StatefulWidget {
  final ui.Image image;
  final CropShape shape;
  final bool jpegSource;
  const _CropPage({required this.image, required this.shape, required this.jpegSource});
  @override
  State<_CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<_CropPage> {
  CropFrame? frame;
  double _startScale = 1;
  Offset _startFocus = Offset.zero;
  Offset _startOffset = Offset.zero;
  bool busy = false;

  bool get avatar => widget.shape == CropShape.avatar;

  @override
  void dispose() {
    widget.image.dispose();
    super.dispose();
  }

  CropFrame _frameFor(Size view) {
    final f = frame;
    if (f != null && f.view == view) return f;
    final n = CropFrame(view: view, image: Size(widget.image.width.toDouble(), widget.image.height.toDouble()));
    if (f == null) {
      n.reset();
      // a barra de zoom depende do enquadramento: redesenha quando ele existir
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    } else {
      // a janela mudou de tamanho (girou o celular): mantém o enquadramento parecido
      n.turns = f.turns;
      n.scale = f.scale * view.width / f.view.width;
      n.offset = f.offset * (view.width / f.view.width);
      n.clamp();
    }
    return frame = n;
  }

  Future<void> _apply() async {
    final f = frame;
    if (f == null || busy) return;
    setState(() => busy = true);
    try {
      final r = await renderCrop(widget.image, f, widget.shape, jpegSource: widget.jpegSource);
      if (mounted) Navigator.pop(context, r);
    } catch (_) {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconButton(tooltip: 'Cancelar', onPressed: busy ? null : () => Navigator.pop(context), icon: const Icon(Icons.close_rounded)),
          const SizedBox(width: 4),
          Expanded(
            child: Text(avatar ? 'Ajustar foto' : 'Ajustar capa', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
          IconButton(
            tooltip: 'Girar',
            onPressed: busy ? null : () => setState(() => frame?.rotate()),
            icon: const Icon(Icons.rotate_90_degrees_cw_rounded),
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          'Arraste para mover e use dois dedos (ou a rodinha do mouse) para aproximar.',
          style: const TextStyle(color: P.textMuted, fontSize: 13),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        Flexible(
          child: LayoutBuilder(builder: (context, c) {
            // janela do recorte, com uma margem em volta para ver o que fica de fora
            const margin = 22.0;
            final maxW = math.min(c.maxWidth, 520.0) - margin * 2;
            final view = avatar ? Size.square(math.min(maxW, 300)) : Size(maxW, maxW / 3);
            final f = _frameFor(view);
            final area = Size(view.width + margin * 2, view.height + margin * 2);
            // no PC (janela) fica do tamanho do conteúdo; no celular, centralizado na tela
            return Center(
              heightFactor: isWide(context) ? 1 : null,
              child: Listener(
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent) {
                    setState(() => f.zoomTo(f.scale * (e.scrollDelta.dy > 0 ? 0.9 : 1.1), e.localPosition - const Offset(margin, margin)));
                  }
                },
                child: GestureDetector(
                  onScaleStart: (d) {
                    _startScale = f.scale;
                    _startFocus = d.localFocalPoint - const Offset(margin, margin);
                    _startOffset = f.offset;
                  },
                  onScaleUpdate: (d) => setState(() {
                    final focus = d.localFocalPoint - const Offset(margin, margin);
                    // ponto da imagem que estava sob os dedos no começo
                    final p = (_startFocus - _startOffset) / _startScale;
                    f.scale = (_startScale * d.scale).clamp(f.minScale, f.maxScale);
                    f.offset = focus - p * f.scale;
                    f.clamp();
                  }),
                  onDoubleTap: () => setState(f.reset),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox.fromSize(
                      size: area,
                      child: CustomPaint(painter: _CropPainter(widget.image, f, avatar: avatar, margin: margin)),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 10),
        if (frame != null)
          Row(children: [
            const Icon(Icons.photo_size_select_small_rounded, size: 18, color: P.textFaint),
            Expanded(
              child: Slider(
                value: ((frame!.scale - frame!.minScale) / (frame!.maxScale - frame!.minScale)).clamp(0.0, 1.0),
                onChanged: (v) => setState(() {
                  final f = frame!;
                  f.zoomTo(f.minScale + v * (f.maxScale - f.minScale), Offset(f.view.width / 2, f.view.height / 2));
                }),
              ),
            ),
            const Icon(Icons.photo_size_select_large_rounded, size: 22, color: P.textFaint),
          ]),
        const SizedBox(height: 8),
        Row(children: [
          TextButton(onPressed: busy ? null : () => setState(() => frame?.reset()), child: const Text('Recomeçar', style: TextStyle(color: P.textMuted))),
          const Spacer(),
          TextButton(onPressed: busy ? null : () => Navigator.pop(context), child: const Text('Cancelar', style: TextStyle(color: P.textMuted))),
          const SizedBox(width: 6),
          FilledButton(onPressed: busy ? null : _apply, child: Text(busy ? 'Preparando...' : 'Aplicar')),
        ]),
      ]),
    );
  }
}

class _CropPainter extends CustomPainter {
  final ui.Image image;
  final CropFrame frame;
  final bool avatar;
  final double margin;
  // guardados para saber quando redesenhar
  final double scale;
  final Offset offset;
  final int turns;
  _CropPainter(this.image, this.frame, {required this.avatar, required this.margin})
      : scale = frame.scale,
        offset = frame.offset,
        turns = frame.turns;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = P.bg0);
    canvas.save();
    canvas.translate(margin, margin);
    frame.paint(canvas, image);
    canvas.restore();
    // escurece o que fica de fora e marca a janela
    final window = Rect.fromLTWH(margin, margin, frame.view.width, frame.view.height);
    final hole = Path();
    if (avatar) {
      hole.addOval(window);
    } else {
      hole.addRRect(RRect.fromRectAndRadius(window, const Radius.circular(10)));
    }
    final mask = Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), hole);
    canvas.drawPath(mask, Paint()..color = Colors.black.withValues(alpha: 0.62));
    canvas.drawPath(
      hole,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) => old.scale != scale || old.offset != offset || old.turns != turns || old.image != image;
}
