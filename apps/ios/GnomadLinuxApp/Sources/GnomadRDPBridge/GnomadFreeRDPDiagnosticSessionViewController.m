#import "GnomadFreeRDPDiagnosticSessionViewController.h"

#import "GnomadGlass.h"
#import "GnomadNodeGeometry.h"
#import "RDPSession.h"
#import "RDPKeyboard.h"
#import "Toast+UIView.h"

#import <CoreGraphics/CoreGraphics.h>
#import <QuartzCore/QuartzCore.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <freerdp/freerdp.h>
#import <freerdp/settings.h>
#import <winpr/input.h>

@interface RDPSessionViewController (GnomadControls)
- (IBAction)toggleKeyboard:(id)sender;
- (IBAction)disconnectSession:(id)sender;
- (BOOL)isKeyboardActive;
@end

@interface GnomadFreeRDPDiagnosticSessionViewController ()
{
	UIView *_gnomadControlBar; // the collapsed GNOMAD Node (54pt circle)
	UIButton *_gnomadNodeButton;
	UIView *_gnomadNodePanel; // transparent icon container
	NSArray *_gnomadNodeIcons;
	UIControl *_gnomadNodeCatcher; // swallows + dismisses outside taps while expanded
	UIView *_gnomadNegotiationOverlay;
	UILabel *_gnomadNegotiationLabel;
	UILabel *_gnomadNegotiationDetail;
	NSDate *_gnomadConnectedAt;
	UIViewPropertyAnimator *_gnomadBarAnimator;
	UIViewPropertyAnimator *_gnomadDockAnimator;
	UIView *_gnomadUtilityPad;
	UIPanGestureRecognizer *_gnomadControlBarPanRecognizer;
	CGPoint _gnomadControlBarCenter; // CGPointZero until dragged or restored for this orientation
	CGPoint _gnomadPanStartCenter;
	CGFloat _gnomadKeyboardHeight; // 0 while the system keyboard is hidden

	BOOL _gnomadNodeExpanded;
	BOOL _gnomadNodeLayoutKnown;
	BOOL _gnomadNodeLandscape;
	CGSize _gnomadLastViewSize;
	UIEdgeInsets _gnomadLastSafeInsets;
	BOOL _gnomadUtilityPadVisible;
	BOOL _gnomadTerminal;
	BOOL _gnomadFirstFrameSeen;
	BOOL _gnomadSecureDesktopActive; // edge-trigger guard for -gnomadSetSecureDesktopActive:
}
- (void)gnomadEmitEvent:(GnomadRDPSessionEvent)event message:(NSString *)message;
@end

// GNOMAD OS palette (docs/gnomad-redesign-spec.md section 2), duplicated here
// as literal UIColors rather than shared with the SwiftUI-side `GnomadPalette`:
// this file compiles with `-fno-objc-arc` as part of the native FreeRDP
// bridge, which has no dependency on the GnomadUI Swift package at all.
static UIColor *GnomadColor(uint32_t hex, CGFloat alpha)
{
	return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
	                       green:((hex >> 8) & 0xFF) / 255.0
	                        blue:(hex & 0xFF) / 255.0
	                       alpha:alpha];
}
static UIColor *GnomadSurfaceColor(void) { return GnomadColor(0x342A43, 1.0); }
static UIColor *GnomadTangerineColor(void) { return GnomadColor(0xFF9A55, 1.0); }
static UIColor *GnomadLavenderColor(void) { return GnomadColor(0xB6A3E3, 1.0); }
static UIColor *GnomadIvoryColor(void) { return GnomadColor(0xFFF8EF, 1.0); }
static UIColor *GnomadRoseColor(void) { return GnomadColor(0xF08B96, 1.0); }

static NSString *GnomadRDPDebugLogPath(void)
{
	NSArray<NSString *> *paths = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
	NSString *documents = [paths firstObject];
	return [documents stringByAppendingPathComponent:@"GnomadRDPDebug.log"];
}

static void GnomadAppendDebugLine(NSString *line)
{
	NSString *formatted = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], line];
	NSString *path = GnomadRDPDebugLogPath();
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

static NSString *GnomadSessionGeometryLine(NSString *event, RDPSession *session)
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

	return [NSString stringWithFormat:@"[GnomadRDPDebug] %@ desktop=%ux%u depth=%u bitmap=%lux%lu bytesPerRow=%lu data=%@",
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
@interface RDPSession (GnomadDiagnostics)
- (UINT32)gnomadLastError;
@end

@implementation RDPSession (GnomadDiagnostics)

- (UINT32)gnomadLastError
{
	Ivar ivar = class_getInstanceVariable([RDPSession class], "_freerdp");
	if (!ivar)
		return 0;

	freerdp *instance = *(freerdp **)((uint8_t *)(__bridge void *)self + ivar_getOffset(ivar));
	return (instance && instance->context) ? freerdp_get_last_error(instance->context) : 0;
}

@end

static NSString *GnomadLastErrorLine(RDPSession *session)
{
	UINT32 code = [session gnomadLastError];
	const char *name = freerdp_get_last_error_name(code);
	const char *description = freerdp_get_last_error_string(code);
	return [NSString stringWithFormat:@"[GnomadRDPDebug] lastError=0x%08X name=%s description=%s",
	                                  code,
	                                  name ? name : "?",
	                                  description ? description : "?"];
}

static NSString *GnomadSettingPresence(rdpSettings *settings, size_t key)
{
	const char *value = freerdp_settings_get_string(settings, key);
	return (value && value[0]) ? @"set" : @"empty";
}

static NSString *GnomadNegotiationLine(RDPSession *session)
{
	rdpSettings *settings = [session getSessionParams];
	if (!settings)
		return @"[GnomadRDPDebug] negotiation settings=nil";

	return [NSString stringWithFormat:@"[GnomadRDPDebug] negotiation port=%u sec(rdp=%d tls=%d nla=%d ext=%d) gfx=%d nsc=%d rfx=%d user=%@ domain=%@ password=%@",
	                                  (unsigned)freerdp_settings_get_uint32(settings, FreeRDP_ServerPort),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_RdpSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_TlsSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_NlaSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_ExtSecurity),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_SupportGraphicsPipeline),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_NSCodec),
	                                  (int)freerdp_settings_get_bool(settings, FreeRDP_RemoteFxCodec),
	                                  GnomadSettingPresence(settings, FreeRDP_Username),
	                                  GnomadSettingPresence(settings, FreeRDP_Domain),
	                                  GnomadSettingPresence(settings, FreeRDP_Password)];
}

@implementation GnomadFreeRDPDiagnosticSessionViewController

@synthesize eventHandler = _eventHandler;
@synthesize touchTransportHandler = _touchTransportHandler;

- (void)gnomadEmitEvent:(GnomadRDPSessionEvent)event message:(NSString *)message
{
	// FreeRDP delegate callbacks can arrive off-main. Serialize state and UIKit teardown.
	dispatch_async(dispatch_get_main_queue(), ^{
		if (_gnomadTerminal) return;
		if (event != GnomadRDPSessionEventConnected) _gnomadTerminal = YES;
		if (_eventHandler) _eventHandler(event, message);
		if (_gnomadTerminal) [self dismissViewControllerAnimated:YES completion:nil];
	});
}

- (void)gnomadEndActiveSession
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadEndActiveSession]; });
		return;
	}
	if (_gnomadTerminal) return;
	[self disconnectSession:nil];
	[self gnomadEmitEvent:GnomadRDPSessionEventDisconnected message:nil];
}

- (void)gnomadToggleKeyboardFromToolbar
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadToggleKeyboardFromToolbar]; });
		return;
	}
	[self toggleKeyboard:nil];
}

- (void)gnomadSetSecureDesktopActive:(BOOL)active
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadSetSecureDesktopActive:active]; });
		return;
	}
	if (active == _gnomadSecureDesktopActive) return;
	_gnomadSecureDesktopActive = active;
	NSString *message = active
	    ? @"Waiting for the host's secure desktop (UAC prompt or lock screen) to clear…"
	    : @"Secure desktop cleared -- resuming.";
	[[self view] makeToast:message duration:(active ? ToastDurationLong : ToastDurationNormal) position:@"top"];
}

- (void)gnomadSendShortcut:(GnomadRDPKeyboardShortcut)shortcut
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadSendShortcut:shortcut]; });
		return;
	}
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	switch (shortcut)
	{
		case GnomadRDPKeyboardShortcutEscape:
			[keyboard sendEscapeKeyStroke];
			break;
		case GnomadRDPKeyboardShortcutTab:
			[keyboard sendVirtualKeyCode:VK_TAB];
			break;
		case GnomadRDPKeyboardShortcutEnter:
			[keyboard sendEnterKeyStroke];
			break;
		case GnomadRDPKeyboardShortcutArrowUp:
			[keyboard sendVirtualKeyCode:(VK_UP | KBDEXT)];
			break;
		case GnomadRDPKeyboardShortcutArrowDown:
			[keyboard sendVirtualKeyCode:(VK_DOWN | KBDEXT)];
			break;
		case GnomadRDPKeyboardShortcutArrowLeft:
			[keyboard sendVirtualKeyCode:(VK_LEFT | KBDEXT)];
			break;
		case GnomadRDPKeyboardShortcutArrowRight:
			[keyboard sendVirtualKeyCode:(VK_RIGHT | KBDEXT)];
			break;
		case GnomadRDPKeyboardShortcutCtrlAltDelete:
			// No dedicated secure-attention-sequence API exists in the vendored headers;
			// this sends a literal Ctrl+Alt+Delete keystroke using the same toggle calls
			// the overlay's own Ctrl/Alt IBActions already use.
			[keyboard toggleCtrlKey];
			[keyboard toggleAltKey];
			[keyboard sendVirtualKeyCode:(VK_DELETE | KBDEXT)];
			[keyboard toggleAltKey];
			[keyboard toggleCtrlKey];
			break;
		case GnomadRDPKeyboardShortcutSuperShiftLeft:
			[keyboard toggleWinKey];
			[keyboard toggleShiftKey];
			[keyboard sendVirtualKeyCode:(VK_LEFT | KBDEXT)];
			[keyboard toggleShiftKey];
			[keyboard toggleWinKey];
			break;
		case GnomadRDPKeyboardShortcutSuperShiftRight:
			[keyboard toggleWinKey];
			[keyboard toggleShiftKey];
			[keyboard sendVirtualKeyCode:(VK_RIGHT | KBDEXT)];
			[keyboard toggleShiftKey];
			[keyboard toggleWinKey];
			break;
	}
}

