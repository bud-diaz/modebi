/*
 RDP Session View Controller

 Copyright 2013 Thincast Technologies GmbH, Author: Martin Fleisz

 This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
 If a copy of the MPL was not distributed with this file, You can obtain one at
 http://mozilla.org/MPL/2.0/.
 */

#import <QuartzCore/QuartzCore.h>
#import <GameController/GameController.h>
#import <objc/runtime.h>
#import "RDPSessionViewController.h"
#import "RDPSessionToolbar.h"
#import "RDPKeyboard.h"
#import "Utils.h"
#import "Toast+UIView.h"
#import "ConnectionParams.h"
#if GNOMAD_LINUX_BRIDGE
#import "ios_freerdp.h"
#import "ios_freerdp_events.h"
#endif

#define TOOLBAR_HEIGHT 44
#define ADVANCED_KEYBOARD_HEIGHT 200

#if GNOMAD_LINUX_BRIDGE
@interface RDPSession (GnomadDisplay)
- (mfInfo *)mfi;
@end
#endif

@interface RDPSessionViewController (Private)
- (void)showSessionToolbar:(BOOL)show;
- (UIToolbar *)keyboardToolbar;
- (void)initGestureRecognizers;
- (void)suspendSession;
- (void)fitSessionViewToViewport;
- (void)centerSessionViewInViewport;
- (CGPoint)remotePositionForSessionViewPosition:(CGPoint)position;
- (CGPoint)sessionViewPositionForRemotePosition:(CGPoint)position;
- (CGPoint)clampedSessionViewCursorPosition:(CGPoint)position;
- (NSDictionary *)eventDescriptorForMouseEvent:(int)event position:(CGPoint)position;
- (void)handleMouseMoveForPosition:(CGPoint)position;
- (CGPoint)currentCursorViewPosition;
- (void)moveCursorByViewportDelta:(CGPoint)delta;
- (void)moveCursorToSessionViewPosition:(CGPoint)position;
- (void)sendMouseButtonEvent:(int)event;
- (BOOL)isKeyboardActive;
@end

@interface RDPSessionViewController ()
{
	// Stored so input-mode changes can enable/disable exactly these
	// recognizers without re-running the whole setup.
	UITapGestureRecognizer *_gnomadSingleTapRecognizer;
	UILongPressGestureRecognizer *_gnomadLongPressRecognizer;
	UIPanGestureRecognizer *_gnomadMousePanRecognizer;
	UILongPressGestureRecognizer *_gnomadDoubleLongPressRecognizer;
	UITapGestureRecognizer *_gnomadSingle3FingersTapRecognizer;
	// Quick two-finger tap -- a faster alternative to the existing
	// long-press-based right-click, in Mouse Compatibility only.
	UITapGestureRecognizer *_gnomadTwoFingerTapRecognizer;
	// Direct Touch's labeled absolute-mouse fallback -- active only while
	// Direct Touch is selected and RDPEI has decisively failed to negotiate.
	UITapGestureRecognizer *_gnomadDirectFallbackTapRecognizer;
	UIPanGestureRecognizer *_gnomadDirectFallbackPanRecognizer;
	UILongPressGestureRecognizer *_gnomadDirectFallbackLongPressRecognizer;
	// Same quick two-finger-tap-as-right-click convention as
	// _gnomadTwoFingerTapRecognizer, for the Direct Touch fallback instead.
	UITapGestureRecognizer *_gnomadDirectFallbackTwoFingerTapRecognizer;
}
- (CGSize)gnomadPhonePixelsForViewSize:(CGSize)viewSize;
- (void)gnomadSendPendingMonitorLayout;
- (void)gnomadScrollCursorIntoViewIfNeeded;
- (void)gnomadApplyInputModeGestureConfiguration;
- (void)gnomadApplyCursorVisibilityPolicy;
- (BOOL)gnomadShouldShowRemoteCursor;
- (BOOL)gnomadDirectTouchFallbackActive;
- (void)gnomadReleaseHeldInputForTransition;
- (void)gnomadHandleDirectFallbackTap:(UITapGestureRecognizer *)gesture;
- (void)gnomadHandleDirectFallbackPan:(UIPanGestureRecognizer *)gesture;
- (void)gnomadHandleDirectFallbackLongPress:(UILongPressGestureRecognizer *)gesture;
- (void)handleTwoFingerTap:(UITapGestureRecognizer *)gesture;
- (void)gnomadHandleDirectFallbackTwoFingerTap:(UITapGestureRecognizer *)gesture;
- (CGFloat)gnomadTopSafeInset;
- (CGRect)gnomadViewerFrame;
@end

// Protect completion with the worker's condition to prevent lost wakeups.
static void GnomadCompleteCertificatePrompt(RDPSession *session, NSMutableDictionary *params, BOOL accepted)
{
	NSCondition *condition = [session uiRequestCompleted];
	[condition lock];
	[params setObject:[NSNumber numberWithBool:accepted] forKey:@"result"];
	[params setObject:@YES forKey:@"completed"];
	[condition signal];
	[condition unlock];
}

@implementation RDPSessionViewController
@synthesize gnomadPhoneDisplayEnabled = _gnomadPhoneDisplayEnabled;
@synthesize gnomadNotDeskScalePercent = _gnomadNotDeskScalePercent;
@synthesize gnomadShowCursorInDirectTouchOverride = _gnomadShowCursorInDirectTouchOverride;
@synthesize gnomadTouchTransportState = _gnomadTouchTransportState;
@synthesize gnomadTouchTransportVersion = _gnomadTouchTransportVersion;
@synthesize gnomadTouchTransportFeatures = _gnomadTouchTransportFeatures;
@synthesize gnomadTouchTransportReason = _gnomadTouchTransportReason;
@synthesize gnomadInputMode = _gnomadInputMode;
@synthesize gnomadPinnedCertificateFingerprint = _gnomadPinnedCertificateFingerprint;

#pragma mark class methods

- (id)initWithNibName:(NSString *)nibNameOrNil
               bundle:(NSBundle *)nibBundleOrNil
              session:(RDPSession *)session
{
	self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
	if (self)
	{
		_session = [session retain];
		[_session setDelegate:self];
		_session_initilized = NO;

		_advanced_keyboard_view = nil;
		_last_session_viewport_size = CGSizeZero;

		// Starts false even though the toolbar normally shows itself once the
		// first bitmap context arrives (see -sessionBitmapContextWillChange:)
		// -- -gnomadViewerFrame reads this live, so a -connect that still
		// needs -sizeForFitScreenForSession: (no saved width/height yet) will
		// under-reserve by one TOOLBAR_HEIGHT for that single initial
		// request. Self-corrects on the first real layout/rotation after
		// connect; harmless in practice since normal saved-profile connects
		// never hit -sizeForFitScreenForSession: at all (see RDPSession.mm's
		// -connect).
		_session_toolbar_visible = NO;

		_cursor_view_position = CGPointZero;
		_last_mouse_pan_location = CGPointZero;
		_has_cursor_view_position = NO;
		_has_user_moved_cursor = NO;
		_mouse_pan_active = NO;
		_long_press_active = NO;
		_mouse_drag_active = NO;
		_pointer_is_indirect = NO;
		_gnomadInputMode = GnomadInputModeDirectTouch;
		// Matches today's unconditional default so any codepath that never
		// calls -setGnomadNotDeskScalePercent: (the launcher sets it before
		// presentation) keeps the pre-existing look.
		_gnomadNotDeskScalePercent = 300;
		_gnomadTouchTransportState = GnomadTouchTransportStateNegotiating;
		_gnomadShowCursorInDirectTouchOverride = NO;
		// A sane portrait default so a phone-mode session started without
		// the launcher ever calling -setGnomadRequestedPhoneDisplaySize:
		// still requests something valid, never CGSizeZero or a landscape
		// size (matches NotDeskPortraitPreset.balanced in GnomadCore).
		_gnomadRequestedPhoneDisplaySize = CGSizeMake(720, 1560);
	}

	return self;
}

// Implement loadView to create a view hierarchy programmatically, without using a nib.
- (void)loadView
{
	// load default view and set background color and resizing mask
	[super loadView];

	// let pointer input pass through the session toolbar to the remote session
	object_setClass(_session_toolbar, [RDPSessionToolbar class]);
	[(RDPSessionToolbar *)_session_toolbar setPassthroughView:_session_scrollview];

	// init keyboard toolbar
	_keyboard_toolbar = [[self keyboardToolbar] retain];
	[_dummy_textfield setInputAccessoryView:_keyboard_toolbar];

	// init gesture recognizers
	[self initGestureRecognizers];

	// hide session toolbar
	[_session_toolbar
	    setFrame:CGRectMake(0.0, -TOOLBAR_HEIGHT, [[self view] bounds].size.width, TOOLBAR_HEIGHT)];
}

// Implement viewDidLoad to do additional setup after loading the view, typically from a nib.
- (void)viewDidLoad
{
	[super viewDidLoad];

	[_session_scrollview setContentInsetAdjustmentBehavior:UIScrollViewContentInsetAdjustmentNever];
	[_session_scrollview setContentInset:UIEdgeInsetsZero];
	[_session_scrollview setScrollIndicatorInsets:UIEdgeInsetsZero];
	[_session_scrollview setShowsHorizontalScrollIndicator:NO];
	[_session_scrollview setShowsVerticalScrollIndicator:NO];
	[_session_scrollview setAlwaysBounceHorizontal:NO];
	[_session_scrollview setAlwaysBounceVertical:NO];
	[_session_scrollview setBounces:NO];

	// -supportedInterfaceOrientations already reflects _gnomadPhoneDisplayEnabled
	// by the time viewDidLoad runs (the launcher sets it before this view
	// controller's owning UINavigationController is even allocated), so this
	// is defensive/documented-pattern insurance per Apple's guidance, not a
	// fix for a real stale-mask case in this codebase today.
	[self setNeedsUpdateOfSupportedInterfaceOrientations];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];

	CGRect viewportFrame = [self gnomadViewerFrame];
	[_session_scrollview setFrame:viewportFrame];

	CGSize viewportSize = [_session_scrollview bounds].size;
	if (!CGSizeEqualToSize(viewportSize, _last_session_viewport_size))
		[self fitSessionViewToViewport];
	else
		[self centerSessionViewInViewport];

	// set toolbar 'dummy item' width (for margin)
	const CGFloat margin = [self systemMinimumLayoutMargins].leading;
	[[[_keyboard_toolbar items] firstObject] setWidth:margin];
	[[[_keyboard_toolbar items] lastObject] setWidth:margin];
}

