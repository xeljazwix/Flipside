#import <AVFoundation/AVFoundation.h>

/// Flipside's effect chain for one player: input gain, up to sixteen peaking
/// filters per channel and a peak limiter, run on the decoded audio through an
/// MTAudioProcessingTap. The iOS counterpart of Android's DynamicsProcessing.
@interface FlipsideFx : NSObject

/// Puts the chain on [item]. Does nothing until the chain was first enabled,
/// so players that never use effects keep the untouched system path.
- (void)attachTo:(AVPlayerItem *)item;

/// [left] and [right] hold the filters as flat triples: frequency in Hz, gain
/// in dB, width in octaves.
- (void)setEnabled:(BOOL)enabled
            gainDb:(double)gainDb
              left:(NSArray<NSNumber *> *)left
             right:(NSArray<NSNumber *> *)right;

@property (readonly, nonatomic) BOOL enabled;

@end