#pragma mark - Input mode control

// Secondary line on the Node's Input Mode row (spec 11.2): "Touch (Direct)"
// or "Precision", plus the negotiated transport when Direct Touch is not
// running natively, so the selected mode is always clear.
- (NSString *)gnomadModeRowDetail
{
	if (self.gnomadInputMode == GnomadInputModeMouseCompatibility)
		return @"Precision";
	switch (self.gnomadTouchTransportState)
	{
		case GnomadTouchTransportStateFallback:
			return @"Touch (Direct) · mouse fallback";
		case GnomadTouchTransportStateUnavailable:
			return @"Touch (Direct) · unavailable";
		case GnomadTouchTransportStateNegotiating:
			return @"Touch (Direct) · starting";
		case GnomadTouchTransportStateNative:
		default:
			return @"Touch (Direct)";
	}
}

- (NSString *)gnomadModeStatusLine
{
	if (self.gnomadInputMode == GnomadInputModeMouseCompatibility)
		return @"Precision (mouse pointer)";
	switch (self.gnomadTouchTransportState)
	{
		case GnomadTouchTransportStateNative:
			return @"Direct Touch — native multi-touch active";
		case GnomadTouchTransportStateFallback:
			return [NSString stringWithFormat:@"Direct Touch — Mouse fallback (%@)",
			                                  self.gnomadTouchTransportReason ?: @"RDPEI unavailable"];
		case GnomadTouchTransportStateUnavailable:
			return [NSString stringWithFormat:@"Direct Touch — unavailable (%@)",
			                                  self.gnomadTouchTransportReason ?: @"unknown reason"];
		case GnomadTouchTransportStateNegotiating:
		default:
			return @"Direct Touch — negotiating";
	}
}

// Display/Session details: real session data only, never secrets.
- (NSString *)gnomadDisplayDetailLine
{
	rdpSettings *settings = _session ? [_session getSessionParams] : NULL;
	if (!settings) return @"Not available yet.";
	UINT32 width = freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth);
	UINT32 height = freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight);
	if (width == 0 || height == 0) return @"Not available yet.";
	return [NSString stringWithFormat:@"%u×%u (negotiated desktop size)", width, height];
}

- (NSString *)gnomadSessionDetailLine
{
	NSMutableString *line = [NSMutableString stringWithString:@"Connected"];
	if (_gnomadConnectedAt) {
		NSInteger minutes = (NSInteger)(-[_gnomadConnectedAt timeIntervalSinceNow] / 60.0);
		[line appendFormat:@" for %ld min", (long)minutes];
	}
	[line appendFormat:@"\nDesktop: %@\nInput: %@", [self gnomadDisplayDetailLine], [self gnomadModeStatusLine]];
	return line;
}

- (void)gnomadPresentInfoAlertWithTitle:(NSString *)title message:(NSString *)message
{
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
	                                                                 message:message
	                                                          preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

// Input mode picker (spec 10.3/11.2): explicit, never an automatic switch.
- (void)gnomadTapModeButton:(id)sender
{
	CGRect sourceRect = [sender isKindOfClass:[UIView class]]
		? [(UIView *)sender convertRect:[(UIView *)sender bounds] toView:self.view] : _gnomadControlBar.frame;
	[self gnomadSetNodeExpanded:NO];
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Input Mode"
	                                                                message:[self gnomadModeStatusLine]
	                                                         preferredStyle:UIAlertControllerStyleActionSheet];

	NSString *directTitle = (self.gnomadInputMode == GnomadInputModeDirectTouch) ? @"✓ Touch (Direct)" : @"Touch (Direct)";
	[sheet addAction:[UIAlertAction actionWithTitle:directTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self gnomadSelectInputMode:GnomadInputModeDirectTouch];
	                                         }]];

	NSString *precisionTitle = (self.gnomadInputMode == GnomadInputModeMouseCompatibility) ? @"✓ Precision (mouse pointer)" : @"Precision (mouse pointer)";
	[sheet addAction:[UIAlertAction actionWithTitle:precisionTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self gnomadSelectInputMode:GnomadInputModeMouseCompatibility];
	                                         }]];

	NSString *cursorTitle = self.gnomadShowCursorInDirectTouchOverride
	    ? @"Hide cursor in Direct Touch (debug)"
	    : @"Show cursor in Direct Touch (debug)";
	[sheet addAction:[UIAlertAction actionWithTitle:cursorTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self setGnomadShowCursorInDirectTouchOverride:!self.gnomadShowCursorInDirectTouchOverride];
	                                         }]];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

	// Action sheets need a source for their popover anchor on iPad.
	sheet.popoverPresentationController.sourceView = self.view;
	sheet.popoverPresentationController.sourceRect = sourceRect;
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)gnomadSelectInputMode:(GnomadInputMode)mode
{
	if (self.gnomadInputMode == mode) return;
	UISelectionFeedbackGenerator *feedback = [[UISelectionFeedbackGenerator alloc] init];
	[feedback selectionChanged];
	[feedback release];
	[self setGnomadInputMode:mode];
}

- (void)gnomadInputModeDidChange:(GnomadInputMode)mode
{
	[super gnomadInputModeDidChange:mode];
	[self gnomadSyncNodeRowDetails];
	[self gnomadRecord:[NSString stringWithFormat:@"[GnomadRDPDebug] inputModeChanged mode=%ld", (long)mode]];
}

- (void)gnomadTouchTransportDidChange
{
	[super gnomadTouchTransportDidChange];
	[self gnomadSyncNodeRowDetails];
	[self gnomadRecord:[NSString stringWithFormat:@"[GnomadRDPDebug] touchTransportChanged state=%ld reason=%@",
	                                              (long)self.gnomadTouchTransportState,
	                                              self.gnomadTouchTransportReason ?: @"-"]];
	if (_touchTransportHandler)
		_touchTransportHandler(self.gnomadTouchTransportState, self.gnomadTouchTransportVersion,
		                       self.gnomadTouchTransportFeatures, self.gnomadTouchTransportReason);
}

#pragma mark - GNOMAD Node (docs/gnomad-redesign-spec.md sections 10.4 and 11)

// The Living Terminal hood on the spec's 128-unit master, shared verbatim
// with `GnomadMascot.swift` and `scripts/gnomad_brand_assets.py`. Change all
// three together.
static UIBezierPath *GnomadHoodPath(void)
{
	UIBezierPath *p = [UIBezierPath bezierPath];
	[p moveToPoint:CGPointMake(67, 10)];
	[p addCurveToPoint:CGPointMake(89, 27) controlPoint1:CGPointMake(77, 10) controlPoint2:CGPointMake(83, 17)];
	[p addCurveToPoint:CGPointMake(107, 78) controlPoint1:CGPointMake(99, 43) controlPoint2:CGPointMake(107, 61)];
	[p addCurveToPoint:CGPointMake(80, 104) controlPoint1:CGPointMake(107, 95) controlPoint2:CGPointMake(96, 104)];
	[p addLineToPoint:CGPointMake(50, 104)];
	[p addCurveToPoint:CGPointMake(21, 80) controlPoint1:CGPointMake(32, 104) controlPoint2:CGPointMake(21, 95)];
	[p addCurveToPoint:CGPointMake(45, 27) controlPoint1:CGPointMake(21, 63) controlPoint2:CGPointMake(31, 44)];
	[p addCurveToPoint:CGPointMake(67, 10) controlPoint1:CGPointMake(52, 18) controlPoint2:CGPointMake(58, 10)];
	[p closePath];
	return p;
}

static UIBezierPath *GnomadFacePath(void)
{
	UIBezierPath *p = [UIBezierPath bezierPath];
	[p moveToPoint:CGPointMake(65, 42)];
	[p addCurveToPoint:CGPointMake(92, 76) controlPoint1:CGPointMake(77, 42) controlPoint2:CGPointMake(92, 61)];
	[p addCurveToPoint:CGPointMake(75, 91) controlPoint1:CGPointMake(92, 86) controlPoint2:CGPointMake(85, 91)];
	[p addLineToPoint:CGPointMake(55, 91)];
	[p addCurveToPoint:CGPointMake(38, 76) controlPoint1:CGPointMake(45, 91) controlPoint2:CGPointMake(38, 85)];
	[p addCurveToPoint:CGPointMake(65, 42) controlPoint1:CGPointMake(38, 61) controlPoint2:CGPointMake(53, 42)];
	[p closePath];
	return p;
}