// Not-Desk requests a fixed *portrait* virtual display (NotDeskPortraitPreset
// in GnomadCore); letting the device physically rotate to landscape during
// that session wouldn't rotate the remote Ubuntu desktop (see
// -gnomadRequestPhoneDisplaySize:/-gnomadPhonePixelsForViewSize: -- the
// retained request never swaps width/height), it would just letterbox the
// fixed-portrait content inside a landscape-shaped local viewport for no
// benefit. Ordinary Desktop RDP keeps the app's full Info.plist-declared
// mask (portrait + both landscapes, no upside-down) unchanged.
//
// KNOWN LIMITATION (2026-10-22, confirmed live on-device): this does not
// actually stop the device from rotating to landscape during a Not-Desk
// session. The override is correctly placed (not shadowed by the (Private)
// category below or by GnomadFreeRDPDiagnosticSessionViewController, which
// doesn't touch orientation), and the installed binary was confirmed
// freshly built, so the root cause isn't yet understood -- see HANDOFF.md.
// Left in place since it's the textbook-correct API and harmless either
// way; do not assume it's providing the lock it describes.
- (UIInterfaceOrientationMask)supportedInterfaceOrientations
{
	return _gnomadPhoneDisplayEnabled ? UIInterfaceOrientationMaskPortrait
	                                   : UIInterfaceOrientationMaskAllButUpsideDown;
}

- (BOOL)prefersStatusBarHidden
{
	return YES;
}

- (UIStatusBarAnimation)preferredStatusBarUpdateAnimation
{
	return UIStatusBarAnimationSlide;
}

- (void)viewWillTransitionToSize:(CGSize)size withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator
{
	[super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
#if GNOMAD_LINUX_BRIDGE
	// An in-flight contact's coordinates are meaningless once the remote
	// bitmap's geometry is about to change under it.
	[_session_view gnomadCancelAllDirectContacts];
#endif
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(gnomadSendPendingMonitorLayout) object:nil];
	if (_gnomadPhoneDisplayEnabled)
	{
		_gnomadPendingViewSize = size;
		[self performSelector:@selector(gnomadSendPendingMonitorLayout) withObject:nil afterDelay:0.3];
	}
}

- (void)gnomadSendPendingMonitorLayout
{
	[self gnomadRequestPhoneDisplaySize:_gnomadPendingViewSize];
}

- (CGSize)gnomadRequestedPhoneDisplaySize
{
	return _gnomadRequestedPhoneDisplaySize;
}

- (void)setGnomadRequestedPhoneDisplaySize:(CGSize)size
{
	// Defense in depth, independent of whatever validated the preset
	// upstream (NotDeskPortraitPreset in GnomadCore): never let an invalid
	// value -- not even/portrait/within the native bridge's 200...4096
	// bound per side -- regress this to the old hard-coded fixed-landscape
	// behavior.
	NSInteger width = (NSInteger)size.width;
	NSInteger height = (NSInteger)size.height;
	BOOL valid = width >= 200 && width <= 4096 && height >= 200 && height <= 4096 &&
	    width < height && (width % 2) == 0 && (height % 2) == 0;
	_gnomadRequestedPhoneDisplaySize = valid ? size : CGSizeMake(720, 1560);
}

- (void)gnomadRequestPhoneDisplaySize:(CGSize)viewSize
{
	if (!_gnomadPhoneDisplayEnabled)
		return;
#if GNOMAD_LINUX_BRIDGE
	if ([_session mfi]->connection_state != TSXConnectionConnected)
		return;
	// By the time this debounced call fires (0.3s after the rotation
	// transition started, see -viewWillTransitionToSize:), the view's own
	// bounds/safe-area insets already reflect the new orientation -- more
	// accurate than the transition callback's raw target size, and keeps
	// this below the session toolbar / above the home indicator like every
	// other sizing path in this file.
	CGSize pixels = [self gnomadPhonePixelsForViewSize:[self gnomadViewerFrame].size];
	(void)ios_events_send([_session mfi], @{ @"type": @"monitor-layout",
	    @"width": @((UINT32)pixels.width), @"height": @((UINT32)pixels.height) });
#else
	(void)viewSize; // Native Xcode target consumes an external, unpatched FreeRDP bridge.
#endif
}

- (void)didReceiveMemoryWarning
{
	// Releases the view if it doesn't have a superview.
	[super didReceiveMemoryWarning];

	// Release any cached data, images, etc. that aren't in use.
}

- (void)viewDidUnload
{
	[super viewDidUnload];
	// Release any retained subviews of the main view.
	// e.g. self.myOutlet = nil;
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
#if GNOMAD_LINUX_BRIDGE
	[_session mfi]->phone_display_enabled = _gnomadPhoneDisplayEnabled;
	[_session mfi]->notdesk_scale_percent = (UINT32)_gnomadNotDeskScalePercent;
#endif

	// remote screen always fit in device screen
	[self setNeedsStatusBarAppearanceUpdate];
	[[self navigationController] setNeedsStatusBarAppearanceUpdate];
	[[self navigationController] setNavigationBarHidden:YES animated:animated];
	if (@available(iOS 18.0, *))
		[[self tabBarController] setTabBarHidden:YES animated:animated];
	else
		[[[self tabBarController] tabBar] setHidden:YES];

	// if session is suspended - notify that we got a new bitmap context
	if ([_session isSuspended])
		[self sessionBitmapContextWillChange:_session];

	// init keyboard
	[[RDPKeyboard getSharedRDPKeyboard] initWithSession:_session delegate:self];
}

- (void)viewDidAppear:(BOOL)animated
{
	[super viewDidAppear:animated];

	if (!_session_initilized)
	{
		if ([_session isSuspended])
		{
			[_session resume];
			[self sessionBitmapContextDidChange:_session];
		}
		else
			[_session connect];

		_session_initilized = YES;
	}
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	// Session teardown: never leave a held button or in-flight contact
	// behind for whatever comes next.
	[self gnomadReleaseHeldInputForTransition];

	[[self navigationController] setNeedsStatusBarAppearanceUpdate];
	[[self navigationController] setNavigationBarHidden:NO animated:animated];
	if (@available(iOS 18.0, *))
		[[self tabBarController] setTabBarHidden:NO animated:animated];
	else
		[[[self tabBarController] tabBar] setHidden:NO];

	// reset all modifier keys on rdp keyboard
	[[RDPKeyboard getSharedRDPKeyboard] reset];

	// hide toolbar and keyboard
	[self showSessionToolbar:NO];
	[_dummy_textfield resignFirstResponder];
}

- (void)dealloc
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(gnomadSendPendingMonitorLayout) object:nil];
	// remove any observers
	[[NSNotificationCenter defaultCenter] removeObserver:self];

	// the session lives on longer so set the delegate to nil
	[_session setDelegate:nil];

	[_advanced_keyboard_view release];
	[_keyboard_toolbar release];
	[_gnomadTouchTransportReason release];
	[_session release];
	[super dealloc];
}

#pragma mark -
#pragma mark ScrollView delegate methods

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView
{
	return _session_view;
}

- (void)scrollViewDidZoom:(UIScrollView *)scrollView
{
	[self centerSessionViewInViewport];
}

- (void)scrollViewDidEndZooming:(UIScrollView *)scrollView
                       withView:(UIView *)view
                        atScale:(CGFloat)scale
{
	NSLog(@"New zoom scale: %f", scale);
	[self centerSessionViewInViewport];
	[_session_view setNeedsDisplayInRemoteRect:[_session_view bounds]];
}

#pragma mark -
#pragma mark TextField delegate methods
- (BOOL)textFieldShouldBeginEditing:(UITextField *)textField
{
	return YES;
}

- (BOOL)textFieldShouldEndEditing:(UITextField *)textField
{
	[self destroyAdvancedKeyboard];
	return YES;
}

- (BOOL)textField:(UITextField *)textField
    shouldChangeCharactersInRange:(NSRange)range
                replacementString:(NSString *)string
{
	if ([string length] > 0)
	{
		for (int i = 0; i < [string length]; i++)
		{
			unichar curChar = [string characterAtIndex:i];

			// special handling for return/enter key
			if (curChar == '\n')
				[[RDPKeyboard getSharedRDPKeyboard] sendEnterKeyStroke];
			else
				[[RDPKeyboard getSharedRDPKeyboard] sendUnicode:curChar];
		}
	}
	else
	{
		[[RDPKeyboard getSharedRDPKeyboard] sendBackspaceKeyStroke];
	}

	return NO;
}

#pragma mark -
#pragma mark AdvancedKeyboardDelegate functions
- (void)advancedKeyPressedVKey:(NSInteger)key
{
	[[RDPKeyboard getSharedRDPKeyboard] sendVirtualKeyCode:key];
}

- (void)advancedKeyPressedUnicode:(NSInteger)key
{
	[[RDPKeyboard getSharedRDPKeyboard] sendUnicode:key];
}

#pragma mark - RDP keyboard handler

