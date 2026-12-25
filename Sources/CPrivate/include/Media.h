// Video playback and file thumbnails. Their frameworks are large and rarely needed, so they
// load on first use instead of every time Perch starts.
#pragma once
#include <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A playing video with controls, or nil if macOS can't provide one.
NSView *_Nullable MediaPlayerCreate(NSURL *file) NS_RETURNS_RETAINED NS_SWIFT_UI_ACTOR;
void MediaPlayerStop(NSView *player) NS_SWIFT_UI_ACTOR;

/// `done` runs on any thread, with nil if there's no thumbnail.
void MediaThumbnail(NSURL *file, CGFloat size, void (^NS_SWIFT_SENDABLE done)(CGImageRef _Nullable));

NS_ASSUME_NONNULL_END
