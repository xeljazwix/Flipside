/// Pure Dart parser for native FLAC `STREAMINFO` metadata headers.
///
/// Reads the first 42 bytes of a FLAC file (`fLaC` magic + 4-byte metadata
/// block header + 34-byte STREAMINFO block) so Flipside can report real bit
/// depth, sample rate, channel count and duration instead of guessing.
class FlacHeader {
  final int sampleRate;
  final int channels;
  final int bitDepth;
  final int totalSamples;

  const FlacHeader({
    required this.sampleRate,
    required this.channels,
    required this.bitDepth,
    required this.totalSamples,
  });

  Duration? get duration => sampleRate > 0 && totalSamples > 0
      ? Duration(milliseconds: (totalSamples * 1000 / sampleRate).round())
      : null;

  /// Approximate uncompressed PCM bitrate in bps (used only as a fallback
  /// when the server does not report a stream bitrate).
  int get pcmBitrate => sampleRate * channels * bitDepth;

  static FlacHeader? parse(List<int> bytes) {
    if (bytes.length < 42) return null;
    if (bytes[0] != 0x66 ||
        bytes[1] != 0x4C ||
        bytes[2] != 0x61 ||
        bytes[3] != 0x43) {
      return null;
    }
    final blockType = bytes[4] & 0x7F;
    final blockLen = (bytes[5] << 16) | (bytes[6] << 8) | bytes[7];
    if (blockType != 0 || blockLen < 34) return null;

    // Bytes 18..25 (offsets 10..17 inside STREAMINFO) pack:
    //   20 bits sampleRate
    //    3 bits (channels - 1)
    //    5 bits (bitDepth - 1)
    //   36 bits totalSamples
    final b18 = bytes[18] & 0xFF;
    final b19 = bytes[19] & 0xFF;
    final b20 = bytes[20] & 0xFF;
    final b21 = bytes[21] & 0xFF;
    final b22 = bytes[22] & 0xFF;
    final b23 = bytes[23] & 0xFF;
    final b24 = bytes[24] & 0xFF;
    final b25 = bytes[25] & 0xFF;

    final sampleRate = (b18 << 12) | (b19 << 4) | (b20 >> 4);
    final channels = ((b20 >> 1) & 0x07) + 1;
    final bitDepth = (((b20 & 0x01) << 4) | (b21 >> 4)) + 1;
    final totalSamples = ((b21 & 0x0F) * 0x100000000) +
        (b22 << 24) +
        (b23 << 16) +
        (b24 << 8) +
        b25;

    if (sampleRate <= 0 || channels <= 0 || bitDepth <= 0) return null;
    return FlacHeader(
      sampleRate: sampleRate,
      channels: channels,
      bitDepth: bitDepth,
      totalSamples: totalSamples,
    );
  }
}
