import 'dart:io';

/// Covers saved beside downloaded songs, so they also show offline. Known by
/// their address without the size, since the same cover is asked for in many.
class OfflineCovers {
  OfflineCovers._();

  static final _files = <String, String>{};

  static String _key(String url) => url.replaceFirst(RegExp(r'=(w\d+-h\d+|s\d+).*$'), '');

  static void add(String? url, String path) {
    if (url != null && url.isNotEmpty) _files[_key(url)] = path;
  }

  static File? of(String? url) {
    final path = url == null ? null : _files[_key(url)];
    return path == null ? null : File(path);
  }
}
