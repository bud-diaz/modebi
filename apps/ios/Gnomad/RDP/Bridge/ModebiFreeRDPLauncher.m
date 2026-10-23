#import "ModebiFreeRDPLauncher.h"

#import "Bookmark.h"
#import "ConnectionParams.h"
#import "RDPSession.h"
#import "ModebiFreeRDPDiagnosticSessionViewController.h"

static NSString *const ModebiFreeRDPLauncherErrorDomain = @"systems.paperweight.modebi.freerdp-launcher";
// Weak references: the presented navigation controller owns the session controller.
static NSHashTable<ModebiFreeRDPDiagnosticSessionViewController *> *ModebiActiveSessions;
static BOOL ModebiNextPhoneDisplayMode;
static ModebiInputMode ModebiNextInputMode = ModebiInputModeDirectTouch;

@implementation ModebiFreeRDPLauncher

+ (void)setPhoneDisplayModeForNextSession:(BOOL)enabled
{
	NSAssert([NSThread isMainThread], @"Display mode must be set on main thread");
	ModebiNextPhoneDisplayMode = enabled;
}

+ (void)setInputModeForNextSession:(ModebiInputMode)mode
{
	NSAssert([NSThread isMainThread], @"Input mode must be set on main thread");
	ModebiNextInputMode = mode;
}

+ (void)setInputModeOnActiveSession:(ModebiInputMode)mode
{
	[[ModebiActiveSessions anyObject] setModebiInputMode:mode];
}

+ (void)resizeActiveSessionToWidth:(NSInteger)width height:(NSInteger)height
{
	NSAssert([NSThread isMainThread], @"Resize must run on main thread");
	if (width < 200 || height < 200 || width > 4096 || height > 4096)
		return;
	[[ModebiActiveSessions anyObject] modebiRequestPhoneDisplaySize:CGSizeMake(width, height)];
}

+ (void)dismissActiveSession
{
	[[ModebiActiveSessions anyObject] modebiEndActiveSession];
}

+ (void)toggleKeyboardOnActiveSession
{
	[[ModebiActiveSessions anyObject] modebiToggleKeyboardFromToolbar];
}

+ (void)sendShortcutOnActiveSession:(ModebiRDPKeyboardShortcut)shortcut
{
	[[ModebiActiveSessions anyObject] modebiSendShortcut:shortcut];
}

