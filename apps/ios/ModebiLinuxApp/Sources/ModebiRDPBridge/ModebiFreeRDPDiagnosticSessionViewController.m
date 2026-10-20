#import "ModebiFreeRDPDiagnosticSessionViewController.h"

#import "ModebiGnomadGlass.h"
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
- (BOOL)isKeyboardActive;
@end

@interface ModebiFreeRDPDiagnosticSessionViewController ()
{
	UIView *_modebiControlBar; // the collapsed GNOMAD Node (54pt circle)
	UIButton *_modebiNodeButton;
	UIView *_modebiNodePanel; // expanded Node menu
	UIScrollView *_modebiNodeScroll;
	UIControl *_modebiNodeCatcher; // swallows + dismisses outside taps while expanded
	UIButton *_modebiNodeCloseButton;
	UIButton *_modebiKeysChip;
	UILabel *_modebiKeyboardRowDetailLabel;
	UILabel *_modebiModeRowDetailLabel;
	UIView *_modebiNegotiationOverlay;
	UILabel *_modebiNegotiationLabel;
	UILabel *_modebiNegotiationDetail;
	NSDate *_modebiConnectedAt;
	UIViewPropertyAnimator *_modebiBarAnimator;
	UIViewPropertyAnimator *_modebiDockAnimator;
	UIView *_modebiUtilityPad;
	UIPanGestureRecognizer *_modebiControlBarPanRecognizer;
	CGPoint _modebiControlBarCenter; // CGPointZero until dragged or restored for this orientation
	CGPoint _modebiPanStartCenter;
	CGFloat _modebiKeyboardHeight; // 0 while the system keyboard is hidden
	CGFloat _modebiNodeContentHeight;
	BOOL _modebiNodeExpanded;
	BOOL _modebiNodeLayoutKnown;
	BOOL _modebiNodeLandscape;
	BOOL _modebiUtilityPadVisible;
	BOOL _modebiTerminal;
	BOOL _modebiFirstFrameSeen;
}
- (void)modebiEmitEvent:(ModebiRDPSessionEvent)event message:(NSString *)message;
@end

// GNOMAD OS palette (docs/gnomad-redesign-spec.md section 2), duplicated here
// as literal UIColors rather than shared with the SwiftUI-side `GnomadPalette`:
// this file compiles with `-fno-objc-arc` as part of the native FreeRDP
// bridge, which has no dependency on the ModebiUI Swift package at all.
static UIColor *ModebiGnomadColor(uint32_t hex, CGFloat alpha)
{
	return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
	                       green:((hex >> 8) & 0xFF) / 255.0
	                        blue:(hex & 0xFF) / 255.0
	                       alpha:alpha];
}
static UIColor *ModebiGnomadSurfaceColor(void) { return ModebiGnomadColor(0x342A43, 1.0); }
static UIColor *ModebiGnomadTangerineColor(void) { return ModebiGnomadColor(0xFF9A55, 1.0); }
static UIColor *ModebiGnomadLavenderColor(void) { return ModebiGnomadColor(0xB6A3E3, 1.0); }
static UIColor *ModebiGnomadIvoryColor(void) { return ModebiGnomadColor(0xFFF8EF, 1.0); }
static UIColor *ModebiGnomadRoseColor(void) { return ModebiGnomadColor(0xF08B96, 1.0); }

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
@synthesize touchTransportHandler = _touchTransportHandler;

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

#pragma mark - Input mode control

// Secondary line on the Node's Input Mode row (spec 11.2): "Touch (Direct)"
// or "Precision", plus the negotiated transport when Direct Touch is not
// running natively, so the selected mode is always clear.
- (NSString *)modebiModeRowDetail
{
	if (self.modebiInputMode == ModebiInputModeMouseCompatibility)
		return @"Precision";
	switch (self.modebiTouchTransportState)
	{
		case ModebiTouchTransportStateFallback:
			return @"Touch (Direct) · mouse fallback";
		case ModebiTouchTransportStateUnavailable:
			return @"Touch (Direct) · unavailable";
		case ModebiTouchTransportStateNegotiating:
			return @"Touch (Direct) · starting";
		case ModebiTouchTransportStateNative:
		default:
			return @"Touch (Direct)";
	}
}

- (NSString *)modebiModeStatusLine
{
	if (self.modebiInputMode == ModebiInputModeMouseCompatibility)
		return @"Precision (mouse pointer)";
	switch (self.modebiTouchTransportState)
	{
		case ModebiTouchTransportStateNative:
			return @"Direct Touch — native multi-touch active";
		case ModebiTouchTransportStateFallback:
			return [NSString stringWithFormat:@"Direct Touch — Mouse fallback (%@)",
			                                  self.modebiTouchTransportReason ?: @"RDPEI unavailable"];
		case ModebiTouchTransportStateUnavailable:
			return [NSString stringWithFormat:@"Direct Touch — unavailable (%@)",
			                                  self.modebiTouchTransportReason ?: @"unknown reason"];
		case ModebiTouchTransportStateNegotiating:
		default:
			return @"Direct Touch — negotiating";
	}
}

// Display/Session details: real session data only, never secrets.
- (NSString *)modebiDisplayDetailLine
{
	rdpSettings *settings = _session ? [_session getSessionParams] : NULL;
	if (!settings) return @"Not available yet.";
	UINT32 width = freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth);
	UINT32 height = freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight);
	if (width == 0 || height == 0) return @"Not available yet.";
	return [NSString stringWithFormat:@"%u×%u (negotiated desktop size)", width, height];
}

- (NSString *)modebiSessionDetailLine
{
	NSMutableString *line = [NSMutableString stringWithString:@"Connected"];
	if (_modebiConnectedAt) {
		NSInteger minutes = (NSInteger)(-[_modebiConnectedAt timeIntervalSinceNow] / 60.0);
		[line appendFormat:@" for %ld min", (long)minutes];
	}
	[line appendFormat:@"\nDesktop: %@\nInput: %@", [self modebiDisplayDetailLine], [self modebiModeStatusLine]];
	return line;
}

- (void)modebiPresentInfoAlertWithTitle:(NSString *)title message:(NSString *)message
{
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
	                                                                 message:message
	                                                          preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

// Input mode picker (spec 10.3/11.2): explicit, never an automatic switch.
- (void)modebiTapModeButton:(id)sender
{
	[self modebiSetNodeExpanded:NO];
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Input Mode"
	                                                                message:[self modebiModeStatusLine]
	                                                         preferredStyle:UIAlertControllerStyleActionSheet];

	NSString *directTitle = (self.modebiInputMode == ModebiInputModeDirectTouch) ? @"✓ Touch (Direct)" : @"Touch (Direct)";
	[sheet addAction:[UIAlertAction actionWithTitle:directTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self modebiSelectInputMode:ModebiInputModeDirectTouch];
	                                         }]];

	NSString *precisionTitle = (self.modebiInputMode == ModebiInputModeMouseCompatibility) ? @"✓ Precision (mouse pointer)" : @"Precision (mouse pointer)";
	[sheet addAction:[UIAlertAction actionWithTitle:precisionTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self modebiSelectInputMode:ModebiInputModeMouseCompatibility];
	                                         }]];

	NSString *cursorTitle = self.modebiShowCursorInDirectTouchOverride
	    ? @"Hide cursor in Direct Touch (debug)"
	    : @"Show cursor in Direct Touch (debug)";
	[sheet addAction:[UIAlertAction actionWithTitle:cursorTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self setModebiShowCursorInDirectTouchOverride:!self.modebiShowCursorInDirectTouchOverride];
	                                         }]];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

	// Action sheets need a source for their popover anchor on iPad.
	sheet.popoverPresentationController.sourceView = _modebiControlBar;
	sheet.popoverPresentationController.sourceRect = _modebiControlBar.bounds;
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)modebiSelectInputMode:(ModebiInputMode)mode
{
	if (self.modebiInputMode == mode) return;
	UISelectionFeedbackGenerator *feedback = [[UISelectionFeedbackGenerator alloc] init];
	[feedback selectionChanged];
	[feedback release];
	[self setModebiInputMode:mode];
}

