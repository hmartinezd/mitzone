import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

Future<Uint8List> encodeProfileImage(
  File source, {
  int maxEdge = 1200,
  int maxBytes = 1536 * 1024,
}) async {
  if (await source.length() > 8 * 1024 * 1024) {
    throw const FormatException('Image is too large');
  }
  final original = await source.readAsBytes();
  for (final limit in [maxEdge, maxEdge * 3 ~/ 4, maxEdge ~/ 2]) {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(original),
      getTargetSize: (width, height) {
        if (width * height > 20 * 1000 * 1000) {
          throw const FormatException('Image dimensions are too large');
        }
        final scale = math.min(1.0, limit / math.max(width, height));
        return ui.TargetImageSize(
          width: math.max(1, (width * scale).round()),
          height: math.max(1, (height * scale).round()),
        );
      },
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        if (png == null) continue;
        final pixels = _pixelChunks(png);
        if (pixels.lengthInBytes <= maxBytes) return pixels;
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }
  throw const FormatException('Image could not be compressed');
}

// The engine re-encodes decoded pixels. Keep only the structural PNG chunks
// so the server can reject metadata chunks even from a modified client.
Uint8List _pixelChunks(ByteData png) {
  final bytes = png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  final output = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, 8));
  for (var pos = 8; pos <= bytes.length - 12;) {
    final length = png.getUint32(pos);
    final end = pos + length + 12;
    if (end > bytes.length) throw const FormatException('Invalid image');
    final tag = png.getUint32(pos + 4);
    if (tag == 0x49484452 || tag == 0x49444154 || tag == 0x49454e44) {
      output.add(Uint8List.sublistView(bytes, pos, end));
    }
    if (tag == 0x49454e44) return output.takeBytes();
    pos = end;
  }
  throw const FormatException('Invalid image');
}
