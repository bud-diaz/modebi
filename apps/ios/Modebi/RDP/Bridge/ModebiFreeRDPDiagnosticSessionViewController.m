#import "ModebiFreeRDPDiagnosticSessionViewController.h"

#import "RDPSession.h"
#import "RDPKeyboard.h"

#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <freerdp/freerdp.h>
#import <freerdp/settings.h>
#import <winpr/input.h>

@interface RDPSessionViewController (ModebiControls)
- (IBAction)toggleKeyboard:(id)sender;
- (IBAction)disconnectSession:(id)sender;
@end

@interface ModebiFreeRDPDiagnosticSessionViewController ()
{
	UILabel *_modebiDiagnosticLabel;
	UILabel *_modebiScalingLabel;
	UIButton *_modebiKeyboardButton;
	UIButton *_modebiCloseButton;
	NSMutableString *_modebiDiagnosticText;
	BOOL _modebiTerminal;
}
- (void)modebiEmitEvent:(ModebiRDPSessionEvent)event message:(NSString *)message;
@end

static NSString *ModebiRDPDebugLogPath(void)
{
	NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
	NSString *documents = [paths firstObject];
	return [documents stringByAppendingPathComponent:@"ModebiRDPDebug.log"];
}

static void ModebiAppendDebugLine(NSString *line)
{
	NSString *formatted = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], line];
	NSString *path = ModebiRDPDebugLogPath();
	NSData *data = [formatted dataUsingEncoding:NSUTF8StringEncoding];
	if (![[NSFileManager defaultManager] fileExistsAtPath:path])
		[[NSFileManager defaultManager] createFileAtPath:path contents:nil attributes:nil];
	NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
	@try
	{
		[handle seekToEndOfFile];
		[handle writeData:data];
	}
	@finally
	{
		[handle closeFile];
	}
	NSLog(@"%@", line);
}

static NSString *ModebiSessionGeometryLine(NSString *event, RDPSession *session)
{
	rdpSettings *settings = [session getSessionParams];
	UINT32 desktopWidth = settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth) : 0;
	UINT32 desktopHeight = settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight) : 0;
	UINT32 colorDepth = settings ? freerdp_settings_get_uint32(settings, FreeRDP_ColorDepth) : 0;

	CGContextRef bitmapContext = [session bitmapContext];
	NSUInteger bitmapWidth = bitmapContext ? CGBitmapContextGetWidth(bitmapContext) : 0;
	NSUInteger bitmapHeight = bitmapContext ? CGBitmapContextGetHeight(bitmapContext) : 0;
	NSUInteger bytesPerRow = bitmapContext ? CGBitmapContextGetBytesPerRow(bitmapContext) : 0;
	void *bitmapData = bitmapContext ? CGBitmapContextGetData(bitmapContext) : NULL;

	return [NSString stringWithFormat:@"[ModebiRDPDebug] %@ desktop=%ux%u depth=%u bitmap=%lux%lu bytesPerRow=%lu data=%@",
	                                  event,
	                                  desktopWidth,
	                                  desktopHeight,
	                                  colorDepth,
	                                  (unsigned long)bitmapWidth,
	                                  (unsigned long)bitmapHeight,
	                                  (unsigned long)bytesPerRow,
	                                  bitmapData ? @"yes" : @"no"];
}

// RDPSession declares _freerdp as @private and exposes no accessor, so read it through the
// Objective-C runtime instead of patching the upstream header.
@interface RDPSession (ModebiDiagnostics)
- (UINT32)modebiLastError;
@end

@implementation RDPSession (ModebiDiagnostics)

- (UINT32)modebiLastError
{
	Ivar ivar = class_getInstanceVariable([RDPSession class], "_freerdp");
	if (!ivar)
		return 0;

	freerdp *instance = *(freerdp **)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar));
	return (instance && instance->context) ? freerdp_get_last_error(instance->context) : 0;
}

@end

static NSString *ModebiLastErrorLine(RDPSession *session)
{
	UINT32 code = [session modebiLastError];
	const char *name = freerdp_get_last_error_name(code);
	const char *description = freerdp_get_last_error_string(code);
	return [NSString stringWithFormat:@"[ModebiRDPDebug] lastError=0x%08X name=%s description=%s",
	                                  code,
	                                  name ? name : "?",
	                                  description ? description : "?"];
}

static NSString *ModebiSettingPresence(rdpSettings *settings, size_t key)
{
	const char *value = freerdp_settings_get_string(settings, key);
	return (value && value[0]) ? @"set" : @"empty";
}