- (void)modebiInputModeDidChange:(ModebiInputMode)mode
{
	[super modebiInputModeDidChange:mode];
	[self modebiSyncNodeRowDetails];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] inputModeChanged mode=%ld", (long)mode]];
}

- (void)modebiTouchTransportDidChange
{
	[super modebiTouchTransportDidChange];
	[self modebiSyncNodeRowDetails];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] touchTransportChanged state=%ld reason=%@",
	                                              (long)self.modebiTouchTransportState,
	                                              self.modebiTouchTransportReason ?: @"-"]];
	if (_touchTransportHandler)
		_touchTransportHandler(self.modebiTouchTransportState, self.modebiTouchTransportVersion,
		                       self.modebiTouchTransportFeatures, self.modebiTouchTransportReason);
}

#pragma mark - GNOMAD Node (docs/gnomad-redesign-spec.md sections 10.4 and 11)

// The Living Terminal hood on the spec's 128-unit master, shared verbatim
// with `GnomadMascot.swift` and `scripts/gnomad_brand_assets.py`. Change all
// three together.
static UIBezierPath *ModebiGnomadHoodPath(void)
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

static UIBezierPath *ModebiGnomadFacePath(void)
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
static UIImage *ModebiGnomadHoodImage(CGFloat size)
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

		UIBezierPath *hood = ModebiGnomadHoodPath();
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

		UIBezierPath *face = ModebiGnomadFacePath();
		[face applyTransform:grid];
		[ModebiGnomadColor(0x100D16, 1.0) setFill];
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

static UIFont *ModebiGnomadMonoFont(CGFloat size, BOOL semibold)
{
	// Registered process-wide by the SwiftUI side (`GnomadFonts`); falls back
	// to the system monospace design with matching metrics.
	UIFont *font = [UIFont fontWithName:(semibold ? @"IBMPlexMono-SmBld" : @"IBMPlexMono-Medm") size:size];
	return font ?: [UIFont monospacedSystemFontOfSize:size weight:(semibold ? UIFontWeightSemibold : UIFontWeightMedium)];
}

static UIFont *ModebiGnomadUIFont(CGFloat size, UIFontWeight weight)
{
	NSString *name = weight >= UIFontWeightBold ? @"Geist-Bold" : (weight >= UIFontWeightSemibold ? @"Geist-SemiBold" : @"Geist-Regular");
	UIFont *font = [UIFont fontWithName:name size:size];
	return font ?: [UIFont systemFontOfSize:size weight:weight];
}

static NSString *ModebiNodePositionDefaultsKey(CGSize bounds)
{
	return bounds.width > bounds.height ? @"ui.node_position.landscape" : @"ui.node_position.portrait";
}

static const CGFloat kModebiNodeDiameter = 54.0;
static const CGFloat kModebiNodeEdgeClearance = 8.0;
static const CGFloat kModebiNodeRowHeight = 50.0;
static const CGFloat kModebiNodeHeaderHeight = 44.0;
// Tag for the glass subview `modebiOverlayButtonWithTitle:action:` inserts,
// so `modebiSetUtilityModifierButton:active:` can hide it and reveal the
// flat active-highlight color underneath -- outside the 0/1001-1003 range
// already used by utility key button tags themselves.
static const NSInteger kModebiGlassSubviewTag = 7001;

- (UIButton *)modebiOverlayButtonWithTitle:(NSString *)title action:(SEL)action
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:ModebiGnomadIvoryColor() forState:UIControlStateNormal];
	[[button titleLabel] setFont:ModebiGnomadUIFont(14, UIFontWeightBold)];
	[[button layer] setCornerRadius:10.0];
	[[button layer] setBorderWidth:1.0];
	[[button layer] setBorderColor:[ModebiGnomadColor(0x675477, 0.55) CGColor]];
	UIView *glass = ModebiGnomadGlassView([button bounds], ModebiGnomadGlassTintLavender, 10.0);
	[glass setTag:kModebiGlassSubviewTag];
	[button insertSubview:glass atIndex:0];
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

// Collapsed Node (spec 10.4): a 54pt deep-plum circle with a lavender rim
// and the hood symbol, no text label. The pan recognizer lives on the Node
// itself and cancels the button's touch once a drag starts, so dragging
// never opens the menu.
- (void)modebiInstallOverlayControls
{
	_modebiControlBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kModebiNodeDiameter, kModebiNodeDiameter)];
	[_modebiControlBar addSubview:ModebiGnomadGlassView([_modebiControlBar bounds], ModebiGnomadGlassTintPlum, kModebiNodeDiameter / 2.0)];
	CALayer *layer = [_modebiControlBar layer];
	[layer setCornerRadius:kModebiNodeDiameter / 2.0];
	[layer setBorderWidth:1.0];
	[layer setBorderColor:[ModebiGnomadColor(0xB6A3E3, 0.4) CGColor]];
	[layer setShadowColor:[[UIColor blackColor] CGColor]];
	[layer setShadowOpacity:0.45];
	[layer setShadowRadius:12.0];
	[layer setShadowOffset:CGSizeMake(0, 8)];
	[_modebiControlBar setAccessibilityViewIsModal:NO];

	_modebiNodeButton = [[UIButton buttonWithType:UIButtonTypeCustom] retain];
	[_modebiNodeButton setFrame:[_modebiControlBar bounds]];
	[_modebiNodeButton setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	UIImage *mark = [ModebiGnomadHoodImage(30.0) imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
	[_modebiNodeButton setImage:mark forState:UIControlStateNormal];
	[_modebiNodeButton setAdjustsImageWhenHighlighted:YES];
	[_modebiNodeButton setAccessibilityLabel:@"GNOMAD controls"];
	[_modebiNodeButton setAccessibilityHint:@"Opens desktop, keyboard, input, display, session and disconnect controls."];
	[_modebiNodeButton addTarget:self action:@selector(modebiToggleNode:) forControlEvents:UIControlEventTouchUpInside];
	[_modebiControlBar addSubview:_modebiNodeButton];

	_modebiControlBarPanRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self
	                                                                         action:@selector(modebiControlBarPanned:)];
	[_modebiControlBar addGestureRecognizer:_modebiControlBarPanRecognizer];

	[self.view addSubview:_modebiControlBar];
	[self modebiLoadPersistedNodeCenter];
	[self modebiPositionControlBar];

	[self modebiInstallNodePanel];
	[self modebiInstallUtilityPad];
	[self.view bringSubviewToFront:_modebiControlBar];

	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(modebiKeyboardWillChangeFrame:)
	                                              name:UIKeyboardWillShowNotification
	                                            object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(modebiKeyboardWillChangeFrame:)
	                                              name:UIKeyboardWillChangeFrameNotification
	                                            object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                          selector:@selector(modebiKeyboardWillHide:)
	                                              name:UIKeyboardWillHideNotification
	                                            object:nil];
}

#pragma mark Expanded Node panel

