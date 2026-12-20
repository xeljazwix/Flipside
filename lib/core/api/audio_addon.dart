import 'dart:convert';

import 'jiosaavn_parser.dart';

/// One quality choice advertised by an HTTP audio add-on's `manifest.json`.
class AddonQualityOption {
  final String label;
  final String value;

  const AddonQualityOption({required this.label, required this.value});

  Map<String, dynamic> toJson() => {'label': label, 'value': value};

  static AddonQualityOption? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final value = raw['value']?.toString().trim() ?? '';
    if (value.isEmpty) return null;
    final label = raw['label']?.toString().trim();
    return AddonQualityOption(
      label: (label != null && label.isNotEmpty) ? label : value,
      value: value,
    );
  }
}

/// A user-configured HTTP audio add-on following the open manifest protocol:
/// `GET /manifest.json`, `GET /search?q=...`, `GET /stream/{id}`.
///
/// Flipside ships no built-in add-on hosts; every entry is added by the user.
class AudioAddon {
  final String id;
  final String name;
  final String description;
  final String version;
  final String manifestUrl;
  final String baseUrl;
  final String qualityKey;
  final String? selectedQuality;
  final List<AddonQualityOption> qualityOptions;

  /// Non-quality defaults declared by the manifest, forwarded on every request
  /// so servers relying on optional settings keep working.
  final Map<String, String> defaultParams;

  final bool allowDownloads;
  final bool enabled;

  const AudioAddon({
    required this.id,
    required this.name,
    this.description = '',
    this.version = '',
    required this.manifestUrl,
    required this.baseUrl,
    this.qualityKey = 'quality',
    this.selectedQuality,
    this.qualityOptions = const [],
    this.defaultParams = const {},
    this.allowDownloads = true,
    this.enabled = true,
  });

  String get sourceId => 'addon:$id';

  String get selectedQualityLabel {
    final chosen = selectedQuality;
    if (chosen == null || chosen.isEmpty) return 'Default';
    for (final opt in qualityOptions) {
      if (opt.value == chosen) return opt.label;
    }
    return chosen;
  }

  /// Strips the path so secret URL tokens never show up in Settings.
  String get hostLabel {
    final uri = Uri.tryParse(manifestUrl);
    if (uri == null || uri.host.isEmpty) return manifestUrl;
    return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
  }

  Map<String, String> get queryParams => {
        ...defaultParams,
        if (selectedQuality != null && selectedQuality!.isNotEmpty)
          qualityKey: selectedQuality!,
      };

  AudioAddon copyWith({
    String? id,
    String? name,
    String? description,
    String? version,
    String? manifestUrl,
    String? baseUrl,
    String? qualityKey,
    String? selectedQuality,
    List<AddonQualityOption>? qualityOptions,
    Map<String, String>? defaultParams,
    bool? allowDownloads,
    bool? enabled,
  }) =>
      AudioAddon(
        id: id ?? this.id,
        name: name ?? this.name,
        description: description ?? this.description,
        version: version ?? this.version,
        manifestUrl: manifestUrl ?? this.manifestUrl,
        baseUrl: baseUrl ?? this.baseUrl,
        qualityKey: qualityKey ?? this.qualityKey,
        selectedQuality: selectedQuality ?? this.selectedQuality,
        qualityOptions: qualityOptions ?? this.qualityOptions,
        defaultParams: defaultParams ?? this.defaultParams,
        allowDownloads: allowDownloads ?? this.allowDownloads,
        enabled: enabled ?? this.enabled,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'version': version,
        'manifestUrl': manifestUrl,
        'baseUrl': baseUrl,
        'qualityKey': qualityKey,
        'selectedQuality': selectedQuality,
        'qualityOptions': [for (final o in qualityOptions) o.toJson()],
        'defaultParams': defaultParams,
        'allowDownloads': allowDownloads,
        'enabled': enabled,
      };

