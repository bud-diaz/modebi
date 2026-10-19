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
- (BOOL)isKeyboardActive;
@end

@interface ModebiFreeRDPDiagnosticSessionViewController ()
{
	UIView *_modebiControlBar;
	UIView *_modebiControlBarRow;
	UIButton *_modebiExpandButton;
	UIButton *_modebiCollapseButton;
	UIViewPropertyAnimator *_modebiBarAnimator;
	UIViewPropertyAnimator *_modebiDockAnimator;
	UIButton *_modebiKeyboardButton;
	UIButton *_modebiUtilityButton;
	UIButton *_modebiModeButton;
	UIButton *_modebiCloseButton;
	UIView *_modebiUtilityPad;
	UIPanGestureRecognizer *_modebiControlBarPanRecognizer;
	CGPoint _modebiControlBarCenter; // CGPointZero until the user drags the bar once
	CGPoint _modebiPanStartCenter;
	CGFloat _modebiKeyboardHeight; // 0 while the system keyboard is hidden
	CGFloat _modebiControlBarAvailableWidth; // last safe-area width used to lay out the row
	BOOL _modebiControlBarCollapsed;
	BOOL _modebiUtilityPadVisible;
	BOOL _modebiTerminal;
}
- (void)modebiEmitEvent:(ModebiRDPSessionEvent)event message:(NSString *)message;
@end

// GNOMAD OS palette (docs/redesign_concept.md section 3), duplicated here as
// literal UIColors rather than shared with the SwiftUI-side `GnomadPalette`:
// this file compiles with `-fno-objc-arc` as part of the native FreeRDP
// bridge, which has no dependency on the ModebiUI Swift package at all.
static UIColor *ModebiGnomadSurfaceColor(void) { return [UIColor colorWithRed:0.204 green:0.165 blue:0.263 alpha:1.0]; }
static UIColor *ModebiGnomadTangerineColor(void) { return [UIColor colorWithRed:1.000 green:0.604 blue:0.333 alpha:1.0]; }
static UIColor *ModebiGnomadLavenderColor(void) { return [UIColor colorWithRed:0.714 green:0.639 blue:0.890 alpha:1.0]; }
static UIColor *ModebiGnomadIvoryColor(void) { return [UIColor colorWithRed:1.000 green:0.973 blue:0.937 alpha:1.0]; }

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

// Short enough to fit the compact mode button without the bar growing wider
// than a phone's screen; the action sheet presented by -modebiTapModeButton:
// carries the full status in its title instead.
- (NSString *)modebiModeButtonTitle
{
	if (self.modebiInputMode == ModebiInputModeMouseCompatibility)
		return @"Mouse";
	switch (self.modebiTouchTransportState)
	{
		case ModebiTouchTransportStateNative:
			return @"Touch";
		case ModebiTouchTransportStateFallback:
			return @"Fallback";
		case ModebiTouchTransportStateUnavailable:
			return @"No Touch";
		case ModebiTouchTransportStateNegotiating:
		default:
			return @"Touch…";
	}
}

- (NSString *)modebiModeStatusLine
{
	if (self.modebiInputMode == ModebiInputModeMouseCompatibility)
		return @"Mouse Compatibility";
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

- (void)modebiUpdateModeButtonTitle
{
	[_modebiModeButton setTitle:[self modebiModeButtonTitle] forState:UIControlStateNormal];
}

// Real session data only -- no "Desktop overview" entry, since no such
// target exists in this native bridge (docs/redesign_concept.md section 9:
// omit Node entries that aren't actually available rather than fabricate
// one).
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
	return [NSString stringWithFormat:@"Connected\n%@", [self modebiModeStatusLine]];
}

- (void)modebiPresentInfoAlertWithTitle:(NSString *)title message:(NSString *)message
{
	UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
	                                                                 message:message
	                                                          preferredStyle:UIAlertControllerStyleAlert];
	[alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
	[self presentViewController:alert animated:YES completion:nil];
}

