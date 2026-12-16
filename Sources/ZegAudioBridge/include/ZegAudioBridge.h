#import <AVFAudio/AVFAudio.h>
#import <CoreAudio/CoreAudio.h>

NS_ASSUME_NONNULL_BEGIN

/// One input graph for a single recording attempt. Discard it on any failure.
@interface ZegAudioInput : NSObject
- (instancetype)init NS_UNAVAILABLE;
- (nullable instancetype)initWithEngine:(AVAudioEngine *)engine deviceID:(AudioDeviceID)deviceID;
@property (nonatomic, readonly) double sampleRate;
- (BOOL)prepareWithBufferSize:(AVAudioFrameCount)size tap:(AVAudioNodeTapBlock)tap;
- (BOOL)start;
- (void)stop;
@end

NS_ASSUME_NONNULL_END
