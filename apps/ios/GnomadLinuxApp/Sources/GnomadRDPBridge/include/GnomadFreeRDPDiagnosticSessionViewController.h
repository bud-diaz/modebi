#import "RDPSessionViewController.h"
#import "GnomadFreeRDPLauncher.h"

NS_ASSUME_NONNULL_BEGIN

@interface GnomadFreeRDPDiagnosticSessionViewController : RDPSessionViewController
@property (nonatomic, copy) GnomadRDPSessionEventHandler eventHandler;
@property (nonatomic, copy, nullable) GnomadRDPTouchTransportHandler touchTransportHandler;
- (void)gnomadEndActiveSession;
- (void)gnomadToggleKeyboardFromToolbar;
- (void)gnomadSendShortcut:(GnomadRDPKeyboardShortcut)shortcut;
@end

NS_ASSUME_NONNULL_END