// The simplified hood symbol (spec 5.5): gradient hood, near-black face and
// a white `>_` prompt, no feet. Below 32pt the prompt is enlarged ~25% so it
// stays legible at Node scale (spec 5.1 responsive rule).
static UIImage *GnomadHoodImage(CGFloat size)
{
	// Crop the 128-unit grid to the hood's padded bounds (x15..113, y8..106).
	CGFloat scale = size / 98.0;
	CGAffineTransform grid = CGAffineTransformScale(CGAffineTransformMakeTranslation(-15.0 * scale, -8.0 * scale), scale, scale);
	BOOL enlarge = size < 32.0;

	UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
	[format setOpaque:NO];
	UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
	UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
		CGContextRef context = [rendererContext CGContext];

		UIBezierPath *hood = GnomadHoodPath();
		[hood applyTransform:grid];
		CGRect bounds = [hood bounds];
		CGFloat components[] = {
			1.000, 0.816, 0.604, 1.0, // #FFD09A
			1.000, 0.604, 0.333, 1.0, // #FF9A55
			0.937, 0.510, 0.412, 1.0, // #EF8269
			0.714, 0.639, 0.890, 1.0, // #B6A3E3
		};
		CGFloat locations[] = { 0.0, 0.37, 0.62, 1.0 };
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 4);
		CGContextSaveGState(context);
		[hood addClip];
		CGContextDrawLinearGradient(context, gradient,
		                            CGPointMake(CGRectGetMaxX(bounds), CGRectGetMinY(bounds)),
		                            CGPointMake(CGRectGetMinX(bounds), CGRectGetMaxY(bounds)), 0);
		CGContextRestoreGState(context);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);

		UIBezierPath *face = GnomadFacePath();
		[face applyTransform:grid];
		[GnomadColor(0x100D16, 1.0) setFill];
		[face fill];

		CGAffineTransform promptTransform = grid;
		if (enlarge) {
			CGAffineTransform zoom = CGAffineTransformMakeTranslation(64, 70);
			zoom = CGAffineTransformScale(zoom, 1.25, 1.25);
			zoom = CGAffineTransformTranslate(zoom, -64, -70);
			promptTransform = CGAffineTransformConcat(zoom, grid);
		}
		UIBezierPath *prompt = [UIBezierPath bezierPath];
		[prompt moveToPoint:CGPointMake(51, 63)];
		[prompt addLineToPoint:CGPointMake(59, 70)];
		[prompt addLineToPoint:CGPointMake(51, 77)];
		[prompt moveToPoint:CGPointMake(63, 78)];
		[prompt addLineToPoint:CGPointMake(76, 78)];
		[prompt applyTransform:promptTransform];
		[prompt setLineWidth:5.5 * scale * (enlarge ? 1.25 : 1.0)];
		[prompt setLineCapStyle:kCGLineCapRound];
		[prompt setLineJoinStyle:kCGLineJoinRound];
		[[UIColor whiteColor] setStroke];
		[prompt stroke];
	}];
	[renderer release];
	return image;
}

static UIFont *GnomadMonoFont(CGFloat size, BOOL semibold)
{
	// Registered process-wide by the SwiftUI side (`GnomadFonts`); falls back
	// to the system monospace design with matching metrics.
	UIFont *font = [UIFont fontWithName:(semibold ? @"IBMPlexMono-SmBld" : @"IBMPlexMono-Medm") size:size];
	return font ?: [UIFont monospacedSystemFontOfSize:size weight:(semibold ? UIFontWeightSemibold : UIFontWeightMedium)];
}

static UIFont *GnomadUIFont(CGFloat size, UIFontWeight weight)
{
	NSString *name = weight >= UIFontWeightBold ? @"Geist-Bold" : (weight >= UIFontWeightSemibold ? @"Geist-SemiBold" : @"Geist-Regular");
	UIFont *font = [UIFont fontWithName:name size:size];
	return font ?: [UIFont systemFontOfSize:size weight:weight];
}

static NSString *GnomadNodePositionDefaultsKey(CGSize bounds)
{
	return bounds.width > bounds.height ? @"ui.node_position.landscape" : @"ui.node_position.portrait";
}

static const CGFloat kGnomadNodeDiameter = 54.0;
static const CGFloat kGnomadNodeEdgeClearance = 8.0;
// Tag for the glass subview `gnomadOverlayButtonWithTitle:action:` inserts,
// so `gnomadSetUtilityModifierButton:active:` can hide it and reveal the
// flat active-highlight color underneath -- outside the 0/1001-1003 range
// already used by utility key button tags themselves.
static const NSInteger kGnomadGlassSubviewTag = 7001;

- (UIButton *)gnomadOverlayButtonWithTitle:(NSString *)title action:(SEL)action
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:GnomadIvoryColor() forState:UIControlStateNormal];
	[[button titleLabel] setFont:GnomadUIFont(14, UIFontWeightBold)];
	[[button layer] setCornerRadius:10.0];
	[[button layer] setBorderWidth:1.0];
	[[button layer] setBorderColor:[GnomadColor(0x675477, 0.55) CGColor]];
	UIView *glass = GnomadGlassView([button bounds], GnomadGlassTintLavender, 10.0);
	[glass setTag:kGnomadGlassSubviewTag];
	[button insertSubview:glass atIndex:0];
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

// Collapsed Node (spec 10.4): a 54pt deep-plum circle with a lavender rim
// and the hood symbol, no text label. The pan recognizer lives on the Node
// itself and cancels the button's touch once a drag starts, so dragging
// never opens the menu.
- (void)gnomadInstallOverlayControls
{
	_gnomadControlBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kGnomadNodeDiameter, kGnomadNodeDiameter)];
	[_gnomadControlBar addSubview:GnomadGlassView([_gnomadControlBar bounds], GnomadGlassTintPlum, kGnomadNodeDiameter / 2.0)];
	CALayer *layer = [_gnomadControlBar layer];
	[layer setCornerRadius:kGnomadNodeDiameter / 2.0];
	[layer setBorderWidth:1.0];
	[layer setBorderColor:[GnomadColor(0xB6A3E3, 0.4) CGColor]];
	[layer setShadowColor:[[UIColor blackColor] CGColor]];
	[layer setShadowOpacity:0.45];
	[layer setShadowRadius:12.0];
	[layer setShadowOffset:CGSizeMake(0, 8)];
	[_gnomadControlBar setAccessibilityViewIsModal:NO];

	_gnomadNodeButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
	[_gnomadNodeButton setFrame:[_gnomadControlBar bounds]];
	[_gnomadNodeButton setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	UIImage *mark = [GnomadHoodImage(30.0) imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
	[_gnomadNodeButton setImage:mark forState:UIControlStateNormal];
	[_gnomadNodeButton setAdjustsImageWhenHighlighted:YES];
	[_gnomadNodeButton setAccessibilityLabel:@"GNOMAD controls"];
	[_gnomadNodeButton setAccessibilityHint:@"Opens desktop, keyboard, input, display, session and disconnect controls."];
	[_gnomadNodeButton addTarget:self action:@selector(gnomadToggleNode:) forControlEvents:UIControlEventTouchUpInside];
	[_gnomadControlBar addSubview:_gnomadNodeButton];

	_gnomadControlBarPanRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self
	                                                                         action:@selector(gnomadControlBarPanned:)];
	[_gnomadControlBar addGestureRecognizer:_gnomadControlBarPanRecognizer];

	[self.view addSubview:_gnomadControlBar];
	[self gnomadLoadPersistedNodeCenter];
	[self gnomadPositionControlBar];

	[self gnomadInstallNodePanel];
	[self gnomadInstallUtilityPad];
	[self.view bringSubviewToFront:_gnomadControlBar];

	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(gnomadKeyboardWillChangeFrame:)
	                                              name:UIKeyboardWillShowNotification
	                                            object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(gnomadKeyboardWillChangeFrame:)
	                                              name:UIKeyboardWillChangeFrameNotification
	                                            object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(gnomadKeyboardWillHide:)
	                                              name:UIKeyboardWillHideNotification
	                                            object:nil];
}

#pragma mark Expanded Node panel


// The usable rectangle is the measured viewport, including notch/home-indicator
// and keyboard exclusions. The geometry module owns all eight dock placements.
- (MBRect)gnomadNodeSafeRect
{
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottom = MAX(insets.bottom, _gnomadKeyboardHeight);
	return MBRectMake(insets.left + 8, insets.top + 8,
	                  MAX(0, self.view.bounds.size.width - insets.left - insets.right - 16),
	                  MAX(0, self.view.bounds.size.height - insets.top - bottom - 16));
}

- (UIButton *)gnomadNodeIcon:(NSString *)symbol label:(NSString *)label action:(SEL)action
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	[button setFrame:CGRectMake(0, 0, 44, 44)];
	[button setBackgroundColor:GnomadColor(0x191322, 1.0)];
	button.layer.cornerRadius = 12;
	button.layer.borderWidth = 1;
	button.layer.borderColor = [GnomadColor(0xB6A3E3, 0.55) CGColor];
	button.layer.shadowColor = [UIColor blackColor].CGColor;
	button.layer.shadowOpacity = 0.45;
	button.layer.shadowRadius = 5;
	button.layer.shadowOffset = CGSizeMake(0, 3);
	UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:20 weight:UIImageSymbolWeightMedium];
	[button setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
	[button setTintColor:[label isEqualToString:@"Disconnect"] ? GnomadRoseColor() : GnomadIvoryColor()];
	[button setAccessibilityLabel:label];
	[button setAccessibilityTraits:UIAccessibilityTraitButton];
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[button addTarget:self action:@selector(gnomadNodeIconPressed:) forControlEvents:UIControlEventTouchDown];
	[button addTarget:self action:@selector(gnomadNodeIconReleased:)
	   forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit)];
	return button;
}

