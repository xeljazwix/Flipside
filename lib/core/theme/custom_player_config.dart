import 'dart:convert';

enum VolumeBarStyle {
  neumorphic('Neumorphic'),
  slim('Slim'),
  ticks('Ticks');

  final String label;
  const VolumeBarStyle(this.label);
}

enum CustomPlayerBlock {
  topBar('Top bar'),
  artwork('Artwork'),
  titleInfo('Title & info'),
  seekBar('Seek bar'),
  controls('Controls'),
  volumeBar('Volume bar'),
  actionsBar('Actions & output'),
  inlineLyrics('Inline lyrics');

  final String label;
  const CustomPlayerBlock(this.label);
}

enum CustomArtworkStyle {
  rounded('Rounded'),
  vinyl('Vinyl'),
  fullBleed('Full bleed'),
  minimal('Minimal'),
  hidden('Hidden');

  final String label;
  const CustomArtworkStyle(this.label);
}

enum CustomControlsStyle {
  neumorphic('Neumorphic'),
  glass('Glass'),
  minimal('Minimal'),
  solid('Solid');

  final String label;
  const CustomControlsStyle(this.label);
}

enum CustomSeekStyle {
  followApp('App default'),
  neumorphic('Neumorphic'),
  line('Line'),
  squiggle('Squiggle');

  final String label;
  const CustomSeekStyle(this.label);
}

enum CustomActionsStyle {
  pill('Glass pill'),
  flat('Flat'),
  minimal('Compact');

  final String label;
  const CustomActionsStyle(this.label);
}

enum CustomBackdropStyle {
  followApp('App default'),
  blur('Blur'),
  gradient('Gradient'),
  solid('Solid');

  final String label;
  const CustomBackdropStyle(this.label);
}

enum CustomAlignment {
  left('Left'),
  center('Center');

  final String label;
  const CustomAlignment(this.label);
}

enum CustomDensity {
  airy('Airy'),
  balanced('Balanced'),
  compact('Compact');

  final String label;
  const CustomDensity(this.label);
}

class CustomPlayerPreset {
  final String id;
  final String name;
  final String description;
  final CustomPlayerConfig config;

  const CustomPlayerPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.config,
  });
}

/// Complete layout and visual configuration for the customizable player style.
class CustomPlayerConfig {
  final List<CustomPlayerBlock> blockOrder;
  final Set<CustomPlayerBlock> enabledBlocks;
  final CustomArtworkStyle artworkStyle;
  final CustomControlsStyle controlsStyle;
  final CustomSeekStyle seekStyle;
  final VolumeBarStyle volumeStyle;
  final CustomActionsStyle actionsStyle;
  final CustomBackdropStyle backdropStyle;
  final CustomAlignment alignment;
  final CustomDensity density;
  final double artworkSize;
  final double cornerRadius;
  final bool showQualityPill;
  final bool showLikeInTitle;

  const CustomPlayerConfig({
    this.blockOrder = defaultOrder,
    this.enabledBlocks = defaultEnabled,
    this.artworkStyle = CustomArtworkStyle.rounded,
    this.controlsStyle = CustomControlsStyle.neumorphic,
    this.seekStyle = CustomSeekStyle.followApp,
    this.volumeStyle = VolumeBarStyle.neumorphic,
    this.actionsStyle = CustomActionsStyle.pill,
    this.backdropStyle = CustomBackdropStyle.followApp,
    this.alignment = CustomAlignment.left,
    this.density = CustomDensity.balanced,
    this.artworkSize = 0.86,
    this.cornerRadius = 24.0,
    this.showQualityPill = true,
    this.showLikeInTitle = true,
  });

  static const List<CustomPlayerBlock> defaultOrder = [
    CustomPlayerBlock.topBar,
    CustomPlayerBlock.artwork,
    CustomPlayerBlock.titleInfo,
    CustomPlayerBlock.inlineLyrics,
    CustomPlayerBlock.seekBar,
    CustomPlayerBlock.controls,
    CustomPlayerBlock.volumeBar,
    CustomPlayerBlock.actionsBar,
  ];

  static const Set<CustomPlayerBlock> defaultEnabled = {
    CustomPlayerBlock.topBar,
    CustomPlayerBlock.artwork,
    CustomPlayerBlock.titleInfo,
    CustomPlayerBlock.seekBar,
    CustomPlayerBlock.controls,
    CustomPlayerBlock.volumeBar,
    CustomPlayerBlock.actionsBar,
  };