- (void)modifiersChangedForKeyboard:(RDPKeyboard *)keyboard
{
	UIBarButtonItem *curItem;

	// index 0 is empty space, index 1 is 'esc' button
	int objectIdx = 1;
	if (IsPad())
	{
		objectIdx += 2;
		curItem = (UIBarButtonItem *)[[_keyboard_toolbar items] objectAtIndex:objectIdx];
		[curItem setStyle:[keyboard shiftPressed] ? UIBarButtonItemStyleDone
		                                          : UIBarButtonItemStylePlain];
	}

	// ctrl button
	objectIdx += 2;
	curItem = (UIBarButtonItem *)[[_keyboard_toolbar items] objectAtIndex:objectIdx];
	[curItem
	    setStyle:[keyboard ctrlPressed] ? UIBarButtonItemStyleDone : UIBarButtonItemStylePlain];

	// win button
	objectIdx += 2;
	curItem = (UIBarButtonItem *)[[_keyboard_toolbar items] objectAtIndex:objectIdx];
	[curItem setStyle:[keyboard winPressed] ? UIBarButtonItemStyleDone : UIBarButtonItemStylePlain];

	// alt button
	objectIdx += 2;
	curItem = (UIBarButtonItem *)[[_keyboard_toolbar items] objectAtIndex:objectIdx];
	[curItem setStyle:[keyboard altPressed] ? UIBarButtonItemStyleDone : UIBarButtonItemStylePlain];
}

#pragma mark -
#pragma mark RDPSessionDelegate functions

- (void)session:(RDPSession *)session didFailToConnect:(int)reason
{
	// remove and release connecting view
	[_connecting_indicator_view stopAnimating];
	[_connecting_view removeFromSuperview];
	[_connecting_view autorelease];

	// return to bookmark list
	[[self navigationController] popViewControllerAnimated:YES];
}

- (void)sessionWillConnect:(RDPSession *)session
{
	// load connecting view
	[[NSBundle mainBundle] loadNibNamed:@"RDPConnectingView" owner:self options:nil];

	// set strings
	[_lbl_connecting setText:NSLocalizedString(@"Connecting", @"Connecting progress view - label")];
	[_cancel_connect_button setTitle:NSLocalizedString(@"Cancel", @"Cancel Button")
	                        forState:UIControlStateNormal];

	// center view and give it round corners
	[_connecting_view setCenter:[[self view] center]];
	[[_connecting_view layer] setCornerRadius:10];

	// display connecting view and start indicator
	[[self view] addSubview:_connecting_view];
	[_connecting_indicator_view startAnimating];
}

- (void)sessionDidConnect:(RDPSession *)session
{
	// register keyboard notification handlers
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(keyboardWillShow:)
	                                             name:UIKeyboardWillShowNotification
	                                           object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(keyboardWillHide:)
	                                             name:UIKeyboardWillHideNotification
	                                           object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(keyboardDidHide:)
	                                             name:UIKeyboardDidHideNotification
	                                           object:nil];

	// register hardware keyboard connection handlers (for ipad magic keyboard)
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(hardwareKeyboardChanged:)
	                                             name:GCKeyboardDidConnectNotification
	                                           object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(hardwareKeyboardChanged:)
	                                             name:GCKeyboardDidDisconnectNotification
	                                           object:nil];
	[self hardwareKeyboardChanged:nil];

	// remove and release connecting view
	[_connecting_indicator_view stopAnimating];
	[_connecting_view removeFromSuperview];
	[_connecting_view autorelease];

	// check if session settings changed ...
	// The 2nd width check is to ignore changes in resolution settings due to the RDVH display bug
	// (refer to RDPSEssion.m for more details)
	ConnectionParams *orig_params = [session params];
	rdpSettings *sess_params = [session getSessionParams];
	const UINT32 width = freerdp_settings_get_uint32(sess_params, FreeRDP_DesktopWidth);
	const UINT32 height = freerdp_settings_get_uint32(sess_params, FreeRDP_DesktopHeight);
	const UINT32 depth = freerdp_settings_get_uint32(sess_params, FreeRDP_ColorDepth);

	if (([orig_params intForKey:@"width"] != width &&
	     [orig_params intForKey:@"width"] != (width + 1ul)) ||
	    [orig_params intForKey:@"height"] != height || [orig_params intForKey:@"colors"] != depth)
	{
		// display notification that the session params have been changed by the server
		NSString *message =
		    [NSString stringWithFormat:NSLocalizedString(
		                                   @"The server changed the screen settings to %dx%dx%d",
		                                   @"Screen settings not supported message with width, "
		                                   @"height and colors parameter"),
		                               width, height, depth];
		[[self view] makeToast:message duration:ToastDurationNormal position:@"bottom"];
	}
}

- (void)sessionWillDisconnect:(RDPSession *)session
{
}

- (void)sessionDidDisconnect:(RDPSession *)session
{
	// return to bookmark list
	[[self navigationController] popViewControllerAnimated:YES];
}

- (void)sessionBitmapContextWillChange:(RDPSession *)session
{
	[_session_view prepareForBitmapContextChange];

	// calc new view frame
	rdpSettings *sess_params = [session getSessionParams];
	CGRect view_rect =
	    CGRectMake(0, 0, freerdp_settings_get_uint32(sess_params, FreeRDP_DesktopWidth),
	               freerdp_settings_get_uint32(sess_params, FreeRDP_DesktopHeight));

	// set session view to its native (remote) size and update content size
	[_session_scrollview setZoomScale:1.0];
	[_session_view setFrame:view_rect];
	[_session_scrollview setContentSize:view_rect.size];
	_has_cursor_view_position = NO;
	_has_user_moved_cursor = NO;
	_last_session_viewport_size = CGSizeZero;
	[self fitSessionViewToViewport];

	// Gnomad keeps this toolbar permanently hidden -- its Keyboard/Disconnect
	// buttons duplicate the GNOMAD Node's own controls, and letting it show
	// steals TOOLBAR_HEIGHT from -gnomadViewerFrame for no benefit.
	[_session setToolbarVisible:NO];
	[self showSessionToolbar:NO];
}

- (void)sessionBitmapContextDidChange:(RDPSession *)session
{
	// associate view with session
	[_session_view setSession:session];
	[_session_view setDefaultRemoteCursor];
	if (!_has_cursor_view_position)
		(void)[self currentCursorViewPosition];

	// Upload the new desktop once; subsequent EndPaint callbacks update only dirty regions.
	[_session_view setNeedsDisplayInRemoteRect:[_session_view bounds]];
}

- (void)session:(RDPSession *)session needsRedrawInRect:(CGRect)rect
{
	[_session_view setNeedsDisplayInRemoteRect:rect];
}

- (void)session:(RDPSession *)session didSetRemoteCursor:(RDPCursor *)cursor
{
	(void)session;
	[_session_view setRemoteCursor:cursor];
	[self gnomadApplyCursorVisibilityPolicy];

	if (!_has_user_moved_cursor &&
	    (!_has_cursor_view_position || CGPointEqualToPoint(_cursor_view_position, CGPointZero)))
	{
		_has_cursor_view_position = NO;
		(void)[self currentCursorViewPosition];
	}
}

- (void)session:(RDPSession *)session didMoveRemoteCursor:(CGPoint)position
{
	(void)session;
	if (_mouse_pan_active || _long_press_active)
		return;
	CGPoint viewPosition = [self sessionViewPositionForRemotePosition:position];
	if (!_has_user_moved_cursor && CGPointEqualToPoint(position, CGPointZero) &&
	    _has_cursor_view_position && !CGPointEqualToPoint(_cursor_view_position, CGPointZero))
		return;

	_cursor_view_position = viewPosition;
	_has_cursor_view_position = YES;
	[_session_view setRemoteCursorPosition:viewPosition];
	[self gnomadScrollCursorIntoViewIfNeeded];
}

- (void)sessionDidHideRemoteCursor:(RDPSession *)session
{
	(void)session;
	[_session_view hideRemoteCursor];
}

- (void)sessionDidSetDefaultRemoteCursor:(RDPSession *)session
{
	(void)session;
	[_session_view setDefaultRemoteCursor];
	[self gnomadApplyCursorVisibilityPolicy];
}

- (void)session:(RDPSession *)session didUpdateTouchTransport:(NSDictionary *)info
{
	(void)session;
	NSString *state = [info objectForKey:@"state"];
	if ([state isEqualToString:@"native"])
	{
		_gnomadTouchTransportState = GnomadTouchTransportStateNative;
		_gnomadTouchTransportVersion = [[info objectForKey:@"version"] integerValue];
		_gnomadTouchTransportFeatures = [[info objectForKey:@"features"] integerValue];
		[_gnomadTouchTransportReason release];
		_gnomadTouchTransportReason = nil;
	}
	else if ([state isEqualToString:@"fallback"])
	{
		_gnomadTouchTransportState = GnomadTouchTransportStateFallback;
		[_gnomadTouchTransportReason release];
		_gnomadTouchTransportReason = [[info objectForKey:@"reason"] copy];
	}
	else if ([state isEqualToString:@"unavailable"])
	{
		_gnomadTouchTransportState = GnomadTouchTransportStateUnavailable;
		[_gnomadTouchTransportReason release];
		_gnomadTouchTransportReason = [[info objectForKey:@"reason"] copy];
	}
	else
	{
		_gnomadTouchTransportState = GnomadTouchTransportStateNegotiating;
		[_gnomadTouchTransportReason release];
		_gnomadTouchTransportReason = nil;
	}

	// A transport transition mid-session (e.g. negotiating -> fallback right
	// after connect) must hand off as cleanly as a manual mode switch: never
	// leave a button/contact held by whichever path is being left.
	[self gnomadReleaseHeldInputForTransition];
	[self gnomadApplyInputModeGestureConfiguration];
	[self gnomadApplyCursorVisibilityPolicy];
	[self gnomadTouchTransportDidChange];
}

