#import "./include/just_audio/FlipsideFx.h"
#import <MediaToolbox/MediaToolbox.h>
#import <os/lock.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

#define FX_MAX_PEAKS 16
#define FX_CHANNELS 2

typedef struct {
    int count;
    double freq[FX_MAX_PEAKS];
    double gain[FX_MAX_PEAKS];
    double octaves[FX_MAX_PEAKS];
} FxPeaks;

typedef struct {
    BOOL enabled;
    double gain; // linear
    FxPeaks peaks[FX_CHANNELS];
    uint32_t version;
} FxParams;

/// What the main thread writes and the audio thread reads. The audio thread
/// only ever tries the lock, so it is never held up.
@interface FlipsideFxState : NSObject {
@public
    os_unfair_lock lock;
    FxParams params;
}
@end

@implementation FlipsideFxState
- (instancetype)init {
    self = [super init];
    if (self) {
        lock = OS_UNFAIR_LOCK_INIT;
        memset(&params, 0, sizeof(params));
        params.gain = 1;
    }
    return self;
}
@end

typedef struct {
    double b0, b1, b2, a1, a2;
} FxBiquad;

/// Everything one tap needs; owned by the tap, touched by its audio thread.
typedef struct {
    void *state; // retained FlipsideFxState
    BOOL usable;
    BOOL interleaved;
    int channels;
    double rate;
    FxParams params;
    uint32_t built; // version the filters were computed for
    BOOL running;
    FxBiquad filters[FX_CHANNELS][FX_MAX_PEAKS];
    double z1[FX_CHANNELS][FX_MAX_PEAKS];
    double z2[FX_CHANNELS][FX_MAX_PEAKS];
    double gain;     // smoothed towards params.gain
    double envelope; // limiter gain, 0..1
} FxTap;

/// Peaking filter from the Audio EQ Cookbook (the same formula as FxCurve in
/// audio_fx.dart). A flat or out of range filter passes the sound through.
static FxBiquad FxMakePeak(double freq, double gainDb, double octaves, double rate) {
    FxBiquad f = {1, 0, 0, 0, 0};
    if (fabs(gainDb) < 1e-6 || freq <= 0 || octaves <= 0 || freq >= rate * 0.49) return f;
    double a = pow(10, gainDb / 40);
    double w0 = 2 * M_PI * freq / rate;
    double sinW0 = sin(w0), cosW0 = cos(w0);
    double alpha = sinW0 * sinh(M_LN2 / 2 * octaves * w0 / sinW0);
    double a0 = 1 + alpha / a;
    f.b0 = (1 + alpha * a) / a0;
    f.b1 = -2 * cosW0 / a0;
    f.b2 = (1 - alpha * a) / a0;
    f.a1 = -2 * cosW0 / a0;
    f.a2 = (1 - alpha / a) / a0;
    return f;
}

static void FxBuild(FxTap *t) {
    for (int c = 0; c < FX_CHANNELS; c++) {
        FxPeaks *p = &t->params.peaks[c];
        for (int i = 0; i < p->count; i++) {
            t->filters[c][i] = FxMakePeak(p->freq[i], p->gain[i], p->octaves[i], t->rate);
        }
    }
    t->built = t->params.version;
}

static void FxTapInit(MTAudioProcessingTapRef tap, void *clientInfo, void **storageOut) {
    FxTap *t = calloc(1, sizeof(FxTap));
    if (t) {
        t->state = clientInfo; // retained by the caller for the tap
        t->envelope = 1;
        t->gain = 1;
    }
    *storageOut = t;
}

static void FxTapFinalize(MTAudioProcessingTapRef tap) {
    FxTap *t = (FxTap *)MTAudioProcessingTapGetStorage(tap);
    if (!t) return;
    if (t->state) CFRelease(t->state);
    free(t);
}