// One menu row: 32pt icon tile, title + secondary line, optional chevron.
// Rows are plain custom buttons so VoiceOver reads them as buttons with
// their title and detail combined.
- (UIButton *)modebiNodeRowWithSymbol:(NSString *)symbol
                                title:(NSString *)title
                               detail:(NSString *)detail
                                 tint:(UIColor *)tint
                              chevron:(BOOL)chevron
                               action:(SEL)action
                          detailLabel:(UILabel **)detailLabelOut
{
	CGFloat width = [_modebiNodePanel bounds].size.width - 20.0;
	UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
	[row setFrame:CGRectMake(10.0, 0, width, kModebiNodeRowHeight)];
	[[row layer] setCornerRadius:12.0];
	[row addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[row addTarget:self action:@selector(modebiNodeRowHighlight:) forControlEvents:(UIControlEventTouchDown | UIControlEventTouchDragEnter)];
	[row addTarget:self action:@selector(modebiNodeRowUnhighlight:)
	    forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit)];

	UIView *tile = [[UIView alloc] initWithFrame:CGRectMake(6.0, (kModebiNodeRowHeight - 32.0) / 2.0, 32.0, 32.0)];
	[tile setBackgroundColor:ModebiGnomadColor(0x191322, 1.0)];
	[[tile layer] setCornerRadius:10.0];
	[tile setUserInteractionEnabled:NO];
	UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightSemibold];
	UIImageView *icon = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:symbol withConfiguration:config]];
	[icon setTintColor:tint];
	[icon setContentMode:UIViewContentModeCenter];
	[icon setFrame:[tile bounds]];
	[tile addSubview:icon];
	[icon release];
	[row addSubview:tile];
	[tile release];

	CGFloat textX = 50.0;
	CGFloat textWidth = width - textX - (chevron ? 28.0 : 8.0);
	UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, detail ? 7.0 : 0, textWidth, detail ? 20.0 : kModebiNodeRowHeight)];
	[titleLabel setText:title];
	[titleLabel setFont:ModebiGnomadUIFont(15, UIFontWeightSemibold)];
	[titleLabel setTextColor:([tint isEqual:ModebiGnomadRoseColor()] ? tint : ModebiGnomadIvoryColor())];
	[titleLabel setUserInteractionEnabled:NO];
	[row addSubview:titleLabel];
	[titleLabel release];

	if (detail) {
		UILabel *detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(textX, 27.0, textWidth, 16.0)];
		[detailLabel setText:detail];
		[detailLabel setFont:ModebiGnomadMonoFont(11, NO)];
		[detailLabel setTextColor:ModebiGnomadColor(0xA99CB9, 1.0)];
		[detailLabel setAdjustsFontSizeToFitWidth:YES];
		[detailLabel setMinimumScaleFactor:0.8];
		[detailLabel setUserInteractionEnabled:NO];
		[row addSubview:detailLabel];
		if (detailLabelOut) *detailLabelOut = detailLabel;
		[detailLabel release];
	}

	if (chevron) {
		UIImageView *chevronView = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
		[chevronView setTintColor:ModebiGnomadColor(0xA99CB9, 1.0)];
		[chevronView setContentMode:UIViewContentModeCenter];
		[chevronView setFrame:CGRectMake(width - 26.0, 0, 20.0, kModebiNodeRowHeight)];
		[chevronView setUserInteractionEnabled:NO];
		[row addSubview:chevronView];
		[chevronView release];
	}

	[row setIsAccessibilityElement:YES];
	[row setAccessibilityTraits:UIAccessibilityTraitButton];
	[row setAccessibilityLabel:detail ? [NSString stringWithFormat:@"%@, %@", title, detail] : title];
	return row;
}

- (void)modebiNodeRowHighlight:(UIButton *)row
{
	[row setBackgroundColor:ModebiGnomadColor(0xB6A3E3, 0.12)];
}

- (void)modebiNodeRowUnhighlight:(UIButton *)row
{
	[row setBackgroundColor:[UIColor clearColor]];
}

// Panel (spec 11.1): #241B31 at 97%, 20pt radius, 40% lavender rim, six rows
// in the spec's exact order. A transparent catcher sits behind it: a tap
// outside dismisses and is swallowed, so nothing leaks to the remote desktop
// while the menu is open (spec 11.3).
- (void)modebiInstallNodePanel
{
	_modebiNodeCatcher = [[UIControl alloc] initWithFrame:[self.view bounds]];
	[_modebiNodeCatcher setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	[_modebiNodeCatcher setBackgroundColor:ModebiGnomadColor(0x0C0814, 0.28)];
	[_modebiNodeCatcher setAlpha:0.0];
	[_modebiNodeCatcher setHidden:YES];
	[_modebiNodeCatcher setIsAccessibilityElement:YES];
	[_modebiNodeCatcher setAccessibilityLabel:@"Close GNOMAD controls"];
	[_modebiNodeCatcher addTarget:self action:@selector(modebiCollapseNode:) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_modebiNodeCatcher];

	CGFloat width = [self modebiNodePanelWidth];
	_modebiNodePanel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 100)];
	[_modebiNodePanel addSubview:ModebiGnomadGlassView([_modebiNodePanel bounds], ModebiGnomadGlassTintPlum, 20.0)];
	CALayer *layer = [_modebiNodePanel layer];
	[layer setCornerRadius:20.0];
	[layer setBorderWidth:1.0];
	[layer setBorderColor:[ModebiGnomadColor(0xB6A3E3, 0.4) CGColor]];
	[layer setShadowColor:[[UIColor blackColor] CGColor]];
	[layer setShadowOpacity:0.5];
	[layer setShadowRadius:15.0];
	[layer setShadowOffset:CGSizeMake(0, 12)];
	[_modebiNodePanel setHidden:YES];
	[_modebiNodePanel setAccessibilityViewIsModal:YES];

	UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(modebiCollapseNode:)];
	[swipe setDirection:UISwipeGestureRecognizerDirectionDown];
	[_modebiNodePanel addGestureRecognizer:swipe];
	[swipe release];

	// Header: small mono brand label at left, 44pt close target at right --
	// above the rows, never overlapping them.
	UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(18.0, 8.0, width - 80.0, kModebiNodeHeaderHeight - 8.0)];
	[header setText:@"GNOMAD"];
	[header setFont:ModebiGnomadMonoFont(11, YES)];
	[header setTextColor:ModebiGnomadColor(0xC8BDD8, 1.0)];
	[header setAccessibilityTraits:UIAccessibilityTraitHeader];
	[_modebiNodePanel addSubview:header];
	[header release];

	_modebiNodeCloseButton = [[UIButton buttonWithType:UIButtonTypeSystem] retain];
	UIImageSymbolConfiguration *closeConfig = [UIImageSymbolConfiguration configurationWithPointSize:14 weight:UIImageSymbolWeightBold];
	[_modebiNodeCloseButton setImage:[UIImage systemImageNamed:@"xmark" withConfiguration:closeConfig] forState:UIControlStateNormal];
	[_modebiNodeCloseButton setTintColor:ModebiGnomadIvoryColor()];
	[_modebiNodeCloseButton setFrame:CGRectMake(width - 48.0, 4.0, 44.0, 44.0)];
	[_modebiNodeCloseButton setAccessibilityLabel:@"Close"];
	[_modebiNodeCloseButton addTarget:self action:@selector(modebiCollapseNode:) forControlEvents:UIControlEventTouchUpInside];
	[_modebiNodePanel addSubview:_modebiNodeCloseButton];

	_modebiNodeScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, kModebiNodeHeaderHeight, width, 100)];
	[_modebiNodeScroll setShowsVerticalScrollIndicator:YES];
	[_modebiNodeScroll setAlwaysBounceVertical:NO];
	[_modebiNodePanel addSubview:_modebiNodeScroll];

	UILabel *keyboardDetail = nil;
	UILabel *modeDetail = nil;
	NSArray *rows = @[
		[self modebiNodeRowWithSymbol:@"macwindow.on.rectangle" title:@"Desktop" detail:@"Overview & windows"
		                         tint:ModebiGnomadLavenderColor() chevron:NO action:@selector(modebiNodeDesktopTapped:) detailLabel:NULL],
		[self modebiNodeRowWithSymbol:@"keyboard" title:@"Keyboard" detail:[self modebiKeyboardRowDetail]
		                         tint:ModebiGnomadLavenderColor() chevron:NO action:@selector(modebiNodeKeyboardTapped:) detailLabel:&keyboardDetail],
		[self modebiNodeRowWithSymbol:@"hand.tap" title:@"Input Mode" detail:[self modebiModeRowDetail]
		                         tint:ModebiGnomadLavenderColor() chevron:YES action:@selector(modebiTapModeButton:) detailLabel:&modeDetail],
		[self modebiNodeRowWithSymbol:@"display" title:@"Display" detail:@"Resolution & scaling"
		                         tint:ModebiGnomadLavenderColor() chevron:YES action:@selector(modebiNodeDisplayTapped:) detailLabel:NULL],
		[self modebiNodeRowWithSymbol:@"info.circle" title:@"Session" detail:@"Connection info"
		                         tint:ModebiGnomadLavenderColor() chevron:YES action:@selector(modebiNodeSessionTapped:) detailLabel:NULL],
		[self modebiNodeRowWithSymbol:@"rectangle.portrait.and.arrow.right" title:@"Disconnect" detail:nil
		                         tint:ModebiGnomadRoseColor() chevron:NO action:@selector(modebiNodeDisconnectTapped:) detailLabel:NULL],
	];
	_modebiKeyboardRowDetailLabel = [keyboardDetail retain];
	_modebiModeRowDetailLabel = [modeDetail retain];

	CGFloat y = 0;
	for (NSUInteger index = 0; index < [rows count]; index++) {
		UIButton *row = [rows objectAtIndex:index];
		CGRect frame = [row frame];
		frame.origin.y = y;
		[row setFrame:frame];
		[_modebiNodeScroll addSubview:row];
		y += kModebiNodeRowHeight;
		if (index + 1 < [rows count]) {
			UIView *separator = [[UIView alloc] initWithFrame:CGRectMake(60.0, y - 0.5, width - 76.0, 1.0)];
			[separator setBackgroundColor:ModebiGnomadColor(0xB6A3E3, 0.18)];
			[separator setUserInteractionEnabled:NO];
			[_modebiNodeScroll addSubview:separator];
			[separator release];
		}
	}
	// "Keys" chip on the Keyboard row opens the existing utility key pad
	// (Esc/Tab/Enter, Ctrl/Alt/Shift, Ctrl+Alt+Del, arrows), which the spec's
	// six-row menu has no slot for but which must not be lost.
	UIButton *keyboardRow = [rows objectAtIndex:1];
	_modebiKeysChip = [[UIButton buttonWithType:UIButtonTypeSystem] retain];
	[_modebiKeysChip setTitle:@"Keys" forState:UIControlStateNormal];
	[[_modebiKeysChip titleLabel] setFont:ModebiGnomadMonoFont(11, YES)];
	[_modebiKeysChip setTitleColor:ModebiGnomadIvoryColor() forState:UIControlStateNormal];
	[_modebiKeysChip setBackgroundColor:ModebiGnomadSurfaceColor()];
	[[_modebiKeysChip layer] setCornerRadius:10.0];
	[[_modebiKeysChip layer] setBorderWidth:1.0];
	[[_modebiKeysChip layer] setBorderColor:[ModebiGnomadColor(0xB6A3E3, 0.5) CGColor]];
	CGFloat rowWidth = [keyboardRow bounds].size.width;
	[_modebiKeysChip setFrame:CGRectMake(rowWidth - 58.0, (kModebiNodeRowHeight - 32.0) / 2.0, 52.0, 32.0)];
	[_modebiKeysChip setAccessibilityLabel:@"Utility keys"];
	[_modebiKeysChip addTarget:self action:@selector(modebiToggleUtilityPad:) forControlEvents:UIControlEventTouchUpInside];
	[keyboardRow addSubview:_modebiKeysChip];

	_modebiNodeContentHeight = y + 8.0;
	[_modebiNodeScroll setContentSize:CGSizeMake(width, _modebiNodeContentHeight)];
	[self.view addSubview:_modebiNodePanel];
}

