/*
 RDP run-loop

 Copyright 2013 Thincast Technologies GmbH, Authors: Martin Fleisz, Dorian Johnson
 Copyright 2023 Iordan Iordanov

 This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
 If a copy of the MPL was not distributed with this file, You can obtain one at
 http://mozilla.org/MPL/2.0/.
 */

#import <CoreGraphics/CoreGraphics.h>

#import <freerdp/freerdp.h>
#import <freerdp/channels/channels.h>
#import "TSXTypes.h"
#import <winpr/clipboard.h>
#import <freerdp/client/cliprdr.h>
#import <freerdp/client/disp.h>
#import <freerdp/client/rdpei.h>

@class RDPSession, RDPSessionView;

typedef BOOL (*pServerCutText)(rdpContext *context, UINT8 *data, UINT32 size);

// FreeRDP extended structs
typedef struct mf_info mfInfo;

typedef struct mf_context
{
	rdpContext _p;

	mfInfo *mfi;
	rdpSettings *settings;

	BOOL clipboardSync;
	wClipboard *clipboard;
	UINT32 numServerFormats;
	UINT32 requestedFormatId;
	HANDLE clipboardRequestEvent;
	CLIPRDR_FORMAT *serverFormats;
	CliprdrClientContext *cliprdr;
	UINT32 clipboardCapabilities;
	WINPR_ATTR_NODISCARD pServerCutText ServerCutText;
} mfContext;

struct mf_info
{
	// RDP
	freerdp *instance;
	mfContext *context;
	rdpContext *_context;

	// UI
	RDPSession *session;
	DispClientContext *disp;
	BOOL phone_display_enabled;
	RdpeiClientContext *rdpei;

	// Graphics
	CGContextRef bitmap_context;

	// Events
	int event_pipe_producer;
	int event_pipe_consumer;
	HANDLE handle;

	// Tracking connection state
	volatile TSXConnectionState connection_state;
	volatile BOOL
	    unwanted; // set when controlling Session no longer wants the connection to continue
};

#define MFI_FROM_INSTANCE(inst) (((mfContext *)((inst)->context))->mfi)

enum MF_EXIT_CODE
{
	MF_EXIT_SUCCESS = 0,

	MF_EXIT_CONN_FAILED = 128,
	MF_EXIT_CONN_CANCELED = 129,
	MF_EXIT_LOGON_TIMEOUT = 130,

	MF_EXIT_UNKNOWN = 255
};

void ios_init_freerdp(void);
void ios_uninit_freerdp(void);
freerdp *ios_freerdp_new(void);
int ios_run_freerdp(freerdp *instance);
void ios_freerdp_free(freerdp *instance);
void ios_send_clipboard_data(void *context, const void *data, UINT32 size);
BOOL ios_send_monitor_layout(mfInfo *mfi, UINT32 width, UINT32 height);
// Forwards one finger's RDPEI touch contact. phase: 0 = begin, 1 = update,
// 2 = end/cancel. externalId identifies one finger's contact for its
// lifetime; RDPSessionView only ever forwards once 2+ direct touches are
// concurrently down (see its activeDirectTouchCount), capped at two
// contacts (externalId 0/1) -- a lone finger goes through the existing
// mouse-emulation gesture path instead, never both at once.
BOOL ios_send_touch_contact(mfInfo *mfi, INT32 externalId, INT32 x, INT32 y, int phase);