- (void)gnomadNodeIconPressed:(UIButton *)button
{
	[button setAlpha:0.78];
	if (!UIAccessibilityIsReduceMotionEnabled()) button.transform = CGAffineTransformMakeScale(0.94, 0.94);
}

- (void)gnomadNodeIconReleased:(UIButton *)button
{
	[button setAlpha:1.0];
	button.transform = CGAffineTransformIdentity;
}

- (void)gnomadInstallNodePanel
{
	_gnomadNodeCatcher = [[UIControl alloc] initWithFrame:self.view.bounds];
	_gnomadNodeCatcher.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_gnomadNodeCatcher.hidden = YES;
	[_gnomadNodeCatcher addTarget:self action:@selector(gnomadCollapseNode:) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_gnomadNodeCatcher];
	_gnomadNodePanel = [[UIControl alloc] initWithFrame:self.view.bounds];
	_gnomadNodePanel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_gnomadNodePanel.backgroundColor = [UIColor clearColor];
	_gnomadNodePanel.hidden = YES;
	_gnomadNodePanel.accessibilityViewIsModal = YES;
	[(UIControl *)_gnomadNodePanel addTarget:self action:@selector(gnomadCollapseNode:) forControlEvents:UIControlEventTouchUpInside];
	UIButton *desktop = [self gnomadNodeIcon:@"macwindow.on.rectangle" label:@"Desktop" action:@selector(gnomadNodeDesktopTapped:)];
	UIButton *keyboard = [self gnomadNodeIcon:@"keyboard" label:@"Keyboard" action:@selector(gnomadNodeKeyboardTapped:)];
	UIButton *input = [self gnomadNodeIcon:@"hand.tap" label:@"Input mode" action:@selector(gnomadTapModeButton:)];
	UIButton *display = [self gnomadNodeIcon:@"display" label:@"Display" action:@selector(gnomadNodeDisplayTapped:)];
	UIButton *session = [self gnomadNodeIcon:@"info.circle" label:@"Session" action:@selector(gnomadNodeSessionTapped:)];
	UIButton *disconnect = [self gnomadNodeIcon:@"rectangle.portrait.and.arrow.right" label:@"Disconnect" action:@selector(gnomadNodeDisconnectTapped:)];
	[keyboard setAccessibilityHint:@"Double tap to toggle the iOS keyboard. Utility keys are available as a custom action."];
	[input setAccessibilityHint:@"Opens the input mode picker."];
	[display setAccessibilityHint:@"Opens display information."];
	[session setAccessibilityHint:@"Opens session information."];
	[disconnect setAccessibilityHint:@"Opens a disconnect confirmation."];
	[disconnect setAccessibilityTraits:UIAccessibilityTraitButton];
	disconnect.layer.borderColor = [GnomadRoseColor() CGColor];
	UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(gnomadKeyboardIconLongPressed:)];
	[keyboard addGestureRecognizer:press];
	[press release];
	UIAccessibilityCustomAction *keys = [[UIAccessibilityCustomAction alloc] initWithName:@"Utility keys" target:self selector:@selector(gnomadKeyboardUtilityAccessibilityAction:)];
	[keyboard setAccessibilityCustomActions:@[keys]];
	[keys release];
	_gnomadNodeIcons = [@[desktop, keyboard, input, display, session, disconnect] retain];
	for (UIButton *icon in _gnomadNodeIcons) [_gnomadNodePanel addSubview:icon];
	[self.view addSubview:_gnomadNodePanel];
}

- (void)gnomadKeyboardIconLongPressed:(UILongPressGestureRecognizer *)press
{
	if (press.state != UIGestureRecognizerStateBegan) return;
	UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	[feedback impactOccurred];
	[feedback release];
	[self gnomadToggleUtilityPad:nil];
}

- (BOOL)gnomadKeyboardUtilityAccessibilityAction:(UIAccessibilityCustomAction *)action
{
	[self gnomadToggleUtilityPad:nil];
	return YES;
}

- (void)gnomadSyncNodeRowDetails
{
	if ([_gnomadNodeIcons count] != 6) return;
	UIButton *keyboard = [_gnomadNodeIcons objectAtIndex:1];
	UIButton *input = [_gnomadNodeIcons objectAtIndex:2];
	keyboard.accessibilityValue = [self isKeyboardActive] ? @"shown" : @"hidden";
	input.accessibilityValue = [self gnomadModeRowDetail];
	keyboard.layer.borderColor = [( [self isKeyboardActive] ? GnomadTangerineColor() : GnomadLavenderColor()) CGColor];
	input.layer.borderColor = [(self.gnomadInputMode == GnomadInputModeMouseCompatibility ? GnomadTangerineColor() : GnomadLavenderColor()) CGColor];
}

- (BOOL)gnomadPositionNodePanel
{
	if (!_gnomadNodePanel) return NO;
	MBNodeLayout layout = MBNodeCompute([self gnomadNodeSafeRect], MBPointMake(_gnomadControlBar.center.x, _gnomadControlBar.center.y));
	if (!layout.fits) return NO;
	for (NSUInteger i = 0; i < 6; ++i) {
		MBRect b = layout.buttons[i];
		[[_gnomadNodeIcons objectAtIndex:i] setFrame:CGRectMake(b.x, b.y, b.width, b.height)];
	}
	return YES;
}

- (void)gnomadToggleNode:(id)sender
{
	[self gnomadSetNodeExpanded:!_gnomadNodeExpanded];
}

- (void)gnomadCollapseNode:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
}

- (void)gnomadSetNodeExpanded:(BOOL)expanded
{
	if (_gnomadNodeExpanded == expanded) return;
	[self gnomadStopBarAnimations];
	if (expanded && ![self gnomadPositionNodePanel]) return;
	_gnomadNodeExpanded = expanded;
	if (expanded && _gnomadUtilityPadVisible) [self gnomadSetUtilityPadVisible:NO];
	[self gnomadSyncNodeRowDetails];

	// Active rim while open (spec 10.4: optional narrow tangerine rim).
	CALayer *nodeLayer = [_gnomadControlBar layer];
	[nodeLayer setBorderColor:[(expanded ? GnomadTangerineColor() : GnomadColor(0xB6A3E3, 0.4)) CGColor]];
	[nodeLayer setBorderWidth:expanded ? 1.5 : 1.0];
	[_gnomadNodeButton setAccessibilityLabel:expanded ? @"Close GNOMAD controls" : @"GNOMAD controls"];

	BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
	if (expanded) {
		[_gnomadNodeCatcher setHidden:NO];
		[_gnomadNodePanel setHidden:NO];
		[self.view bringSubviewToFront:_gnomadNodeCatcher];
		[self.view bringSubviewToFront:_gnomadNodePanel];
		[self.view bringSubviewToFront:_gnomadControlBar];
		[_gnomadNodePanel setAlpha:0.0];
		for (UIButton *icon in _gnomadNodeIcons) {
			CGPoint delta = CGPointMake(_gnomadControlBar.center.x - icon.center.x, _gnomadControlBar.center.y - icon.center.y);
			icon.transform = reduceMotion ? CGAffineTransformIdentity : CGAffineTransformMakeTranslation(delta.x, delta.y);
		}
	}
	id<UITimingCurveProvider> timing = reduceMotion
		? [[[UICubicTimingParameters alloc] initWithAnimationCurve:UIViewAnimationCurveEaseOut] autorelease]
		: [[[UISpringTimingParameters alloc] initWithDampingRatio:0.86] autorelease];
	_gnomadBarAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:(reduceMotion ? 0.15 : 0.28) timingParameters:timing];
	[_gnomadBarAnimator addAnimations:^{
		[_gnomadNodePanel setAlpha:expanded ? 1.0 : 0.0];
		[_gnomadNodeCatcher setAlpha:expanded ? 1.0 : 0.0];
		for (UIButton *icon in _gnomadNodeIcons) icon.transform = CGAffineTransformIdentity;
	}];
	[_gnomadBarAnimator addCompletion:^(UIViewAnimatingPosition position) {
		if (!_gnomadNodeExpanded) {
			// Dismissal restores direct desktop input immediately: nothing
			// above the session view keeps intercepting touches.
			[_gnomadNodePanel setHidden:YES];
			[_gnomadNodeCatcher setHidden:YES];
		}
		[_gnomadBarAnimator release];
		_gnomadBarAnimator = nil;
	}];
	if (!expanded) {
		// Stop intercepting right away rather than after the fade.
		[_gnomadNodeCatcher setUserInteractionEnabled:NO];
		[_gnomadNodePanel setUserInteractionEnabled:NO];
		[_gnomadNodePanel setHidden:YES];
		[_gnomadNodeCatcher setHidden:YES];
	} else {
		[_gnomadNodeCatcher setUserInteractionEnabled:YES];
		[_gnomadNodePanel setUserInteractionEnabled:YES];
	}
	[_gnomadBarAnimator startAnimation];

	UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	[feedback impactOccurred];
	[feedback release];
	UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, expanded ? (id)_gnomadNodePanel : (id)_gnomadNodeButton);
}

