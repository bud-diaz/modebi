#import "RDPSessionViewController.h"
#import "ModebiFreeRDPLauncher.h"

NS_ASSUME_NONNULL_BEGIN

@interface ModebiFreeRDPDiagnosticSessionViewController : RDPSessionViewController
@property (nonatomic, copy) ModebiRDPSessionEventHandler eventHandler;
@property (nonatomic, copy, nullable) ModebiRDPTouchTransportHandler touchTransportHandler;
- (void)modebiEndActiveSession;
- (void)modebiToggleKeyboardFromToolbar;
- (void)modebiSendShortcut:(ModebiRDPKeyboardShortcut)shortcut;
@end

NS_ASSUME_NONNULL_END
