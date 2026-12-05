import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Recorta a imagem no centro (quadrado) e reduz para [size]x[size] em PNG.
/// Deixa fotos de perfil e ícones de sala leves (~50–150 KB).
Future<Uint8List> squareThumbnail(Uint8List bytes, {int size = 256}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  final desc = await ui.ImageDescriptor.encoded(buffer);
  final w = desc.width, h = desc.height;
  // Decodifica já reduzida (o lado menor fica com `size`) para gastar pouca memória.
  final scale = size / (w < h ? w : h);
  final codec = await desc.instantiateCodec(
    targetWidth: scale < 1 ? (w * scale).round() : w,
    targetHeight: scale < 1 ? (h * scale).round() : h,
  );
  final frame = await codec.getNextFrame();
  final img = frame.image;
  final side = img.width < img.height ? img.width : img.height;
  final src = Rect.fromLTWH((img.width - side) / 2, (img.height - side) / 2, side.toDouble(), side.toDouble());
  final out = side < size ? side : size;
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawImageRect(img, src, Rect.fromLTWH(0, 0, out.toDouble(), out.toDouble()), Paint()..filterQuality = FilterQuality.high);
  final result = await recorder.endRecording().toImage(out, out);
  final data = await result.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  result.dispose();
  codec.dispose();
  desc.dispose();
  buffer.dispose();
  return data!.buffer.asUint8List();
}
