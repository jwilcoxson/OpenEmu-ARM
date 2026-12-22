// SPDX-License-Identifier: BSD-3-Clause
#import <Foundation/Foundation.h>

@protocol OESystemResponderClient;

typedef NS_ENUM(NSUInteger, OEXboxButton) {
    OEXboxButtonUp,
    OEXboxButtonDown,
    OEXboxButtonLeft,
    OEXboxButtonRight,
    OEXboxButtonA,
    OEXboxButtonB,
    OEXboxButtonX,
    OEXboxButtonY,
    OEXboxButtonBlack,
    OEXboxButtonWhite,
    OEXboxButtonLeftTrigger,
    OEXboxButtonRightTrigger,
    OEXboxButtonLeftThumb,
    OEXboxButtonRightThumb,
    OEXboxButtonStart,
    OEXboxButtonBack,
    OEXboxLeftAnalogUp,
    OEXboxLeftAnalogDown,
    OEXboxLeftAnalogLeft,
    OEXboxLeftAnalogRight,
    OEXboxRightAnalogUp,
    OEXboxRightAnalogDown,
    OEXboxRightAnalogLeft,
    OEXboxRightAnalogRight,
    OEXboxButtonCount
};

@protocol OEXboxSystemResponderClient <OESystemResponderClient, NSObject>

/// The sticks and the analog triggers, value 0 to 1.
- (oneway void)didMoveXboxJoystickDirection:(OEXboxButton)button withValue:(CGFloat)value forPlayer:(NSUInteger)player;
- (oneway void)didPushXboxButton:(OEXboxButton)button forPlayer:(NSUInteger)player;
- (oneway void)didReleaseXboxButton:(OEXboxButton)button forPlayer:(NSUInteger)player;

@end
