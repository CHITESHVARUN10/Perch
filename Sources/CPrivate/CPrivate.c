#include "CPrivate.h"
#include <dlfcn.h>

_Static_assert(sizeof(PrivateDisplayMode) == 212, "must match the layout macOS fills in");

// Looked up at run time so Perch still launches if Apple removes them.
static void *lookUp(const char *name) {
    static void *library;
    if (!library) library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
    return library ? dlsym(library, name) : NULL;
}

int PrivateDisplayModeCount(CGDirectDisplayID display) {
    CGError (*call)(CGDirectDisplayID, int *) = lookUp("CGSGetNumberOfDisplayModes");
    int count = 0;
    return call && call(display, &count) == kCGErrorSuccess ? count : 0;
}

bool PrivateDisplayModeGet(CGDirectDisplayID display, int index, PrivateDisplayMode *mode) {
    static CGError (*call)(CGDirectDisplayID, int, void *, int);  // kept, since there are hundreds of modes
    if (!call) call = lookUp("CGSGetDisplayModeDescriptionOfLength");
    return call && call(display, index, mode, sizeof(*mode)) == kCGErrorSuccess;
}

CGError PrivateDisplayModeConfigure(CGDisplayConfigRef config, CGDirectDisplayID display, int mode) {
    CGError (*call)(CGDisplayConfigRef, CGDirectDisplayID, int) = lookUp("CGSConfigureDisplayMode");
    return call ? call(config, display, mode) : kCGErrorNotImplemented;
}

bool PrivateWindowBringToFront(pid_t pid, CGWindowID window) {
    OSStatus (*find)(pid_t, ProcessSerialNumber *) = dlsym(RTLD_DEFAULT, "GetProcessForPID");
    CGError (*bring)(ProcessSerialNumber *, uint32_t, uint32_t) = lookUp("_SLPSSetFrontProcessWithOptions");
    ProcessSerialNumber process;
    if (!find || !bring || find(pid, &process) != noErr) return false;
    return bring(&process, window, 0x200) == kCGErrorSuccess;  // 0x200: as if the user clicked it
}