static void FxTapPrepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames,
                         const AudioStreamBasicDescription *format) {
    FxTap *t = (FxTap *)MTAudioProcessingTapGetStorage(tap);
    if (!t) return;
    t->rate = format->mSampleRate;
    t->channels = (int)format->mChannelsPerFrame;
    t->interleaved = !(format->mFormatFlags & kAudioFormatFlagIsNonInterleaved);
    // Mono and stereo only: surround and spatial streams play untouched.
    t->usable = format->mFormatID == kAudioFormatLinearPCM &&
        (format->mFormatFlags & kAudioFormatFlagIsFloat) &&
        format->mBitsPerChannel == 32 && t->channels >= 1 &&
        t->channels <= FX_CHANNELS && t->rate > 0;
    t->running = NO;
    t->built = 0;
}

static void FxTapUnprepare(MTAudioProcessingTapRef tap) {
    FxTap *t = (FxTap *)MTAudioProcessingTapGetStorage(tap);
    if (t) t->usable = NO;
}

static void FxTapProcess(MTAudioProcessingTapRef tap, CMItemCount frames,
                         MTAudioProcessingTapFlags flags, AudioBufferList *buffers,
                         CMItemCount *framesOut, MTAudioProcessingTapFlags *flagsOut) {
    OSStatus status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, NULL, framesOut);
    if (status != noErr) return;
    FxTap *t = (FxTap *)MTAudioProcessingTapGetStorage(tap);
    if (!t || !t->usable || !t->state) return;

    FlipsideFxState *state = (__bridge FlipsideFxState *)t->state;
    if (os_unfair_lock_trylock(&state->lock)) {
        if (state->params.version != t->params.version) t->params = state->params;
        os_unfair_lock_unlock(&state->lock);
    }
    if (!t->params.enabled) {
        t->running = NO;
        return;
    }
    if (!t->running) {
        memset(t->z1, 0, sizeof(t->z1));
        memset(t->z2, 0, sizeof(t->z2));
        t->gain = t->params.gain;
        t->envelope = 1;
        t->running = YES;
    }
    if (t->built != t->params.version) FxBuild(t);

    // Where each channel's samples are, and how far apart.
    float *data[FX_CHANNELS] = {NULL, NULL};
    int stride = t->interleaved ? t->channels : 1;
    for (int c = 0; c < t->channels; c++) {
        if (t->interleaved) {
            if (buffers->mNumberBuffers < 1 || !buffers->mBuffers[0].mData) return;
            data[c] = (float *)buffers->mBuffers[0].mData + c;
        } else {
            if ((int)buffers->mNumberBuffers <= c || !buffers->mBuffers[c].mData) return;
            data[c] = (float *)buffers->mBuffers[c].mData;
        }
    }

    const double ceiling = 0.891;                           // -1 dBFS
    const double glide = 1 - exp(-1 / (0.010 * t->rate));   // gain changes, 10 ms
    const double release = 1 - exp(-1 / (0.060 * t->rate)); // limiter, 60 ms
    const double target = t->params.gain;
    CMItemCount n = *framesOut;

    for (CMItemCount i = 0; i < n; i++) {
        t->gain += (target - t->gain) * glide;
        double out[FX_CHANNELS] = {0, 0};
        double peak = 0;
        for (int c = 0; c < t->channels; c++) {
            double x = data[c][i * stride] * t->gain;
            int count = t->params.peaks[c].count;
            for (int k = 0; k < count; k++) {
                const FxBiquad *f = &t->filters[c][k];
                double y = f->b0 * x + t->z1[c][k];
                t->z1[c][k] = f->b1 * x - f->a1 * y + t->z2[c][k];
                t->z2[c][k] = f->b2 * x - f->a2 * y;
                x = y;
            }
            out[c] = x;
            peak = fmax(peak, fabs(x));
        }
        // Down at once so a boost never clips, back up slowly.
        double wanted = peak > ceiling ? ceiling / peak : 1;
        if (wanted < t->envelope) {
            t->envelope = wanted;
        } else {
            t->envelope += (wanted - t->envelope) * release;
        }
        for (int c = 0; c < t->channels; c++) {
            data[c][i * stride] = (float)(out[c] * t->envelope);
        }
    }

    // Filter tails that fade into denormals cost a lot of CPU.
    for (int c = 0; c < FX_CHANNELS; c++) {
        for (int k = 0; k < FX_MAX_PEAKS; k++) {
            if (!(fabs(t->z1[c][k]) > 1e-20)) t->z1[c][k] = 0;
            if (!(fabs(t->z2[c][k]) > 1e-20)) t->z2[c][k] = 0;
        }
    }
}