- (void)modebiTapModeButton:(id)sender
{
	UIAlertController *sheet = [UIAlertController alertControllerWithTitle:[self modebiModeStatusLine]
	                                                                message:nil
	                                                         preferredStyle:UIAlertControllerStyleActionSheet];

	NSString *directTitle = (self.modebiInputMode == ModebiInputModeDirectTouch) ? @"✓ Direct Touch" : @"Direct Touch";
	[sheet addAction:[UIAlertAction actionWithTitle:directTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self setModebiInputMode:ModebiInputModeDirectTouch];
	                                         }]];

	NSString *mouseTitle = (self.modebiInputMode == ModebiInputModeMouseCompatibility) ? @"✓ Mouse Compatibility" : @"Mouse Compatibility";
	[sheet addAction:[UIAlertAction actionWithTitle:mouseTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self setModebiInputMode:ModebiInputModeMouseCompatibility];
	                                         }]];

	NSString *cursorTitle = self.modebiShowCursorInDirectTouchOverride
	    ? @"Hide cursor in Direct Touch (debug)"
	    : @"Show cursor in Direct Touch (debug)";
	[sheet addAction:[UIAlertAction actionWithTitle:cursorTitle
	                                           style:UIAlertActionStyleDefault
	                                         handler:^(UIAlertAction *action) {
		                                         [self setModebiShowCursorInDirectTouchOverride:!self.modebiShowCursorInDirectTouchOverride];
	                                         }]];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Display" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[self modebiPresentInfoAlertWithTitle:@"Display" message:[self modebiDisplayDetailLine]];
	}]];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Session" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
		[self modebiPresentInfoAlertWithTitle:@"Session" message:[self modebiSessionDetailLine]];
	}]];

	[sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

	// Action sheets need a source for their popover anchor on iPad; this
	// overlay is iPhone-only today, but anchoring defensively costs nothing.
	sheet.popoverPresentationController.sourceView = _modebiModeButton;
	sheet.popoverPresentationController.sourceRect = _modebiModeButton.bounds;
	[self presentViewController:sheet animated:YES completion:nil];
}

- (void)modebiInputModeDidChange:(ModebiInputMode)mode
{
	[super modebiInputModeDidChange:mode];
	[self modebiUpdateModeButtonTitle];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] inputModeChanged mode=%ld", (long)mode]];
}

- (void)modebiTouchTransportDidChange
{
	[super modebiTouchTransportDidChange];
	[self modebiUpdateModeButtonTitle];
	[self modebiRecord:[NSString stringWithFormat:@"[ModebiRDPDebug] touchTransportChanged state=%ld reason=%@",
	                                              (long)self.modebiTouchTransportState,
	                                              self.modebiTouchTransportReason ?: @"-"]];
	if (_touchTransportHandler)
		_touchTransportHandler(self.modebiTouchTransportState, self.modebiTouchTransportVersion,
		                       self.modebiTouchTransportFeatures, self.modebiTouchTransportReason);
}

// Mirrors `GnomadMark.HoodShape`'s path (ModebiUI/Branding/GnomadMark.swift):
// two conventionally rounded top corners, one asymmetric lower curve, two
// detached feet in Lavender/Tangerine. No face glyph at this size, matching
// the SwiftUI side's `showsFace: false` for Node-collapsed-button scale.
- (UIImage *)modebiGnomadMarkImageWithSize:(CGFloat)size
{
	CGFloat r = size * 0.3;
	UIBezierPath *hood = [UIBezierPath bezierPath];
	[hood moveToPoint:CGPointMake(r, 0)];
	[hood addLineToPoint:CGPointMake(size - r, 0)];
	[hood addArcWithCenter:CGPointMake(size - r, r) radius:r startAngle:-M_PI_2 endAngle:0 clockwise:NO];
	[hood addLineToPoint:CGPointMake(size, size - r * 0.5)];
	[hood addQuadCurveToPoint:CGPointMake(size * 0.55, size) controlPoint:CGPointMake(size, size)];
	[hood addQuadCurveToPoint:CGPointMake(0, size - r * 1.4) controlPoint:CGPointMake(size * 0.1, size)];
	[hood addLineToPoint:CGPointMake(0, r)];
	[hood addArcWithCenter:CGPointMake(r, r) radius:r startAngle:M_PI endAngle:(M_PI * 1.5) clockwise:NO];
	[hood closePath];

	UIBezierPath *footPrimary = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(size * 0.27, size * 0.86, size * 0.16, size * 0.09)
	                                                         cornerRadius:size * 0.045];
	UIBezierPath *footSecondary = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(size * 0.58, size * 0.885, size * 0.14, size * 0.08)
	                                                           cornerRadius:size * 0.04];

	UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
	[format setOpaque:NO];
	UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
	UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
		[ModebiGnomadSurfaceColor() setFill];
		[hood fill];
		[ModebiGnomadLavenderColor() setFill];
		[footPrimary fill];
		[ModebiGnomadTangerineColor() setFill];
		[footSecondary fill];
	}];
	[renderer release];
	return image;
}