- (void)session:(RDPSession *)session requestsAuthenticationWithParams:(NSMutableDictionary *)params
{
	// custom view --> stock UIAlertController
	__block UIAlertController *alert = [UIAlertController
	    alertControllerWithTitle:NSLocalizedString(@"Credentials", @"Credentials title")
	                     message:NSLocalizedString(@"Please provide the missing user information.",
	                                               @"Credentials input view message")
	              preferredStyle:UIAlertControllerStyleAlert];

	// username input field
	[alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
		[textField
		    setPlaceholder:NSLocalizedString(@"Username", @"Credentials Input Username hint")];
		[textField setText:[params valueForKey:@"username"]];
		[textField setAutocapitalizationType:UITextAutocapitalizationTypeNone];
		[textField setAutocorrectionType:UITextAutocorrectionTypeNo];
	}];

	// password input field
	[alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
		[textField
		    setPlaceholder:NSLocalizedString(@"Password", @"Credentials Input Password hint")];
		[textField setText:[params valueForKey:@"password"]];
		[textField setSecureTextEntry:YES];
	}];

	// domain input field
	[alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
		[textField setPlaceholder:NSLocalizedString(@"Domain", @"Credentials Input Domain hint")];
		[textField setText:[params valueForKey:@"domain"]];
		[textField setAutocapitalizationType:UITextAutocapitalizationTypeNone];
		[textField setAutocorrectionType:UITextAutocorrectionTypeNo];
	}];

	// cancel btn
	UIAlertAction *cancelAction =
	    [UIAlertAction actionWithTitle:NSLocalizedString(@"Cancel", @"Cancel Button")
	                             style:UIAlertActionStyleCancel
	                           handler:^(UIAlertAction *action) {
		                           [params setValue:[NSNumber numberWithBool:NO] forKey:@"result"];
		                           [[session uiRequestCompleted] signal];
	                           }];
	[alert addAction:cancelAction];

	// login btn
	UIAlertAction *loginAction = [UIAlertAction
	    actionWithTitle:NSLocalizedString(@"Login", @"Login Button")
	              style:UIAlertActionStyleDefault
	            handler:^(UIAlertAction *action) {
		            NSArray *fields = [alert textFields];
		            [params setValue:[[fields objectAtIndex:0] text] forKey:@"username"];
		            [params setValue:[[fields objectAtIndex:1] text] forKey:@"password"];
		            [params setValue:[[fields objectAtIndex:2] text] forKey:@"domain"];
		            [params setValue:[NSNumber numberWithBool:YES] forKey:@"result"];
		            [[session uiRequestCompleted] signal];
	            }];
	[alert addAction:loginAction];

	[alert setPreferredAction:loginAction];

	[self presentViewController:alert animated:YES completion:nil];
}

- (void)session:(RDPSession *)session verifyCertificateWithParams:(NSMutableDictionary *)params
{
	// A fingerprint captured during companion pairing is a stronger trust
	// basis than FreeRDP's own TOFU prompt (it arrived over the already
	// paired/authenticated companion channel, not this TLS handshake) --
	// match skips the prompt and accepts, mismatch skips it and refuses.
	// Never falls through to the UI either way once a pin is set.
	if (self.gnomadPinnedCertificateFingerprint.length > 0) {
		NSString *fingerprint = [params objectForKey:@"fingerprint"] ?: @"";
		BOOL matchesPin = [fingerprint caseInsensitiveCompare:self.gnomadPinnedCertificateFingerprint] == NSOrderedSame;
		GnomadCompleteCertificatePrompt(session, params, matchesPin);
		return;
	}
	// No visible presenter means no way to obtain consent; unblock the worker with refusal.
	if (!self.view.window) {
		[params setObject:@YES forKey:@"promptUnavailable"];
		return;
	}
	BOOL changed = [[params objectForKey:@"changed"] boolValue];
	NSString *host = [params objectForKey:@"host"] ?: @"";
	NSString *fingerprint = [params objectForKey:@"fingerprint"] ?: @"";
	NSString *warning = changed
	    ? @"The saved certificate for this computer has changed. This could indicate an impersonation attempt. Compare BOTH fingerprints with your computer before trusting the replacement."
	    : @"This computer's identity has not been verified. Compare the fingerprint with your computer before trusting it.";
	NSString *message = changed
	    ? [NSString stringWithFormat:@"%@\n\nHost: %@:%@\nPrevious fingerprint: %@\nNew fingerprint: %@\nIssuer: %@",
	       warning, host, [params objectForKey:@"port"], [params objectForKey:@"oldFingerprint"],
	       fingerprint, [params objectForKey:@"issuer"]]
	    : [NSString stringWithFormat:@"%@\n\nHost: %@:%@\nFingerprint: %@\nIssuer: %@",
	       warning, host, [params objectForKey:@"port"], fingerprint, [params objectForKey:@"issuer"]];
	if ([[params objectForKey:@"nameMismatch"] boolValue])
		message = [message stringByAppendingString:@"\n\nWarning: The certificate hostname does not match this computer."];
	UIAlertController *alert =
	    [UIAlertController alertControllerWithTitle:changed ? @"Certificate changed" : @"Unknown certificate"
	                                        message:message
	                                 preferredStyle:UIAlertControllerStyleAlert];

	[alert addAction:[UIAlertAction actionWithTitle:@"Refuse connection"
	                                          style:UIAlertActionStyleCancel
	                                        handler:^(UIAlertAction *action) {
		                                        GnomadCompleteCertificatePrompt(session, params, NO);
		                                        }]];
	[alert addAction:[UIAlertAction actionWithTitle:changed ? @"Trust replacement" : @"Trust certificate"
	                                          style:UIAlertActionStyleDestructive
	                                        handler:^(UIAlertAction *action) {
		                                        GnomadCompleteCertificatePrompt(session, params, YES);
		                                        }]];
	// Refusal is the default, not a preselected trust action.
	[self presentViewController:alert animated:YES completion:nil];
}

- (CGSize)sizeForFitScreenForSession:(RDPSession *)session
{
	// Measured against the viewer frame (below the session toolbar, above
	// the bottom safe area), not the full screen -- this method only runs
	// when no explicit width/height was requested yet (see RDPSession.mm's
	// -connect), which is before the first bitmap context exists, so
	// -gnomadViewerFrame's toolbar-visible assumption reflects whatever
	// -viewDidLoad left it as rather than a live value; harmless here since
	// the toolbar is TOOLBAR_HEIGHT (44pt) at most and this path only ever
	// runs for ad-hoc/no-saved-size connects, not normal saved-profile ones.
	if (_gnomadPhoneDisplayEnabled)
		return [self gnomadPhonePixelsForViewSize:[self gnomadViewerFrame].size];
	// set remote resolution that matches the on-screen viewport.
	CGSize size = [self gnomadViewerFrame].size;
	UIScreen *screen = [[self view] window] ? [[[self view] window] screen] : [UIScreen mainScreen];
	CGFloat scale =
	    [screen respondsToSelector:@selector(nativeScale)] ? [screen nativeScale] : [screen scale];
	if (scale <= 0.0f)
		scale = 1.0f;

	size.width = ceilf(size.width * scale);
	size.height = ceilf(size.height * scale);

	CGFloat maxDimension = MAX(size.width, size.height);
	if (maxDimension > 4096.0f)
	{
		CGFloat downscale = 4096.0f / maxDimension;
		size.width = floorf(size.width * downscale);
		size.height = floorf(size.height * downscale);
	}

	size.width = MAX(64.0f, size.width);
	size.height = MAX(64.0f, size.height);
	return size;
}

// Not-Desk portrait geometry: always request _gnomadRequestedPhoneDisplaySize
// -- the validated size the launcher captured once from the user's chosen
// Not-Desk portrait preset (GnomadCore's NotDeskPortraitPreset) -- while
// phone-display mode is enabled, independent of the live device
// viewport/orientation or anything the server later negotiates. This is a
// per-host user setting (docs/not-desk-portrait-presets.md), not a
// per-device adaptive size or the old fixed-landscape default.
// DesktopScaleFactor/DeviceScaleFactor stay at 100 in
// ios_pre_connect/ios_send_monitor_layout -- do not compound a second DPI
// hint here.
- (CGSize)gnomadPhonePixelsForViewSize:(CGSize)viewSize
{
	(void)viewSize;
	return _gnomadRequestedPhoneDisplaySize;
}

#pragma mark - Keyboard Toolbar Handlers

- (void)showAdvancedKeyboardAnimated
{
	// already advanced keyboard activated
	if (_advanced_keyboard_view)
		return;

	CGRect rect = CGRectMake(0, 0, [[self view] bounds].size.width, ADVANCED_KEYBOARD_HEIGHT);
	_advanced_keyboard_view = [[AdvancedKeyboardView alloc] initWithFrame:rect delegate:self];

	[_dummy_textfield setInputView:_advanced_keyboard_view];
	[_dummy_textfield reloadInputViews];
}

- (void)destroyAdvancedKeyboard
{
	// advanced keyboard not activated
	if (!_advanced_keyboard_view)
		return;

	[_dummy_textfield setInputView:nil];
	[_advanced_keyboard_view autorelease];
	_advanced_keyboard_view = nil;
}

// toggle advanced keyboard (not keyboard)
- (IBAction)toggleKeyboardWhenOtherVisible:(id)sender
{
	if (!_advanced_keyboard_view)
	{
		// show advanced keyboard
		[self showAdvancedKeyboardAnimated];
	}
	else
	{
		// close advanced keyboard
		[self destroyAdvancedKeyboard];
		[_dummy_textfield reloadInputViews];
	}
}

- (IBAction)toggleWinKey:(id)sender
{
	[[RDPKeyboard getSharedRDPKeyboard] toggleWinKey];
}

- (IBAction)toggleShiftKey:(id)sender
{
	[[RDPKeyboard getSharedRDPKeyboard] toggleShiftKey];
}

- (IBAction)toggleCtrlKey:(id)sender
{
	[[RDPKeyboard getSharedRDPKeyboard] toggleCtrlKey];
}

- (IBAction)toggleAltKey:(id)sender
{
	[[RDPKeyboard getSharedRDPKeyboard] toggleAltKey];
}

- (IBAction)pressEscKey:(id)sender
{
	[[RDPKeyboard getSharedRDPKeyboard] sendEscapeKeyStroke];
}

#pragma mark -
#pragma mark event handlers