- (CGFloat)modebiNodePanelWidth
{
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat usable = self.view.bounds.size.width - insets.left - insets.right;
	return MAX(200.0, MIN(264.0, usable - 32.0));
}

- (NSString *)modebiKeyboardRowDetail
{
	return [self isKeyboardActive] ? @"Hide iOS keyboard" : @"Show iOS keyboard";
}

- (void)modebiSyncNodeRowDetails
{
	[_modebiKeyboardRowDetailLabel setText:[self modebiKeyboardRowDetail]];
	[_modebiModeRowDetailLabel setText:[self modebiModeRowDetail]];
}

// Anchored next to the Node, flipping left/right and up/down to stay inside
// the safe viewport (spec 11.1); height never exceeds usableHeight - 24 and
// the rows scroll internally if needed.
- (void)modebiPositionNodePanel
{
	if (!_modebiNodePanel) return;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGSize bounds = self.view.bounds.size;
	CGFloat bottomInset = MAX(insets.bottom, _modebiKeyboardHeight);
	CGFloat top = insets.top + kModebiNodeEdgeClearance;
	CGFloat bottom = bounds.height - bottomInset - kModebiNodeEdgeClearance;
	CGFloat left = insets.left + kModebiNodeEdgeClearance;
	CGFloat right = bounds.width - insets.right - kModebiNodeEdgeClearance;

	// Rows were laid out at install time for this width (it only differs
	// from `-modebiNodePanelWidth` on screens narrower than any iPhone).
	CGFloat width = [_modebiNodePanel bounds].size.width;
	CGFloat height = MIN(kModebiNodeHeaderHeight + _modebiNodeContentHeight, MAX(120.0, bottom - top - 16.0));
	CGRect node = [_modebiControlBar frame];
	CGFloat gap = 10.0;

	CGFloat x = (CGRectGetMidX(node) > bounds.width / 2.0) ? CGRectGetMaxX(node) - width : CGRectGetMinX(node);
	x = MIN(MAX(x, left), MAX(left, right - width));

	CGFloat y = CGRectGetMinY(node) - gap - height;
	if (y < top) {
		CGFloat below = CGRectGetMaxY(node) + gap;
		y = (below + height <= bottom) ? below : MAX(top, bottom - height);
	}

	// Anchor toward the Node so the expansion grows out of it. Set through
	// bounds + center (never frame) so this stays correct mid-animation while
	// a scale transform is applied.
	CGPoint anchor = CGPointMake(MIN(MAX((CGRectGetMidX(node) - x) / width, 0.0), 1.0),
	                             MIN(MAX((CGRectGetMidY(node) - y) / height, 0.0), 1.0));
	[[_modebiNodePanel layer] setAnchorPoint:anchor];
	[_modebiNodePanel setBounds:CGRectMake(0, 0, width, height)];
	[_modebiNodePanel setCenter:CGPointMake(x + anchor.x * width, y + anchor.y * height)];
	[_modebiNodeScroll setFrame:CGRectMake(0, kModebiNodeHeaderHeight, width, height - kModebiNodeHeaderHeight)];
}

- (void)modebiToggleNode:(id)sender
{
	[self modebiSetNodeExpanded:!_modebiNodeExpanded];
}

- (void)modebiCollapseNode:(id)sender
{
	[self modebiSetNodeExpanded:NO];
}

- (void)modebiSetNodeExpanded:(BOOL)expanded
{
	if (_modebiNodeExpanded == expanded) return;
	[self modebiStopBarAnimations];
	_modebiNodeExpanded = expanded;
	if (expanded && _modebiUtilityPadVisible) [self modebiSetUtilityPadVisible:NO];
	[self modebiSyncNodeRowDetails];
	[self modebiPositionNodePanel];

	// Active rim while open (spec 10.4: optional narrow tangerine rim).
	CALayer *nodeLayer = [_modebiControlBar layer];
	[nodeLayer setBorderColor:[(expanded ? ModebiGnomadTangerineColor() : ModebiGnomadColor(0xB6A3E3, 0.4)) CGColor]];
	[nodeLayer setBorderWidth:expanded ? 1.5 : 1.0];
	[_modebiNodeButton setAccessibilityLabel:expanded ? @"Close GNOMAD controls" : @"GNOMAD controls"];

	BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
	if (expanded) {
		[_modebiNodeCatcher setHidden:NO];
		[_modebiNodePanel setHidden:NO];
		[self.view bringSubviewToFront:_modebiNodeCatcher];
		[self.view bringSubviewToFront:_modebiNodePanel];
		[self.view bringSubviewToFront:_modebiControlBar];
		[_modebiNodePanel setAlpha:0.0];
		[_modebiNodePanel setTransform:reduceMotion ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.92, 0.92)];
	}
	id<UITimingCurveProvider> timing = reduceMotion
		? [[[UICubicTimingParameters alloc] initWithAnimationCurve:UIViewAnimationCurveEaseOut] autorelease]
		: [[[UISpringTimingParameters alloc] initWithDampingRatio:0.86] autorelease];
	_modebiBarAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:(reduceMotion ? 0.15 : 0.28) timingParameters:timing];
	[_modebiBarAnimator addAnimations:^{
		[_modebiNodePanel setAlpha:expanded ? 1.0 : 0.0];
		[_modebiNodeCatcher setAlpha:expanded ? 1.0 : 0.0];
		if (!reduceMotion)
			[_modebiNodePanel setTransform:expanded ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.92, 0.92)];
	}];
	[_modebiBarAnimator addCompletion:^(UIViewAnimatingPosition position) {
		if (!_modebiNodeExpanded) {
			// Dismissal restores direct desktop input immediately: nothing
			// above the session view keeps intercepting touches.
			[_modebiNodePanel setHidden:YES];
			[_modebiNodeCatcher setHidden:YES];
			[_modebiNodePanel setTransform:CGAffineTransformIdentity];
		}
		[_modebiBarAnimator release];
		_modebiBarAnimator = nil;
	}];
	if (!expanded) {
		// Stop intercepting right away rather than after the fade.
		[_modebiNodeCatcher setUserInteractionEnabled:NO];
		[_modebiNodePanel setUserInteractionEnabled:NO];
	} else {
		[_modebiNodeCatcher setUserInteractionEnabled:YES];
		[_modebiNodePanel setUserInteractionEnabled:YES];
	}
	[_modebiBarAnimator startAnimation];

	UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
	[feedback impactOccurred];
	[feedback release];
	UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, expanded ? (id)_modebiNodePanel : (id)_modebiNodeButton);
}