- (UIButton *)modebiOverlayButtonWithTitle:(NSString *)title action:(SEL)action
{
	UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:ModebiGnomadIvoryColor() forState:UIControlStateNormal];
	[[button titleLabel] setFont:[UIFont systemFontOfSize:14 weight:UIFontWeightBold]];
	[button setBackgroundColor:[ModebiGnomadSurfaceColor() colorWithAlphaComponent:0.72]];
	[[button layer] setCornerRadius:10.0];
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

// One material surface carries both states; the gesture belongs to the surface
// so the collapsed button stays draggable without a separate grab handle.
- (void)modebiInstallOverlayControls
{
	CGFloat barWidth = MIN(304.0, MAX(44.0, self.view.bounds.size.width - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right));
	_modebiControlBarAvailableWidth = barWidth;
	CGFloat barHeight = 52.0;
	_modebiControlBarCollapsed = [[NSUserDefaults standardUserDefaults] boolForKey:@"ui.control_bar_collapsed"];
	UIVisualEffectView *material = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterialDark]];
	_modebiControlBar = material;
	[_modebiControlBar setFrame:CGRectMake(0, 0, _modebiControlBarCollapsed ? 44.0 : barWidth,
	                                           _modebiControlBarCollapsed ? 44.0 : barHeight)];
	[_modebiControlBar layer].cornerRadius = _modebiControlBarCollapsed ? 22.0 : 26.0;
	[_modebiControlBar setClipsToBounds:YES];
	UIView *content = [material contentView];

	// Tints the system blur material toward GNOMAD's Muted Plum instead of
	// leaving it neutral black/gray -- skin only, the blur/animation engine
	// above and below this is untouched.
	UIView *tint = [[UIView alloc] initWithFrame:content.bounds];
	[tint setBackgroundColor:[ModebiGnomadSurfaceColor() colorWithAlphaComponent:0.35]];
	[tint setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	[tint setUserInteractionEnabled:NO];
	[content addSubview:tint];
	[tint release];

	_modebiControlBarRow = [[UIView alloc] initWithFrame:CGRectMake(0, 0, barWidth, barHeight)];
	[content addSubview:_modebiControlBarRow];
	CGFloat gap = 4.0;
	CGFloat buttonWidth = (barWidth - 12.0 - 32.0 - gap * 4.0) / 4.0;
	CGFloat buttonHeight = 40.0;
	CGFloat y = 6.0;

	_modebiControlBarPanRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self
	                                                                         action:@selector(modebiControlBarPanned:)];
	[_modebiControlBar addGestureRecognizer:_modebiControlBarPanRecognizer];

	_modebiKeyboardButton = [[self modebiOverlayButtonWithTitle:@"Keyboard"
	                                                   action:@selector(modebiToggleKeyboard:)] retain];
	[[_modebiKeyboardButton titleLabel] setFont:[UIFont systemFontOfSize:11 weight:UIFontWeightSemibold]];
	[_modebiKeyboardButton setFrame:CGRectMake(6.0, y, buttonWidth, buttonHeight)];
	[_modebiControlBarRow addSubview:_modebiKeyboardButton];

	_modebiUtilityButton = [[self modebiOverlayButtonWithTitle:@"Keys"
	                                                   action:@selector(modebiToggleUtilityPad:)] retain];
	[_modebiUtilityButton setFrame:CGRectMake(6.0 + buttonWidth + gap, y, buttonWidth, buttonHeight)];
	[_modebiControlBarRow addSubview:_modebiUtilityButton];

	_modebiModeButton = [[self modebiOverlayButtonWithTitle:[self modebiModeButtonTitle]
	                                                  action:@selector(modebiTapModeButton:)] retain];
	[[_modebiModeButton titleLabel] setFont:[UIFont systemFontOfSize:12 weight:UIFontWeightSemibold]];
	[_modebiModeButton setFrame:CGRectMake(6.0 + (buttonWidth + gap) * 2.0, y, buttonWidth, buttonHeight)];
	[_modebiControlBarRow addSubview:_modebiModeButton];

	_modebiCloseButton = [[self modebiOverlayButtonWithTitle:@"End"
	                                                action:@selector(modebiEndSession:)] retain];
	[_modebiCloseButton setFrame:CGRectMake(6.0 + (buttonWidth + gap) * 3.0, y, buttonWidth, buttonHeight)];
	[_modebiControlBarRow addSubview:_modebiCloseButton];
	for (UIButton *button in @[_modebiKeyboardButton, _modebiUtilityButton, _modebiModeButton, _modebiCloseButton])
		[button setBackgroundColor:[UIColor clearColor]];

	_modebiCollapseButton = [[UIButton buttonWithType:UIButtonTypeSystem] retain];
	[_modebiCollapseButton setImage:[UIImage systemImageNamed:@"chevron.compact.down"] forState:UIControlStateNormal];
	[_modebiCollapseButton setTintColor:ModebiGnomadIvoryColor()];
	[_modebiCollapseButton setFrame:CGRectMake(barWidth - 38.0, 4.0, 32.0, 44.0)];
	[_modebiCollapseButton setAccessibilityLabel:@"Collapse session controls"];
	[_modebiCollapseButton addTarget:self action:@selector(modebiCollapseControlBar:) forControlEvents:UIControlEventTouchUpInside];
	[_modebiControlBarRow addSubview:_modebiCollapseButton];

	// Collapsed Node: the simplified GNOMAD mark, drawn to the same
	// coordinates as the SwiftUI-side `GnomadMark` (ModebiUI/Branding/
	// GnomadMark.swift) so both toolbar stacks read as the same mark.
	// Full color (not a template image/tintColor) since the mark itself is
	// multi-colored.
	_modebiExpandButton = [[UIButton buttonWithType:UIButtonTypeSystem] retain];
	UIImage *markImage = [[self modebiGnomadMarkImageWithSize:26.0] imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
	[_modebiExpandButton setImage:markImage forState:UIControlStateNormal];
	[_modebiExpandButton setFrame:CGRectMake(0, 0, 44.0, 44.0)];
	[_modebiExpandButton setAccessibilityLabel:@"Expand session controls"];
	[_modebiExpandButton addTarget:self action:@selector(modebiExpandControlBar:) forControlEvents:UIControlEventTouchUpInside];
	[content addSubview:_modebiExpandButton];
	[_modebiControlBarRow setAlpha:_modebiControlBarCollapsed ? 0.0 : 1.0];
	[_modebiExpandButton setAlpha:_modebiControlBarCollapsed ? 1.0 : 0.0];
	[_modebiControlBarRow setUserInteractionEnabled:!_modebiControlBarCollapsed];
	[_modebiExpandButton setUserInteractionEnabled:_modebiControlBarCollapsed];

	[self.view addSubview:_modebiControlBar];
	[self modebiPositionControlBar];
	[self.view bringSubviewToFront:_modebiControlBar];

	[self modebiInstallUtilityPad];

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

- (void)modebiCollapseControlBar:(id)sender { [self modebiSetControlBarCollapsed:YES]; }
- (void)modebiExpandControlBar:(id)sender { [self modebiSetControlBarCollapsed:NO]; }

- (void)modebiStopBarAnimations
{
	// UIKit's model geometry may already equal the destination while the
	// presentation layer is still in flight. Pick up at the visible frame.
	CALayer *visible = [_modebiControlBar.layer presentationLayer];
	CGRect bounds = visible ? visible.bounds : _modebiControlBar.bounds;
	CGPoint center = visible ? visible.position : _modebiControlBar.center;
	CGFloat radius = visible ? visible.cornerRadius : _modebiControlBar.layer.cornerRadius;
	if (_modebiBarAnimator) {
		[_modebiBarAnimator stopAnimation:YES];
		[_modebiBarAnimator release];
		_modebiBarAnimator = nil;
	}
	if (_modebiDockAnimator) {
		[_modebiDockAnimator stopAnimation:YES];
		[_modebiDockAnimator release];
		_modebiDockAnimator = nil;
	}
	if (visible) {
		[CATransaction begin];
		[CATransaction setDisableActions:YES];
		[_modebiControlBar setBounds:bounds];
		[_modebiControlBar setCenter:center];
		[_modebiControlBar layer].cornerRadius = radius;
		[CATransaction commit];
	}
}

- (void)modebiSetControlBarCollapsed:(BOOL)collapsed
{
	if (_modebiControlBarCollapsed == collapsed) return;
	if (collapsed && _modebiUtilityPadVisible) [self modebiSetUtilityPadVisible:NO];
	[self modebiStopBarAnimations];
	_modebiControlBarCollapsed = collapsed;
	[[NSUserDefaults standardUserDefaults] setBool:collapsed forKey:@"ui.control_bar_collapsed"];
	[_modebiControlBarRow setUserInteractionEnabled:!collapsed];
	[_modebiExpandButton setUserInteractionEnabled:collapsed];
	CGFloat width = MIN(304.0, MAX(44.0, self.view.bounds.size.width - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right));
	CGSize size = collapsed ? CGSizeMake(44.0, 44.0) : CGSizeMake(width, 52.0);
	CGPoint center = _modebiControlBar.center;
	center.y += (_modebiControlBar.bounds.size.height - size.height) / 2.0;
	CGFloat minX = self.view.safeAreaInsets.left + size.width / 2.0;
	CGFloat maxX = self.view.bounds.size.width - self.view.safeAreaInsets.right - size.width / 2.0;
	center.x = MIN(MAX(center.x, minX), MAX(minX, maxX));
	CGFloat bottom = MAX(self.view.safeAreaInsets.bottom, _modebiKeyboardHeight);
	center.y = MIN(center.y, self.view.bounds.size.height - bottom - size.height / 2.0);
	BOOL reduceMotion = UIAccessibilityIsReduceMotionEnabled();
	if (reduceMotion) {
		// Reduced motion changes geometry immediately; only opacity animates.
		[_modebiControlBar setBounds:(CGRect){CGPointZero, size}];
		[_modebiControlBar setCenter:center];
		[_modebiControlBar layer].cornerRadius = size.height / 2.0;
	}
	id<UITimingCurveProvider> timing = reduceMotion
		? [[[UICubicTimingParameters alloc] initWithAnimationCurve:UIViewAnimationCurveEaseInOut] autorelease]
		: [[[UISpringTimingParameters alloc] initWithDampingRatio:1.0] autorelease];
	_modebiBarAnimator = [[UIViewPropertyAnimator alloc] initWithDuration:reduceMotion ? 0.18 : 0.36 timingParameters:timing];
	[_modebiBarAnimator addAnimations:^{
		if (!reduceMotion) {
			[_modebiControlBar setBounds:(CGRect){CGPointZero, size}];
			[_modebiControlBar setCenter:center];
			[_modebiControlBar layer].cornerRadius = size.height / 2.0;
		}
		[_modebiControlBarRow setAlpha:collapsed ? 0.0 : 1.0];
		[_modebiExpandButton setAlpha:collapsed ? 1.0 : 0.0];
	}];
	[_modebiBarAnimator addCompletion:^(UIViewAnimatingPosition position) {
		if (position == UIViewAnimatingPositionEnd && _modebiControlBarCollapsed == collapsed) {
			UIImpactFeedbackGenerator *feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
			[feedback impactOccurred];
			[feedback release];
			_modebiControlBarCenter = _modebiControlBar.center;
		}
		[_modebiBarAnimator release];
		_modebiBarAnimator = nil;
	}];
	[_modebiBarAnimator startAnimation];
}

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
	                                  : [ModebiGnomadSurfaceColor() colorWithAlphaComponent:0.72]];
}