static NSString *ModebiNegotiationLine(RDPSession *session)
{
	rdpSettings *settings = [session getSessionParams];
	if (!settings)
		return @"[ModebiRDPDebug] negotiation settings=nil";

	return [NSString stringWithFormat:@"[ModebiRDPDebug] negotiation port=%u sec(rdp=%d tls=%d nla=%d ext=%d) gfx=%d nsc=%d rfx=%d user=%@ domain=%@ password=%@",
	                                  (unsigned)freerdp_settings_get_uint32(settings, FreeRDP_ServerPort),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_RdpSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_TlsSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_NlaSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_ExtSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_SupportGraphicsPipeline),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_NSCodec),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_RemoteFxCodec),
	                                  ModebiSettingPresence(settings, FreeRDP_Username),
	                                  ModebiSettingPresence(settings, FreeRDP_Domain),
	                                  ModebiSettingPresence(settings, FreeRDP_Password)];
}

@implementation ModebiFreeRDPDiagnosticSessionViewController

@synthesize eventHandler = _eventHandler;

- (void)modebiEmitEvent:(ModebiRDPSessionEvent)event message:(NSString *)message
{
	// FreeRDP delegate callbacks can arrive off-main. Serialize state and UIKit teardown.
	dispatch_async(dispatch_get_main_queue(), ^{
		if (_modebiTerminal) return;
		if (event != ModebiRDPSessionEventConnected) _modebiTerminal = YES;
		if (_eventHandler) _eventHandler(event, message);
		if (_modebiTerminal) [self dismissViewControllerAnimated:YES completion:nil];
	});
}

- (void)modebiEndActiveSession
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self modebiEndActiveSession]; });
		return;
	}
	if (_modebiTerminal) return;
	[self disconnectSession:nil];
	[self modebiEmitEvent:ModebiRDPSessionEventDisconnected message:nil];
}

- (void)modebiToggleKeyboardFromToolbar
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self modebiToggleKeyboardFromToolbar]; });
		return;
	}
	[self toggleKeyboard:nil];
}

- (void)modebiSendShortcut:(ModebiRDPKeyboardShortcut)shortcut
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self modebiSendShortcut:shortcut]; });
		return;
	}
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	switch (shortcut)
	{
		case ModebiRDPKeyboardShortcutEscape:
			[keyboard sendEscapeKeyStroke];
			break;
		case ModebiRDPKeyboardShortcutTab:
			[keyboard sendVirtualKeyCode:VK_TAB];
			break;
		case ModebiRDPKeyboardShortcutEnter:
			[keyboard sendEnterKeyStroke];
			break;
		case ModebiRDPKeyboardShortcutArrowUp:
			[keyboard sendVirtualKeyCode:(VK_UP | KBDEXT)];
			break;
		case ModebiRDPKeyboardShortcutArrowDown:
			[keyboard sendVirtualKeyCode:(VK_DOWN | KBDEXT)];
			break;
		case ModebiRDPKeyboardShortcutArrowLeft:
			[keyboard sendVirtualKeyCode:(VK_LEFT | KBDEXT)];
			break;
		case ModebiRDPKeyboardShortcutArrowRight:
			[keyboard sendVirtualKeyCode:(VK_RIGHT | KBDEXT)];
			break;
		case ModebiRDPKeyboardShortcutCtrlAltDelete:
			// No dedicated secure-attention-sequence API exists in the vendored headers;
			// this sends a literal Ctrl+Alt+Delete keystroke using the same toggle calls
			// the overlay's own Ctrl/Alt IBActions already use.
			[keyboard toggleCtrlKey];
			[keyboard toggleAltKey];
			[keyboard sendVirtualKeyCode:(VK_DELETE | KBDEXT)];
			[keyboard toggleAltKey];
			[keyboard toggleCtrlKey];
			break;
	}
}

- (UIButton *)modebiOverlayButtonWithTitle:(NSString *)title action:(SEL)action
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	[[button titleLabel] setFont:[UIFont systemFontOfSize:14 weight:UIFontWeightBold]];
	[button setBackgroundColor:[[UIColor blackColor] colorWithAlphaComponent:0.72]];
	[[button layer] setCornerRadius:10.0];
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[button setAutoresizingMask:UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleBottomMargin];
	return button;
}