- (BOOL)accessibilityPerformEscape
{
	if (_modebiNodeExpanded) {
		[self modebiSetNodeExpanded:NO];
		return YES;
	}
	return [super accessibilityPerformEscape];
}

- (void)modebiStopBarAnimations
{
	if (_modebiBarAnimator) {
		[_modebiBarAnimator stopAnimation:NO];
		[_modebiBarAnimator finishAnimationAtPosition:UIViewAnimatingPositionEnd];
	}
	if (_modebiDockAnimator) {
		CALayer *visible = [_modebiControlBar.layer presentationLayer];
		CGPoint center = visible ? visible.position : _modebiControlBar.center;
		[_modebiDockAnimator stopAnimation:YES];
		[_modebiDockAnimator release];
		_modebiDockAnimator = nil;
		[_modebiControlBar setCenter:center];
	}
}

#pragma mark Node row actions

// Desktop: GNOME's Activities overview (windows + workspaces) is bound to
// the Super key, so this sends a real Super press/release -- an actual
// remote action, not a no-op.
- (void)modebiNodeDesktopTapped:(id)sender
{
	[self modebiSetNodeExpanded:NO];
	[self modebiRecord:@"[ModebiRDPDebug] nodeDesktopTapped"];
	[[RDPKeyboard getSharedRDPKeyboard] sendVirtualKeyCode:(VK_LWIN | KBDEXT)];
}

- (void)modebiNodeKeyboardTapped:(id)sender
{
	[self modebiSetNodeExpanded:NO];
	[self modebiToggleKeyboard:sender];
}

- (void)modebiNodeDisplayTapped:(id)sender
{
	[self modebiSetNodeExpanded:NO];
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Display"
	                                                                message:[self modebiDisplayDetailLine]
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
	sheet.popoverPresentationController.sourceView = _modebiControlBar;
	sheet.popoverPresentationController.sourceRect = _modebiControlBar.bounds;
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)modebiNodeSessionTapped:(id)sender
{
	[self modebiSetNodeExpanded:NO];
	[self modebiPresentInfoAlertWithTitle:@"Session" message:[self modebiSessionDetailLine]];
}

- (void)modebiNodeDisconnectTapped:(id)sender
{
	[self modebiSetNodeExpanded:NO];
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
		                                         [self modebiEndSession:nil];
	                                         }]];
	[self presentViewController:alert animated:YES completion:nil];
}

#pragma mark Negotiation overlay

// Covers iFreeRDP's own connecting view from launch until the first real
// frame, continuing the SwiftUI connection timeline truthfully: NEGOTIATING
// while the RDP handshake runs, ADAPTING once the bridge reports the session
// connected and the desktop surface is being sized, gone on the first
// redraw. Cancel ends the attempt through the normal safe path.
- (void)modebiInstallNegotiationOverlay
{
	_modebiNegotiationOverlay = [[UIView alloc] initWithFrame:[self.view bounds]];
	[_modebiNegotiationOverlay setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	[_modebiNegotiationOverlay setBackgroundColor:ModebiGnomadColor(0x211A2E, 1.0)];

	CGFloat width = self.view.bounds.size.width;
	CGFloat height = self.view.bounds.size.height;

	UIImageView *mark = [[UIImageView alloc] initWithImage:ModebiGnomadHoodImage(96.0)];
	[mark setFrame:CGRectMake((width - 96.0) / 2.0, height * 0.22, 96.0, 96.0)];
	[mark setAutoresizingMask:(UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin)];
	[mark setIsAccessibilityElement:NO];
	[_modebiNegotiationOverlay addSubview:mark];
	[mark release];

	_modebiNegotiationLabel = [[UILabel alloc] initWithFrame:CGRectMake(24.0, height * 0.22 + 128.0, width - 48.0, 20.0)];
	[_modebiNegotiationLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth];
	[_modebiNegotiationLabel setTextAlignment:NSTextAlignmentCenter];
	[_modebiNegotiationLabel setFont:ModebiGnomadMonoFont(12, YES)];
	[_modebiNegotiationLabel setTextColor:ModebiGnomadTangerineColor()];
	[_modebiNegotiationOverlay addSubview:_modebiNegotiationLabel];

	_modebiNegotiationDetail = [[UILabel alloc] initWithFrame:CGRectMake(24.0, height * 0.22 + 152.0, width - 48.0, 20.0)];
	[_modebiNegotiationDetail setAutoresizingMask:UIViewAutoresizingFlexibleWidth];
	[_modebiNegotiationDetail setTextAlignment:NSTextAlignmentCenter];
	[_modebiNegotiationDetail setFont:ModebiGnomadUIFont(13, UIFontWeightRegular)];
	[_modebiNegotiationDetail setTextColor:ModebiGnomadColor(0xC8BDD8, 1.0)];
	[_modebiNegotiationOverlay addSubview:_modebiNegotiationDetail];

	UIButton *cancel = [self modebiOverlayButtonWithTitle:@"Cancel" action:@selector(modebiEndSession:)];
	[[cancel titleLabel] setFont:ModebiGnomadUIFont(15, UIFontWeightBold)];
	[[cancel layer] setCornerRadius:14.0];
	[[[cancel viewWithTag:kModebiGlassSubviewTag] layer] setCornerRadius:14.0];
	[[cancel layer] setBorderColor:[ModebiGnomadColor(0xB6A3E3, 0.7) CGColor]];
	CGFloat buttonWidth = MIN(360.0, width - 40.0);
	[cancel setFrame:CGRectMake((width - buttonWidth) / 2.0, height - self.view.safeAreaInsets.bottom - 24.0 - 48.0 - 16.0, buttonWidth, 48.0)];
	[cancel setAutoresizingMask:(UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin)];
	[_modebiNegotiationOverlay addSubview:cancel];

	[self modebiSetNegotiationStage:@"NEGOTIATING SESSION..." detail:@"Connecting and signing in to your desktop."];
	[self.view addSubview:_modebiNegotiationOverlay];
	[_modebiControlBar setHidden:YES];
}

- (void)modebiSetNegotiationStage:(NSString *)stage detail:(NSString *)detail
{
	if (!_modebiNegotiationOverlay) return;
	[_modebiNegotiationLabel setText:stage];
	[_modebiNegotiationDetail setText:detail];
	UIAccessibilityPostNotification(UIAccessibilityAnnouncementNotification, [stage capitalizedString]);
}

- (void)modebiDismissNegotiationOverlay
{
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{ [self modebiDismissNegotiationOverlay]; });
		return;
	}
	if (!_modebiNegotiationOverlay) return;
	UIView *overlay = _modebiNegotiationOverlay;
	_modebiNegotiationOverlay = nil;
	[_modebiControlBar setHidden:NO];
	[self.view bringSubviewToFront:_modebiControlBar];
	[UIView animateWithDuration:0.15
	    animations:^{ [overlay setAlpha:0.0]; }
	    completion:^(BOOL finished) {
		    [overlay removeFromSuperview];
		    [overlay release];
	    }];
}