- (BOOL)accessibilityPerformEscape
{
	if (_gnomadNodeExpanded) {
		[self gnomadSetNodeExpanded:NO];
		return YES;
	}
	return [super accessibilityPerformEscape];
}

- (void)gnomadStopBarAnimations
{
	if (_gnomadBarAnimator) {
		[_gnomadBarAnimator stopAnimation:NO];
		[_gnomadBarAnimator finishAnimationAtPosition:UIViewAnimatingPositionEnd];
	}
	if (_gnomadDockAnimator) {
		CALayer *visible = [_gnomadControlBar.layer presentationLayer];
		CGPoint center = visible ? visible.position : _gnomadControlBar.center;
		[_gnomadDockAnimator stopAnimation:YES];
		[_gnomadDockAnimator release];
		_gnomadDockAnimator = nil;
		[_gnomadControlBar setCenter:center];
	}
}

#pragma mark Node row actions

// Desktop: GNOME's Activities overview (windows + workspaces) is bound to
// the Super key, so this sends a real Super press/release -- an actual
// remote action, not a no-op.
- (void)gnomadNodeDesktopTapped:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
	[self gnomadRecord:@"[GnomadRDPDebug] nodeDesktopTapped"];
	[[RDPKeyboard getSharedRDPKeyboard] sendVirtualKeyCode:(VK_LWIN | KBDEXT)];
}

- (void)gnomadNodeKeyboardTapped:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
	[self gnomadToggleKeyboard:sender];
}

- (void)gnomadNodeDisplayTapped:(id)sender
{
	CGRect sourceRect = [sender isKindOfClass:[UIView class]]
		? [(UIView *)sender convertRect:[(UIView *)sender bounds] toView:self.view] : _gnomadControlBar.frame;
	[self gnomadSetNodeExpanded:NO];
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Display"
	                                                                message:[self gnomadDisplayDetailLine]
	                                                         preferredStyle:UIAlertControllerStyleActionSheet];
	// Fit / Fill / 1:1 scaling policies aren't wired into iFreeRDP's session
	// view yet, so they are listed honestly disabled rather than offered as
	// controls that would silently do nothing (spec 11.2).
	for (NSString *policy in @[@"Fit", @"Fill", @"1:1"]) {
		UIAlertAction *action = [UIAlertAction actionWithTitle:policy style:UIAlertActionStyleDefault handler:nil];
		[action setEnabled:NO];
		[sheet addAction:action];
	}
	[sheet addAction:[UIAlertAction actionWithTitle:@"Done" style:UIAlertActionStyleCancel handler:nil]];
	sheet.popoverPresentationController.sourceView = self.view;
	sheet.popoverPresentationController.sourceRect = sourceRect;
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)gnomadNodeSessionTapped:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
	[self gnomadPresentInfoAlertWithTitle:@"Session" message:[self gnomadSessionDetailLine]];
}

- (void)gnomadNodeDisconnectTapped:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Disconnect from this desktop?"
	                                                                 message:@"You can reconnect any time from Machines."
	                                                          preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
	[alert addAction:[UIAlertAction actionWithTitle:@"Disconnect"
	                                           style:UIAlertActionStyleDestructive
	                                         handler:^(UIAlertAction *action) {
		                                         UINotificationFeedbackGenerator *feedback = [[UINotificationFeedbackGenerator alloc] init];
		                                         [feedback notificationOccurred:UINotificationFeedbackTypeWarning];
		                                         [feedback release];
		                                         [self gnomadEndSession:nil];
	                                         }]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Negotiation overlay

// Covers iFreeRDP's own connecting view from launch until the first real
// frame, continuing the SwiftUI connection timeline truthfully: NEGOTIATING
// while the RDP handshake runs, ADAPTING once the bridge reports the session
// connected and the desktop surface is being sized, gone on the first
// redraw. Cancel ends the attempt through the normal safe path.
- (void)gnomadInstallNegotiationOverlay
{
	_gnomadNegotiationOverlay = [[UIView alloc] initWithFrame:[self.view bounds]];
	[_gnomadNegotiationOverlay setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	[_gnomadNegotiationOverlay setBackgroundColor:GnomadColor(0x211A2E, 1.0)];

	CGFloat width = self.view.bounds.size.width;
	CGFloat height = self.view.bounds.size.height;

	UIImageView *mark = [[UIImageView alloc] initWithImage:GnomadHoodImage(96.0)];
	[mark setFrame:CGRectMake((width - 96.0) / 2.0, height * 0.22, 96.0, 96.0)];
	[mark setAutoresizingMask:(UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin)];
	[mark setIsAccessibilityElement:NO];
	[_gnomadNegotiationOverlay addSubview:mark];
	[mark release];

	_gnomadNegotiationLabel = [[UILabel alloc] initWithFrame:CGRectMake(24.0, height * 0.22 + 128.0, width - 48.0, 20.0)];
	[_gnomadNegotiationLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth];
	[_gnomadNegotiationLabel setTextAlignment:NSTextAlignmentCenter];
	[_gnomadNegotiationLabel setFont:GnomadMonoFont(12, YES)];
	[_gnomadNegotiationLabel setTextColor:GnomadTangerineColor()];
	[_gnomadNegotiationOverlay addSubview:_gnomadNegotiationLabel];

	_gnomadNegotiationDetail = [[UILabel alloc] initWithFrame:CGRectMake(24.0, height * 0.22 + 152.0, width - 48.0, 20.0)];
	[_gnomadNegotiationDetail setAutoresizingMask:UIViewAutoresizingFlexibleWidth];
	[_gnomadNegotiationDetail setTextAlignment:NSTextAlignmentCenter];
	[_gnomadNegotiationDetail setFont:GnomadUIFont(13, UIFontWeightRegular)];
	[_gnomadNegotiationDetail setTextColor:GnomadColor(0xC8BDD8, 1.0)];
	[_gnomadNegotiationOverlay addSubview:_gnomadNegotiationDetail];

	UIButton *cancel = [self gnomadOverlayButtonWithTitle:@"Cancel" action:@selector(gnomadEndSession:)];
	[[cancel titleLabel] setFont:GnomadUIFont(15, UIFontWeightBold)];
	[[cancel layer] setCornerRadius:14.0];
	[[[cancel viewWithTag:kGnomadGlassSubviewTag] layer] setCornerRadius:14.0];
	[[cancel layer] setBorderColor:[GnomadColor(0xB6A3E3, 0.7) CGColor]];
	CGFloat buttonWidth = MIN(360.0, width - 40.0);
	[cancel setFrame:CGRectMake((width - buttonWidth) / 2.0, height - self.view.safeAreaInsets.bottom - 24.0 - 48.0 - 16.0, buttonWidth, 48.0)];
	[cancel setAutoresizingMask:(UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin)];
	[_gnomadNegotiationOverlay addSubview:cancel];

	[self gnomadSetNegotiationStage:@"NEGOTIATING SESSION..." detail:@"Connecting and signing in to your desktop."];
	[self.view addSubview:_gnomadNegotiationOverlay];
	[_gnomadControlBar setHidden:YES];
}

- (void)gnomadSetNegotiationStage:(NSString *)stage detail:(NSString *)detail
{
	if (!_gnomadNegotiationOverlay) return;
	[_gnomadNegotiationLabel setText:stage];
	[_gnomadNegotiationDetail setText:detail];
	UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [stage capitalizedString]);
}

- (void)gnomadDismissNegotiationOverlay
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadDismissNegotiationOverlay]; });
		return;
	}
	if (!_gnomadNegotiationOverlay) return;
	UIView *overlay = _gnomadNegotiationOverlay;
	_gnomadNegotiationOverlay = nil;
	[_gnomadControlBar setHidden:NO];
	[self.view bringSubviewToFront:_gnomadControlBar];
	[UIView animateWithDuration:0.15
	    animations:^{ [overlay setAlpha:0.0]; }
	    completion:^(BOOL finished) {
		    [overlay removeFromSuperview];
		    [overlay release];
	    }];
}

#pragma mark Node placement

- (void)gnomadLoadPersistedNodeCenter
{
	_gnomadControlBarCenter = CGPointZero;
	CGSize bounds = self.view.bounds.size;
	if (bounds.width <= 0 || bounds.height <= 0) return;
	NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:GnomadNodePositionDefaultsKey(bounds)];
	if (!stored) return;
	CGPoint normalized = CGPointFromString(stored);
	if (normalized.x <= 0 || normalized.y <= 0) return;
	_gnomadControlBarCenter = CGPointMake(normalized.x * bounds.width, normalized.y * bounds.height);
}

- (void)gnomadPersistNodeCenter:(CGPoint)center
{
	CGSize bounds = self.view.bounds.size;
	if (bounds.width <= 0 || bounds.height <= 0) return;
	CGPoint normalized = CGPointMake(center.x / bounds.width, center.y / bounds.height);
	[[NSUserDefaults standardUserDefaults] setObject:NSStringFromCGPoint(normalized) forKey:GnomadNodePositionDefaultsKey(bounds)];
}

#pragma mark Utility key pad

