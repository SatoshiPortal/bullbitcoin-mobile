import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;

/// The Bull logo drawn in the seal of an Exchange order scene.
///
/// The logo is this package's copy of the splash logo (unchanged): near-white
/// on a pure red field, where the green channel is the coverage of
/// the bull. The field is keyed out and the image cropped to the bull. The
/// logo is never redrawn.
///
/// The seal draws the mark about 50 logical pixels wide, so the source is
/// decoded at [_decodeSize] pixels rather than at its full 768.
///
/// One image is shared by every scene for the life of the app: callers never
/// dispose it. A load that failed is not remembered, so the next scene tries
/// again.
Future<ui.Image?> loadExchangeMark({AssetBundle? bundle}) {
  final pending = _mark ??= _load(bundle ?? rootBundle);
  return pending.then((image) {
    if (image == null && identical(_mark, pending)) _mark = null;
    return image;
  });
}

/// Forgets the shared image so a test starts from a cold cache.
@visibleForTesting
void resetExchangeMark() => _mark = null;

Future<ui.Image?>? _mark;

/// Owned by this package, so the mark never depends on the host app's bundle.
const _asset = 'packages/bull_ui/assets/bull_exchange_mark.png';
const _decodeSize = 256;

Future<ui.Image?> _load(AssetBundle bundle) async {
  ui.Codec? codec;
  ui.Image? source;
  ui.Image? keyed;
  try {
    final data = await bundle.load(_asset);
    codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      targetWidth: _decodeSize,
      targetHeight: _decodeSize,
    );
    source = (await codec.getNextFrame()).image;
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
    keyed = await _decode(pixels, width, height);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImage(
      keyed,
      ui.Offset(-left.toDouble(), -top.toDouble()),
      ui.Paint(),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(right - left + 1, bottom - top + 1);
    } finally {
      picture.dispose();
    }
  } on Object {
    return null;
  } finally {
    // What this load made along the way; only the cropped image is kept.
    keyed?.dispose();
    source?.dispose();
    codec?.dispose();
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
