// SPDX-License-Identifier: BSD-3-Clause
@import OpenEmuSystem;
#import "OEXboxSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEXboxSystemResponder : OESystemResponder

@property (nonatomic, weak) id<OEXboxSystemResponderClient> client;

@end