- (IBAction)switchSession:(id)sender
{
	[self suspendSession];
}

- (IBAction)toggleKeyboard:(id)sender
{
	if (![self isKeyboardActive])
		[_dummy_textfield becomeFirstResponder];
	else
		[_dummy_textfield resignFirstResponder];
}

- (IBAction)toggleExtKeyboard:(id)sender
{
	// if the sys kb is shown but not the advanced kb then toggle the advanced kb
	if ([self isKeyboardActive] && !_advanced_keyboard_view)
		[self toggleKeyboardWhenOtherVisible:nil];
	else
	{
		if (![self isKeyboardActive])
			[self showAdvancedKeyboardAnimated];
		[self toggleKeyboard:nil];
	}
}

- (IBAction)disconnectSession:(id)sender
{
	[_session disconnect];
}

- (IBAction)cancelButtonPressed:(id)sender
{
	[_session disconnect];
}

#pragma mark -
#pragma mark iOS Keyboard Notification Handlers

- (void)keyboardWillShow:(NSNotification *)notification
{
	(void)notification;
	[self centerSessionViewInViewport];
}

- (void)keyboardWillHide:(NSNotification *)notification
{
	(void)notification;
	[self centerSessionViewInViewport];
}

- (void)keyboardDidHide:(NSNotification *)notification
{
	// release adanced keyboard view
	if (![self isKeyboardActive])
		[self destroyAdvancedKeyboard];

	// resume capturing the hardware keyboard once the on-screen keyboard is gone
	if (![self isKeyboardActive] && [_session_view hardwareKeyboardActive])
		[_session_view becomeFirstResponder];
}

- (void)hardwareKeyboardChanged:(NSNotification *)notification
{
	BOOL connected = (GCKeyboard.coalescedKeyboard != nil);
	[_session_view setHardwareKeyboardActive:connected];

	if (connected && ![self isKeyboardActive])
		[_session_view becomeFirstResponder];
	else if (!connected)
		[_session_view resignFirstResponder];
}

#pragma mark -
#pragma mark Gesture handlers

- (void)handleSingleTap:(UITapGestureRecognizer *)gesture
{
	if (_pointer_is_indirect)
		[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
}

- (void)handleSecondaryTap:(UITapGestureRecognizer *)gesture
{
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(NO)];
}

