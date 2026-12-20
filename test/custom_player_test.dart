import 'package:flipside/core/player/media_volume_provider.dart';
import 'package:flipside/core/theme/custom_player_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MediaVolumeState', () {
    test('maps steps to normalized ratios and back', () {
      expect(MediaVolumeState.stepToRatio(0, 0, 15), 0.0);
      expect(MediaVolumeState.stepToRatio(15, 0, 15), 1.0);
      expect(MediaVolumeState.stepToRatio(8, 0, 16), 0.5);

      expect(MediaVolumeState.ratioToStep(0.0, 0, 15), 0);
      expect(MediaVolumeState.ratioToStep(1.0, 0, 15), 15);
      expect(MediaVolumeState.ratioToStep(0.5, 0, 16), 8);
      expect(MediaVolumeState.ratioToStep(-0.4, 0, 15), 0);
      expect(MediaVolumeState.ratioToStep(1.4, 0, 15), 15);
    });

    test('handles non-zero min and degenerate spans safely', () {
      expect(MediaVolumeState.stepToRatio(5, 5, 5), 0.0);
      expect(MediaVolumeState.ratioToStep(0.7, 5, 5), 5);
      expect(MediaVolumeState.stepToRatio(6, 2, 10), 0.5);
      expect(MediaVolumeState.ratioToStep(0.5, 2, 10), 6);
    });
  });

  group('CustomPlayerConfig', () {
    test('normalizes missing and duplicate blocks without losing any', () {
      final normalized = CustomPlayerConfig.normalizeOrder([
        CustomPlayerBlock.volumeBar,
        CustomPlayerBlock.volumeBar,
        CustomPlayerBlock.artwork,
      ]);
      expect(normalized.length, CustomPlayerBlock.values.length);
      expect(normalized.first, CustomPlayerBlock.volumeBar);
      expect(normalized[1], CustomPlayerBlock.artwork);
      expect(normalized.toSet(), CustomPlayerBlock.values.toSet());
    });

    test('reorders blocks using onReorderItem target index semantics', () {
      const cfg = CustomPlayerConfig();
      final moved = cfg.reorderBlock(5, 2);
      expect(moved.blockOrder[2], CustomPlayerBlock.controls);
      expect(moved.blockOrder.length, CustomPlayerBlock.values.length);

      final movedDown = cfg.reorderBlock(1, 4);
      expect(movedDown.blockOrder[4], CustomPlayerBlock.artwork);
    });

    test('toggles blocks and refuses disabling the last remaining block', () {
      const cfg = CustomPlayerConfig(
        enabledBlocks: {CustomPlayerBlock.controls},
      );
      final stillOn = cfg.toggleBlock(CustomPlayerBlock.controls, false);
      expect(stillOn.isEnabled(CustomPlayerBlock.controls), isTrue);

      final added = stillOn.toggleBlock(CustomPlayerBlock.volumeBar, true);
      expect(added.enabledBlocks, {
        CustomPlayerBlock.controls,
        CustomPlayerBlock.volumeBar,
      });
      final removed = added.toggleBlock(CustomPlayerBlock.controls, false);
      expect(removed.enabledBlocks, {CustomPlayerBlock.volumeBar});
    });

    test('round-trips JSON encoding and recovers from invalid input', () {
      final original = CustomPlayerConfig.presets[1].config.copyWith(
        artworkSize: 0.72,
        cornerRadius: 18,
        showQualityPill: false,
        showLikeInTitle: false,
      );
      final decoded = CustomPlayerConfig.decode(original.encode());
      expect(decoded, original);

      expect(CustomPlayerConfig.decode(null), const CustomPlayerConfig());
      expect(CustomPlayerConfig.decode('not json'), const CustomPlayerConfig());
      expect(
        CustomPlayerConfig.decode('{"artworkStyle":"unknown","artworkSize":99}').artworkSize,
        1.0,
      );
      expect(
        CustomPlayerConfig.decode('{"artworkStyle":"compact"}').artworkStyle,
        CustomArtworkStyle.minimal,
      );
    });
  });
}