// A fixed-position panel, hidden by default and toggled by the bar's "Keys"
// button: Esc/Tab/Enter and an arrow cluster reuse `modebiSendShortcut:`
// (already implemented below for the Swift-facing keyboard toolbar); Ctrl/
// Alt/Shift are real held-down toggles via `RDPKeyboard`'s own
// toggleCtrlKey/toggleAltKey/toggleShiftKey -- standalone modifier buttons
// were explicitly left out of the earlier Swift-only toolbar for lack of
// exactly this bridge wiring (see `KeyboardToolbar.swift`'s doc comment);
// this closes that gap natively. Not draggable, same reasoning as the
// control bar's handle would otherwise require -- not requested here.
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
	// No enclosing panel fill -- same transparent-container convention as
	// `_modebiControlBar` itself; only the individual key buttons below have
	// their own (already-existing) rounded-rect backgrounds.
	[_modebiUtilityPad setBackgroundColor:[UIColor clearColor]];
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

// Bottom-center, right at the safe area -- the bar's bottom edge lands
// exactly where the home indicator's exclusion zone starts, no extra
// padding. Expressed as a clamp of an unreachably-low candidate point so it
// shares the exact same bound `modebiClampedControlBarCenter:` already uses
// for the system keyboard -- the default position rises above the keyboard
// automatically, not via separate logic. Only used until the user drags the
// bar for the first time.
- (CGPoint)modebiDefaultControlBarCenter
{
	CGFloat x = self.view.bounds.size.width / 2.0;
	return [self modebiClampedControlBarCenter:CGPointMake(x, CGFLOAT_MAX)];
}