- (void)handleTwoFingerTap:(UITapGestureRecognizer *)gesture
{
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(NO)];
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture
{
	if ([gesture state] == UIGestureRecognizerStateBegan)
	{
		_long_press_active = YES;
		_mouse_drag_active = NO;
	}
	else if ([gesture state] == UIGestureRecognizerStateEnded ||
	         [gesture state] == UIGestureRecognizerStateCancelled ||
	         [gesture state] == UIGestureRecognizerStateFailed)
	{
		if (_mouse_drag_active)
			[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
		else if ([gesture state] == UIGestureRecognizerStateEnded)
		{
			[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(YES)];
			[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(NO)];
		}

		_mouse_drag_active = NO;
		_long_press_active = NO;
	}
}

- (void)handleMousePan:(UIPanGestureRecognizer *)gesture
{
	// A mouse/trackpad drag holds a button down, so move the cursor absolutely and
	// keep the left button pressed for the duration of the drag.
	if (_pointer_is_indirect)
	{
		[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];

		if ([gesture state] == UIGestureRecognizerStateBegan)
		{
			[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
			_mouse_drag_active = YES;
		}
		else if ([gesture state] == UIGestureRecognizerStateEnded ||
		         [gesture state] == UIGestureRecognizerStateCancelled ||
		         [gesture state] == UIGestureRecognizerStateFailed)
		{
			if (_mouse_drag_active)
				[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
			_mouse_drag_active = NO;
		}
		return;
	}

	CGPoint location = [gesture locationInView:_session_scrollview];

	if ([gesture state] == UIGestureRecognizerStateBegan)
	{
		_mouse_pan_active = YES;
		_last_mouse_pan_location = location;
		if (_long_press_active && !_mouse_drag_active)
		{
			[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
			_mouse_drag_active = YES;
		}
	}
	else if ([gesture state] == UIGestureRecognizerStateChanged)
	{
		if (_long_press_active && !_mouse_drag_active)
		{
			[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
			_mouse_drag_active = YES;
		}

		CGPoint delta = CGPointMake(location.x - _last_mouse_pan_location.x,
		                            location.y - _last_mouse_pan_location.y);
		[self moveCursorByViewportDelta:delta];
		_last_mouse_pan_location = location;
	}
	else if ([gesture state] == UIGestureRecognizerStateEnded ||
	         [gesture state] == UIGestureRecognizerStateCancelled ||
	         [gesture state] == UIGestureRecognizerStateFailed)
	{
		_mouse_pan_active = NO;
	}
}

- (void)handleHover:(UIHoverGestureRecognizer *)gesture
{
	if ([gesture state] != UIGestureRecognizerStateBegan &&
	    [gesture state] != UIGestureRecognizerStateChanged)
		return;

	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
}

- (void)handleDoubleLongPress:(UILongPressGestureRecognizer *)gesture
{
	// this point is mapped against the scroll view because we want to have relative movement to the
	// screen/scrollview
	CGPoint pos = [gesture locationInView:_session_scrollview];
	CGPoint session_view_pos = [self currentCursorViewPosition];

	if ([gesture state] == UIGestureRecognizerStateBegan)
		_prev_long_press_position = pos;
	else if ([gesture state] == UIGestureRecognizerStateChanged)
	{
		int delta = _prev_long_press_position.y - pos.y;

		if (delta > GetScrollGestureDelta())
		{
			[_session sendInputEvent:[self eventDescriptorForMouseEvent:GetMouseWheelEvent(YES)
			                                                   position:session_view_pos]];
			_prev_long_press_position = pos;
		}
		else if (delta < -GetScrollGestureDelta())
		{
			[_session sendInputEvent:[self eventDescriptorForMouseEvent:GetMouseWheelEvent(NO)
			                                                   position:session_view_pos]];
			_prev_long_press_position = pos;
		}
	}
}

- (void)handleScroll:(UIPanGestureRecognizer *)gesture
{
	CGFloat delta = [gesture translationInView:_session_view].y;
	if (fabs(delta) < GetScrollGestureDelta())
		return;

	CGPoint position = [self currentCursorViewPosition];
	[_session sendInputEvent:[self eventDescriptorForMouseEvent:GetMouseWheelEvent(delta > 0)
	                                                   position:position]];
	[gesture setTranslation:CGPointZero inView:_session_view];
}

- (void)handleSingle3FingersTap:(UITapGestureRecognizer *)gesture
{
	// No-op: Gnomad keeps the session toolbar permanently hidden (see
	// -sessionBitmapContextWillChange:), so this vendor gesture must not be
	// able to bring it back.
}

- (UIPointerStyle *)pointerInteraction:(UIPointerInteraction *)interaction
                        styleForRegion:(UIPointerRegion *)region
{
	return [UIPointerStyle hiddenPointerStyle];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
       shouldReceiveTouch:(UITouch *)touch
{
	// the scroll recognizer only handles pointer scroll events, never touches
	if ([gestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]] &&
	    [(UIPanGestureRecognizer *)gestureRecognizer allowedScrollTypesMask] != 0)
		return NO;

	_pointer_is_indirect = ([touch type] == UITouchTypeIndirectPointer);

	// the long press maps to a right-click / drag for touch input, which a connected
	// mouse handles through its own buttons instead
	if (_pointer_is_indirect &&
	    [gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]])
		return NO;

	return YES;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)otherGestureRecognizer
{
	BOOL panAndHold =
	    ([gestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]] &&
	     [otherGestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]]) ||
	    ([gestureRecognizer isKindOfClass:[UILongPressGestureRecognizer class]] &&
	     [otherGestureRecognizer isKindOfClass:[UIPanGestureRecognizer class]]);
	return panAndHold;
}

@end

@implementation RDPSessionViewController (Private)

#pragma mark -
#pragma mark Helper functions

- (void)fitSessionViewToViewport
{
	CGSize viewportSize = [_session_scrollview bounds].size;
	CGSize remoteSize = [_session_view bounds].size;
	if (viewportSize.width <= 0.0f || viewportSize.height <= 0.0f || remoteSize.width <= 0.0f ||
	    remoteSize.height <= 0.0f)
		return;

	CGFloat fitScale =
	    MIN(viewportSize.width / remoteSize.width, viewportSize.height / remoteSize.height);
	[_session_scrollview setMinimumZoomScale:fitScale];
	[_session_scrollview setMaximumZoomScale:MAX(2.0f, fitScale)];
	[_session_scrollview setZoomScale:fitScale animated:NO];
	[_session_scrollview setContentOffset:CGPointZero animated:NO];
	_last_session_viewport_size = viewportSize;
	[self centerSessionViewInViewport];
}

- (void)centerSessionViewInViewport
{
	CGSize viewportSize = [_session_scrollview bounds].size;
	CGRect sessionFrame = [_session_view frame];
	if (viewportSize.width <= 0.0f || viewportSize.height <= 0.0f ||
	    sessionFrame.size.width <= 0.0f || sessionFrame.size.height <= 0.0f)
		return;

	sessionFrame.origin.x = MAX((viewportSize.width - sessionFrame.size.width) * 0.5f, 0.0f);
	sessionFrame.origin.y = MAX((viewportSize.height - sessionFrame.size.height) * 0.5f, 0.0f);
	[_session_view setFrame:sessionFrame];

	[_session_scrollview
	    setContentSize:CGSizeMake(MAX(viewportSize.width, sessionFrame.size.width),
	                              MAX(viewportSize.height, sessionFrame.size.height))];
}

// Devices without a notch (e.g. iPad) have no top inset once the status bar
// is hidden, so keep at least the system margin to the top edge. Shared by
// -showSessionToolbar: (positions the toolbar itself) and -gnomadViewerFrame
// (positions the viewport below it) so the two can never disagree about
// where the toolbar's top edge actually is.
- (CGFloat)gnomadTopSafeInset
{
	CGFloat top = [[self view] safeAreaInsets].top;
	return MAX(top, [self systemMinimumLayoutMargins].leading);
}

// The on-screen region available for the remote desktop: below the session
// toolbar (the "gray overlay") when it's visible, and above the bottom
// safe area (home indicator). Shared by -viewDidLayoutSubviews (so the
// scrollview never renders content underneath the toolbar) and by
// -sizeForFitScreenForSession:/-gnomadPhonePixelsForViewSize: (so the
// requested remote framebuffer matches this region's aspect ratio, not the
// full screen's).
- (CGRect)gnomadViewerFrame
{
	UIEdgeInsets safe = [[self view] safeAreaInsets];
	CGFloat y = [self gnomadTopSafeInset] + (_session_toolbar_visible ? TOOLBAR_HEIGHT : 0.0);
	CGRect bounds = [[self view] bounds];
	CGFloat width = MAX(bounds.size.width - safe.left - safe.right, 0.0);
	CGFloat height = MAX(bounds.size.height - y - safe.bottom, 0.0);
	return CGRectMake(safe.left, y, width, height);
}

- (void)showSessionToolbar:(BOOL)show
{
	// already shown or hidden?
	if (_session_toolbar_visible == show)
		return;

	// Offset by the safe-area insets so the toolbar/buttons are not hidden behind
	// the status bar / notch / Dynamic Island on modern devices (and side notch
	// in landscape).
	UIEdgeInsets safe = [[self view] safeAreaInsets];
	CGFloat topInset = [self gnomadTopSafeInset];
	CGFloat toolbarWidth = [[self view] bounds].size.width - safe.left - safe.right;

	// Flip first so -gnomadViewerFrame (read inside the animation block
	// below) already reflects the new state -- the viewport and the
	// toolbar move together in the same animation instead of the viewport
	// jumping before or after it.
	_session_toolbar_visible = show;

	[UIView animateWithDuration:0.4
	                      delay:0.0
	                    options:UIViewAnimationOptionCurveLinear
	                 animations:^{
		                 [_session_toolbar setFrame:CGRectMake(safe.left,
		                                                       show ? topInset : -TOOLBAR_HEIGHT,
		                                                       toolbarWidth, TOOLBAR_HEIGHT)];
		                 [_session_scrollview setFrame:[self gnomadViewerFrame]];
	                 }
	                 completion:^(BOOL finished) {
		                 // The viewport's size just changed; re-fit rather than
		                 // just re-center so the remote content actually uses
		                 // the reclaimed (or newly reserved) space.
		                 [self fitSessionViewToViewport];
	                 }];
}

- (UIToolbar *)keyboardToolbar
{
	UIToolbar *keyboard_toolbar = [[[UIToolbar alloc] initWithFrame:CGRectNull] autorelease];
	[keyboard_toolbar setBarStyle:UIBarStyleBlack];

	UIBarButtonItem *esc_btn =
	    [[[UIBarButtonItem alloc] initWithTitle:@"Esc"
	                                      style:UIBarButtonItemStylePlain
	                                     target:self
	                                     action:@selector(pressEscKey:)] autorelease];
	UIImage *win_icon =
	    [UIImage imageWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"toolbar_icon_win"
	                                                                     ofType:@"png"]];
	UIBarButtonItem *win_btn =
	    [[[UIBarButtonItem alloc] initWithImage:win_icon
	                                      style:UIBarButtonItemStylePlain
	                                     target:self
	                                     action:@selector(toggleWinKey:)] autorelease];
	UIBarButtonItem *ctrl_btn =
	    [[[UIBarButtonItem alloc] initWithTitle:@"Ctrl"
	                                      style:UIBarButtonItemStylePlain
	                                     target:self
	                                     action:@selector(toggleCtrlKey:)] autorelease];
	UIBarButtonItem *alt_btn =
	    [[[UIBarButtonItem alloc] initWithTitle:@"Alt"
	                                      style:UIBarButtonItemStylePlain
	                                     target:self
	                                     action:@selector(toggleAltKey:)] autorelease];
	UIBarButtonItem *ext_btn = [[[UIBarButtonItem alloc]
	    initWithTitle:@"Ext"
	            style:UIBarButtonItemStylePlain
	           target:self
	           action:@selector(toggleKeyboardWhenOtherVisible:)] autorelease];
	UIBarButtonItem *flex_spacer =
	    [[[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
	                                                   target:nil
	                                                   action:nil] autorelease];
	// edge spacers, sized to the system margins in viewDidLayoutSubviews
	UIBarButtonItem *leading_spacer = [UIBarButtonItem fixedSpaceItemOfWidth:0];
	UIBarButtonItem *trailing_spacer = [UIBarButtonItem fixedSpaceItemOfWidth:0];

	// iPad gets a shift button, iphone doesn't (there's just not enough space ...)
	NSArray *items;
	if (IsPad())
	{
		UIBarButtonItem *shift_btn =
		    [[[UIBarButtonItem alloc] initWithTitle:@"Shift"
		                                      style:UIBarButtonItemStylePlain
		                                     target:self
		                                     action:@selector(toggleShiftKey:)] autorelease];
		items = [NSArray arrayWithObjects:leading_spacer, esc_btn, flex_spacer, shift_btn,
		                                  flex_spacer, ctrl_btn, flex_spacer, win_btn, flex_spacer,
		                                  alt_btn, flex_spacer, ext_btn, trailing_spacer, nil];
	}
	else
	{
		items = [NSArray arrayWithObjects:leading_spacer, esc_btn, flex_spacer, ctrl_btn,
		                                  flex_spacer, win_btn, flex_spacer, alt_btn, flex_spacer,
		                                  ext_btn, trailing_spacer, nil];
	}

	[keyboard_toolbar setItems:items];
	[keyboard_toolbar sizeToFit];
	return keyboard_toolbar;
}

- (void)initGestureRecognizers
{
	// single tap recognizer. A double-click is just two quick taps, which the server
	// coalesces on its own, so we avoid the latency of waiting for a double-tap to fail.
	UITapGestureRecognizer *singleTapRecognizer =
	    [[[UITapGestureRecognizer alloc] initWithTarget:self
	                                             action:@selector(handleSingleTap:)] autorelease];
	[singleTapRecognizer setNumberOfTouchesRequired:1];
	[singleTapRecognizer setNumberOfTapsRequired:1];
	[singleTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[singleTapRecognizer setDelegate:self];
	_gnomadSingleTapRecognizer = singleTapRecognizer;

	// Primary mouse/trackpad clicks do not reliably arrive as direct touch taps on iOS.
	// Give indirect pointer primary-button clicks their own recognizer so a visible
	// remote cursor movement can be followed by an actual left-click/select event.
	UITapGestureRecognizer *primaryPointerTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleSingleTap:)] autorelease];
	[primaryPointerTapRecognizer setNumberOfTapsRequired:1];
	[primaryPointerTapRecognizer setButtonMaskRequired:UIEventButtonMaskPrimary];
	[primaryPointerTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeIndirectPointer)]];
	[primaryPointerTapRecognizer setDelegate:self];

	// long press gesture recognizer
	UILongPressGestureRecognizer *longPressRecognizer = [[[UILongPressGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleLongPress:)] autorelease];
	[longPressRecognizer setMinimumPressDuration:0.45];
	[longPressRecognizer setAllowableMovement:12.0];
	[longPressRecognizer setDelegate:self];
	_gnomadLongPressRecognizer = longPressRecognizer;

	// One-finger movement behaves like a trackpad and moves the remote cursor relatively.
	UIPanGestureRecognizer *mousePanRecognizer =
	    [[[UIPanGestureRecognizer alloc] initWithTarget:self
	                                             action:@selector(handleMousePan:)] autorelease];
	[mousePanRecognizer setMinimumNumberOfTouches:1];
	[mousePanRecognizer setMaximumNumberOfTouches:1];
	[mousePanRecognizer setDelegate:self];
	_gnomadMousePanRecognizer = mousePanRecognizer;

	// A connected mouse/trackpad moves the remote cursor absolutely while hovering.
	UIHoverGestureRecognizer *hoverRecognizer =
	    [[[UIHoverGestureRecognizer alloc] initWithTarget:self
	                                               action:@selector(handleHover:)] autorelease];
	[hoverRecognizer setDelegate:self];

	// Secondary mouse/trackpad button maps to a right-click. Standard tap recognizers
	// only track the primary button, so this needs its own recognizer.
	UITapGestureRecognizer *secondaryTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleSecondaryTap:)] autorelease];
	[secondaryTapRecognizer setButtonMaskRequired:UIEventButtonMaskSecondary];
	[secondaryTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeIndirectPointer)]];
	[secondaryTapRecognizer setDelegate:self];

	// Mouse wheel and trackpad scrolling are forwarded as remote wheel events. Setting a
	// scroll type mask lets this pan recognizer receive pointer scroll device events.
	UIPanGestureRecognizer *scrollRecognizer =
	    [[[UIPanGestureRecognizer alloc] initWithTarget:self
	                                             action:@selector(handleScroll:)] autorelease];
	[scrollRecognizer setAllowedScrollTypesMask:UIScrollTypeMaskAll];
	[scrollRecognizer setDelegate:self];

	// double long press gesture recognizer
	UILongPressGestureRecognizer *doubleLongPressRecognizer = [[[UILongPressGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleDoubleLongPress:)] autorelease];
	[doubleLongPressRecognizer setNumberOfTouchesRequired:2];
	[doubleLongPressRecognizer setMinimumPressDuration:0.5];
	_gnomadDoubleLongPressRecognizer = doubleLongPressRecognizer;

	// 3 finger, single tap gesture for showing/hiding the toolbar
	UITapGestureRecognizer *single3FingersTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleSingle3FingersTap:)] autorelease];
	[single3FingersTapRecognizer setNumberOfTapsRequired:1];
	[single3FingersTapRecognizer setNumberOfTouchesRequired:3];
	[singleTapRecognizer requireGestureRecognizerToFail:longPressRecognizer];
	_gnomadSingle3FingersTapRecognizer = single3FingersTapRecognizer;

	// Quick two-finger tap also maps to a right-click -- the familiar
	// trackpad convention, and a faster alternative to holding for
	// -handleLongPress:'s long-press-based right-click. Direct-only: a
	// mouse/trackpad's actual secondary button is secondaryTapRecognizer's
	// job, above. Requires the 2-finger long-press (scroll) recognizer to
	// fail first so a deliberate 2-finger scroll can never also fire this.
	UITapGestureRecognizer *twoFingerTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(handleTwoFingerTap:)] autorelease];
	[twoFingerTapRecognizer setNumberOfTapsRequired:1];
	[twoFingerTapRecognizer setNumberOfTouchesRequired:2];
	[twoFingerTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[twoFingerTapRecognizer setDelegate:self];
	[twoFingerTapRecognizer requireGestureRecognizerToFail:doubleLongPressRecognizer];
	_gnomadTwoFingerTapRecognizer = twoFingerTapRecognizer;

	// The scrollview's own pan (local viewport drag) and pinch (local zoom)
	// recognizers are Mouse Compatibility-only: Direct Touch must not reserve
	// any finger count for local viewport control, so
	// -gnomadApplyInputModeGestureConfiguration fully disables both there on
	// the Linux-cross target. The native target links an external, unpatched
	// FreeRDP without RDPEI -- RDPSessionView never forwards anything there
	// regardless -- so it keeps the original two-finger pan/pinch
	// unconditionally instead of taking on the mode-aware toggle.
	[[_session_scrollview panGestureRecognizer] setMinimumNumberOfTouches:2];

	// Direct Touch's labeled absolute-mouse fallback: only engaged once
	// -gnomadApplyInputModeGestureConfiguration confirms Direct Touch is
	// selected and RDPEI has decisively failed to negotiate. Direct-only so
	// they never compete with the indirect-pointer recognizers above, and a
	// single finger only -- additional concurrent fingers are silently
	// ignored, matching the fallback's documented limits.
	UITapGestureRecognizer *directFallbackTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(gnomadHandleDirectFallbackTap:)] autorelease];
	[directFallbackTapRecognizer setNumberOfTapsRequired:1];
	[directFallbackTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[directFallbackTapRecognizer setDelegate:self];
	[directFallbackTapRecognizer setEnabled:NO];
	_gnomadDirectFallbackTapRecognizer = directFallbackTapRecognizer;

	UIPanGestureRecognizer *directFallbackPanRecognizer = [[[UIPanGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(gnomadHandleDirectFallbackPan:)] autorelease];
	[directFallbackPanRecognizer setMinimumNumberOfTouches:1];
	[directFallbackPanRecognizer setMaximumNumberOfTouches:1];
	[directFallbackPanRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[directFallbackPanRecognizer setDelegate:self];
	[directFallbackPanRecognizer setEnabled:NO];
	_gnomadDirectFallbackPanRecognizer = directFallbackPanRecognizer;

	UILongPressGestureRecognizer *directFallbackLongPressRecognizer = [[[UILongPressGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(gnomadHandleDirectFallbackLongPress:)] autorelease];
	[directFallbackLongPressRecognizer setMinimumPressDuration:0.45];
	[directFallbackLongPressRecognizer setAllowableMovement:12.0];
	[directFallbackLongPressRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[directFallbackLongPressRecognizer setDelegate:self];
	[directFallbackLongPressRecognizer setEnabled:NO];
	_gnomadDirectFallbackLongPressRecognizer = directFallbackLongPressRecognizer;
	[directFallbackTapRecognizer requireGestureRecognizerToFail:directFallbackLongPressRecognizer];

	// Same quick two-finger-tap-as-right-click convention as
	// twoFingerTapRecognizer above, for Direct Touch's fallback instead of
	// Mouse Compatibility -- only engaged once
	// -gnomadApplyInputModeGestureConfiguration confirms the fallback is
	// active, same as the rest of this group.
	UITapGestureRecognizer *directFallbackTwoFingerTapRecognizer = [[[UITapGestureRecognizer alloc]
	    initWithTarget:self
	            action:@selector(gnomadHandleDirectFallbackTwoFingerTap:)] autorelease];
	[directFallbackTwoFingerTapRecognizer setNumberOfTapsRequired:1];
	[directFallbackTwoFingerTapRecognizer setNumberOfTouchesRequired:2];
	[directFallbackTwoFingerTapRecognizer setAllowedTouchTypes:@[@(UITouchTypeDirect)]];
	[directFallbackTwoFingerTapRecognizer setDelegate:self];
	[directFallbackTwoFingerTapRecognizer setEnabled:NO];
	_gnomadDirectFallbackTwoFingerTapRecognizer = directFallbackTwoFingerTapRecognizer;

	// add gestures to scroll view
	[_session_scrollview addGestureRecognizer:singleTapRecognizer];
	[_session_scrollview addGestureRecognizer:primaryPointerTapRecognizer];
	[_session_scrollview addGestureRecognizer:longPressRecognizer];
	[_session_scrollview addGestureRecognizer:mousePanRecognizer];
	[_session_scrollview addGestureRecognizer:hoverRecognizer];
	[_session_scrollview addGestureRecognizer:secondaryTapRecognizer];
	[_session_scrollview addGestureRecognizer:scrollRecognizer];
	[_session_scrollview addGestureRecognizer:doubleLongPressRecognizer];
	[_session_scrollview addGestureRecognizer:single3FingersTapRecognizer];
	[_session_scrollview addGestureRecognizer:twoFingerTapRecognizer];
	[_session_scrollview addGestureRecognizer:directFallbackTapRecognizer];
	[_session_scrollview addGestureRecognizer:directFallbackPanRecognizer];
	[_session_scrollview addGestureRecognizer:directFallbackLongPressRecognizer];
	[_session_scrollview addGestureRecognizer:directFallbackTwoFingerTapRecognizer];

	// Hide the system pointer over the session so only the remote cursor is visible.
	UIPointerInteraction *pointerInteraction =
	    [[[UIPointerInteraction alloc] initWithDelegate:self] autorelease];
	[_session_view addInteraction:pointerInteraction];

	[self gnomadApplyInputModeGestureConfiguration];
	[self gnomadApplyCursorVisibilityPolicy];
}

#pragma mark - Gnomad input mode

- (void)setGnomadInputMode:(GnomadInputMode)mode
{
	if (_gnomadInputMode == mode)
		return;

	[self gnomadReleaseHeldInputForTransition];
	_gnomadInputMode = mode;
	[self gnomadApplyInputModeGestureConfiguration];
	[self gnomadApplyCursorVisibilityPolicy];
	[self gnomadInputModeDidChange:mode];
}

- (void)setGnomadShowCursorInDirectTouchOverride:(BOOL)override
{
	if (_gnomadShowCursorInDirectTouchOverride == override)
		return;
	_gnomadShowCursorInDirectTouchOverride = override;
	[self gnomadApplyCursorVisibilityPolicy];
}

/// Default no-op; GnomadFreeRDPDiagnosticSessionViewController overrides
/// this to update its overlay label and forward the change to Swift.
- (void)gnomadInputModeDidChange:(GnomadInputMode)mode
{
	(void)mode;
}

- (void)gnomadTouchTransportDidChange
{
}

- (BOOL)gnomadShouldShowRemoteCursor
{
	if (_gnomadInputMode == GnomadInputModeMouseCompatibility)
		return YES;
	return _gnomadShowCursorInDirectTouchOverride;
}

- (void)gnomadApplyCursorVisibilityPolicy
{
	if ([self gnomadShouldShowRemoteCursor])
		[_session_view showRemoteCursor];
	else
		[_session_view hideRemoteCursor];
}

/// YES once Direct Touch is selected and the session has decisively failed
/// to negotiate RDPEI (fallback or unavailable) -- NO while still
/// negotiating, since input before that point is a no-op anyway (the event
/// pipe only sends once the session is connected) and jumping straight to
/// fallback would flash mouse semantics for a channel that's about to come
/// up native.
- (BOOL)gnomadDirectTouchFallbackActive
{
	return (_gnomadInputMode == GnomadInputModeDirectTouch) &&
	    (_gnomadTouchTransportState == GnomadTouchTransportStateFallback ||
	     _gnomadTouchTransportState == GnomadTouchTransportStateUnavailable);
}

/// Direct Touch sends every direct finger over RDPEI once native, or routes
/// the first finger through the labeled absolute-mouse fallback otherwise,
/// and must not let any local relative-pointer recognizer compete for the
/// same contacts. Mouse Compatibility restores every legacy
/// relative-pointer recognizer instead.
- (void)gnomadApplyInputModeGestureConfiguration
{
	BOOL directTouch = (_gnomadInputMode == GnomadInputModeDirectTouch);
	BOOL fallbackActive = [self gnomadDirectTouchFallbackActive];

	[_gnomadSingleTapRecognizer setEnabled:!directTouch];
	[_gnomadLongPressRecognizer setEnabled:!directTouch];
	[_gnomadMousePanRecognizer setEnabled:!directTouch];
	[_gnomadDoubleLongPressRecognizer setEnabled:!directTouch];
	[_gnomadSingle3FingersTapRecognizer setEnabled:!directTouch];
	[_gnomadTwoFingerTapRecognizer setEnabled:!directTouch];

	[_gnomadDirectFallbackTapRecognizer setEnabled:fallbackActive];
	[_gnomadDirectFallbackPanRecognizer setEnabled:fallbackActive];
	[_gnomadDirectFallbackLongPressRecognizer setEnabled:fallbackActive];
	[_gnomadDirectFallbackTwoFingerTapRecognizer setEnabled:fallbackActive];

#if GNOMAD_LINUX_BRIDGE
	[[_session_scrollview panGestureRecognizer] setEnabled:!directTouch];
	[[_session_scrollview pinchGestureRecognizer] setEnabled:!directTouch];

	// RDPSessionView only exists on the Linux-cross target; the native
	// target's own (unpatched, externally supplied) session view has no
	// such flag and never forwards direct touches regardless of mode.
	// Only actually forward over RDPEI once the channel is confirmed native
	// -- while negotiating or on fallback, the view must stay quiet so the
	// fallback recognizers above are the only thing moving the cursor.
	[_session_view setGnomadDirectTouchEnabled:(directTouch && _gnomadTouchTransportState == GnomadTouchTransportStateNative)];
#endif
}

- (void)gnomadHandleDirectFallbackTap:(UITapGestureRecognizer *)gesture
{
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
}

- (void)gnomadHandleDirectFallbackPan:(UIPanGestureRecognizer *)gesture
{
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];

	if ([gesture state] == UIGestureRecognizerStateBegan)
	{
		[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(YES)];
		_mouse_drag_active = YES;
	}
	else if ([gesture state] == UIGestureRecognizerStateEnded ||
	         [gesture state] == UIGestureRecognizerStateCancelled ||
	         [gesture state] == UIGestureRecognizerStateFailed)
	{
		if (_mouse_drag_active)
			[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
		_mouse_drag_active = NO;
	}
}

- (void)gnomadHandleDirectFallbackLongPress:(UILongPressGestureRecognizer *)gesture
{
	if ([gesture state] != UIGestureRecognizerStateBegan)
		return;
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(NO)];
}

- (void)gnomadHandleDirectFallbackTwoFingerTap:(UITapGestureRecognizer *)gesture
{
	[self moveCursorToSessionViewPosition:[gesture locationInView:_session_view]];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(YES)];
	[self sendMouseButtonEvent:GetRightMouseButtonClickEvent(NO)];
}

/// Releases whatever the mode being left was holding down -- a mouse button
/// from Mouse Compatibility, or native/fallback contacts from Direct Touch --
/// so the next mode never inherits a stuck gesture.
- (void)gnomadReleaseHeldInputForTransition
{
	if (_mouse_drag_active)
		[self sendMouseButtonEvent:GetLeftMouseButtonClickEvent(NO)];
	_mouse_drag_active = NO;
	_mouse_pan_active = NO;
	_long_press_active = NO;
#if GNOMAD_LINUX_BRIDGE
	[_session_view gnomadCancelAllDirectContacts];
#endif
}

- (void)suspendSession
{
	// suspend session and pop navigation controller
	[_session suspend];

	// pop current view controller
	[[self navigationController] popViewControllerAnimated:YES];
}

- (NSDictionary *)eventDescriptorForMouseEvent:(int)event position:(CGPoint)position
{
	CGPoint remote_position = [self remotePositionForSessionViewPosition:position];
	return [NSDictionary
	    dictionaryWithObjectsAndKeys:@"mouse", @"type", [NSNumber numberWithUnsignedShort:event],
	                                 @"flags",
	                                 [NSNumber numberWithUnsignedShort:lrintf(remote_position.x)],
	                                 @"coord_x",
	                                 [NSNumber numberWithUnsignedShort:lrintf(remote_position.y)],
	                                 @"coord_y", nil];
}

- (CGPoint)remotePositionForSessionViewPosition:(CGPoint)position
{
	rdpSettings *settings = [_session getSessionParams];
	CGSize viewSize = [_session_view bounds].size;
	CGFloat desktopWidth =
	    settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth) : 0;
	CGFloat desktopHeight =
	    settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight) : 0;

	if ((viewSize.width > 0.0f) && (desktopWidth > 0.0f))
		position.x = position.x * desktopWidth / viewSize.width;
	if ((viewSize.height > 0.0f) && (desktopHeight > 0.0f))
		position.y = position.y * desktopHeight / viewSize.height;

	if (desktopWidth > 0.0f)
		position.x = MIN(MAX(position.x, 0.0f), desktopWidth - 1.0f);
	if (desktopHeight > 0.0f)
		position.y = MIN(MAX(position.y, 0.0f), desktopHeight - 1.0f);

	return position;
}