  static AudioAddon? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final name = raw['name']?.toString().trim() ?? '';
    final manifestUrl = raw['manifestUrl']?.toString().trim() ?? '';
    final baseUrl = raw['baseUrl']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty || manifestUrl.isEmpty || baseUrl.isEmpty) {
      return null;
    }
    final opts = <AddonQualityOption>[
      for (final o in (raw['qualityOptions'] as List? ?? const []))
        ?AddonQualityOption.fromJson(o),
    ];
    final params = <String, String>{};
    final rawParams = raw['defaultParams'];
    if (rawParams is Map) {
      for (final e in rawParams.entries) {
        final k = e.key?.toString().trim() ?? '';
        final v = e.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) params[k] = v;
      }
    }
    return AudioAddon(
      id: id,
      name: name,
      description: raw['description']?.toString().trim() ?? '',
      version: raw['version']?.toString().trim() ?? '',
      manifestUrl: manifestUrl,
      baseUrl: baseUrl,
      qualityKey: raw['qualityKey']?.toString().trim().isNotEmpty == true
          ? raw['qualityKey'].toString().trim()
          : 'quality',
      selectedQuality: raw['selectedQuality']?.toString().trim(),
      qualityOptions: opts,
      defaultParams: params,
      allowDownloads: raw['allowDownloads'] != false,
      enabled: raw['enabled'] != false,
    );
  }

  static String encodeList(List<AudioAddon> list) =>
      jsonEncode([for (final a in list) a.toJson()]);

  static List<AudioAddon> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded) ?fromJson(item),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// One candidate track returned by an add-on's `GET /search` endpoint.
class AddonTrackCandidate {
  final String id;
  final String title;
  final List<String> artists;
  final String? album;
  final Duration? duration;
  final bool isExplicit;
  final String? format;

  const AddonTrackCandidate({
    required this.id,
    required this.title,
    required this.artists,
    this.album,
    this.duration,
    this.isExplicit = false,
    this.format,
  });

  String get artistDisplay => artists.join(', ');
}

/// Parsed response from an add-on's `GET /stream/{id}` JSON endpoint.
class AddonStreamPayload {
  final String url;
  final String? mimeType;
  final Map<String, String> headers;
  final int? bitrate;
  final int? bitDepth;
  final int? sampleRate;
  final String? format;
  final Duration? duration;

  const AddonStreamPayload({
    required this.url,
    this.mimeType,
    this.headers = const {},
    this.bitrate,
    this.bitDepth,
    this.sampleRate,
    this.format,
    this.duration,
  });
}

/// Pure parsing, URL normalization, source-priority normalization and track
/// matching for HTTP audio add-ons.
class AudioAddonParser {
  AudioAddonParser._();

  static const kSourceJioSaavn = 'jiosaavn';
  static const kSourceYouTube = 'youtube';

