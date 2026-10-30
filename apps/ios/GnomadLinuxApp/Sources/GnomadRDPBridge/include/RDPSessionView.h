/*
 RDP Session View

 Copyright 2013 Thincast Technologies GmbH, Author: Martin Fleisz

 This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
 If a copy of the MPL was not distributed with this file, You can obtain one at
 http://mozilla.org/MPL/2.0/.
 */

#import <UIKit/UIKit.h>
#import "RDPSession.h"

@class RDPCursor;

@interface RDPSessionView : UIView
{
	RDPSession *_session;
}

@property(nonatomic, assign) BOOL hardwareKeyboardActive;
/// Direct (finger) touches currently tracked and forwarded over RDPEI. See
/// RDPSessionView.mm's touch overrides and stable contact tracker.
@property(nonatomic, readonly) NSUInteger activeDirectTouchCount;
/// Whether direct `UITouch`es should be forwarded as RDPEI contacts at all.
/// YES (Direct Touch mode) forwards every direct touch starting from the
/// first finger. NO (Mouse Compatibility mode, or RDPEI unavailable and the
/// controller is driving the absolute-mouse fallback instead) drops direct
/// touches here entirely so the existing gesture recognizers see them
/// exclusively. Toggling this cancels any contacts already in flight.
@property(nonatomic, assign) BOOL gnomadDirectTouchEnabled;

- (void)setSession:(RDPSession *)session;
- (void)prepareForBitmapContextChange;
/// Sends TouchCancel for every contact currently tracked and frees their
/// external IDs. Called before a bitmap/geometry change and by the
/// controller on mode switch, orientation change, and session teardown --
/// never leaves a gesture active across one of those transitions.
- (void)gnomadCancelAllDirectContacts;
- (void)setNeedsDisplayInRemoteRect:(CGRect)rect;
- (void)setRemoteCursor:(RDPCursor *)cursor;
- (void)setRemoteCursorPosition:(CGPoint)position;
- (void)showRemoteCursor;
- (void)hideRemoteCursor;
- (void)setDefaultRemoteCursor;

@end