- (CGPoint)sessionViewPositionForRemotePosition:(CGPoint)position
{
	rdpSettings *settings = [_session getSessionParams];
	CGSize viewSize = [_session_view bounds].size;
	CGFloat desktopWidth =
	    settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth) : 0;
	CGFloat desktopHeight =
	    settings ? freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight) : 0;

	if ((desktopWidth > 0.0f) && (viewSize.width > 0.0f))
		position.x = position.x * viewSize.width / desktopWidth;
	if ((desktopHeight > 0.0f) && (viewSize.height > 0.0f))
		position.y = position.y * viewSize.height / desktopHeight;

	return [self clampedSessionViewCursorPosition:position];
}

- (CGPoint)clampedSessionViewCursorPosition:(CGPoint)position
{
	CGSize viewSize = [_session_view bounds].size;
	if (viewSize.width > 0.0f)
		position.x = MIN(MAX(position.x, 0.0f), viewSize.width - 1.0f);
	if (viewSize.height > 0.0f)
		position.y = MIN(MAX(position.y, 0.0f), viewSize.height - 1.0f);
	return position;
}

- (CGPoint)currentCursorViewPosition
{
	if (!_has_cursor_view_position)
	{
		CGSize viewSize = [_session_view bounds].size;
		_cursor_view_position = CGPointMake(MAX(viewSize.width - 1.0, 0.0) * 0.5,
		                                    MAX(viewSize.height - 1.0, 0.0) * 0.5);
		_has_cursor_view_position = YES;
		[_session_view setRemoteCursorPosition:_cursor_view_position];
	}
	[self gnomadApplyCursorVisibilityPolicy];

	return _cursor_view_position;
}

