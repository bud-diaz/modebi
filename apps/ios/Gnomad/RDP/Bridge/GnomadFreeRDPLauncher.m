#import "GnomadFreeRDPLauncher.h"

#import "Bookmark.h"
#import "ConnectionParams.h"
#import "RDPSession.h"
#import "GnomadFreeRDPDiagnosticSessionViewController.h"

static NSString *const GnomadFreeRDPLauncherErrorDomain = @"systems.paperweight.gnomad.freerdp-launcher";
// Weak references: the presented navigation controller owns the session controller.
static NSHashTable<GnomadFreeRDPDiagnosticSessionViewController *> *GnomadActiveSessions;
static BOOL GnomadNextPhoneDisplayMode;
// 300 matches today's unconditional default, so any caller that never
// invokes +setNotDeskScaleForNextSession: keeps the pre-existing behavior.
static NSUInteger GnomadNextNotDeskScalePercent = 300;
static GnomadInputMode GnomadNextInputMode = GnomadInputModeDirectTouch;

@implementation GnomadFreeRDPLauncher

+ (void)setPhoneDisplayModeForNextSession:(BOOL)enabled
{
	NSAssert([NSThread isMainThread], @"Display mode must be set on main thread");
	GnomadNextPhoneDisplayMode = enabled;
}

+ (void)setNotDeskScaleForNextSession:(NSUInteger)percent
{
	NSAssert([NSThread isMainThread], @"Not-Desk scale must be set on main thread");
	GnomadNextNotDeskScalePercent = percent;
}

+ (void)setInputModeForNextSession:(GnomadInputMode)mode
{
	NSAssert([NSThread isMainThread], @"Input mode must be set on main thread");
	GnomadNextInputMode = mode;
}

+ (void)setInputModeOnActiveSession:(GnomadInputMode)mode
{
	[[GnomadActiveSessions anyObject] setGnomadInputMode:mode];
}

+ (void)resizeActiveSessionToWidth:(NSInteger)width height:(NSInteger)height
{
	NSAssert([NSThread isMainThread], @"Resize must run on main thread");
	if (width < 200 || height < 200 || width > 4096 || height > 4096)
		return;
	[[GnomadActiveSessions anyObject] gnomadRequestPhoneDisplaySize:CGSizeMake(width, height)];
}

+ (void)dismissActiveSession
{
	[[GnomadActiveSessions anyObject] gnomadEndActiveSession];
}

+ (void)toggleKeyboardOnActiveSession
{
	[[GnomadActiveSessions anyObject] gnomadToggleKeyboardFromToolbar];
}

+ (void)sendShortcutOnActiveSession:(GnomadRDPKeyboardShortcut)shortcut
{
	[[GnomadActiveSessions anyObject] gnomadSendShortcut:shortcut];
}

+ (void)setSecureDesktopActiveOnActiveSession:(BOOL)active
{
	[[GnomadActiveSessions anyObject] gnomadSetSecureDesktopActive:active];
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
         pinnedCertificateFingerprint:(NSString *)pinnedCertificateFingerprint
             touchTransportHandler:(GnomadRDPTouchTransportHandler)touchTransportHandler
                      eventHandler:(GnomadRDPSessionEventHandler)eventHandler
                             error:(NSError **)error
{
	NSAssert([NSThread isMainThread], @"RDP presentation must be on the main thread");
	if (!GnomadActiveSessions)
		GnomadActiveSessions = [[NSHashTable weakObjectsHashTable] retain];
	if ([GnomadActiveSessions anyObject])
	{
		if (error)
			*error = [NSError errorWithDomain:GnomadFreeRDPLauncherErrorDomain code:4
			                       userInfo:@{NSLocalizedDescriptionKey: @"An RDP session is already presented"}];
		return NO;
	}
	BOOL phoneDisplay = GnomadNextPhoneDisplayMode;
	GnomadNextPhoneDisplayMode = NO;
	NSUInteger notDeskScalePercent = GnomadNextNotDeskScalePercent;
	GnomadInputMode inputMode = GnomadNextInputMode;

	if (host.length == 0)
	{
		if (error)
			*error = [NSError errorWithDomain:GnomadFreeRDPLauncherErrorDomain
			                           code:1
			                       userInfo:@{NSLocalizedDescriptionKey: @"RDP host is required"}];
		return NO;
	}

	NSInteger clampedSecurity = MIN(MAX(security, 0), 3);
	NSLog(@"[GnomadRDPSpike] ObjC launcher building ComputerBookmark host=%@ port=%ld security=%ld", host, (long)port, (long)clampedSecurity);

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
			*error = [NSError errorWithDomain:GnomadFreeRDPLauncherErrorDomain
			                           code:2
			                       userInfo:@{NSLocalizedDescriptionKey: @"iFreeRDP rejected the generated session parameters"}];
		return NO;
	}

	GnomadFreeRDPDiagnosticSessionViewController *sessionViewController =
	    [[GnomadFreeRDPDiagnosticSessionViewController alloc] initWithNibName:@"RDPSessionView"
	                                                              bundle:[NSBundle mainBundle]
	                                                             session:session];
	[session release];

	if (!sessionViewController)
	{
		if (error)
			*error = [NSError errorWithDomain:GnomadFreeRDPLauncherErrorDomain
			                           code:3
			                       userInfo:@{NSLocalizedDescriptionKey: @"Failed to create iFreeRDP session view controller"}];
		return NO;
	}

	[sessionViewController setGnomadPhoneDisplayEnabled:phoneDisplay];
	[sessionViewController setGnomadNotDeskScalePercent:notDeskScalePercent];
	if (phoneDisplay)
	{
		// `width`/`height` already carry the caller's chosen Not-Desk
		// portrait preset pixels (GnomadCore's NotDeskPortraitPreset) --
		// retain them once here rather than re-deriving/re-reading them
		// later, so rotations can't drift from what the user picked.
		[sessionViewController setGnomadRequestedPhoneDisplaySize:CGSizeMake(width, height)];
	}
	[sessionViewController setGnomadInputMode:inputMode];
	[sessionViewController setGnomadPinnedCertificateFingerprint:pinnedCertificateFingerprint];
	[sessionViewController setEventHandler:eventHandler];
	[sessionViewController setTouchTransportHandler:touchTransportHandler];
	[GnomadActiveSessions addObject:sessionViewController];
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
