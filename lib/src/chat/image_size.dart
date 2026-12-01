import 'dart:typed_data';

/// The longest side a header is read as: no larger one can fit the pixel limit
/// with a side of any length, and the product of two never overflows.
const _side = 1 << 24;

/// What a header claims when a side alone is too long: over every limit.
const _over = 1 << 60;

/// How many pixels the header of a PNG, GIF, JPEG or WebP claims, or null for
/// any other format or a header that is cut short. Only the header is read, so
/// a small file cannot claim a picture that takes gigabytes to decode.
///
/// The app's one image size check: a remote tool image and an inline MCP image
/// both refuse a payload it cannot read or that claims more pixels than the
/// caller's cap.
int? claimedPixels(Uint8List b) {
  int be16(int i) => b[i] << 8 | b[i + 1];
  int be32(int i) => be16(i) << 16 | be16(i + 2);
  int le16(int i) => b[i] | b[i + 1] << 8;
  int le24(int i) => le16(i) | b[i + 2] << 16;
  final n = b.length;
  if (n >= 24 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E) {
    final width = be32(16);
    final height = be32(20);
    // Past this a side alone is over any limit, and the product could wrap.
    return width > _side || height > _side ? _over : width * height;
  }
  if (n >= 10 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return le16(6) * le16(8);
  }
  if (n >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var i = 2;
    while (i + 9 < n) {
      if (b[i] != 0xFF) {
        i++;
        continue;
      }
      final marker = b[i + 1];
      if (marker == 0xFF) {
        i++;
      } else if (marker == 0xD8 ||
          marker == 0x01 ||
          (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
      } else if (marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC) {
        return be16(i + 5) * be16(i + 7);
      } else {
        i += 2 + be16(i + 2);
      }
    }
    return null;
  }
  if (n >= 30 && b[0] == 0x52 && b[8] == 0x57 && b[9] == 0x45) {
    final kind = String.fromCharCodes(b.sublist(12, 16));
    if (kind == 'VP8 ') return (le16(26) & 0x3fff) * (le16(28) & 0x3fff);
    if (kind == 'VP8L') {
      final width = 1 + ((b[22] & 0x3f) << 8 | b[21]);
      final height =
          1 + ((b[24] & 0x0f) << 10 | b[23] << 2 | (b[22] & 0xc0) >> 6);
      return width * height;
    }
    if (kind == 'VP8X') return (1 + le24(24)) * (1 + le24(27));
  }
  return null;
}