  /// Normalizes a user-entered manifest or base URL. Accepts `https://...`
  /// (and `http://` for local/LAN/Tailscale servers). Returns `(manifestUrl,
  /// baseUrl)` or null if invalid.
  static ({String manifestUrl, String baseUrl})? normalizeUrls(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('://')) trimmed = 'https://$trimmed';
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      return null;
    }

    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final String manifestPath;
    final String basePath;
    if (path.toLowerCase().endsWith('/manifest.json')) {
      manifestPath = path;
      basePath = path.substring(0, path.length - '/manifest.json'.length);
    } else {
      basePath = path;
      manifestPath = '$path/manifest.json';
    }

    final manifestUri = uri.replace(path: manifestPath).removeFragment();
    final baseUri = Uri(
      scheme: uri.scheme,
      userInfo: uri.userInfo.isEmpty ? null : uri.userInfo,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: basePath,
    );
    var baseStr = baseUri.toString();
    while (baseStr.endsWith('/')) {
      baseStr = baseStr.substring(0, baseStr.length - 1);
    }
    return (manifestUrl: manifestUri.toString(), baseUrl: baseStr);
  }

  /// Parses a `manifest.json` object into an [AudioAddon]. Throws a
  /// [FormatException] with a plain message when required fields or resources
  /// are missing.
  static AudioAddon parseManifest(
    Map<String, dynamic> root, {
    required String manifestUrl,
    required String baseUrl,
  }) {
    final id = root['id']?.toString().trim() ?? '';
    final name = root['name']?.toString().trim() ?? '';
    if (id.isEmpty || name.isEmpty) {
      throw const FormatException('Manifest is missing id or name');
    }

    final rawResources = root['resources'];
    if (rawResources is List && rawResources.isNotEmpty) {
      final names = <String>{};
      for (final r in rawResources) {
        if (r is String) {
          names.add(r.toLowerCase().trim());
        } else if (r is Map && r['name'] != null) {
          names.add(r['name'].toString().toLowerCase().trim());
        }
      }
      if (!names.contains('search') || !names.contains('stream')) {
        throw const FormatException('Manifest must support search and stream');
      }
    }

    var qualityKey = 'quality';
    String? defaultQuality;
    final qualityOptions = <AddonQualityOption>[];
    final defaultParams = <String, String>{};

    final rawSettings = root['settings'];
    if (rawSettings is List) {
      for (final entry in rawSettings) {
        if (entry is! Map) continue;
        final key = entry['key']?.toString().trim() ?? '';
        if (key.isEmpty) continue;
        final def = entry['default']?.toString().trim();
        final rawOpts = entry['options'];
        final isQuality = key.toLowerCase() == 'quality' ||
            (qualityOptions.isEmpty &&
                key.toLowerCase().contains('quality') &&
                rawOpts is List);
        if (isQuality) {
          qualityKey = key;
          if (def != null && def.isNotEmpty) defaultQuality = def;
          if (rawOpts is List) {
            for (final o in rawOpts) {
              if (o is String && o.trim().isNotEmpty) {
                qualityOptions.add(AddonQualityOption(label: o.trim(), value: o.trim()));
              } else {
                final parsed = AddonQualityOption.fromJson(o);
                if (parsed != null) qualityOptions.add(parsed);
              }
            }
          }
        } else if (def != null && def.isNotEmpty) {
          defaultParams[key] = def;
        }
      }
    }

    // Some manifests list qualities at top level (`qualities: [...]`).
    if (qualityOptions.isEmpty && root['qualities'] is List) {
      for (final o in root['qualities'] as List) {
        if (o is String && o.trim().isNotEmpty) {
          qualityOptions.add(AddonQualityOption(label: o.trim(), value: o.trim()));
        } else {
          final parsed = AddonQualityOption.fromJson(o);
          if (parsed != null) qualityOptions.add(parsed);
        }
      }
    }

    if ((defaultQuality == null || defaultQuality.isEmpty) &&
        qualityOptions.isNotEmpty) {
      // Prefer a lossless/flac option by default when advertised.
      final lossless = qualityOptions.where((o) {
        final v = '${o.value} ${o.label}'.toLowerCase();
        return v.contains('lossless') || v.contains('flac') || v.contains('hi_res') || v.contains('best');
      }).firstOrNull;
      defaultQuality = (lossless ?? qualityOptions.first).value;
    }

    final allowDl = root['allowDownloads'];
    final allowDownloads = switch (allowDl) {
      bool b => b,
      num n => n != 0,
      String s => s.toLowerCase() != 'false' && s != '0',
      _ => true,
    };

    return AudioAddon(
      id: id,
      name: name,
      description: root['description']?.toString().trim() ?? '',
      version: root['version']?.toString().trim() ?? '',
      manifestUrl: manifestUrl,
      baseUrl: baseUrl,
      qualityKey: qualityKey,
      selectedQuality: defaultQuality,
      qualityOptions: qualityOptions,
      defaultParams: defaultParams,
      allowDownloads: allowDownloads,
      enabled: true,
    );
  }

  /// Parses a `/search` JSON payload into candidates.
  static List<AddonTrackCandidate> parseSearchResults(Object? root) {
    final List? list;
    if (root is List) {
      list = root;
    } else if (root is Map) {
      final candidate = root['tracks'] ?? root['results'] ?? root['items'] ?? root['data'];
      list = candidate is List
          ? candidate
          : (candidate is Map ? (candidate['items'] ?? candidate['tracks']) as List? : null);
    } else {
      list = null;
    }
    if (list == null) return const [];

    final out = <AddonTrackCandidate>[];
    for (final raw in list) {
      if (raw is! Map) continue;
      final id = (raw['id'] ?? raw['trackId'])?.toString().trim() ?? '';
      final title = (raw['title'] ?? raw['name'])?.toString().trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      final artists = _extractArtists(raw);
      final duration = _parseDuration(raw['duration'] ?? raw['durationMs'] ?? raw['duration_ms']);
      final explicit = raw['explicit'] == true ||
          raw['isExplicit'] == true ||
          raw['explicit']?.toString() == '1';
      final format = (raw['format'] ?? raw['codec'] ?? raw['quality'])?.toString().trim();

      String? album;
      final rawAlbum = raw['album'];
      if (rawAlbum is String && rawAlbum.trim().isNotEmpty) {
        album = rawAlbum.trim();
      } else if (rawAlbum is Map && rawAlbum['title'] != null) {
        album = rawAlbum['title'].toString().trim();
      }

      out.add(AddonTrackCandidate(
        id: id,
        title: title,
        artists: artists,
        album: album,
        duration: duration,
        isExplicit: explicit,
        format: (format != null && format.isNotEmpty) ? format : null,
      ));
    }
    return out;
  }

  static List<String> _extractArtists(Map raw) {
    final seen = <String>{};
    final out = <String>[];
    void add(Object? v) {
      final s = v?.toString().trim() ?? '';
      if (s.isEmpty) return;
      if (seen.add(s.toLowerCase())) out.add(s);
    }

    for (final key in const ['artistNames', 'artists']) {
      final v = raw[key];
      if (v is List) {
        for (final item in v) {
          if (item is String) {
            add(item);
          } else if (item is Map) {
            add(item['name'] ?? item['title']);
          }
        }
      }
    }
    if (out.isEmpty) {
      final single = raw['artist'];
      if (single is Map) {
        add(single['name'] ?? single['title']);
      } else if (single is String && single.trim().isNotEmpty) {
        for (final part in single.split(RegExp(r'\s*(?:,|&|feat\.?|ft\.?)\s*', caseSensitive: false))) {
          add(part);
        }
      }
    }
    return out;
  }

  static Duration? _parseDuration(Object? raw) {
    if (raw == null) return null;
    final n = raw is num ? raw.toDouble() : double.tryParse(raw.toString().trim());
    if (n == null || n <= 0) return null;
    // Values > 36000 are almost certainly milliseconds (10+ hours in seconds).
    if (n > 36000) return Duration(milliseconds: n.round());
    return Duration(milliseconds: (n * 1000).round());
  }

  /// Parses a JSON response from `GET /stream/{id}`. Returns null if encrypted
  /// or no valid HTTP(S) media URL is present.
  static AddonStreamPayload? parseStreamResponse(Object? root) {
    if (root is! Map) return null;
    Map target = root;
    if (target['url'] == null && target['streamUrl'] == null) {
      if (target['stream'] is Map) {
        target = target['stream'] as Map;
      } else if (target['data'] is Map) {
        target = target['data'] as Map;
      } else if (target['streams'] is List && (target['streams'] as List).isNotEmpty) {
        final first = (target['streams'] as List).first;
        if (first is Map) target = first;
      }
    }
    if (target['encrypted'] == true) return null;
    final url = (target['url'] ?? target['streamUrl'])?.toString().trim() ?? '';
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) {
      return null;
    }

    final headers = <String, String>{};
    final rawHeaders = target['headers'];
    if (rawHeaders is Map) {
      for (final e in rawHeaders.entries) {
        final k = e.key?.toString().trim() ?? '';
        final v = e.value?.toString().trim() ?? '';
        if (k.isNotEmpty && v.isNotEmpty) headers[k] = v;
      }
    }

    int? intField(List<String> keys) {
      for (final k in keys) {
        final v = target[k];
        if (v is num && v > 0) return v.round();
        final parsed = int.tryParse(v?.toString() ?? '');
        if (parsed != null && parsed > 0) return parsed;
      }
      return null;
    }

    var bitrate = intField(const ['bitrate', 'bitrateBps', 'bps']);
    if (bitrate != null && bitrate > 0 && bitrate < 10000) {
      // Reported in kbps rather than bps.
      bitrate = bitrate * 1000;
    } else if (bitrate == null) {
      final kbps = intField(const ['kbps', 'bitrateKbps']);
      if (kbps != null) bitrate = kbps * 1000;
    }

    return AddonStreamPayload(
      url: url,
      mimeType: (target['mimeType'] ?? target['contentType'] ?? target['mime'])
          ?.toString()
          .trim(),
      headers: headers,
      bitrate: bitrate,
      bitDepth: intField(const ['bitDepth', 'bit_depth', 'bitsPerSample']),
      sampleRate: intField(const ['sampleRate', 'sample_rate']),
      format: (target['format'] ?? target['codec'])?.toString().trim(),
      duration: _parseDuration(target['duration'] ?? target['durationMs']),
    );
  }

  /// Picks the highest-scoring candidate matching the requested track, reusing
  /// the same strict title/artist/duration/explicit scoring as JioSaavn.
  static AddonTrackCandidate? pickBest(
    List<AddonTrackCandidate> candidates, {
    required String wantedTitle,
    List<String> wantedArtists = const [],
    Duration? wantedDuration,
    bool explicit = true,
  }) {
    AddonTrackCandidate? best;
    var bestScore = JioSaavnMatcher.minScore - 1;
    var bestExplicit = false;

    for (final c in candidates) {
      if (!explicit && c.isExplicit) continue;
      final proxy = JioSaavnCandidate(
        id: c.id,
        title: c.title,
        artists: c.artists,
        album: c.album,
        duration: c.duration,
        encryptedMediaUrl: 'x',
        isExplicit: c.isExplicit,
      );
      final s = JioSaavnMatcher.scoreCandidate(
        wantedTitle: wantedTitle,
        wantedArtists: wantedArtists,
        wantedDuration: wantedDuration,
        candidate: proxy,
      );
      if (s < JioSaavnMatcher.minScore) continue;
      final better = explicit && c.isExplicit != bestExplicit
          ? c.isExplicit
          : s > bestScore;
      if (best == null || better) {
        bestScore = s;
        best = c;
        bestExplicit = c.isExplicit;
      }
    }
    return best;
  }

  /// Normalizes the persisted audio source priority list against the currently
  /// installed [addons], keeping user order, dropping removed add-ons, and
  /// ensuring built-in sources (`jiosaavn`, `youtube`) are present once.
  static List<String> normalizeOrder(
    List<String> saved,
    List<AudioAddon> addons,
  ) {
    final valid = <String>{
      for (final a in addons) a.sourceId,
      kSourceJioSaavn,
      kSourceYouTube,
    };
    final out = <String>[];
    final seen = <String>{};
    for (final id in saved) {
      if (valid.contains(id) && seen.add(id)) out.add(id);
    }
    // Newly added add-ons go at the top before built-ins so lossless sources
    // are preferred until the user drags them elsewhere.
    final missingAddons = [
      for (final a in addons)
        if (seen.add(a.sourceId)) a.sourceId,
    ];
    if (missingAddons.isNotEmpty) {
      out.insertAll(0, missingAddons);
    }
    if (seen.add(kSourceJioSaavn)) {
      final ytIndex = out.indexOf(kSourceYouTube);
      if (ytIndex >= 0) {
        out.insert(ytIndex, kSourceJioSaavn);
      } else {
        out.add(kSourceJioSaavn);
      }
    }
    if (seen.add(kSourceYouTube)) {
      out.add(kSourceYouTube);
    }
    return out;
  }

  /// Reorders [order] using `ReorderableListView.onReorderItem` semantics
  /// (where [newIndex] is already the target index after removal).
  static List<String> reorder(List<String> order, int oldIndex, int newIndex) {
    if (order.isEmpty) return order;
    final from = oldIndex.clamp(0, order.length - 1);
    final to = newIndex.clamp(0, order.length - 1);
    final list = [...order];
    list.insert(to, list.removeAt(from));
    return list;
  }
}