- (UIButton *)gnomadUtilityKeyButtonWithTitle:(NSString *)title tag:(NSInteger)tag action:(SEL)action
{
	UIButton *button = [self gnomadOverlayButtonWithTitle:title action:action];
	[[button titleLabel] setFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
	[button setTag:tag];
	return button;
}

// Modifier (Ctrl/Alt/Shift) buttons are held-down toggles, not one-shot
// presses -- tinted while active so e.g. a real Ctrl+click elsewhere still
// reads as "Ctrl is down" at a glance. Looked up by tag rather than kept as
// dedicated ivars since nothing outside this one method needs them.
- (void)gnomadSetUtilityModifierButton:(NSInteger)tag active:(BOOL)active
{
	UIButton *button = (UIButton *)[_gnomadUtilityPad viewWithTag:tag];
	[button setBackgroundColor:active ? [GnomadTangerineColor() colorWithAlphaComponent:0.85]
	                                  : GnomadSurfaceColor()];
	// The button's own backgroundColor only shows through once the glass
	// subview covering it is hidden -- active state hides the glass so the
	// flat tangerine highlight reads clearly; idle state restores the glass.
	[[button viewWithTag:kGnomadGlassSubviewTag] setHidden:active];
}

// A panel anchored to the Node, hidden by default and toggled by the Node
// menu's "Keys" chip: Esc/Tab/Enter and an arrow cluster reuse `gnomadSendShortcut:`
// (already implemented below for the Swift-facing keyboard toolbar); Ctrl/
// Alt/Shift are real held-down toggles via `RDPKeyboard`'s own
// toggleCtrlKey/toggleAltKey/toggleShiftKey. It follows the Node rather
// than being draggable on its own.
- (void)gnomadInstallUtilityPad
{
	CGFloat buttonW = 58.0;
	CGFloat buttonH = 32.0;
	CGFloat gap = 6.0;
	CGFloat padding = 12.0;
	CGFloat arrowSize = 32.0;

	CGFloat keysWidth = buttonW * 3.0 + gap * 2.0;
	CGFloat keysHeight = buttonH * 4.0 + gap * 3.0;
	CGFloat arrowsWidth = arrowSize * 3.0 + gap * 2.0;
	CGFloat arrowsHeight = arrowSize * 3.0 + gap * 2.0;
	CGFloat contentHeight = MAX(keysHeight, arrowsHeight);
	CGFloat panelWidth = padding * 3.0 + keysWidth + arrowsWidth;
	CGFloat panelHeight = padding * 2.0 + contentHeight;

	_gnomadUtilityPad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, panelWidth, panelHeight)];
	// Same floating-panel treatment as the expanded Node (spec 11.1).
	[_gnomadUtilityPad setBackgroundColor:GnomadColor(0x241B31, 0.97)];
	[[_gnomadUtilityPad layer] setCornerRadius:20.0];
	[[_gnomadUtilityPad layer] setBorderWidth:1.0];
	[[_gnomadUtilityPad layer] setBorderColor:[GnomadColor(0xB6A3E3, 0.4) CGColor]];
	[_gnomadUtilityPad setHidden:YES];

	CGFloat col0 = padding;
	CGFloat col1 = col0 + buttonW + gap;
	CGFloat col2 = col1 + buttonW + gap;
	CGFloat row0 = padding;
	CGFloat row1 = row0 + buttonH + gap;
	CGFloat row2 = row1 + buttonH + gap;
	CGFloat row3 = row2 + buttonH + gap;

	UIButton *escButton = [self gnomadUtilityKeyButtonWithTitle:@"Esc" tag:0 action:@selector(gnomadUtilityPressEscape:)];
	[escButton setFrame:CGRectMake(col0, row0, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:escButton];

	UIButton *tabButton = [self gnomadUtilityKeyButtonWithTitle:@"Tab" tag:0 action:@selector(gnomadUtilityPressTab:)];
	[tabButton setFrame:CGRectMake(col1, row0, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:tabButton];

	UIButton *enterButton = [self gnomadUtilityKeyButtonWithTitle:@"Enter" tag:0 action:@selector(gnomadUtilityPressEnter:)];
	[enterButton setFrame:CGRectMake(col2, row0, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:enterButton];

	UIButton *ctrlButton = [self gnomadUtilityKeyButtonWithTitle:@"Ctrl" tag:1001 action:@selector(gnomadUtilityToggleCtrl:)];
	[ctrlButton setFrame:CGRectMake(col0, row1, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:ctrlButton];

	UIButton *altButton = [self gnomadUtilityKeyButtonWithTitle:@"Alt" tag:1002 action:@selector(gnomadUtilityToggleAlt:)];
	[altButton setFrame:CGRectMake(col1, row1, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:altButton];

	UIButton *shiftButton = [self gnomadUtilityKeyButtonWithTitle:@"Shift" tag:1003 action:@selector(gnomadUtilityToggleShift:)];
	[shiftButton setFrame:CGRectMake(col2, row1, buttonW, buttonH)];
	[_gnomadUtilityPad addSubview:shiftButton];

	UIButton *ctrlAltDelButton = [self gnomadUtilityKeyButtonWithTitle:@"Ctrl+Alt+Del" tag:0 action:@selector(gnomadUtilityPressCtrlAltDel:)];
	[ctrlAltDelButton setFrame:CGRectMake(col0, row2, keysWidth, buttonH)];
	[_gnomadUtilityPad addSubview:ctrlAltDelButton];

	// Two directions, not just one: which way moves a window onto the phone's
	// virtual monitor depends on this host's own monitor arrangement, which
	// varies by machine and can change if it's reconfigured.
	CGFloat moveButtonWidth = (keysWidth - gap) / 2.0;
	UIButton *superShiftLeftButton = [self gnomadUtilityKeyButtonWithTitle:@"Super+Shift+←" tag:0 action:@selector(gnomadUtilityPressSuperShiftLeft:)];
	[superShiftLeftButton setFrame:CGRectMake(col0, row3, moveButtonWidth, buttonH)];
	[_gnomadUtilityPad addSubview:superShiftLeftButton];

	UIButton *superShiftRightButton = [self gnomadUtilityKeyButtonWithTitle:@"Super+Shift+→" tag:0 action:@selector(gnomadUtilityPressSuperShiftRight:)];
	[superShiftRightButton setFrame:CGRectMake(col0 + moveButtonWidth + gap, row3, moveButtonWidth, buttonH)];
	[_gnomadUtilityPad addSubview:superShiftRightButton];

	CGFloat arrowsX = padding + keysWidth + padding;
	CGFloat arrowsY = padding + (contentHeight - arrowsHeight) / 2.0;
	CGFloat arrowCol0 = arrowsX;
	CGFloat arrowCol1 = arrowCol0 + arrowSize + gap;
	CGFloat arrowCol2 = arrowCol1 + arrowSize + gap;
	CGFloat arrowRow0 = arrowsY;
	CGFloat arrowRow1 = arrowRow0 + arrowSize + gap;

	UIButton *upButton = [self gnomadUtilityKeyButtonWithTitle:@"^" tag:0 action:@selector(gnomadUtilityPressArrowUp:)];
	[upButton setFrame:CGRectMake(arrowCol1, arrowRow0, arrowSize, arrowSize)];
	[_gnomadUtilityPad addSubview:upButton];

	UIButton *leftButton = [self gnomadUtilityKeyButtonWithTitle:@"<" tag:0 action:@selector(gnomadUtilityPressArrowLeft:)];
	[leftButton setFrame:CGRectMake(arrowCol0, arrowRow1, arrowSize, arrowSize)];
	[_gnomadUtilityPad addSubview:leftButton];

	UIButton *rightButton = [self gnomadUtilityKeyButtonWithTitle:@">" tag:0 action:@selector(gnomadUtilityPressArrowRight:)];
	[rightButton setFrame:CGRectMake(arrowCol2, arrowRow1, arrowSize, arrowSize)];
	[_gnomadUtilityPad addSubview:rightButton];

	UIButton *downButton = [self gnomadUtilityKeyButtonWithTitle:@"v" tag:0 action:@selector(gnomadUtilityPressArrowDown:)];
	[downButton setFrame:CGRectMake(arrowCol1, arrowRow1 + arrowSize + gap, arrowSize, arrowSize)];
	[_gnomadUtilityPad addSubview:downButton];

	[self.view addSubview:_gnomadUtilityPad];
	[self gnomadPositionUtilityPad];
}

// Bottom-right (spec 10.4), inside the safe/keyboard-aware bounds, with the
// Node's edge 16pt from the right and 24pt above the bottom usable edge.
// Expressed through the same clamp as every other position so it rises
// above the system keyboard automatically. Used until the user drags it.
- (CGPoint)gnomadDefaultControlBarCenter
{
	CGFloat radius = kGnomadNodeDiameter / 2.0;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _gnomadKeyboardHeight);
	CGPoint candidate = CGPointMake(self.view.bounds.size.width - insets.right - 16.0 - radius,
	                                self.view.bounds.size.height - bottomInset - 24.0 - radius);
	return [self gnomadClampedControlBarCenter:candidate];
}

// Keeps the Node fully inside the safe area (and above the system keyboard,
// tracked in `_gnomadKeyboardHeight`), with 8pt clearance from the bounds
// and edge gestures (spec 10.4).
- (CGPoint)gnomadClampedControlBarCenter:(CGPoint)center
{
	CGSize barSize = _gnomadControlBar.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _gnomadKeyboardHeight);
	CGFloat minX = insets.left + kGnomadNodeEdgeClearance + barSize.width / 2.0;
	CGFloat maxX = self.view.bounds.size.width - insets.right - kGnomadNodeEdgeClearance - barSize.width / 2.0;
	CGFloat minY = insets.top + kGnomadNodeEdgeClearance + barSize.height / 2.0;
	CGFloat maxY = self.view.bounds.size.height - bottomInset - kGnomadNodeEdgeClearance - barSize.height / 2.0;
	return CGPointMake(MIN(MAX(center.x, minX), MAX(minX, maxX)),
	                   MIN(MAX(center.y, minY), MAX(minY, maxY)));
}

// The utility key pad floats directly above the Node (or below it when the
// Node sits near the top), clamped to the safe area.
- (void)gnomadPositionUtilityPad
{
	CGSize panelSize = _gnomadUtilityPad.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _gnomadKeyboardHeight);
	CGFloat gap = 12.0;
	CGFloat availableWidth = self.view.bounds.size.width - insets.left - insets.right - 2 * kGnomadNodeEdgeClearance;
	CGFloat scale = MIN(1.0, availableWidth / MAX(panelSize.width, 1.0));
	_gnomadUtilityPad.transform = CGAffineTransformMakeScale(scale, scale);
	panelSize = _gnomadUtilityPad.frame.size;

	CGFloat x = CGRectGetMidX(_gnomadControlBar.frame) - panelSize.width / 2.0;
	CGFloat minX = insets.left + kGnomadNodeEdgeClearance;
	CGFloat maxX = self.view.bounds.size.width - insets.right - kGnomadNodeEdgeClearance - panelSize.width;
	x = MIN(MAX(x, minX), MAX(minX, maxX));

	CGFloat y = CGRectGetMinY(_gnomadControlBar.frame) - gap - panelSize.height;
	if (y < insets.top + kGnomadNodeEdgeClearance)
		y = CGRectGetMaxY(_gnomadControlBar.frame) + gap;
	y = MIN(MAX(y, insets.top + kGnomadNodeEdgeClearance),
	        MAX(insets.top + kGnomadNodeEdgeClearance,
	            self.view.bounds.size.height - bottomInset - kGnomadNodeEdgeClearance - panelSize.height));

	[_gnomadUtilityPad setCenter:CGPointMake(x + panelSize.width / 2, y + panelSize.height / 2)];
}

// Re-clamps the Node above the keyboard (or lets it fall back down once the
// keyboard hides) by re-running the normal clamp with the new
// `_gnomadKeyboardHeight` -- `viewDidLayoutSubviews` doesn't reliably fire
// when the keyboard appears/disappears, so these are driven by
// `UIKeyboardWillShowNotification`/`UIKeyboardWillChangeFrameNotification`/
// `UIKeyboardWillHideNotification` directly instead.
- (void)gnomadKeyboardWillChangeFrame:(NSNotification *)notification
{
	NSValue *frameValue = [[notification userInfo] objectForKey:UIKeyboardFrameEndUserInfoKey];
	CGRect keyboardFrame = frameValue ? [frameValue CGRectValue] : CGRectZero;
	CGRect localFrame = [self.view convertRect:keyboardFrame fromView:nil];
	_gnomadKeyboardHeight = MAX(self.view.bounds.size.height - localFrame.origin.y, 0.0);
	[self gnomadAnimateControlBarRepositionFromNotification:notification];
}

- (void)gnomadKeyboardWillHide:(NSNotification *)notification
{
	_gnomadKeyboardHeight = 0.0;
	[self gnomadAnimateControlBarRepositionFromNotification:notification];
}

- (void)gnomadAnimateControlBarRepositionFromNotification:(NSNotification *)notification
{
	NSNumber *durationValue = [[notification userInfo] objectForKey:UIKeyboardAnimationDurationUserInfoKey];
	NSTimeInterval duration = durationValue ? [durationValue doubleValue] : 0.25;
	[self gnomadSyncNodeRowDetails];
	if (_gnomadNodeExpanded) [self gnomadSetNodeExpanded:NO];
	[UIView animateWithDuration:duration
	                 animations:^{
	                   [self gnomadPositionControlBar];
	                   [self gnomadPositionUtilityPad];

	                 }];
}

// Before the first drag (or with no persisted position for this
// orientation) this re-derives the bottom-right default so it tracks
// safe-area changes; afterwards it keeps the user's chosen position, just
// clamped to whatever the current bounds allow.
- (void)gnomadPositionControlBar
{
	CGPoint center = CGPointEqualToPoint(_gnomadControlBarCenter, CGPointZero)
		? [self gnomadDefaultControlBarCenter]
		: [self gnomadClampedControlBarCenter:_gnomadControlBarCenter];
	[_gnomadControlBar setCenter:center];
}

// Drag anywhere on the Node; on release it snaps to the nearest left/right
// edge (velocity-projected) at the height it was released, and that
// position persists per orientation (spec 10.4).
- (void)gnomadControlBarPanned:(UIPanGestureRecognizer *)recognizer
{
	if (recognizer.state == UIGestureRecognizerStateBegan) {
		[self gnomadStopBarAnimations];
		if (_gnomadNodeExpanded) [self gnomadSetNodeExpanded:NO];
		_gnomadPanStartCenter = _gnomadControlBar.center;
		[recognizer setTranslation:CGPointZero inView:self.view];
	}
	if (recognizer.state == UIGestureRecognizerStateChanged) {
		CGPoint translation = [recognizer translationInView:self.view];
		CGPoint candidate = CGPointMake(_gnomadPanStartCenter.x + translation.x,
		                                 _gnomadPanStartCenter.y + translation.y);
		[_gnomadControlBar setCenter:[self gnomadClampedControlBarCenter:candidate]];
		if (_gnomadUtilityPadVisible) [self gnomadPositionUtilityPad];
	}
	if (recognizer.state == UIGestureRecognizerStateEnded || recognizer.state == UIGestureRecognizerStateCancelled) {
		CGPoint velocity = recognizer.state == UIGestureRecognizerStateCancelled ? CGPointZero : [recognizer velocityInView:self.view];
		CGFloat projectedX = _gnomadControlBar.center.x + (velocity.x / 1000.0) * 0.998 / (1.0 - 0.998);
		CGFloat projectedY = _gnomadControlBar.center.y + (velocity.y / 1000.0) * 0.998 / (1.0 - 0.998) * 0.25;
		MBNodeLayout dock = MBNodeCompute([self gnomadNodeSafeRect], MBPointMake(projectedX, projectedY));
		CGPoint target = [self gnomadClampedControlBarCenter:CGPointMake(dock.center.x, dock.center.y)];
		CGPoint start = _gnomadControlBar.center;
		_gnomadControlBarCenter = target;
		[self gnomadPersistNodeCenter:target];
		if (UIAccessibilityIsReduceMotionEnabled()) {
			[_gnomadControlBar setCenter:target];
			[self gnomadPositionUtilityPad];
			return;
		}
		CGVector initialVelocity = CGVectorMake(velocity.x / MAX(fabs(target.x - start.x), 1.0),
		                                        velocity.y / MAX(fabs(target.y - start.y), 1.0));
		UISpringTimingParameters *timing = [[UISpringTimingParameters alloc] initWithDampingRatio:1.0 initialVelocity:initialVelocity];
		_gnomadDockAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.4 timingParameters:timing];
		[_gnomadDockAnimator addAnimations:^{
			[_gnomadControlBar setCenter:target];
			if (_gnomadUtilityPadVisible) [self gnomadPositionUtilityPad];
		}];
		[_gnomadDockAnimator addCompletion:^(UIViewAnimatingPosition position) {
			[_gnomadDockAnimator release];
			_gnomadDockAnimator = nil;
		}];
		[_gnomadDockAnimator startAnimation];
		[timing release];
	}
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	// The base class's own keyboard accessory toolbar (Esc/Ctrl/Win/Alt/Ext,
	// shown above the system keyboard) duplicates the "Keys" utility pad
	// below -- removed so only one modifier-key UI exists.
	[_dummy_textfield setInputAccessoryView:nil];
	[self gnomadInstallOverlayControls];
	[self gnomadInstallNegotiationOverlay];
	[self gnomadRecord:@"[GnomadRDPDebug] overlayReady file=Documents/GnomadRDPDebug.log controls=gnomad-node,draggable"];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	// Orientation changed: switch to that orientation's persisted position.
	CGSize bounds = self.view.bounds.size;
	BOOL landscape = bounds.width > bounds.height;
	UIEdgeInsets safeInsets = self.view.safeAreaInsets;
	if (_gnomadNodeLayoutKnown && (!CGSizeEqualToSize(bounds, _gnomadLastViewSize) ||
	                              !UIEdgeInsetsEqualToEdgeInsets(safeInsets, _gnomadLastSafeInsets))) {
		if (_gnomadNodeExpanded) [self gnomadSetNodeExpanded:NO];
	}
	_gnomadLastViewSize = bounds;
	_gnomadLastSafeInsets = safeInsets;
	if (!_gnomadNodeLayoutKnown || landscape != _gnomadNodeLandscape) {
		if (_gnomadNodeExpanded) [self gnomadSetNodeExpanded:NO];
		_gnomadNodeLayoutKnown = YES;
		_gnomadNodeLandscape = landscape;
		[self gnomadLoadPersistedNodeCenter];
	}
	[self gnomadPositionControlBar];
	[self gnomadPositionUtilityPad];
	if (_gnomadNodeExpanded && ![self gnomadPositionNodePanel]) [self gnomadSetNodeExpanded:NO];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self gnomadStopBarAnimations];
	[_gnomadControlBarPanRecognizer release];
	[_gnomadNodeButton release];
	[_gnomadControlBar release];
	[_gnomadNodePanel release];
	[_gnomadNodeIcons release];
	[_gnomadNodeCatcher release];
	[_gnomadNegotiationOverlay release];
	[_gnomadNegotiationLabel release];
	[_gnomadNegotiationDetail release];
	[_gnomadConnectedAt release];
	[_gnomadUtilityPad release];
	[_eventHandler release];
	[_touchTransportHandler release];
	[super dealloc];
}