  static const List<CustomPlayerPreset> presets = [
    CustomPlayerPreset(
      id: 'studio',
      name: 'Classic Studio',
      description: 'Rounded cover, neumorphic controls and balanced spacing',
      config: CustomPlayerConfig(),
    ),
    CustomPlayerPreset(
      id: 'vinyl_deck',
      name: 'Vinyl Deck',
      description: 'Spinning turntable, centered title, glass controls and slim volume',
      config: CustomPlayerConfig(
        artworkStyle: CustomArtworkStyle.vinyl,
        controlsStyle: CustomControlsStyle.glass,
        seekStyle: CustomSeekStyle.line,
        volumeStyle: VolumeBarStyle.slim,
        alignment: CustomAlignment.center,
        density: CustomDensity.airy,
        artworkSize: 0.90,
      ),
    ),
    CustomPlayerPreset(
      id: 'bleed',
      name: 'Editorial Bleed',
      description: 'Edge-to-edge top cover melting into minimal controls',
      config: CustomPlayerConfig(
        artworkStyle: CustomArtworkStyle.fullBleed,
        controlsStyle: CustomControlsStyle.minimal,
        seekStyle: CustomSeekStyle.line,
        volumeStyle: VolumeBarStyle.slim,
        actionsStyle: CustomActionsStyle.flat,
        density: CustomDensity.airy,
        artworkSize: 0.88,
      ),
    ),
    CustomPlayerPreset(
      id: 'minimal_lyrics',
      name: 'Minimal & Lyrics',
      description: 'Editorial minimal hero with live word-synced lyrics and tactile ticks',
      config: CustomPlayerConfig(
        blockOrder: [
          CustomPlayerBlock.topBar,
          CustomPlayerBlock.artwork,
          CustomPlayerBlock.inlineLyrics,
          CustomPlayerBlock.seekBar,
          CustomPlayerBlock.controls,
          CustomPlayerBlock.volumeBar,
          CustomPlayerBlock.actionsBar,
          CustomPlayerBlock.titleInfo,
        ],
        enabledBlocks: {
          CustomPlayerBlock.topBar,
          CustomPlayerBlock.artwork,
          CustomPlayerBlock.inlineLyrics,
          CustomPlayerBlock.seekBar,
          CustomPlayerBlock.controls,
          CustomPlayerBlock.volumeBar,
          CustomPlayerBlock.actionsBar,
        },
        artworkStyle: CustomArtworkStyle.minimal,
        controlsStyle: CustomControlsStyle.minimal,
        seekStyle: CustomSeekStyle.squiggle,
        volumeStyle: VolumeBarStyle.ticks,
        actionsStyle: CustomActionsStyle.flat,
        density: CustomDensity.balanced,
        cornerRadius: 18.0,
      ),
    ),
    CustomPlayerPreset(
      id: 'pure_focus',
      name: 'Pure Focus',
      description: 'Minimal centered stack with generous breathing room',
      config: CustomPlayerConfig(
        artworkStyle: CustomArtworkStyle.rounded,
        controlsStyle: CustomControlsStyle.minimal,
        seekStyle: CustomSeekStyle.squiggle,
        volumeStyle: VolumeBarStyle.slim,
        actionsStyle: CustomActionsStyle.minimal,
        alignment: CustomAlignment.center,
        density: CustomDensity.airy,
        artworkSize: 0.78,
        cornerRadius: 32.0,
        showLikeInTitle: false,
      ),
    ),
  ];

  bool isEnabled(CustomPlayerBlock block) => enabledBlocks.contains(block);

  /// Visible blocks in the user's chosen order.
  List<CustomPlayerBlock> get visibleBlocks => [
        for (final b in normalizeOrder(blockOrder))
          if (enabledBlocks.contains(b)) b,
      ];

  double get gap => switch (density) {
        CustomDensity.airy => 18.0,
        CustomDensity.balanced => 12.0,
        CustomDensity.compact => 8.0,
      };

  String blockStyleChip(CustomPlayerBlock block) => switch (block) {
        CustomPlayerBlock.topBar => isEnabled(block) ? 'Shown' : 'Off',
        CustomPlayerBlock.artwork => artworkStyle.label,
        CustomPlayerBlock.titleInfo => alignment.label,
        CustomPlayerBlock.seekBar => seekStyle.label,
        CustomPlayerBlock.controls => controlsStyle.label,
        CustomPlayerBlock.volumeBar => volumeStyle.label,
        CustomPlayerBlock.actionsBar => actionsStyle.label,
        CustomPlayerBlock.inlineLyrics => isEnabled(block) ? 'Live' : 'Off',
      };