// The lower bound also accounts for the system keyboard, kept in
// `_modebiKeyboardHeight` by the notification handlers below -- 0 while it's
// hidden, so this collapses to the plain safe-area clamp in that case.
- (CGPoint)modebiClampedControlBarCenter:(CGPoint)center
{
	CGSize barSize = _modebiControlBar.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat bottomInset = MAX(insets.bottom, _modebiKeyboardHeight);
	CGFloat minX = insets.left + barSize.width / 2.0;
	CGFloat maxX = self.view.bounds.size.width - insets.right - barSize.width / 2.0;
	CGFloat minY = insets.top + barSize.height / 2.0;
	CGFloat maxY = self.view.bounds.size.height - bottomInset - barSize.height / 2.0;
	return CGPointMake(MIN(MAX(center.x, minX), MAX(minX, maxX)),
	                   MIN(MAX(center.y, minY), MAX(minY, maxY)));
}

// Anchored to wherever the control bar currently is (directly above it,
// horizontally centered on it) rather than independently computing its own
// "near the bottom" position -- the two used to overlap whenever the bar
// sat at its new bottom-center default. Clamped to the safe area so it
// still stays fully on-screen if the bar has been dragged near an edge.
- (void)modebiPositionUtilityPad
{
	CGSize panelSize = _modebiUtilityPad.bounds.size;
	UIEdgeInsets insets = self.view.safeAreaInsets;
	CGFloat gap = 12.0;

	CGFloat x = CGRectGetMidX(_modebiControlBar.frame) - panelSize.width / 2.0;
	CGFloat minX = insets.left;
	CGFloat maxX = self.view.bounds.size.width - insets.right - panelSize.width;
	x = MIN(MAX(x, minX), maxX);

	CGFloat y = CGRectGetMinY(_modebiControlBar.frame) - gap - panelSize.height;
	y = MAX(y, insets.top);

	[_modebiUtilityPad setFrame:CGRectMake(x, y, panelSize.width, panelSize.height)];
}