- (void)modebiInstallOverlayControls
{
	CGFloat top = MAX(self.view.safeAreaInsets.top, 12.0) + 8.0;
	CGFloat right = MAX(self.view.safeAreaInsets.right, 12.0) + 12.0;
	CGFloat buttonWidth = 96.0;
	CGFloat buttonHeight = 40.0;
	CGFloat gap = 8.0;
	CGFloat closeX = self.view.bounds.size.width - right - buttonWidth;
	CGFloat keyboardX = closeX - gap - buttonWidth;

	_modebiKeyboardButton = [[self modebiOverlayButtonWithTitle:@"Keyboard"
	                                                   action:@selector(modebiToggleKeyboard:)] retain];
	[_modebiKeyboardButton setFrame:CGRectMake(keyboardX, top, buttonWidth, buttonHeight)];
	[self.view addSubview:_modebiKeyboardButton];

	_modebiCloseButton = [[self modebiOverlayButtonWithTitle:@"End"
	                                                action:@selector(modebiEndSession:)] retain];
	[_modebiCloseButton setFrame:CGRectMake(closeX, top, buttonWidth, buttonHeight)];
	[self.view addSubview:_modebiCloseButton];
	[self.view bringSubviewToFront:_modebiKeyboardButton];
	[self.view bringSubviewToFront:_modebiCloseButton];
}

- (void)modebiUpdateScalingLabel
{
	rdpSettings *settings = _session ? [_session getSessionParams] : NULL;
	UINT32 desktopWidth = settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth) : 0;
	UINT32 desktopHeight = settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight) : 0;
	if (self.modebiPhoneDisplayEnabled && desktopWidth >= 200 && desktopHeight >= 200)
		[_modebiScalingLabel setText:[NSString stringWithFormat:@"Phone display %ux%u", desktopWidth, desktopHeight]];
	else
		[_modebiScalingLabel setText:[NSString stringWithFormat:
		    @"Fixed %ux%u — scaled to fit, not resized", desktopWidth, desktopHeight]];
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	_modebiDiagnosticText = [[NSMutableString alloc] init];
	_modebiDiagnosticLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 96, self.view.bounds.size.width - 24, 132)];
	[_modebiDiagnosticLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin];
	[_modebiDiagnosticLabel setNumberOfLines:0];
	[_modebiDiagnosticLabel setTextColor:[UIColor whiteColor]];
	[_modebiDiagnosticLabel setBackgroundColor:[[UIColor blackColor] colorWithAlphaComponent:0.72]];
	[_modebiDiagnosticLabel setFont:[UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightSemibold]];
	[_modebiDiagnosticLabel setText:@"Modebi RDP debug overlay waiting…"];
	[self.view addSubview:_modebiDiagnosticLabel];

	_modebiScalingLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 56, self.view.bounds.size.width - 24, 20)];
	[_modebiScalingLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin];
	[_modebiScalingLabel setNumberOfLines:1];
	[_modebiScalingLabel setTextColor:[UIColor whiteColor]];
	[_modebiScalingLabel setBackgroundColor:[[UIColor blackColor] colorWithAlphaComponent:0.72]];
	[_modebiScalingLabel setFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
	[self modebiUpdateScalingLabel];
	[self.view addSubview:_modebiScalingLabel];

	[self modebiInstallOverlayControls];
	[self modebiRecord:@"[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log controls=keyboard,end"];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	CGFloat top = MAX(self.view.safeAreaInsets.top, 12.0) + 8.0;
	CGFloat right = MAX(self.view.safeAreaInsets.right, 12.0) + 12.0;
	CGFloat buttonWidth = 96.0;
	CGFloat buttonHeight = 40.0;
	CGFloat gap = 8.0;
	CGFloat closeX = self.view.bounds.size.width - right - buttonWidth;
	CGFloat keyboardX = closeX - gap - buttonWidth;
	[_modebiKeyboardButton setFrame:CGRectMake(keyboardX, top, buttonWidth, buttonHeight)];
	[_modebiCloseButton setFrame:CGRectMake(closeX, top, buttonWidth, buttonHeight)];
	CGFloat scalingLabelTop = top + buttonHeight + 8.0;
	[_modebiScalingLabel setFrame:CGRectMake(12, scalingLabelTop, self.view.bounds.size.width - 24, 20)];
	[_modebiDiagnosticLabel setFrame:CGRectMake(12, scalingLabelTop + 24.0, self.view.bounds.size.width - 24, 132)];
	// fitSessionViewToViewport (inherited) already ran as part of super's call above, so
	// the remote resolution/scale shown here stays accurate across every rotation.
	[self modebiUpdateScalingLabel];
}

- (void)dealloc
{
	[_modebiDiagnosticLabel release];
	[_modebiScalingLabel release];
	[_modebiKeyboardButton release];
	[_modebiCloseButton release];
	[_modebiDiagnosticText release];
	[_eventHandler release];
	[super dealloc];
}

- (void)modebiToggleKeyboard:(id)sender
{
	[self modebiRecord:@"[ModebiRDPDebug] overlayKeyboardButtonTapped"];
	[self toggleKeyboard:sender];
}

- (void)modebiEndSession:(id)sender
{
	[self modebiRecord:@"[ModebiRDPDebug] overlayEndButtonTapped"];
	[self modebiEndActiveSession];
}

