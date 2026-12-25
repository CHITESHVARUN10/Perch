// macOS calls Apple doesn't document. A macOS update could change them.
#pragma once
#include <ApplicationServices/ApplicationServices.h>
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <IOKit/IOKitLib.h>
#ifdef __OBJC__
#include "Media.h"
#endif

CF_ASSUME_NONNULL_BEGIN

// MARK: Monitor control channel (DDC) on Apple silicon

CF_IMPLICIT_BRIDGING_ENABLED
CFTypeRef _Nullable IOAVServiceCreateWithService(CFAllocatorRef _Nullable allocator, io_service_t service) CF_RETURNS_RETAINED;
CF_IMPLICIT_BRIDGING_DISABLED
IOReturn IOAVServiceCopyEDID(CFTypeRef service, CFDataRef _Nullable * _Nonnull CF_RETURNS_RETAINED edid);
IOReturn IOAVServiceReadI2C(CFTypeRef service, uint32_t chip, uint32_t offset, void *buffer, uint32_t size);
IOReturn IOAVServiceWriteI2C(CFTypeRef service, uint32_t chip, uint32_t offset, const void *buffer, uint32_t size);

// MARK: Full display mode list
// The public list leaves out most HiDPI modes unless they are already in use.

typedef struct {
    uint32_t mode;
    uint32_t flags;
    uint32_t width;   // points
    uint32_t height;  // points
    uint32_t depth;
    uint32_t unknown1[42];
    uint16_t unknown2;
    uint16_t refreshRate;
    uint32_t unknown3[4];
    float density;    // pixels per point
} PrivateDisplayMode;

/// Number of modes, or 0 if this macOS version no longer has these calls.
int PrivateDisplayModeCount(CGDirectDisplayID display);
bool PrivateDisplayModeGet(CGDirectDisplayID display, int index, PrivateDisplayMode *mode);
CGError PrivateDisplayModeConfigure(CGDisplayConfigRef _Nullable config, CGDirectDisplayID display, int mode);

// MARK: Windows

/// The window server's ID for an Accessibility window.
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *id);

/// Brings one window of any app to the front and gives its app the keyboard.
bool PrivateWindowBringToFront(pid_t pid, CGWindowID window);

CF_ASSUME_NONNULL_END
