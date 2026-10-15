#import "RDPSessionViewController.h"
#import "ModebiFreeRDPLauncher.h"

NS_ASSUME_NONNULL_BEGIN

@interface ModebiFreeRDPDiagnosticSessionViewController : RDPSessionViewController
@property (nonatomic, copy) ModebiRDPSessionEventHandler eventHandler;
- (void)modebiEndActiveSession;
@end

NS_ASSUME_NONNULL_END