- (void)modebiRecord:(NSString *)line
{
	ModebiAppendDebugLine(line);
	if (!_modebiDiagnosticText)
		_modebiDiagnosticText = [[NSMutableString alloc] init];
	[_modebiDiagnosticText appendFormat:@"%@\n", line];
	NSArray<NSString *> *lines = [_modebiDiagnosticText componentsSeparatedByString:@"\n"];
	NSUInteger start = lines.count > 10 ? lines.count - 10 : 0;
	NSArray<NSString *> *tail = [lines subarrayWithRange:NSMakeRange(start, lines.count - start)];
	NSString *visible = [tail componentsJoinedByString:@"\n"];
	dispatch_async(dispatch_get_main_queue(), ^{
		[_modebiDiagnosticLabel setText:visible];
		[self.view bringSubviewToFront:_modebiDiagnosticLabel];
	});
}

- (void)sessionWillConnect:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionWillConnect"];
	[self modebiRecord:ModebiSessionGeometryLine(@"willConnect", session)];
	[self modebiRecord:ModebiNegotiationLine(session)];
	[super sessionWillConnect:session];
}

- (void)sessionDidConnect:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionDidConnect"];
	[self modebiRecord:ModebiSessionGeometryLine(@"didConnect", session)];
	[super sessionDidConnect:session];
	[self modebiEmitEvent:ModebiRDPSessionEventConnected message:nil];
}

- (void)sessionBitmapContextWillChange:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionBitmapContextWillChange"];
	[self modebiRecord:ModebiSessionGeometryLine(@"bitmapWillChange", session)];
	[super sessionBitmapContextWillChange:session];
}

- (void)sessionBitmapContextDidChange:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionBitmapContextDidChange"];
	[self modebiRecord:ModebiSessionGeometryLine(@"bitmapDidChange", session)];
	[super sessionBitmapContextDidChange:session];
	[self modebiUpdateScalingLabel];
}

- (void)session:(RDPSession *)session needsRedrawInRect:(CGRect)rect
{
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] needsRedraw rect=%@", NSStringFromCGRect(rect)]];
	[super session:session needsRedrawInRect:rect];
}

- (NSString *)modebiConnectionFailureMessageForReason:(int)reason session:(RDPSession *)session
{
	UINT32 code = [session modebiLastError];
	const char *description = freerdp_get_last_error_string(code);
	switch (reason)
	{
		case 128:
			return [NSString stringWithFormat:@"RDP connection failed before login/render.\nFreeRDP: %s (0x%08X)\nGNOME Remote Desktop requires NLA and its own RDP credentials (grdctl rdp set-credentials).",
			                                  (code && description) ? description : "no error recorded",
			                                  code];
		case 129:
			return @"RDP connection was cancelled before the desktop rendered.";
		case 130:
			return @"RDP login timed out before the desktop rendered. Check credentials, target load, and network path.";
		default:
			return [NSString stringWithFormat:@"RDP connection failed before the desktop rendered. FreeRDP reason=%d.", reason];
	}
}

- (void)modebiShowConnectionFailureMessage:(NSString *)message
{
	dispatch_async(dispatch_get_main_queue(), ^{
		UILabel *failureLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 220, self.view.bounds.size.width - 32, 180)];
		[failureLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin];
		[failureLabel setNumberOfLines:0];
		[failureLabel setTextColor:[UIColor whiteColor]];
		[failureLabel setBackgroundColor:[[UIColor colorWithRed:0.55 green:0.05 blue:0.05 alpha:1.0] colorWithAlphaComponent:0.88]];
		[failureLabel setFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
		[failureLabel setText:[NSString stringWithFormat:@"Modebi RDP connection failed\n\n%@", message]];
		[self.view addSubview:failureLabel];
		[self.view bringSubviewToFront:failureLabel];
		[failureLabel release];
	});
}

- (void)session:(RDPSession *)session didFailToConnect:(int)reason
{
	NSString *message = [self modebiConnectionFailureMessageForReason:reason session:session];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] didFailToConnect reason=%d message=%@", reason, message]];
	[self modebiRecord:ModebiLastErrorLine(session)];
	[self modebiRecord:ModebiNegotiationLine(session)];
	[self modebiRecord:ModebiSessionGeometryLine(@"didFailToConnect", session)];
	[self modebiShowConnectionFailureMessage:message];
	[super session:session didFailToConnect:reason];
	[self modebiEmitEvent:ModebiRDPSessionEventFailed message:message];
}

- (void)sessionDidDisconnect:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionDidDisconnect"];
	[self modebiRecord:ModebiSessionGeometryLine(@"didDisconnect", session)];
	[super sessionDidDisconnect:session];
	[self modebiEmitEvent:ModebiRDPSessionEventDisconnected message:nil];
}

@end
