import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'sonar_models.dart';
import 'sonar_wire.dart';

/// Saved Sonar chats: one JSON file per chat in the app's documents folder
/// (`sonar/chats/<id>.json`).
class SonarStore {
  final Future<Directory> Function() _dir;

  SonarStore(this._dir);

  SonarStore.at(Directory dir) : _dir = (() async => dir);

  static final instance = SonarStore(() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/sonar/chats');
  });

  Future<Directory> _folder() async {
    final d = await _dir();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  Future<File> _file(String id) async => File('${(await _folder()).path}/$id.json');

  Future<List<SonarChat>> loadAll() async {
    final d = await _folder();
    final chats = <SonarChat>[];
    await for (final f in d.list()) {
      if (f is! File || !f.path.endsWith('.json')) continue;
      try {
        final chat = SonarChat.fromJson(jsonDecode(await f.readAsString()));
        if (chat != null) chats.add(chat);
      } catch (_) {}
    }
    chats.sort((a, b) => b.updated.compareTo(a.updated));
    return chats;
  }

  Future<void> save(SonarChat chat) async {
    final f = await _file(chat.id);
    // Written next to it, then moved over, so a crash never leaves half a
    // chat behind.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(chat.toJson()), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> delete(String id) async {
    final f = await _file(id);
    if (await f.exists()) await f.delete();
  }

  Future<void> deleteAll() async {
    final d = await _folder();
    await for (final f in d.list()) {
      if (f is File) await f.delete();
    }
  }

  Future<void> import(List<SonarChat> chats) async {
    for (final c in chats) {
      await save(c);
    }
  }
}

/// Images the user sent to Sonar, one file each in the app's documents
/// folder (`sonar/images/<name>`). Messages keep only the file name. They
/// are not part of backups.
class SonarImageStore {
  final Future<Directory> Function() _dir;

  SonarImageStore(this._dir);

  SonarImageStore.at(Directory dir) : _dir = (() async => dir);

  static final instance = SonarImageStore(() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/sonar/images');
  });

  static final _rand = Random();

  Future<Directory> folder() async {
    final d = await _dir();
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  /// Saves an image and returns its file name; null when it is not a
  /// format every provider reads (see [SonarImages.mimeOf]).
  Future<String?> save(Uint8List bytes) async {
    final mime = SonarImages.mimeOf(bytes);
    if (mime == null) return null;
    final name = '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
        '${_rand.nextInt(1 << 30).toRadixString(36)}.${SonarImages.extOf(mime)}';
    await File('${(await folder()).path}/$name').writeAsBytes(bytes, flush: true);
    return name;
  }

  Future<File> file(String name) async => File('${(await folder()).path}/$name');

  Future<SonarImage?> read(String name) async {
    try {
      final f = await file(name);
      if (!await f.exists()) return null;
      return SonarImage(SonarImages.mimeOfName(name), base64Encode(await f.readAsBytes()));
    } catch (_) {
      return null;
    }
  }

  Future<void> delete(Iterable<String> names) async {
    for (final n in names) {
      try {
        final f = await file(n);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<void> deleteAll() async {
    final d = await folder();
    await for (final f in d.list()) {
      if (f is File) await f.delete();
    }
  }
}