@implementation FlipsideFx {
    FlipsideFxState *_state;
    NSHashTable<AVPlayerItem *> *_items;
    NSHashTable<AVPlayerItem *> *_tapped;
    BOOL _used;
}

- (instancetype)init {
    self = [super init];
    NSAssert(self, @"super init cannot be nil");
    _state = [[FlipsideFxState alloc] init];
    _items = [NSHashTable weakObjectsHashTable];
    _tapped = [NSHashTable weakObjectsHashTable];
    _used = NO;
    return self;
}

- (BOOL)enabled {
    return _state->params.enabled;
}

- (void)attachTo:(AVPlayerItem *)item {
    if (!item) return;
    [_items addObject:item];
    if (_used) [self tap:item];
}

- (void)setEnabled:(BOOL)enabled
            gainDb:(double)gainDb
              left:(NSArray<NSNumber *> *)left
             right:(NSArray<NSNumber *> *)right {
    FxParams next;
    memset(&next, 0, sizeof(next));
    next.enabled = enabled;
    next.gain = pow(10, gainDb / 20);
    NSArray *sides[FX_CHANNELS] = {left, right};
    for (int c = 0; c < FX_CHANNELS; c++) {
        int count = MIN((int)[sides[c] count] / 3, FX_MAX_PEAKS);
        next.peaks[c].count = count;
        for (int i = 0; i < count; i++) {
            next.peaks[c].freq[i] = [sides[c][i * 3] doubleValue];
            next.peaks[c].gain[i] = [sides[c][i * 3 + 1] doubleValue];
            next.peaks[c].octaves[i] = [sides[c][i * 3 + 2] doubleValue];
        }
    }
    os_unfair_lock_lock(&_state->lock);
    next.version = _state->params.version + 1;
    if (next.version == 0) next.version = 1;
    _state->params = next;
    os_unfair_lock_unlock(&_state->lock);

    if (enabled && !_used) {
        _used = YES;
        for (AVPlayerItem *item in _items.allObjects) [self tap:item];
    }
}

- (void)tap:(AVPlayerItem *)item {
    if ([_tapped containsObject:item]) return;
    [_tapped addObject:item];
    AVAsset *asset = item.asset;
    FlipsideFxState *state = _state;
    __weak AVPlayerItem *weakItem = item;
    [asset loadValuesAsynchronouslyForKeys:@[@"tracks"] completionHandler:^{
        dispatch_async(dispatch_get_main_queue(), ^{
            AVPlayerItem *strongItem = weakItem;
            if (!strongItem) return;
            if ([asset statusOfValueForKey:@"tracks" error:nil] != AVKeyValueStatusLoaded) return;
            AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeAudio].firstObject;
            if (!track) return;

            MTAudioProcessingTapCallbacks callbacks;
            memset(&callbacks, 0, sizeof(callbacks));
            callbacks.version = kMTAudioProcessingTapCallbacksVersion_0;
            callbacks.clientInfo = (void *)CFBridgingRetain(state);
            callbacks.init = FxTapInit;
            callbacks.finalize = FxTapFinalize;
            callbacks.prepare = FxTapPrepare;
            callbacks.unprepare = FxTapUnprepare;
            callbacks.process = FxTapProcess;

            MTAudioProcessingTapRef tap = NULL;
            OSStatus status = MTAudioProcessingTapCreate(
                kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PreEffects, &tap);
            if (status != noErr || !tap) {
                NSLog(@"[FlipsideFx] no processing tap: %d", (int)status);
                return;
            }
            AVMutableAudioMixInputParameters *input =
                [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:track];
            input.audioTapProcessor = tap;
            CFRelease(tap);
            AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
            mix.inputParameters = @[input];
            strongItem.audioMix = mix;
        });
    }];
}

@end