+ (BOOL)presentFromViewController:(UIViewController *)presentingViewController
                      displayName:(NSString *)displayName
                              host:(NSString *)host
                              port:(NSInteger)port
                          username:(NSString *)username
                          password:(NSString *)password
                             width:(NSInteger)width
                            height:(NSInteger)height
                          security:(NSInteger)security
             touchTransportHandler:(ModebiRDPTouchTransportHandler)touchTransportHandler
                      eventHandler:(ModebiRDPSessionEventHandler)eventHandler
                             error:(NSError **)error
{
	NSAssert([NSThread isMainThread], @"RDP presentation must be on the main thread");
	if (!ModebiActiveSessions)
		ModebiActiveSessions = [[NSHashTable weakObjectsHashTable] retain];
	if ([ModebiActiveSessions anyObject])
	{
		if (error)
			*error = [NSError errorWithDomain:ModebiFreeRDPLauncherErrorDomain code:4
			                       userInfo:@{NSLocalizedDescriptionKey: @"An RDP session is already presented"}];
		return NO;
	}
	BOOL phoneDisplay = ModebiNextPhoneDisplayMode;
	ModebiNextPhoneDisplayMode = NO;
	ModebiInputMode inputMode = ModebiNextInputMode;

	if (host.length == 0)
	{
		if (error)
			*error = [NSError errorWithDomain:ModebiFreeRDPLauncherErrorDomain
			                           code:1
			                       userInfo:@{NSLocalizedDescriptionKey: @"RDP host is required"}];
		return NO;
	}

	NSInteger clampedSecurity = MIN(MAX(security, 0), 3);
	NSLog(@"[ModebiRDPSpike] ObjC launcher building ComputerBookmark host=%@ port=%ld security=%ld", host, (long)port, (long)clampedSecurity);

	NSMutableDictionary *params = [@{
		@"hostname" : host,
		@"port" : @(MAX(1, (int)port)),
		@"username" : username ?: @"",
		@"password" : password ?: @"",
		@"domain" : @"",
		@"screen_resolution_type" : @0,
		@"width" : @(MAX(64, (int)width)),
		@"height" : @(MAX(64, (int)height)),
		@"colors" : @32,
		@"security" : @(clampedSecurity),
		@"console" : @NO,
		@"remote_program" : @"",
		@"working_directory" : @"",
		@"perf_font_smoothing" : @NO,
		@"perf_menu_animation" : @NO,
		@"perf_show_desktop" : @NO,
		@"perf_window_dragging" : @NO,
		@"perf_windows_themes" : @NO,
		@"perf_remotefx" : @NO,
		// GNOME Remote Desktop closes the connection during activation when the client does not
		// advertise the Graphics Pipeline, which surfaces as MF_EXIT_CONN_FAILED (128).
		// Plain /gfx only; /gfx:AVC444 (perf_h264) stays off because the embedded build rejects it.
		@"perf_gfx" : @YES,
		@"perf_h264" : @NO,
		@"perf_desktop_composition" : @NO,
		@"enable_3g_settings" : @NO,
		@"enable_tsg_settings" : @NO,
		@"tsg_hostname" : @"",
		@"tsg_port" : @443,
		@"tsg_username" : @"",
		@"tsg_password" : @"",
		@"tsg_domain" : @""
	} mutableCopy];

	ConnectionParams *connectionParams = [[ConnectionParams alloc] initWithDictionary:params];
	[params release];

	ComputerBookmark *bookmark = [[ComputerBookmark alloc] initWithConnectionParameters:connectionParams];
	[connectionParams release];
	[bookmark setLabel:(displayName.length > 0) ? displayName : host];
	[bookmark setConntectedViaWLAN:YES];

	RDPSession *session = [[RDPSession alloc] initWithBookmark:bookmark];
	[bookmark release];

	if (!session)
	{
		if (error)
			*error = [NSError errorWithDomain:ModebiFreeRDPLauncherErrorDomain
			                           code:2
			                       userInfo:@{NSLocalizedDescriptionKey: @"iFreeRDP rejected the generated session parameters"}];
		return NO;
	}

	ModebiFreeRDPDiagnosticSessionViewController *sessionViewController =
	    [[ModebiFreeRDPDiagnosticSessionViewController alloc] initWithNibName:@"RDPSessionView"
	                                                              bundle:[NSBundle mainBundle]
	                                                             session:session];
	[session release];

	if (!sessionViewController)
	{
		if (error)
			*error = [NSError errorWithDomain:ModebiFreeRDPLauncherErrorDomain
			                           code:3
			                       userInfo:@{NSLocalizedDescriptionKey: @"Failed to create iFreeRDP session view controller"}];
		return NO;
	}

	[sessionViewController setModebiPhoneDisplayEnabled:phoneDisplay];
	if (phoneDisplay)
	{
		// `width`/`height` already carry the caller's chosen Not-Desk
		// portrait preset pixels (ModebiCore's NotDeskPortraitPreset) --
		// retain them once here rather than re-deriving/re-reading them
		// later, so rotations can't drift from what the user picked.
		[sessionViewController setModebiRequestedPhoneDisplaySize:CGSizeMake(width, height)];
	}
	[sessionViewController setModebiInputMode:inputMode];
	[sessionViewController setEventHandler:eventHandler];
	[sessionViewController setTouchTransportHandler:touchTransportHandler];
	[ModebiActiveSessions addObject:sessionViewController];
	UINavigationController *navigationController =
	    [[UINavigationController alloc] initWithRootViewController:sessionViewController];
	[sessionViewController release];
	// Hide before presentation, rather than waiting for the child viewWillAppear:
	// the translucent navigation bar otherwise flashes/overlays the RDP viewport.
	[navigationController setNavigationBarHidden:YES animated:NO];
	[navigationController setModalPresentationStyle:UIModalPresentationFullScreen];
	[presentingViewController presentViewController:navigationController animated:YES completion:nil];
	[navigationController release];
	return YES;
}

@end
