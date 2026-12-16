#import "ZegAudioBridge.h"
#import <AudioToolbox/AudioToolbox.h>
#import <math.h>

// A route can change between reading the input format and installing the tap.
// AVFAudio can then raise an NSException, which a Swift catch cannot handle.
// Keep the exception boundary local to the native calls, off the audio callback.
@implementation ZegAudioInput {
    AVAudioEngine *_engine;
    AVAudioInputNode *_input;
    AVAudioFormat *_format;
    BOOL _installed;
}

- (nullable instancetype)initWithEngine:(AVAudioEngine *)engine deviceID:(AudioDeviceID)deviceID {
    self = [super init];
    if (!self) return nil;
    @try {
        _engine = engine;
        _input = engine.inputNode;
        if (deviceID != kAudioObjectUnknown) {
            AudioUnit unit = _input.audioUnit;
            if (!unit || AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                               kAudioUnitScope_Global, 0, &deviceID,
                                               sizeof(deviceID)) != noErr) return nil;
        }
        // The client-side output may still describe the previous Bluetooth route.
        AVAudioFormat *hardware = [_input inputFormatForBus:0];
        if (!isfinite(hardware.sampleRate) || hardware.sampleRate <= 0 ||
            hardware.channelCount == 0) return nil;
        _format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:hardware.sampleRate
                                                                channels:hardware.channelCount];
        if (!_format) return nil;
    } @catch (NSException *exception) {
        return nil;
    }
    return self;
}

- (double)sampleRate {
    return _format.sampleRate;
}

- (BOOL)matchesHardware {
    AVAudioFormat *current = [_input inputFormatForBus:0];
    return current.sampleRate == _format.sampleRate && current.channelCount == _format.channelCount;
}

- (BOOL)prepareWithBufferSize:(AVAudioFrameCount)size tap:(AVAudioNodeTapBlock)tap {
    @try {
        if (![self matchesHardware]) return NO;
        [_input installTapOnBus:0 bufferSize:size format:_format block:tap];
        _installed = YES;
        [_engine prepare];
        return [self matchesHardware];
    } @catch (NSException *exception) {
        return NO;
    }
}

- (BOOL)start {
    @try {
        if (!_installed || ![self matchesHardware] || ![_engine startAndReturnError:nil]) return NO;
        AVAudioFormat *output = [_input outputFormatForBus:0];
        return [self matchesHardware] && output.sampleRate == _format.sampleRate &&
               output.channelCount == _format.channelCount;
    } @catch (NSException *exception) {
        return NO;
    }
}

- (void)stop {
    if (_installed) {
        _installed = NO;
        @try {
            [_input removeTapOnBus:0];
        } @catch (NSException *exception) {
            // A disconnected device may already have torn down this bus.
        }
    }
    @try {
        [_engine stop];
    } @catch (NSException *exception) {
        // This graph is discarded, even when the device has disappeared.
    }
}
@end
