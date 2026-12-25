// Renders tones through FlipsideFx.m and measures what comes out. Runs on a
// Mac without a simulator (see tools/simulator_run.sh).
#import <AVFoundation/AVFoundation.h>
#import "FlipsideFx.h"

static double Level(NSString *path, FlipsideFx *fx, double *peakOut) {
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:path] options:nil];
    AVPlayerItem *item = [AVPlayerItem playerItemWithAsset:asset];
    [fx attachTo:item];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:5];
    while (!item.audioMix && until.timeIntervalSinceNow > 0) {
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    AVAssetReader *reader = [AVAssetReader assetReaderWithAsset:asset error:nil];
    AVAssetReaderAudioMixOutput *out = [AVAssetReaderAudioMixOutput
        assetReaderAudioMixOutputWithAudioTracks:[asset tracksWithMediaType:AVMediaTypeAudio]
                                   audioSettings:@{
                                       AVFormatIDKey: @(kAudioFormatLinearPCM), AVLinearPCMBitDepthKey: @32,
                                       AVLinearPCMIsFloatKey: @YES, AVLinearPCMIsBigEndianKey: @NO,
                                       AVLinearPCMIsNonInterleaved: @NO
                                   }];
    if (item.audioMix) out.audioMix = item.audioMix;
    [reader addOutput:out];
    [reader startReading];
    double sum = 0, peak = 0;
    long seen = 0, used = 0;
    CMSampleBufferRef buffer;
    while ((buffer = [out copyNextSampleBuffer])) {
        CMBlockBufferRef block = CMSampleBufferGetDataBuffer(buffer);
        size_t length = CMBlockBufferGetDataLength(block);
        float *samples = malloc(length);
        CMBlockBufferCopyDataBytes(block, 0, length, samples);
        for (size_t i = 0; i < length / 4; i++, seen++) {
            if (seen < 88200) continue; // let filters and gain settle (1 s)
            sum += samples[i] * samples[i];
            peak = fmax(peak, fabs(samples[i]));
            used++;
        }
        free(samples);
        CFRelease(buffer);
    }
    if (peakOut) *peakOut = 20 * log10(peak);
    return 10 * log10(sum / MAX(used, 1)) + 3.0103; // dBFS of a sine
}

static int failures = 0;
static void Expect(NSString *what, double got, double want, double within) {
    BOOL ok = fabs(got - want) <= within;
    if (!ok) failures++;
    printf("%s %s: %.2f dB (wanted %.2f)\n", ok ? "ok  " : "FAIL", what.UTF8String, got, want);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        NSString *quiet = @(argv[1]), *loud = @(argv[2]);
        FlipsideFx *fx = [[FlipsideFx alloc] init];
        double before = Level(quiet, fx, NULL), peak = 0;
        Expect(@"untouched", before, -20, 0.3);
        NSArray *peakUp = @[@1000, @6, @1], *none = @[];
        [fx setEnabled:YES gainDb:0 left:peakUp right:peakUp];
        Expect(@"+6 dB filter at 1 kHz", Level(quiet, fx, NULL), before + 6, 0.3);
        NSArray *far = @[@100, @9, @1];
        [fx setEnabled:YES gainDb:0 left:far right:far];
        Expect(@"+9 dB filter at 100 Hz leaves 1 kHz", Level(quiet, fx, NULL), before, 0.4);
        [fx setEnabled:YES gainDb:-8 left:none right:none];
        Expect(@"-8 dB gain", Level(quiet, fx, NULL), before - 8, 0.2);
        [fx setEnabled:YES gainDb:12 left:none right:none];
        Level(loud, fx, &peak);
        Expect(@"+12 dB on a loud tone stops at the limiter", peak, -1, 0.3);
        [fx setEnabled:NO gainDb:0 left:none right:none];
        Expect(@"off again", Level(quiet, fx, NULL), before, 0.1);
        return failures ? 1 : 0;
    }
}