  static List<CustomPlayerBlock> normalizeOrder(List<CustomPlayerBlock> input) {
    final seen = <CustomPlayerBlock>{};
    final out = <CustomPlayerBlock>[];
    for (final b in input) {
      if (seen.add(b)) out.add(b);
    }
    for (final b in defaultOrder) {
      if (seen.add(b)) out.add(b);
    }
    return out;
  }

  /// Reorders blocks using `ReorderableListView.onReorderItem` semantics
  /// (where [newIndex] is already the target index after removal).
  CustomPlayerConfig reorderBlock(int oldIndex, int newIndex) {
    final list = List<CustomPlayerBlock>.from(normalizeOrder(blockOrder));
    if (oldIndex < 0 || oldIndex >= list.length) return this;
    final clamped = newIndex.clamp(0, list.length - 1);
    if (clamped == oldIndex) return this;
    final moved = list.removeAt(oldIndex);
    list.insert(clamped, moved);
    return copyWith(blockOrder: list);
  }

  CustomPlayerConfig toggleBlock(CustomPlayerBlock block, bool enabled) {
    final next = Set<CustomPlayerBlock>.from(enabledBlocks);
    if (enabled) {
      next.add(block);
    } else {
      // Keep at least playback controls or top bar so the user can never lock themselves out.
      if (next.length <= 1 && next.contains(block)) return this;
      next.remove(block);
    }
    return copyWith(enabledBlocks: next);
  }

  CustomPlayerConfig copyWith({
    List<CustomPlayerBlock>? blockOrder,
    Set<CustomPlayerBlock>? enabledBlocks,
    CustomArtworkStyle? artworkStyle,
    CustomControlsStyle? controlsStyle,
    CustomSeekStyle? seekStyle,
    VolumeBarStyle? volumeStyle,
    CustomActionsStyle? actionsStyle,
    CustomBackdropStyle? backdropStyle,
    CustomAlignment? alignment,
    CustomDensity? density,
    double? artworkSize,
    double? cornerRadius,
    bool? showQualityPill,
    bool? showLikeInTitle,
  }) =>
      CustomPlayerConfig(
        blockOrder: blockOrder ?? this.blockOrder,
        enabledBlocks: enabledBlocks ?? this.enabledBlocks,
        artworkStyle: artworkStyle ?? this.artworkStyle,
        controlsStyle: controlsStyle ?? this.controlsStyle,
        seekStyle: seekStyle ?? this.seekStyle,
        volumeStyle: volumeStyle ?? this.volumeStyle,
        actionsStyle: actionsStyle ?? this.actionsStyle,
        backdropStyle: backdropStyle ?? this.backdropStyle,
        alignment: alignment ?? this.alignment,
        density: density ?? this.density,
        artworkSize: (artworkSize ?? this.artworkSize).clamp(0.55, 1.0),
        cornerRadius: (cornerRadius ?? this.cornerRadius).clamp(0.0, 40.0),
        showQualityPill: showQualityPill ?? this.showQualityPill,
        showLikeInTitle: showLikeInTitle ?? this.showLikeInTitle,
      );

  Map<String, dynamic> toMap() => {
        'order': [for (final b in normalizeOrder(blockOrder)) b.name],
        'enabled': [for (final b in enabledBlocks) b.name],
        'artworkStyle': artworkStyle.name,
        'controlsStyle': controlsStyle.name,
        'seekStyle': seekStyle.name,
        'volumeStyle': volumeStyle.name,
        'actionsStyle': actionsStyle.name,
        'backdropStyle': backdropStyle.name,
        'alignment': alignment.name,
        'density': density.name,
        'artworkSize': artworkSize,
        'cornerRadius': cornerRadius,
        'showQualityPill': showQualityPill,
        'showLikeInTitle': showLikeInTitle,
      };

  String encode() => jsonEncode(toMap());

  static T _parseEnum<T extends Enum>(List<T> values, Object? raw, T fallback) {
    if (raw is String) {
      for (final v in values) {
        if (v.name == raw) return v;
      }
    }
    return fallback;
  }

