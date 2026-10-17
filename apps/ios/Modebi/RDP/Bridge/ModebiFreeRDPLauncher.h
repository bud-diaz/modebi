#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ModebiRDPSessionEvent) {
    ModebiRDPSessionEventConnected,
    ModebiRDPSessionEventFailed,
    ModebiRDPSessionEventDisconnected
};
typedef void (^ModebiRDPSessionEventHandler)(ModebiRDPSessionEvent event, NSString * _Nullable message);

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

+ (BOOL)presentFromViewController:(UIViewController *)presentingViewController
                      displayName:(NSString *)displayName
                              host:(NSString *)host
                              port:(NSInteger)port
                          username:(NSString *)username
                          password:(NSString *)password
                             width:(NSInteger)width
                            height:(NSInteger)height
                          security:(NSInteger)security
                      eventHandler:(ModebiRDPSessionEventHandler)eventHandler
                             error:(NSError * _Nullable * _Nullable)error;

@end

NS_ASSUME_NONNULL_END