// Re-clamps the bar above the keyboard (or lets it fall back down once the
// keyboard hides) by just re-running the normal clamp with the new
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
	[UIView animateWithDuration:duration
	                 animations:^{
	                   [self modebiPositionControlBar];
	                 }];
}

// Called from both the initial layout and every subsequent layout pass
// (rotation, safe-area changes): before the first drag, this re-derives the
// top-right default so it still tracks safe-area changes exactly like the
// original overlay did; after a drag, it keeps the user's chosen position,
// just clamped to whatever the current bounds allow.
- (void)modebiPositionControlBar
{
	CGPoint center = CGPointEqualToPoint(_modebiControlBarCenter, CGPointZero)
		? [self modebiDefaultControlBarCenter]
		: [self modebiClampedControlBarCenter:_modebiControlBarCenter];
	[_modebiControlBar setCenter:center];
}

- (void)modebiControlBarPanned:(UIPanGestureRecognizer *)recognizer
{
	if (recognizer.state == UIGestureRecognizerStateBegan) {
		[self modebiStopBarAnimations];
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
		CGPoint left = [self modebiClampedControlBarCenter:CGPointMake(-CGFLOAT_MAX, CGFLOAT_MAX)];
		CGPoint right = [self modebiClampedControlBarCenter:CGPointMake(CGFLOAT_MAX, CGFLOAT_MAX)];
		CGPoint target = CGPointMake(fabs(projectedX - left.x) <= fabs(projectedX - right.x) ? left.x : right.x, left.y);
		CGPoint start = _modebiControlBar.center;
		_modebiControlBarCenter = target;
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
	[self modebiRecord:@"[ModebiRDPDebug] overlayReady file=Documents/ModebiRDPDebug.log controls=keyboard,end,draggable"];
}

// Reflow fixed-frame buttons only when the available safe-area width changes.
// The material's bounds animate during collapse, so do not mistake those
// intermediate widths for a rotation and interrupt the transition.
- (void)modebiRelayoutControlBarForWidthChange
{
	CGFloat width = MIN(304.0, MAX(44.0, self.view.bounds.size.width - self.view.safeAreaInsets.left - self.view.safeAreaInsets.right));
	if (fabs(width - _modebiControlBarAvailableWidth) < 0.5) return;
	[self modebiStopBarAnimations];
	_modebiControlBarAvailableWidth = width;
	if (!_modebiControlBarCollapsed)
		[_modebiControlBar setBounds:CGRectMake(0, 0, width, 52.0)];
	[_modebiControlBarRow setFrame:CGRectMake(0, 0, width, 52.0)];
	CGFloat gap = 4.0;
	CGFloat buttonWidth = (width - 12.0 - 32.0 - gap * 4.0) / 4.0;
	NSArray *buttons = @[_modebiKeyboardButton, _modebiUtilityButton, _modebiModeButton, _modebiCloseButton];
	for (NSUInteger index = 0; index < [buttons count]; index++)
		[[buttons objectAtIndex:index] setFrame:CGRectMake(6.0 + index * (buttonWidth + gap), 6.0, buttonWidth, 40.0)];
	[_modebiCollapseButton setFrame:CGRectMake(width - 38.0, 4.0, 32.0, 44.0)];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	[self modebiRelayoutControlBarForWidthChange];
	[self modebiPositionControlBar];
	[self modebiPositionUtilityPad];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self modebiStopBarAnimations];
	[_modebiControlBarPanRecognizer release];
	[_modebiControlBarRow release];
	[_modebiExpandButton release];
	[_modebiCollapseButton release];
	[_modebiControlBar release];
	[_modebiKeyboardButton release];
	[_modebiUtilityButton release];
	[_modebiModeButton release];
	[_modebiCloseButton release];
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
}

- (void)modebiToggleUtilityPad:(id)sender
{
	BOOL show = !_modebiUtilityPadVisible;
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
	[_modebiUtilityButton setBackgroundColor:visible
	                                        ? [[UIColor systemBlueColor] colorWithAlphaComponent:0.55]
	                                        : [UIColor clearColor]];
	if (visible)
		[self.view bringSubviewToFront:_modebiUtilityPad];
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
