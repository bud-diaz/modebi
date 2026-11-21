#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "RDPSessionViewController.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, GnomadRDPSessionEvent) {
    GnomadRDPSessionEventConnected,
    GnomadRDPSessionEventFailed,
    GnomadRDPSessionEventDisconnected
};
typedef void (^GnomadRDPSessionEventHandler)(GnomadRDPSessionEvent event, NSString * _Nullable message);

/// Reported whenever the live session's negotiated touch transport changes.
/// `version`/`features` are only meaningful for `GnomadTouchTransportStateNative`;
/// `reason` is only populated for `GnomadTouchTransportStateFallback`/`Unavailable`.
typedef void (^GnomadRDPTouchTransportHandler)(GnomadTouchTransportState state,
                                                NSInteger version,
                                                NSInteger features,
                                                NSString * _Nullable reason);

typedef NS_ENUM(NSInteger, GnomadRDPKeyboardShortcut) {
    GnomadRDPKeyboardShortcutEscape,
    GnomadRDPKeyboardShortcutTab,
    GnomadRDPKeyboardShortcutEnter,
    GnomadRDPKeyboardShortcutArrowUp,
    GnomadRDPKeyboardShortcutArrowDown,
    GnomadRDPKeyboardShortcutArrowLeft,
    GnomadRDPKeyboardShortcutArrowRight,
    GnomadRDPKeyboardShortcutCtrlAltDelete,
    GnomadRDPKeyboardShortcutSuperShiftLeft,
    GnomadRDPKeyboardShortcutSuperShiftRight,
};

@interface GnomadFreeRDPLauncher : NSObject

+ (void)dismissActiveSession;
+ (void)setPhoneDisplayModeForNextSession:(BOOL)enabled;
/// Sets the Not-Desk RDP DPI hint (DesktopScaleFactor/DeviceScaleFactor
/// percentage) the next `presentFromViewController:...` call will request.
+ (void)setNotDeskScaleForNextSession:(NSUInteger)percent;
+ (void)resizeActiveSessionToWidth:(NSInteger)width height:(NSInteger)height;
+ (void)toggleKeyboardOnActiveSession;
+ (void)sendShortcutOnActiveSession:(GnomadRDPKeyboardShortcut)shortcut;
/// Sets the preferred mode for the next `presentFromViewController:...` call.
+ (void)setInputModeForNextSession:(GnomadInputMode)mode;
/// Pushes a live mode change to the active session, if any.
+ (void)setInputModeOnActiveSession:(GnomadInputMode)mode;
/// Pushes a live secure-desktop (UAC prompt, Win+L lock screen) status
/// change to the active session, if any -- see `GnomadAppState`'s poll
/// loop on the Swift side. A no-op with no active session.
+ (void)setSecureDesktopActiveOnActiveSession:(BOOL)active NS_SWIFT_NAME(setSecureDesktopActive(onActiveSession:));

+ (BOOL)presentFromViewController:(UIViewController *)presentingViewController
                      displayName:(NSString *)displayName
                              host:(NSString *)host
                              port:(NSInteger)port
                          username:(NSString *)username
                          password:(NSString *)password
                             width:(NSInteger)width
                            height:(NSInteger)height
                          security:(NSInteger)security
         pinnedCertificateFingerprint:(NSString * _Nullable)pinnedCertificateFingerprint
             touchTransportHandler:(GnomadRDPTouchTransportHandler _Nullable)touchTransportHandler
                      eventHandler:(GnomadRDPSessionEventHandler)eventHandler
                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