  static CustomPlayerConfig decode(String? raw) {
    if (raw == null || raw.isEmpty) return const CustomPlayerConfig();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const CustomPlayerConfig();

      final orderRaw = decoded['order'];
      final order = <CustomPlayerBlock>[];
      if (orderRaw is List) {
        for (final item in orderRaw) {
          final parsed = _parseBlock(item);
          if (parsed != null) order.add(parsed);
        }
      }

      final enabledRaw = decoded['enabled'];
      final enabled = <CustomPlayerBlock>{};
      if (enabledRaw is List) {
        for (final item in enabledRaw) {
          final parsed = _parseBlock(item);
          if (parsed != null) enabled.add(parsed);
        }
      }

      return CustomPlayerConfig(
        blockOrder: order.isEmpty ? defaultOrder : normalizeOrder(order),
        enabledBlocks: enabled.isEmpty ? defaultEnabled : enabled,
        artworkStyle: decoded['artworkStyle'] == 'compact'
            ? CustomArtworkStyle.minimal
            : _parseEnum(
                CustomArtworkStyle.values,
                decoded['artworkStyle'],
                CustomArtworkStyle.rounded,
              ),
        controlsStyle: _parseEnum(
          CustomControlsStyle.values,
          decoded['controlsStyle'],
          CustomControlsStyle.neumorphic,
        ),
        seekStyle: _parseEnum(
          CustomSeekStyle.values,
          decoded['seekStyle'],
          CustomSeekStyle.followApp,
        ),
        volumeStyle: _parseEnum(
          VolumeBarStyle.values,
          decoded['volumeStyle'],
          VolumeBarStyle.neumorphic,
        ),
        actionsStyle: _parseEnum(
          CustomActionsStyle.values,
          decoded['actionsStyle'],
          CustomActionsStyle.pill,
        ),
        backdropStyle: _parseEnum(
          CustomBackdropStyle.values,
          decoded['backdropStyle'],
          CustomBackdropStyle.followApp,
        ),
        alignment: _parseEnum(
          CustomAlignment.values,
          decoded['alignment'],
          CustomAlignment.left,
        ),
        density: _parseEnum(
          CustomDensity.values,
          decoded['density'],
          CustomDensity.balanced,
        ),
        artworkSize: ((decoded['artworkSize'] as num?)?.toDouble() ?? 0.86).clamp(0.55, 1.0),
        cornerRadius: ((decoded['cornerRadius'] as num?)?.toDouble() ?? 24.0).clamp(0.0, 40.0),
        showQualityPill: decoded['showQualityPill'] is bool ? decoded['showQualityPill'] as bool : true,
        showLikeInTitle: decoded['showLikeInTitle'] is bool ? decoded['showLikeInTitle'] as bool : true,
      );
    } catch (_) {
      return const CustomPlayerConfig();
    }
  }

  static CustomPlayerBlock? _parseBlock(Object? raw) {
    if (raw is! String) return null;
    for (final b in CustomPlayerBlock.values) {
      if (b.name == raw) return b;
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! CustomPlayerConfig) return false;
    if (artworkStyle != other.artworkStyle ||
        controlsStyle != other.controlsStyle ||
        seekStyle != other.seekStyle ||
        volumeStyle != other.volumeStyle ||
        actionsStyle != other.actionsStyle ||
        backdropStyle != other.backdropStyle ||
        alignment != other.alignment ||
        density != other.density ||
        (artworkSize - other.artworkSize).abs() > 0.001 ||
        (cornerRadius - other.cornerRadius).abs() > 0.01 ||
        showQualityPill != other.showQualityPill ||
        showLikeInTitle != other.showLikeInTitle) {
      return false;
    }
    if (blockOrder.length != other.blockOrder.length) return false;
    for (var i = 0; i < blockOrder.length; i++) {
      if (blockOrder[i] != other.blockOrder[i]) return false;
    }
    if (enabledBlocks.length != other.enabledBlocks.length) return false;
    return enabledBlocks.containsAll(other.enabledBlocks);
  }

  @override
  int get hashCode => Object.hash(
        Object.hashAll(blockOrder),
        Object.hashAllUnordered(enabledBlocks),
        artworkStyle,
        controlsStyle,
        seekStyle,
        volumeStyle,
        actionsStyle,
        backdropStyle,
        alignment,
        density,
        artworkSize.round(),
        cornerRadius.round(),
        showQualityPill,
        showLikeInTitle,
      );
}
