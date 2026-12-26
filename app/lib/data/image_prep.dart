import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'models.dart';

const fullMaxPx = 1600;
const thumbMaxPx = 400;

/// Zmenší fotku na JPEG 1600 px + náhled 400 px a otočí ji podle EXIF.
/// Běží v samostatném vlákně, aby se UI nezaseklo. Vrací null, když obrázek nejde načíst.
Future<PreparedPhoto?> preparePhoto(Uint8List bytes) => compute(_prepare, bytes);

PreparedPhoto? _prepare(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final src = img.bakeOrientation(decoded);
  return PreparedPhoto(_shrink(src, fullMaxPx, 82), _shrink(src, thumbMaxPx, 72));
}

Uint8List _shrink(img.Image src, int max, int quality) {
  final longest = src.width > src.height ? src.width : src.height;
  final out = longest <= max
      ? src
      : (src.width >= src.height
          ? img.copyResize(src, width: max, interpolation: img.Interpolation.average)
          : img.copyResize(src, height: max, interpolation: img.Interpolation.average));
  return img.encodeJpg(out, quality: quality);
}
