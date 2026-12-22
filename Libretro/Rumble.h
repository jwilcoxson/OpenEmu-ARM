// SPDX-License-Identifier: GPL-2.0-or-later
// Passes a libretro core's rumble on to OpenEmu. There is one core per process, and its callbacks have no context.
#import <OpenEmuBase/OEGameCore.h>
#include "libretro.h"

enum { OERumblePorts = 8 };
static __weak OEGameCore *OERumbleCore;
static uint16_t OERumbleLevels[OERumblePorts][2];   // [port][strong, weak], as last reported

// Cores may call this for every frame and from any thread, so only changes are passed on.
static bool OESetRumble(unsigned port, enum retro_rumble_effect effect, uint16_t strength)
{
    OEGameCore *core = OERumbleCore;
    if (!core || port >= OERumblePorts || (unsigned)effect > RETRO_RUMBLE_WEAK) return false;
    id<OEGameCoreDelegate> delegate = core.delegate;
    if (![delegate respondsToSelector:@selector(gameCore:rumbleForPlayer:strongIntensity:weakIntensity:)]) return false;
    @synchronized (core) {
        uint16_t *levels = OERumbleLevels[port];
        if (levels[effect] == strength) return true;
        levels[effect] = strength;
        [delegate gameCore:core rumbleForPlayer:port + 1
           strongIntensity:levels[RETRO_RUMBLE_STRONG] / (float)UINT16_MAX
             weakIntensity:levels[RETRO_RUMBLE_WEAK] / (float)UINT16_MAX];
    }
    return true;
}

// Call when the game stops running from where it turned the motors on: it may never turn them off.
static void OEStopRumble(void)
{
    for (unsigned port = 0; port < OERumblePorts; port++) {
        OESetRumble(port, RETRO_RUMBLE_STRONG, 0);
        OESetRumble(port, RETRO_RUMBLE_WEAK, 0);
    }
}

// Answers RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE.
static bool OEGetRumbleInterface(OEGameCore *core, void *data)
{
    if (!core) return false;
    OERumbleCore = core;
    ((struct retro_rumble_interface *)data)->set_rumble_state = OESetRumble;
    return true;
}