// The system keyboard and the Keys pad both want roughly the same screen
// real estate, so each one closes the other rather than letting both show
// at once.
- (void)gnomadToggleKeyboard:(id)sender
{
	[self gnomadRecord:@"[GnomadRDPDebug] overlayKeyboardButtonTapped"];
	if (_gnomadUtilityPadVisible)
		[self gnomadSetUtilityPadVisible:NO];
	[self toggleKeyboard:sender];
	[self gnomadSyncNodeRowDetails];
}

- (void)gnomadToggleUtilityPad:(id)sender
{
	BOOL show = !_gnomadUtilityPadVisible;
	if (_gnomadNodeExpanded)
		[self gnomadSetNodeExpanded:NO];
	if (show && [self isKeyboardActive])
		[self toggleKeyboard:nil];
	[self gnomadSetUtilityPadVisible:show];
}

- (void)gnomadSetUtilityPadVisible:(BOOL)visible
{
	_gnomadUtilityPadVisible = visible;
	[self gnomadRecord:[NSString stringWithFormat:@"[GnomadRDPDebug] overlayUtilityPadButtonTapped visible=%@",
	                                              visible ? @"yes" : @"no"]];
	if (visible)
		[self gnomadPositionUtilityPad];
	[_gnomadUtilityPad setHidden:!visible];

	if (visible) {
		[self.view bringSubviewToFront:_gnomadUtilityPad];
		[self.view bringSubviewToFront:_gnomadControlBar];
	}
}

