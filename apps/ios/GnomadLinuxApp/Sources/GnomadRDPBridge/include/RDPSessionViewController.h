/*
 RDP Session View Controller

 Copyright 2013 Thincast Technologies GmbH, Author: Martin Fleisz

 This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
 If a copy of the MPL was not distributed with this file, You can obtain one at
 http://mozilla.org/MPL/2.0/.
 */

#import <UIKit/UIKit.h>
#import "RDPSession.h"
#import "RDPKeyboard.h"
#import "RDPSessionView.h"
#import "RDPCursor.h"
#import "AdvancedKeyboardView.h"

/// Which input transport the live session should prefer. Direct Touch is the
/// default everywhere; Mouse Compatibility is the explicit opt-in that keeps
/// the legacy relative-pointer gesture recognizers active instead.
typedef NS_ENUM(NSInteger, GnomadInputMode) {
	GnomadInputModeDirectTouch,
	GnomadInputModeMouseCompatibility,
};

/// What the negotiated session actually offers for direct-finger input, as
/// reported by the native bridge (see RDPSession's
/// -session:didUpdateTouchTransport:). Session state, not a static
/// capability -- always starts at GnomadTouchTransportStateNegotiating.
typedef NS_ENUM(NSInteger, GnomadTouchTransportState) {
	GnomadTouchTransportStateNegotiating,
	GnomadTouchTransportStateNative,
	GnomadTouchTransportStateFallback,
	GnomadTouchTransportStateUnavailable,
};

@interface RDPSessionViewController
    : UIViewController <RDPSessionDelegate, AdvancedKeyboardDelegate, RDPKeyboardDelegate,
                        UIScrollViewDelegate, UITextFieldDelegate, UIGestureRecognizerDelegate,
                        UIPointerInteractionDelegate>
{
	// scrollview that hosts the rdp session view
	IBOutlet UIScrollView *_session_scrollview;

	// rdp session view
	IBOutlet RDPSessionView *_session_view;

	// rdp session toolbar
	IBOutlet UIToolbar *_session_toolbar;
	BOOL _session_toolbar_visible;

	// dummy text field used to display the keyboard
	IBOutlet UITextField *_dummy_textfield;

	// connecting view and the controls within that view
	IBOutlet UIView *_connecting_view;
	IBOutlet UILabel *_lbl_connecting;
	IBOutlet UIActivityIndicatorView *_connecting_indicator_view;
	IBOutlet UIButton *_cancel_connect_button;

	// extended keyboard toolbar
	UIToolbar *_keyboard_toolbar;

	// rdp session
	RDPSession *_session;
	BOOL _session_initilized;

	// keyboard extension view
	AdvancedKeyboardView *_advanced_keyboard_view;
	CGSize _last_session_viewport_size;

	CGPoint _prev_long_press_position;
	CGPoint _cursor_view_position;
	CGPoint _last_mouse_pan_location;
	BOOL _has_cursor_view_position;
	BOOL _has_user_moved_cursor;
	BOOL _mouse_pan_active;
	BOOL _long_press_active;
	BOOL _mouse_drag_active;
	BOOL _pointer_is_indirect;
	BOOL _gnomadPhoneDisplayEnabled;
	NSUInteger _gnomadNotDeskScalePercent;
	CGSize _gnomadPendingViewSize;
	CGSize _gnomadRequestedPhoneDisplaySize;
	GnomadInputMode _gnomadInputMode;
	GnomadTouchTransportState _gnomadTouchTransportState;
	NSInteger _gnomadTouchTransportVersion;
	NSInteger _gnomadTouchTransportFeatures;
	NSString *_gnomadTouchTransportReason;
	BOOL _gnomadShowCursorInDirectTouchOverride;
	NSString *_gnomadPinnedCertificateFingerprint;
}

- (id)initWithNibName:(NSString *)nibNameOrNil
               bundle:(NSBundle *)nibBundleOrNil
              session:(RDPSession *)session;

@property (nonatomic, assign) BOOL gnomadPhoneDisplayEnabled;
/// The Not-Desk RDP DPI hint (DesktopScaleFactor/DeviceScaleFactor
/// percentage), set once by the launcher (`GnomadFreeRDPLauncher`) right
/// before presentation from the user's chosen `NotDeskScale`. Defaults to
/// 300 -- today's unconditional behavior -- if never explicitly set, so any
/// caller that bypasses the launcher's setter keeps the pre-existing look.
/// Reused for both the initial connect and any later DISP monitor-layout
/// request, so a rotation never drifts to a different scale mid-session.
@property (nonatomic, assign) NSUInteger gnomadNotDeskScalePercent;
/// The validated phone-mode request, set once by the launcher
/// (`GnomadFreeRDPLauncher`) right before presentation, from the user's
/// chosen Not-Desk portrait preset -- the single source of truth
/// `-sizeForFitScreenForSession:`/`-gnomadRequestPhoneDisplaySize:` reuse
/// for this whole session, regardless of live view size or whatever the
/// server later negotiates, so a rotation can never drift from the chosen
/// preset. Setting an invalid value (not even/portrait/200...4096 per side)
/// falls back to a safe portrait default instead of silently keeping a
/// landscape size.
@property (nonatomic, assign) CGSize gnomadRequestedPhoneDisplaySize;
- (void)gnomadRequestPhoneDisplaySize:(CGSize)viewSize;

/// The live input mode. Defaults to GnomadInputModeDirectTouch. Setting this
/// releases any mouse button/native contact held by the mode being left,
/// re-applies gesture-recognizer and cursor-visibility policy for the new
/// mode, and -- in Direct Touch -- updates the session view's forwarding
/// flag. Safe to call whether or not a session is connected yet.
@property (nonatomic, assign) GnomadInputMode gnomadInputMode;
/// Debug/compatibility override: shows the server cursor even while in
/// Direct Touch mode. Off by default -- Direct Touch never draws a cursor or
/// an artificial finger marker on its own.
@property (nonatomic, assign) BOOL gnomadShowCursorInDirectTouchOverride;
@property (nonatomic, readonly) GnomadTouchTransportState gnomadTouchTransportState;
@property (nonatomic, readonly) NSInteger gnomadTouchTransportVersion;
@property (nonatomic, readonly) NSInteger gnomadTouchTransportFeatures;
@property (nonatomic, readonly, nullable) NSString *gnomadTouchTransportReason;
/// A server certificate fingerprint captured during companion pairing
/// (`CompanionCertificatePinStore`), set once by the launcher before
/// presentation. When non-nil, `-session:verifyCertificateWithParams:`
/// compares it against the live TLS fingerprint instead of prompting: a
/// match auto-accepts, a mismatch auto-refuses, neither ever shows UI. Nil
/// for hosts never paired through the companion API, which leaves today's
/// prompt-based trust-on-first-use flow unchanged for them.
@property (nonatomic, copy, nullable) NSString *gnomadPinnedCertificateFingerprint;

/// Hook for subclasses (the live overlay) to react to a mode or transport
/// change -- e.g. updating a status label or forwarding it to Swift. Default
/// implementation does nothing.
- (void)gnomadInputModeDidChange:(GnomadInputMode)mode;
- (void)gnomadTouchTransportDidChange;

@end