#pragma mark Node placement

- (void)modebiLoadPersistedNodeCenter
{
	_modebiControlBarCenter = CGPointZero;
	CGSize bounds = self.view.bounds.size;
	if (bounds.width <= 0 || bounds.height <= 0) return;
	NSString *stored = [[NSUserDefaults standardUserDefaults] stringForKey:ModebiNodePositionDefaultsKey(bounds)];
	if (!stored) return;
	CGPoint normalized = CGPointFromString(stored);
	if (normalized.x <= 0 || normalized.y <= 0) return;
	_modebiControlBarCenter = CGPointMake(normalized.x * bounds.width, normalized.y * bounds.height);
}

- (void)modebiPersistNodeCenter:(CGPoint)center
{
	CGSize bounds = self.view.bounds.size;
	if (bounds.width <= 0 || bounds.height <= 0) return;
	CGPoint normalized = CGPointMake(center.x / bounds.width, center.y / bounds.height);
	[[NSUserDefaults standardUserDefaults] setObject:NSStringFromCGPoint(normalized) forKey:ModebiNodePositionDefaultsKey(bounds)];
}

#pragma mark Utility key pad

- (UIButton *)modebiUtilityKeyButtonWithTitle:(NSString *)title tag:(NSInteger)tag action:(SEL)action
{
	UIButton *button = [self modebiOverlayButtonWithTitle:title action:action];
	[[button titleLabel] setFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
	[button setTag:tag];
	return button;
}

// Modifier (Ctrl/Alt/Shift) buttons are held-down toggles, not one-shot
// presses -- tinted while active so e.g. a real Ctrl+click elsewhere still
// reads as "Ctrl is down" at a glance. Looked up by tag rather than kept as
// dedicated ivars since nothing outside this one method needs them.
- (void)modebiSetUtilityModifierButton:(NSInteger)tag active:(BOOL)active
{
	UIButton *button = (UIButton *)[_modebiUtilityPad viewWithTag:tag];
	[button setBackgroundColor:active ? [ModebiGnomadTangerineColor() colorWithAlphaComponent:0.85]
	                                  : ModebiGnomadSurfaceColor()];
	// The button's own backgroundColor only shows through once the glass
	// subview covering it is hidden -- active state hides the glass so the
	// flat tangerine highlight reads clearly; idle state restores the glass.
	[[button viewWithTag:kModebiGlassSubviewTag] setHidden:active];
}

// A panel anchored to the Node, hidden by default and toggled by the Node
// menu's "Keys" chip: Esc/Tab/Enter and an arrow cluster reuse `modebiSendShortcut:`
// (already implemented below for the Swift-facing keyboard toolbar); Ctrl/
// Alt/Shift are real held-down toggles via `RDPKeyboard`'s own
// toggleCtrlKey/toggleAltKey/toggleShiftKey. It follows the Node rather
// than being draggable on its own.
- (void)modebiInstallUtilityPad
{
	CGFloat buttonW = 58.0;
	CGFloat buttonH = 32.0;
	CGFloat gap = 6.0;
	CGFloat padding = 12.0;
	CGFloat arrowSize = 32.0;

	CGFloat keysWidth = buttonW * 3.0 + gap * 2.0;
	CGFloat keysHeight = buttonH * 3.0 + gap * 2.0;
	CGFloat arrowsWidth = arrowSize * 3.0 + gap * 2.0;
	CGFloat arrowsHeight = arrowSize * 3.0 + gap * 2.0;
	CGFloat contentHeight = MAX(keysHeight, arrowsHeight);
	CGFloat panelWidth = padding * 3.0 + keysWidth + arrowsWidth;
	CGFloat panelHeight = padding * 2.0 + contentHeight;

	_modebiUtilityPad = [[UIView alloc] initWithFrame:CGRectMake(0, 0, panelWidth, panelHeight)];
	// Same floating-panel treatment as the expanded Node (spec 11.1).
	[_modebiUtilityPad setBackgroundColor:ModebiGnomadColor(0x241B31, 0.97)];
	[[_modebiUtilityPad layer] setCornerRadius:20.0];
	[[_modebiUtilityPad layer] setBorderWidth:1.0];
	[[_modebiUtilityPad layer] setBorderColor:[ModebiGnomadColor(0xB6A3E3, 0.4) CGColor]];
	[_modebiUtilityPad setHidden:YES];

	CGFloat col0 = padding;
	CGFloat col1 = col0 + buttonW + gap;
	CGFloat col2 = col1 + buttonW + gap;
	CGFloat row0 = padding;
	CGFloat row1 = row0 + buttonH + gap;
	CGFloat row2 = row1 + buttonH + gap;

	UIButton *escButton = [self modebiUtilityKeyButtonWithTitle:@"Esc" tag:0 action:@selector(modebiUtilityPressEscape:)];
	[escButton setFrame:CGRectMake(col0, row0, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:escButton];

	UIButton *tabButton = [self modebiUtilityKeyButtonWithTitle:@"Tab" tag:0 action:@selector(modebiUtilityPressTab:)];
	[tabButton setFrame:CGRectMake(col1, row0, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:tabButton];

	UIButton *enterButton = [self modebiUtilityKeyButtonWithTitle:@"Enter" tag:0 action:@selector(modebiUtilityPressEnter:)];
	[enterButton setFrame:CGRectMake(col2, row0, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:enterButton];

	UIButton *ctrlButton = [self modebiUtilityKeyButtonWithTitle:@"Ctrl" tag:1001 action:@selector(modebiUtilityToggleCtrl:)];
	[ctrlButton setFrame:CGRectMake(col0, row1, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:ctrlButton];

	UIButton *altButton = [self modebiUtilityKeyButtonWithTitle:@"Alt" tag:1002 action:@selector(modebiUtilityToggleAlt:)];
	[altButton setFrame:CGRectMake(col1, row1, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:altButton];

	UIButton *shiftButton = [self modebiUtilityKeyButtonWithTitle:@"Shift" tag:1003 action:@selector(modebiUtilityToggleShift:)];
	[shiftButton setFrame:CGRectMake(col2, row1, buttonW, buttonH)];
	[_modebiUtilityPad addSubview:shiftButton];

	UIButton *ctrlAltDelButton = [self modebiUtilityKeyButtonWithTitle:@"Ctrl+Alt+Del" tag:0 action:@selector(modebiUtilityPressCtrlAltDel:)];
	[ctrlAltDelButton setFrame:CGRectMake(col0, row2, keysWidth, buttonH)];
	[_modebiUtilityPad addSubview:ctrlAltDelButton];

	CGFloat arrowsX = padding + keysWidth + padding;
	CGFloat arrowsY = padding + (contentHeight - arrowsHeight) / 2.0;
	CGFloat arrowCol0 = arrowsX;
	CGFloat arrowCol1 = arrowCol0 + arrowSize + gap;
	CGFloat arrowCol2 = arrowCol1 + arrowSize + gap;
	CGFloat arrowRow0 = arrowsY;
	CGFloat arrowRow1 = arrowRow0 + arrowSize + gap;

	UIButton *upButton = [self modebiUtilityKeyButtonWithTitle:@"^" tag:0 action:@selector(modebiUtilityPressArrowUp:)];
	[upButton setFrame:CGRectMake(arrowCol1, arrowRow0, arrowSize, arrowSize)];
	[_modebiUtilityPad addSubview:upButton];

	UIButton *leftButton = [self modebiUtilityKeyButtonWithTitle:@"<" tag:0 action:@selector(modebiUtilityPressArrowLeft:)];
	[leftButton setFrame:CGRectMake(arrowCol0, arrowRow1, arrowSize, arrowSize)];
	[_modebiUtilityPad addSubview:leftButton];

	UIButton *rightButton = [self modebiUtilityKeyButtonWithTitle:@">" tag:0 action:@selector(modebiUtilityPressArrowRight:)];
	[rightButton setFrame:CGRectMake(arrowCol2, arrowRow1, arrowSize, arrowSize)];
	[_modebiUtilityPad addSubview:rightButton];

	UIButton *downButton = [self modebiUtilityKeyButtonWithTitle:@"v" tag:0 action:@selector(modebiUtilityPressArrowDown:)];
	[downButton setFrame:CGRectMake(arrowCol1, arrowRow1 + arrowSize + gap, arrowSize, arrowSize)];
	[_modebiUtilityPad addSubview:downButton];

	[self.view addSubview:_modebiUtilityPad];
	[self modebiPositionUtilityPad];
}

// Bottom-right (spec 10.4), inside the safe/keyboard-aware bounds, with the
// Node's edge 16pt from the right and 24pt above the bottom usable edge.
// Expressed through the same clamp as every other position so it rises
// above the system keyboard automatically. Used until the user drags it.
- (CGPoint)modebiDefaultControlBarCenter
{
	CGFloat radius = kModebiNodeDiameter / 2.0;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _modebiKeyboardHeight);
	CGPoint candidate = CGPointMake(self.view.bounds.size.width - insets.right - 16.0 - radius,
	                                self.view.bounds.size.height - bottomInset - 24.0 - radius);
	return [self modebiClampedControlBarCenter:candidate];
}

// Keeps the Node fully inside the safe area (and above the system keyboard,
// tracked in `_modebiKeyboardHeight`), with 8pt clearance from the bounds
// and edge gestures (spec 10.4).
- (CGPoint)modebiClampedControlBarCenter:(CGPoint)center
{
	CGSize barSize = _modebiControlBar.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _modebiKeyboardHeight);
	CGFloat minX = insets.left + kModebiNodeEdgeClearance + barSize.width / 2.0;
	CGFloat maxX = self.view.bounds.size.width - insets.right - kModebiNodeEdgeClearance - barSize.width / 2.0;
	CGFloat minY = insets.top + kModebiNodeEdgeClearance + barSize.height / 2.0;
	CGFloat maxY = self.view.bounds.size.height - bottomInset - kModebiNodeEdgeClearance - barSize.height / 2.0;
	return CGPointMake(MIN(MAX(center.x, minX), MAX(minX, maxX)),
	                   MIN(MAX(center.y, minY), MAX(minY, maxY)));
}

// The utility key pad floats directly above the Node (or below it when the
// Node sits near the top), clamped to the safe area.
- (void)modebiPositionUtilityPad
{
	CGSize panelSize = _modebiUtilityPad.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _modebiKeyboardHeight);
	CGFloat gap = 12.0;

	CGFloat x = CGRectGetMidX(_modebiControlBar.frame) - panelSize.width / 2.0;
	CGFloat minX = insets.left + kModebiNodeEdgeClearance;
	CGFloat maxX = self.view.bounds.size.width - insets.right - kModebiNodeEdgeClearance - panelSize.width;
	x = MIN(MAX(x, minX), MAX(minX, maxX));

	CGFloat y = CGRectGetMinY(_modebiControlBar.frame) - gap - panelSize.height;
	if (y < insets.top)
		y = MIN(CGRectGetMaxY(_modebiControlBar.frame) + gap, self.view.bounds.size.height - bottomInset - panelSize.height);

	[_modebiUtilityPad setFrame:CGRectMake(x, y, panelSize.width, panelSize.height)];
}

// Re-clamps the Node above the keyboard (or lets it fall back down once the
// keyboard hides) by re-running the normal clamp with the new
// `_modebiKeyboardHeight` -- `viewDidLayoutSubviews` doesn't reliably fire
// when the keyboard appears/disappears, so these are driven by
// `UIKeyboardWillShowNotification`/`UIKeyboardWillChangeFrameNotification`/
// `UIKeyboardWillHideNotification` directly instead.
- (void)modebiKeyboardWillChangeFrame:(NSNotification *)notification
{
	NSValue *frameValue = [[notification userInfo] objectForKey:UIKeyboardFrameEndUserInfoKey];
	CGRect keyboardFrame = frameValue ? [frameValue CGRectValue] : CGRectZero;
	CGRect localFrame = [self.view convertRect:keyboardFrame fromView:nil];
	_modebiKeyboardHeight = MAX(self.view.bounds.size.height - localFrame.origin.y, 0.0);
	[self modebiAnimateControlBarRepositionFromNotification:notification];
}

- (void)modebiKeyboardWillHide:(NSNotification *)notification
{
	_modebiKeyboardHeight = 0.0;
	[self modebiAnimateControlBarRepositionFromNotification:notification];
}

- (void)modebiAnimateControlBarRepositionFromNotification:(NSNotification *)notification
{
	NSNumber *durationValue = [[notification userInfo] objectForKey:UIKeyboardAnimationDurationUserInfoKey];
	NSTimeInterval duration = durationValue ? [durationValue doubleValue] : 0.25;
	[self modebiSyncNodeRowDetails];
	[UIView animateWithDuration:duration
	                 animations:^{
	                   [self modebiPositionControlBar];
	                   [self modebiPositionUtilityPad];
	                   if (_modebiNodeExpanded) [self modebiPositionNodePanel];
	                 }];
}

// Before the first drag (or with no persisted position for this
// orientation) this re-derives the bottom-right default so it tracks
// safe-area changes; afterwards it keeps the user's chosen position, just
// clamped to whatever the current bounds allow.
- (void)modebiPositionControlBar
{
	CGPoint center = CGPointEqualToPoint(_modebiControlBarCenter, CGPointZero)
		? [self modebiDefaultControlBarCenter]
		: [self modebiClampedControlBarCenter:_modebiControlBarCenter];
	[_modebiControlBar setCenter:center];
}

// Drag anywhere on the Node; on release it snaps to the nearest left/right
// edge (velocity-projected) at the height it was released, and that
// position persists per orientation (spec 10.4).
- (void)modebiControlBarPanned:(UIPanGestureRecognizer *)recognizer
{
	if (recognizer.state == UIGestureRecognizerStateBegan) {
		[self modebiStopBarAnimations];
		if (_modebiNodeExpanded) [self modebiSetNodeExpanded:NO];
		_modebiPanStartCenter = _modebiControlBar.center;
		[recognizer setTranslation:CGPointZero inView:self.view];
	}
	if (recognizer.state == UIGestureRecognizerStateChanged) {
		CGPoint translation = [recognizer translationInView:self.view];
		CGPoint candidate = CGPointMake(_modebiPanStartCenter.x + translation.x,
		                                 _modebiPanStartCenter.y + translation.y);
		[_modebiControlBar setCenter:[self modebiClampedControlBarCenter:candidate]];
		if (_modebiUtilityPadVisible) [self modebiPositionUtilityPad];
	}
	if (recognizer.state == UIGestureRecognizerStateEnded || recognizer.state == UIGestureRecognizerStateCancelled) {
		CGPoint velocity = recognizer.state == UIGestureRecognizerStateCancelled ? CGPointZero : [recognizer velocityInView:self.view];
		CGFloat projectedX = _modebiControlBar.center.x + (velocity.x / 1000.0) * 0.998 / (1.0 - 0.998);
		CGFloat projectedY = _modebiControlBar.center.y + (velocity.y / 1000.0) * 0.998 / (1.0 - 0.998) * 0.25;
		CGPoint left = [self modebiClampedControlBarCenter:CGPointMake(-CGFLOAT_MAX, projectedY)];
		CGPoint right = [self modebiClampedControlBarCenter:CGPointMake(CGFLOAT_MAX, projectedY)];
		CGPoint target = fabs(projectedX - left.x) <= fabs(projectedX - right.x) ? left : right;
		CGPoint start = _modebiControlBar.center;
		_modebiControlBarCenter = target;
		[self modebiPersistNodeCenter:target];
		if (UIAccessibilityIsReduceMotionEnabled()) {
			[_modebiControlBar setCenter:target];
			[self modebiPositionUtilityPad];
			return;
		}
		CGVector initialVelocity = CGVectorMake(velocity.x / MAX(fabs(target.x - start.x), 1.0),
		                                        velocity.y / MAX(fabs(target.y - start.y), 1.0));
		UISpringTimingParameters *timing = [[UISpringTimingParameters alloc] initWithDampingRatio:1.0 initialVelocity:initialVelocity];
		_modebiDockAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:0.4 timingParameters:timing];
		[_modebiDockAnimator addAnimations:^{
			[_modebiControlBar setCenter:target];
			if (_modebiUtilityPadVisible) [self modebiPositionUtilityPad];
		}];
		[_modebiDockAnimator addCompletion:^(UIViewAnimatingPosition position) {
			[_modebiDockAnimator release];
			_modebiDockAnimator = nil;
		}];
		[_modebiDockAnimator startAnimation];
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
	[self modebiInstallOverlayControls];
	[self modebiInstallNegotiationOverlay];
	[self modebiRecord:@"[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log controls=gnomad-node,draggable"];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	// Orientation changed: switch to that orientation's persisted position.
	CGSize bounds = self.view.bounds.size;
	BOOL landscape = bounds.width > bounds.height;
	if (!_modebiNodeLayoutKnown || landscape != _modebiNodeLandscape) {
		_modebiNodeLayoutKnown = YES;
		_modebiNodeLandscape = landscape;
		[self modebiLoadPersistedNodeCenter];
	}
	[self modebiPositionControlBar];
	[self modebiPositionUtilityPad];
	if (_modebiNodeExpanded) [self modebiPositionNodePanel];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self modebiStopBarAnimations];
	[_modebiControlBarPanRecognizer release];
	[_modebiNodeButton release];
	[_modebiControlBar release];
	[_modebiNodePanel release];
	[_modebiNodeScroll release];
	[_modebiNodeCatcher release];
	[_modebiNodeCloseButton release];
	[_modebiKeysChip release];
	[_modebiKeyboardRowDetailLabel release];
	[_modebiModeRowDetailLabel release];
	[_modebiNegotiationOverlay release];
	[_modebiNegotiationLabel release];
	[_modebiNegotiationDetail release];
	[_modebiConnectedAt release];
	[_modebiUtilityPad release];
	[_eventHandler release];
	[_touchTransportHandler release];
	[super dealloc];
}

// The system keyboard and the Keys pad both want roughly the same screen
// real estate, so each one closes the other rather than letting both show
// at once.
- (void)modebiToggleKeyboard:(id)sender
{
	[self modebiRecord:@"[ModebiRDPDebug] overlayKeyboardButtonTapped"];
	if (_modebiUtilityPadVisible)
		[self modebiSetUtilityPadVisible:NO];
	[self toggleKeyboard:sender];
	[self modebiSyncNodeRowDetails];
}

- (void)modebiToggleUtilityPad:(id)sender
{
	BOOL show = !_modebiUtilityPadVisible;
	if (_modebiNodeExpanded)
		[self modebiSetNodeExpanded:NO];
	if (show && [self isKeyboardActive])
		[self toggleKeyboard:nil];
	[self modebiSetUtilityPadVisible:show];
}

- (void)modebiSetUtilityPadVisible:(BOOL)visible
{
	_modebiUtilityPadVisible = visible;
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] overlayUtilityPadButtonTapped visible=%@",
	                                              visible ? @"yes" : @"no"]];
	if (visible)
		[self modebiPositionUtilityPad];
	[_modebiUtilityPad setHidden:!visible];
	[_modebiKeysChip setBackgroundColor:visible ? [ModebiGnomadTangerineColor() colorWithAlphaComponent:0.85]
	                                            : ModebiGnomadSurfaceColor()];
	if (visible) {
		[self.view bringSubviewToFront:_modebiUtilityPad];
		[self.view bringSubviewToFront:_modebiControlBar];
	}
}