- (void)gnomadUtilityPressEscape:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutEscape];
}

- (void)gnomadUtilityPressTab:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutTab];
}

- (void)gnomadUtilityPressEnter:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutEnter];
}

- (void)gnomadUtilityPressCtrlAltDel:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutCtrlAltDelete];
}

- (void)gnomadUtilityPressSuperShiftLeft:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutSuperShiftLeft];
}

- (void)gnomadUtilityPressSuperShiftRight:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutSuperShiftRight];
}

- (void)gnomadUtilityPressArrowUp:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutArrowUp];
}

- (void)gnomadUtilityPressArrowDown:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutArrowDown];
}

- (void)gnomadUtilityPressArrowLeft:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutArrowLeft];
}

- (void)gnomadUtilityPressArrowRight:(id)sender
{
	[self gnomadSendShortcut:GnomadRDPKeyboardShortcutArrowRight];
}

- (void)gnomadUtilityToggleCtrl:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleCtrlKey];
	[self gnomadSetUtilityModifierButton:1001 active:[keyboard ctrlPressed]];
}

- (void)gnomadUtilityToggleAlt:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleAltKey];
	[self gnomadSetUtilityModifierButton:1002 active:[keyboard altPressed]];
}

- (void)gnomadUtilityToggleShift:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleShiftKey];
	[self gnomadSetUtilityModifierButton:1003 active:[keyboard shiftPressed]];
}

- (void)gnomadEndSession:(id)sender
{
	[self gnomadSetNodeExpanded:NO];
	[self gnomadRecord:@"[GnomadRDPDebug] overlayEndButtonTapped"];
	[self gnomadEndActiveSession];
}

- (void)gnomadRecord:(NSString *)line
{
	GnomadAppendDebugLine(line);
}

- (void)sessionWillConnect:(RDPSession *)session
{
	[self gnomadRecord:@"[GnomadRDPDebug] sessionWillConnect"];
	[self gnomadRecord:GnomadSessionGeometryLine(@"willConnect", session)];
	[self gnomadRecord:GnomadNegotiationLine(session)];
	[super sessionWillConnect:session];
	// The GNOMAD negotiation overlay replaces iFreeRDP's small connecting
	// card (same Cancel semantics); keep the overlay on top.
	if (_gnomadNegotiationOverlay) {
		[_connecting_view setHidden:YES];
		[self.view bringSubviewToFront:_gnomadNegotiationOverlay];
	}
}

- (void)sessionDidConnect:(RDPSession *)session
{
	[self gnomadRecord:@"[GnomadRDPDebug] sessionDidConnect"];
	[self gnomadRecord:GnomadSessionGeometryLine(@"didConnect", session)];
	[super sessionDidConnect:session];
	dispatch_async(dispatch_get_main_queue(), ^{
		[_gnomadConnectedAt release];
		_gnomadConnectedAt = [[NSDate date] retain];
		// Connected; the desktop surface is now being sized for this
		// viewport. The overlay leaves on the first real frame.
		[self gnomadSetNegotiationStage:@"ADAPTING DESKTOP..." detail:@"Preparing your screen and input."];
		// Safety valve only: if a static remote screen never sends a redraw,
		// don't leave the user staring at the overlay over a live session.
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self gnomadDismissNegotiationOverlay];
		});
	});
	[self gnomadEmitEvent:GnomadRDPSessionEventConnected message:nil];
}

- (void)sessionBitmapContextWillChange:(RDPSession *)session
{
	[self gnomadRecord:@"[GnomadRDPDebug] sessionBitmapContextWillChange"];
	[self gnomadRecord:GnomadSessionGeometryLine(@"bitmapWillChange", session)];
	[super sessionBitmapContextWillChange:session];
}

- (void)sessionBitmapContextDidChange:(RDPSession *)session
{
	[self gnomadRecord:@"[GnomadRDPDebug] sessionBitmapContextDidChange"];
	[self gnomadRecord:GnomadSessionGeometryLine(@"bitmapDidChange", session)];
	[super sessionBitmapContextDidChange:session];
}

- (void)session:(RDPSession *)session needsRedrawInRect:(CGRect)rect
{
	[self gnomadRecord:[NSString stringWithFormat:@"[GnomadRDPDebug] needsRedraw rect=%@", NSStringFromCGRect(rect)]];
	[super session:session needsRedrawInRect:rect];
	if (!_gnomadFirstFrameSeen) {
		// First usable frame: reveal the live desktop immediately (spec 9).
		_gnomadFirstFrameSeen = YES;
		[self gnomadDismissNegotiationOverlay];
	}
}

- (NSString *)gnomadConnectionFailureMessageForReason:(int)reason session:(RDPSession *)session
{
	UINT32 code = [session gnomadLastError];
	const char *description = freerdp_get_last_error_string(code);
	switch (reason)
	{
		case 128:
			if (code == FREERDP_ERROR_CONNECT_TRANSPORT_FAILED)
			{
				return [NSString stringWithFormat:@"RDP connection failed before login/render.\nFreeRDP: %s (0x%08X)\nThe connection closed during RDP negotiation; this code alone does not prove the port is unreachable. GNOME Remote Login (:3389) has separate RDP Login Details credentials from Desktop Sharing (:3390). Check the saved address, the firewall for this port, and the system Remote Login journal to distinguish a blocked connection from an authentication failure.",
				                                  (code && description) ? description : "no error recorded",
				                                  code];
			}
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

- (void)gnomadShowConnectionFailureMessage:(NSString *)message
{
	dispatch_async(dispatch_get_main_queue(), ^{
		UILabel *failureLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 220, self.view.bounds.size.width - 32, 180)];
		[failureLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin];
		[failureLabel setNumberOfLines:0];
		[failureLabel setTextColor:GnomadIvoryColor()];
		[failureLabel setBackgroundColor:GnomadColor(0x342A43, 0.96)];
		[[failureLabel layer] setBorderColor:[GnomadRoseColor() CGColor]];
		[[failureLabel layer] setBorderWidth:1.0];
		[[failureLabel layer] setCornerRadius:14.0];
		[failureLabel setClipsToBounds:YES];
		[failureLabel setFont:[UIFont systemFontOfSize:15 weight:UIFontWeightSemibold]];
		[failureLabel setText:[NSString stringWithFormat:@"GNOMAD couldn't connect\n\n%@", message]];
		[self.view addSubview:failureLabel];
		[self.view bringSubviewToFront:failureLabel];
		[failureLabel release];
	});
}

- (void)session:(RDPSession *)session didFailToConnect:(int)reason
{
	NSString *message = [self gnomadConnectionFailureMessageForReason:reason session:session];
	[self gnomadRecord:[NSString stringWithFormat:@"[GnomadRDPDebug] didFailToConnect reason=%d message=%@", reason, message]];
	[self gnomadRecord:GnomadLastErrorLine(session)];
	[self gnomadRecord:GnomadNegotiationLine(session)];
	[self gnomadRecord:GnomadSessionGeometryLine(@"didFailToConnect", session)];
	[self gnomadDismissNegotiationOverlay];
	[self gnomadShowConnectionFailureMessage:message];
	[super session:session didFailToConnect:reason];
	[self gnomadEmitEvent:GnomadRDPSessionEventFailed message:message];
}

- (void)sessionDidDisconnect:(RDPSession *)session
{
	dispatch_async(dispatch_get_main_queue(), ^{ [self gnomadSetNodeExpanded:NO]; });
	[self gnomadRecord:@"[GnomadRDPDebug] sessionDidDisconnect"];
	[self gnomadRecord:GnomadSessionGeometryLine(@"didDisconnect", session)];
	[super sessionDidDisconnect:session];
	[self gnomadEmitEvent:GnomadRDPSessionEventDisconnected message:nil];
}

@end
