#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import "RDPSessionViewController.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ModebiRDPSessionEvent) {
    ModebiRDPSessionEventConnected,
    ModebiRDPSessionEventFailed,
    ModebiRDPSessionEventDisconnected
};
typedef void (^ModebiRDPSessionEventHandler)(ModebiRDPSessionEvent event, NSString * _Nullable message);

/// Reported whenever the live session's negotiated touch transport changes.
/// `version`/`features` are only meaningful for `ModebiTouchTransportStateNative`;
/// `reason` is only populated for `ModebiTouchTransportStateFallback`/`Unavailable`.
typedef void (^ModebiRDPTouchTransportHandler)(ModebiTouchTransportState state,
                                                NSInteger version,
                                                NSInteger features,
                                                NSString * _Nullable reason);

typedef NS_ENUM(NSInteger, ModebiRDPKeyboardShortcut) {
    ModebiRDPKeyboardShortcutEscape,
    ModebiRDPKeyboardShortcutTab,
    ModebiRDPKeyboardShortcutEnter,
    ModebiRDPKeyboardShortcutArrowUp,
    ModebiRDPKeyboardShortcutArrowDown,
    ModebiRDPKeyboardShortcutArrowLeft,
    ModebiRDPKeyboardShortcutArrowRight,
    ModebiRDPKeyboardShortcutCtrlAltDelete,
};

@interface ModebiFreeRDPLauncher : NSObject

+ (void)dismissActiveSession;
+ (void)setPhoneDisplayModeForNextSession:(BOOL)enabled;
+ (void)resizeActiveSessionToWidth:(NSInteger)width height:(NSInteger)height;
+ (void)toggleKeyboardOnActiveSession;
+ (void)sendShortcutOnActiveSession:(ModebiRDPKeyboardShortcut)shortcut;
/// Sets the preferred mode for the next `presentFromViewController:...` call.
+ (void)setInputModeForNextSession:(ModebiInputMode)mode;
/// Pushes a live mode change to the active session, if any.
+ (void)setInputModeOnActiveSession:(ModebiInputMode)mode;

+ (BOOL)presentFromViewController:(UIViewController *)presentingViewController
                      displayName:(NSString *)displayName
                              host:(NSString *)host
                              port:(NSInteger)port
                          username:(NSString *)username
                          password:(NSString *)password
                             width:(NSInteger)width
                            height:(NSInteger)height
                          security:(NSInteger)security
             touchTransportHandler:(ModebiRDPTouchTransportHandler _Nullable)touchTransportHandler
                      eventHandler:(ModebiRDPSessionEventHandler)eventHandler
                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