- (void)modebiUtilityPressEscape:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutEscape];
}

- (void)modebiUtilityPressTab:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutTab];
}

- (void)modebiUtilityPressEnter:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutEnter];
}

- (void)modebiUtilityPressCtrlAltDel:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutCtrlAltDelete];
}

- (void)modebiUtilityPressArrowUp:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutArrowUp];
}

- (void)modebiUtilityPressArrowDown:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutArrowDown];
}

- (void)modebiUtilityPressArrowLeft:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutArrowLeft];
}

- (void)modebiUtilityPressArrowRight:(id)sender
{
	[self modebiSendShortcut:ModebiRDPKeyboardShortcutArrowRight];
}

- (void)modebiUtilityToggleCtrl:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleCtrlKey];
	[self modebiSetUtilityModifierButton:1001 active:[keyboard ctrlPressed]];
}

- (void)modebiUtilityToggleAlt:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleAltKey];
	[self modebiSetUtilityModifierButton:1002 active:[keyboard altPressed]];
}

- (void)modebiUtilityToggleShift:(id)sender
{
	RDPKeyboard *keyboard = [RDPKeyboard getSharedRDPKeyboard];
	[keyboard toggleShiftKey];
	[self modebiSetUtilityModifierButton:1003 active:[keyboard shiftPressed]];
}

