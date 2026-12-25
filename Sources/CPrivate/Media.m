#include "Media.h"
#include <AVFoundation/AVFoundation.h>
#include <AVKit/AVKit.h>
#include <QuickLookThumbnailing/QuickLookThumbnailing.h>
#include <dlfcn.h>

static Class load(const char *framework, NSString *name) {
    char path[256];
    snprintf(path, sizeof(path), "/System/Library/Frameworks/%s.framework/%s", framework, framework);
    return dlopen(path, RTLD_LAZY) ? NSClassFromString(name) : nil;
}

NSView *MediaPlayerCreate(NSURL *file) {
    Class player = load("AVFoundation", @"AVPlayer"), view = load("AVKit", @"AVPlayerView");
    if (!player || !view) return nil;
    AVPlayerView *result = [[view alloc] initWithFrame:NSZeroRect];
    result.player = [player playerWithURL:file];
    [result.player play];
    return result;
}

void MediaPlayerStop(NSView *player) {
    [((AVPlayerView *)player).player pause];
    ((AVPlayerView *)player).player = nil;
}

void MediaThumbnail(NSURL *file, CGFloat size, void (^done)(CGImageRef)) {
    Class requests = load("QuickLookThumbnailing", @"QLThumbnailGenerationRequest");
    Class generator = NSClassFromString(@"QLThumbnailGenerator");
    if (!requests || !generator) return done(NULL);
    QLThumbnailGenerationRequest *request =
        [[requests alloc] initWithFileAtURL:file size:CGSizeMake(size, size) scale:2
                        representationTypes:QLThumbnailGenerationRequestRepresentationTypeAll];
    [[generator sharedGenerator] generateBestRepresentationForRequest:request
                                                    completionHandler:^(QLThumbnailRepresentation *result, NSError *error) {
        done(result.CGImage);
    }];
}
