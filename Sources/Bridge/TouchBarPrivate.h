#ifndef TouchBarPrivate_h
#define TouchBarPrivate_h

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Capabilities reported by runtime probing of AppKit & DFRFoundation private Touch Bar APIs.
typedef struct {
    BOOL dfrFrameworkLoaded;
    BOOL hasControlStripPresence;
    BOOL hasCloseBoxToggle;
    BOOL hasAddSystemTrayItem;
    BOOL hasRemoveSystemTrayItem;
    BOOL hasPresentSystemModal;
    BOOL hasPresentSystemModalWithPlacement;
    BOOL hasDismissSystemModal;
} ABTouchBarCapabilities;

ABTouchBarCapabilities ABProbeTouchBarCapabilities(void);

BOOL ABAddSystemTrayItem(NSTouchBarItem *item);
BOOL ABRemoveSystemTrayItem(NSTouchBarItem *item);
BOOL ABSetControlStripPresence(NSTouchBarItemIdentifier identifier, BOOL present);
BOOL ABSetSystemModalShowsCloseBox(BOOL show);
BOOL ABPresentSystemModalTouchBar(NSTouchBar *touchBar, NSTouchBarItemIdentifier _Nullable identifier);
BOOL ABMinimizeSystemModalTouchBar(NSTouchBar *touchBar);
BOOL ABDismissSystemModalTouchBar(NSTouchBar *touchBar);

NS_ASSUME_NONNULL_END

#endif /* TouchBarPrivate_h */