- (void)modebiEndSession:(id)sender
{
	[self modebiRecord:@"[ModebiRDPDebug] overlayEndButtonTapped"];
	[self modebiEndActiveSession];
}

- (void)modebiRecord:(NSString *)line
{
	ModebiAppendDebugLine(line);
}

- (void)sessionWillConnect:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionWillConnect"];
	[self modebiRecord:ModebiSessionGeometryLine(@"willConnect", session)];
	[self modebiRecord:ModebiNegotiationLine(session)];
	[super sessionWillConnect:session];
	// The GNOMAD negotiation overlay replaces iFreeRDP's small connecting
	// card (same Cancel semantics); keep the overlay on top.
	if (_modebiNegotiationOverlay) {
		[_connecting_view setHidden:YES];
		[self.view bringSubviewToFront:_modebiNegotiationOverlay];
	}
}

- (void)sessionDidConnect:(RDPSession *)session
{
	[self modebiRecord:@"[ModebiRDPDebug] sessionDidConnect"];
	[self modebiRecord:ModebiSessionGeometryLine(@"didConnect", session)];
	[super sessionDidConnect:session];
	dispatch_async(dispatch_get_main_queue(), ^{
		[_modebiConnectedAt release];
		_modebiConnectedAt = [[NSDate date] retain];
		// Connected; the desktop surface is now being sized for this
		// viewport. The overlay leaves on the first real frame.
		[self modebiSetNegotiationStage:@"ADAPTING DESKTOP..." detail:@"Preparing your screen and input."];
		// Safety valve only: if a static remote screen never sends a redraw,
		// don't leave the user staring at the overlay over a live session.
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
			[self modebiDismissNegotiationOverlay];
		});
	});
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
}

- (void)session:(RDPSession *)session needsRedrawInRect:(CGRect)rect
{
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] needsRedraw rect=%@", NSStringFromCGRect(rect)]];
	[super session:session needsRedrawInRect:rect];
	if (!_modebiFirstFrameSeen) {
		// First usable frame: reveal the live desktop immediately (spec 9).
		_modebiFirstFrameSeen = YES;
		[self modebiDismissNegotiationOverlay];
	}
}

- (NSString *)modebiConnectionFailureMessageForReason:(int)reason session:(RDPSession *)session
{
	UINT32 code = [session modebiLastError];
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

- (void)modebiShowConnectionFailureMessage:(NSString *)message
{
	dispatch_async(dispatch_get_main_queue(), ^{
		UILabel *failureLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 220, self.view.bounds.size.width - 32, 180)];
		[failureLabel setAutoresizingMask:UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin];
		[failureLabel setNumberOfLines:0];
		[failureLabel setTextColor:ModebiGnomadIvoryColor()];
		[failureLabel setBackgroundColor:ModebiGnomadColor(0x342A43, 0.96)];
		[[failureLabel layer] setBorderColor:[ModebiGnomadRoseColor() CGColor]];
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
	NSString *message = [self modebiConnectionFailureMessageForReason:reason session:session];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] didFailToConnect reason=%d message=%@", reason, message]];
	[self modebiRecord:ModebiLastErrorLine(session)];
	[self modebiRecord:ModebiNegotiationLine(session)];
	[self modebiRecord:ModebiSessionGeometryLine(@"didFailToConnect", session)];
	[self modebiDismissNegotiationOverlay];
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
