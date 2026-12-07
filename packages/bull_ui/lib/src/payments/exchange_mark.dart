import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;

/// The Bull logo drawn in the seal of an Exchange order scene.
///
/// The logo asset (`bb-logo-white-splash.png`, unchanged) is near-white on a
/// pure red field: the green channel is the coverage of the bull, so the field
/// is keyed out and the image cropped to the bull. The logo is never redrawn.
Future<ui.Image?> loadExchangeMark() => _mark ??= _load();

Future<ui.Image?>? _mark;

const _asset = 'packages/bull_ui/assets/bull_exchange_mark.png';

Future<ui.Image?> _load() async {
  try {
    final data = await rootBundle.load(_asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final source = (await codec.getNextFrame()).image;
    final bytes = await source.toByteData();
    if (bytes == null) return null;
    final width = source.width, height = source.height;
    final pixels = bytes.buffer.asUint8List().sublist(0);
    var left = width, top = height, right = 0, bottom = 0;
    for (var i = 0; i < pixels.length; i += 4) {
      final alpha = ((pixels[i + 1] - 10) * 255 / 234).round().clamp(0, 255);
      // Premultiplied near-white.
      final value = (242 * alpha / 255).round();
      pixels[i] = pixels[i + 1] = pixels[i + 2] = value;
      pixels[i + 3] = alpha;
      if (alpha > 40) {
        final index = i ~/ 4, x = index % width, y = index ~/ width;
        if (x < left) left = x;
        if (x > right) right = x;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
    }
    if (right < left || bottom < top) return null;
    final keyed = await _decode(pixels, width, height);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImage(
      keyed,
      ui.Offset(-left.toDouble(), -top.toDouble()),
      ui.Paint(),
    );
    return await recorder.endRecording().toImage(
      right - left + 1,
      bottom - top + 1,
    );
  } on Object {
    return null;
  }
}

Future<ui.Image> _decode(Uint8List pixels, int width, int height) {
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    done.complete,
  );
  return done.future;
}