// Nudges the viewport so the cursor stays visible once zoomed in past fit scale --
// otherwise dragging the mouse toward an edge pushes the remote cursor clean off-screen
// with no way to see where it went. Skipped while the scrollview is already being driven
// by the user's own pan/inertia so this never fights that gesture.
- (void)gnomadScrollCursorIntoViewIfNeeded
{
	CGFloat zoomScale = [_session_scrollview zoomScale];
	if (zoomScale <= [_session_scrollview minimumZoomScale])
		return;
	if ([_session_scrollview isDragging] || [_session_scrollview isDecelerating])
		return;

	CGPoint cursorPoint =
	    CGPointMake(_cursor_view_position.x * zoomScale, _cursor_view_position.y * zoomScale);

	CGPoint contentOffset = [_session_scrollview contentOffset];
	CGSize viewportSize = [_session_scrollview bounds].size;
	CGSize contentSize = [_session_scrollview contentSize];
	const CGFloat margin = 24.0;

	CGRect visibleRect =
	    CGRectMake(contentOffset.x + margin, contentOffset.y + margin,
	              viewportSize.width - margin * 2.0, viewportSize.height - margin * 2.0);
	if (visibleRect.size.width <= 0.0 || visibleRect.size.height <= 0.0)
		return;
	if (CGRectContainsPoint(visibleRect, cursorPoint))
		return;

	CGPoint newOffset = contentOffset;
	if (cursorPoint.x < CGRectGetMinX(visibleRect))
		newOffset.x = cursorPoint.x - margin;
	else if (cursorPoint.x > CGRectGetMaxX(visibleRect))
		newOffset.x = cursorPoint.x - viewportSize.width + margin;
	if (cursorPoint.y < CGRectGetMinY(visibleRect))
		newOffset.y = cursorPoint.y - margin;
	else if (cursorPoint.y > CGRectGetMaxY(visibleRect))
		newOffset.y = cursorPoint.y - viewportSize.height + margin;

	CGFloat maxOffsetX = MAX(contentSize.width - viewportSize.width, 0.0);
	CGFloat maxOffsetY = MAX(contentSize.height - viewportSize.height, 0.0);
	newOffset.x = MIN(MAX(newOffset.x, 0.0), maxOffsetX);
	newOffset.y = MIN(MAX(newOffset.y, 0.0), maxOffsetY);

	[_session_scrollview setContentOffset:newOffset animated:NO];
}

- (void)moveCursorByViewportDelta:(CGPoint)delta
{
	CGPoint position = [self currentCursorViewPosition];
	CGFloat zoomScale = [_session_scrollview zoomScale];
	if (zoomScale <= 0.0)
		zoomScale = 1.0;

	position.x += delta.x / zoomScale;
	position.y += delta.y / zoomScale;
	position = [self clampedSessionViewCursorPosition:position];
	_cursor_view_position = position;
	_has_cursor_view_position = YES;
	_has_user_moved_cursor = YES;

	// Local prediction keeps the cursor responsive while the RDP event is in flight.
	[_session_view setRemoteCursorPosition:position];
	[self gnomadScrollCursorIntoViewIfNeeded];
	[self handleMouseMoveForPosition:position];
}

- (void)moveCursorToSessionViewPosition:(CGPoint)position
{
	position = [self clampedSessionViewCursorPosition:position];
	_cursor_view_position = position;
	_has_cursor_view_position = YES;
	_has_user_moved_cursor = YES;

	// Local prediction keeps the cursor responsive while the RDP event is in flight.
	[_session_view setRemoteCursorPosition:position];
	[self gnomadScrollCursorIntoViewIfNeeded];
	[self gnomadApplyCursorVisibilityPolicy];
	[self handleMouseMoveForPosition:position];
}

- (void)sendMouseButtonEvent:(int)event
{
	CGPoint position = [self currentCursorViewPosition];
	[_session sendInputEvent:[self eventDescriptorForMouseEvent:event position:position]];
}

- (void)handleMouseMoveForPosition:(CGPoint)position
{
	[_session sendInputEvent:[self eventDescriptorForMouseEvent:PTR_FLAGS_MOVE position:position]];
}

- (BOOL)isKeyboardActive
{
	return [_dummy_textfield isFirstResponder];
}

@end
