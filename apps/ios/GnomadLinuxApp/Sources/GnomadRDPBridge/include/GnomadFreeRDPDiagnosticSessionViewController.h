#import "RDPSessionViewController.h"
#import "GnomadFreeRDPLauncher.h"

NS_ASSUME_NONNULL_BEGIN

@interface GnomadFreeRDPDiagnosticSessionViewController : RDPSessionViewController
@property (nonatomic, copy) GnomadRDPSessionEventHandler eventHandler;
@property (nonatomic, copy, nullable) GnomadRDPTouchTransportHandler touchTransportHandler;
- (void)gnomadEndActiveSession;
- (void)gnomadToggleKeyboardFromToolbar;
- (void)gnomadSendShortcut:(GnomadRDPKeyboardShortcut)shortcut;
/// Shows (or clears) a non-blocking toast truthfully reporting the host's
/// live secure-desktop state -- edge-triggered: a repeated call with the
/// same value is a no-op, so a 2-second poll loop on the Swift side never
/// re-shows the toast every tick while the condition just continues.
- (void)gnomadSetSecureDesktopActive:(BOOL)active;
@end

NS_ASSUME_NONNULL_END
