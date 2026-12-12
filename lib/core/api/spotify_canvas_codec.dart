import 'dart:convert';
import 'dart:typed_data';

/// Pure helpers for Spotify Canvas GraphQL and Protobuf payloads.
class SpotifyCanvasCodec {
  SpotifyCanvasCodec._();

  static String? parseGraphqlUrl(Map<String, dynamic> root) {
    final data = root['data'];
    if (data is! Map) return null;
    final union = data['trackUnion'];
    if (union is! Map) return null;
    final canvas = union['canvas'];
    if (canvas is! Map) return null;

    for (final key in const ['url', 'videoUrl', 'canvasUrl']) {
      final value = canvas[key]?.toString().trim() ?? '';
      if (isTrustedCanvasUrl(value)) return value;
    }
    return null;
  }

  static Uint8List encodeCanvazRequest(String trackId) {
    final clean = trackId.replaceFirst('spotify:track:', '').trim();
    final uriBytes = utf8.encode('spotify:track:$clean');

    // Entity { string entity_uri = 1; } -> field 1, wire type 2 (0x0A)
    final entity = BytesBuilder(copy: false)
      ..addByte(0x0A)
      ..add(_encodeVarint(uriBytes.length))
      ..add(uriBytes);
    final entityBytes = entity.takeBytes();

    // EntityCanvazRequest { repeated Entity entities = 1; }
    final req = BytesBuilder(copy: false)
      ..addByte(0x0A)
      ..add(_encodeVarint(entityBytes.length))
      ..add(entityBytes);
    return req.takeBytes();
  }

  /// Extracts the first trusted Canvas video URL from a protobuf `EntityCanvazResponse`.
  static String? decodeCanvazResponseUrl(Uint8List bytes) {
    if (bytes.isEmpty) return null;
    var i = 0;
    while (i < bytes.length) {
      final tagRes = _readVarint(bytes, i);
      if (tagRes == null) break;
      final tag = tagRes.$1;
      i = tagRes.$2;
      final wireType = tag & 0x07;
      switch (wireType) {
        case 0:
          final v = _readVarint(bytes, i);
          if (v == null) return null;
          i = v.$2;
        case 1:
          i += 8;
        case 2:
          final lenRes = _readVarint(bytes, i);
          if (lenRes == null) return null;
          final len = lenRes.$1;
          i = lenRes.$2;
          if (len < 0 || i + len > bytes.length) return null;
          final slice = Uint8List.sublistView(bytes, i, i + len);
          i += len;

          final asText = _tryUtf8(slice);
          if (asText != null && isTrustedCanvasUrl(asText)) {
            return asText;
          }
          if (slice.isNotEmpty) {
            final nested = decodeCanvazResponseUrl(slice);
            if (nested != null) return nested;
          }
        case 5:
          i += 4;
        default:
          return null;
      }
    }
    return null;
  }

  static bool isTrustedCanvasUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty) {
      return false;
    }
    final host = uri.host.toLowerCase();
    final isSpotifyHost = host == 'canvaz.scdn.co' ||
        host.endsWith('.scdn.co') ||
        host.endsWith('.spotifycdn.com');
    if (!isSpotifyHost) return false;
    return url.contains('.mp4') || host.startsWith('canvaz.');
  }

  static Uint8List _encodeVarint(int value) {
    final out = <int>[];
    var v = value;
    while ((v & ~0x7F) != 0) {
      out.add((v & 0x7F) | 0x80);
      v >>= 7;
    }
    out.add(v & 0x7F);
    return Uint8List.fromList(out);
  }

  static (int, int)? _readVarint(Uint8List bytes, int start) {
    var result = 0;
    var shift = 0;
    var idx = start;
    while (idx < bytes.length) {
      final b = bytes[idx++];
      result |= (b & 0x7F) << shift;
      if ((b & 0x80) == 0) return (result, idx);
      shift += 7;
      if (shift >= 35) return null;
    }
    return null;
  }

  static String? _tryUtf8(Uint8List bytes) {
    try {
      final s = utf8.decode(bytes);
      return s.startsWith('https://') ? s : null;
    } catch (_) {
      return null;
    }
  }
}
