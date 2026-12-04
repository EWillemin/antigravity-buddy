#import "TouchBarPrivate.h"
#import <dlfcn.h>
#import <objc/message.h>

typedef void (*DFRElementSetControlStripPresenceFn)(NSTouchBarItemIdentifier, BOOL);
typedef void (*DFRSystemModalShowsCloseBoxFn)(BOOL);

static void *sDFRHandle = NULL;
static DFRElementSetControlStripPresenceFn sSetControlStripPresence = NULL;
static DFRSystemModalShowsCloseBoxFn sShowsCloseBoxWhenFrontMost = NULL;

static void ABEnsureDFRLoaded(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sDFRHandle = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
        if (sDFRHandle != NULL) {
            sSetControlStripPresence = (DFRElementSetControlStripPresenceFn)dlsym(
                sDFRHandle, "DFRElementSetControlStripPresenceForIdentifier"
            );
            sShowsCloseBoxWhenFrontMost = (DFRSystemModalShowsCloseBoxFn)dlsym(
                sDFRHandle, "DFRSystemModalShowsCloseBoxWhenFrontMost"
            );
        }
    });
}

ABTouchBarCapabilities ABProbeTouchBarCapabilities(void) {
    ABEnsureDFRLoaded();
    ABTouchBarCapabilities caps = {0};
    caps.dfrFrameworkLoaded = (sDFRHandle != NULL);
    caps.hasControlStripPresence = (sSetControlStripPresence != NULL);
    caps.hasCloseBoxToggle = (sShowsCloseBoxWhenFrontMost != NULL);
    caps.hasAddSystemTrayItem = [NSTouchBarItem respondsToSelector:NSSelectorFromString(@"addSystemTrayItem:")];
    caps.hasRemoveSystemTrayItem = [NSTouchBarItem respondsToSelector:NSSelectorFromString(@"removeSystemTrayItem:")];
    caps.hasPresentSystemModal = [NSTouchBar respondsToSelector:NSSelectorFromString(@"presentSystemModalTouchBar:systemTrayItemIdentifier:")];
    caps.hasPresentSystemModalWithPlacement = [NSTouchBar respondsToSelector:NSSelectorFromString(@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:")];
    caps.hasDismissSystemModal = [NSTouchBar respondsToSelector:NSSelectorFromString(@"dismissSystemModalTouchBar:")];
    return caps;
}

BOOL ABAddSystemTrayItem(NSTouchBarItem *item) {
    SEL sel = NSSelectorFromString(@"addSystemTrayItem:");
    if (![NSTouchBarItem respondsToSelector:sel]) {
        return NO;
    }
    ((void (*)(id, SEL, id))objc_msgSend)([NSTouchBarItem class], sel, item);
    return YES;
}

BOOL ABRemoveSystemTrayItem(NSTouchBarItem *item) {
    SEL sel = NSSelectorFromString(@"removeSystemTrayItem:");
    if (![NSTouchBarItem respondsToSelector:sel]) {
        return NO;
    }
    ((void (*)(id, SEL, id))objc_msgSend)([NSTouchBarItem class], sel, item);
    return YES;
}

BOOL ABSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present) {
    ABEnsureDFRLoaded();
    if (sSetControlStripPresence == NULL) {
        return NO;
    }
    sSetControlStripPresence(identifier, present);
    return YES;
}

BOOL ABSetSystemModalShowsCloseBox(BOOL show) {
    ABEnsureDFRLoaded();
    if (sShowsCloseBoxWhenFrontMost == NULL) {
        return NO;
    }
    sShowsCloseBoxWhenFrontMost(show);
    return YES;
}

BOOL ABPresentSystemModalTouchBar(NSTouchBar *touchBar, NSTouchBarItemIdentifier _Nullable identifier) {
    SEL selBasic = NSSelectorFromString(@"presentSystemModalTouchBar:systemTrayItemIdentifier:");
    if ([NSTouchBar respondsToSelector:selBasic]) {
        ((void (*)(id, SEL, id, id _Nullable))objc_msgSend)(
            [NSTouchBar class], selBasic, touchBar, identifier
        );
        return YES;
    }
    SEL selWithPlacement = NSSelectorFromString(@"presentSystemModalTouchBar:placement:systemTrayItemIdentifier:");
    if ([NSTouchBar respondsToSelector:selWithPlacement]) {
        ((void (*)(id, SEL, id, NSInteger, id _Nullable))objc_msgSend)(
            [NSTouchBar class], selWithPlacement, touchBar, 1, identifier
        );
        return YES;
    }
    return NO;
}

BOOL ABMinimizeSystemModalTouchBar(NSTouchBar *touchBar) {
    SEL sel = NSSelectorFromString(@"minimizeSystemModalTouchBar:");
    if ([NSTouchBar respondsToSelector:sel]) {
        ((void (*)(id, SEL, id))objc_msgSend)([NSTouchBar class], sel, touchBar);
        return YES;
    }
    return ABDismissSystemModalTouchBar(touchBar);
}

BOOL ABDismissSystemModalTouchBar(NSTouchBar *touchBar) {
    SEL sel = NSSelectorFromString(@"dismissSystemModalTouchBar:");
    if (![NSTouchBar respondsToSelector:sel]) {
        return NO;
    }
    ((void (*)(id, SEL, id))objc_msgSend)([NSTouchBar class], sel, touchBar);
    return YES;
}
