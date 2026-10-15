/*
 RDP ui callbacks

 Copyright 2013 Thincast Technologies GmbH, Authors: Martin Fleisz, Dorian Johnson

 This Source Code Form is subject to the terms of the Mozilla Public License, v. 2.0.
 If a copy of the MPL was not distributed with this file, You can obtain one at
 http://mozilla.org/MPL/2.0/.
 */

#import <Foundation/Foundation.h>

#import <freerdp/gdi/gdi.h>
#import "ios_freerdp_ui.h"

#import "RDPSession.h"

#pragma mark -
#pragma mark Certificate authentication

static void ios_resize_display_buffer(mfInfo *mfi);

BOOL ios_ui_authenticate_ex(freerdp *instance, char **username, char **password, char **domain,
                            rdp_auth_reason reason)
{
	const char *target = freerdp_settings_get_server_name(instance->context->settings);
	switch (reason)
	{
		case AUTH_RDSTLS:
		case AUTH_NLA:
			break;

		case AUTH_TLS:
		case AUTH_RDP:
		case AUTH_SMARTCARD_PIN: /* in this case password is pin code */
		case AUTH_FIDO_PIN:
			if ((*username) && (*password))
				return TRUE;
			break;
		case GW_AUTH_HTTP:
		case GW_AUTH_RDG:
		case GW_AUTH_RPC:
			target =
			    freerdp_settings_get_string(instance->context->settings, FreeRDP_GatewayHostname);
			break;
		default:
			break;
	}

	mfInfo *mfi = MFI_FROM_INSTANCE(instance);
	NSMutableDictionary *params = [NSMutableDictionary
	    dictionaryWithObjectsAndKeys:(*username) ? [NSString stringWithUTF8String:*username] : @"",
	                                 @"username",
	                                 (*password) ? [NSString stringWithUTF8String:*password] : @"",
	                                 @"password",
	                                 (*domain) ? [NSString stringWithUTF8String:*domain] : @"",
	                                 @"domain", [NSString stringWithUTF8String:target],
	                                 @"hostname", // used for the auth prompt message; not changed
	                                 nil];
	// request auth UI
	[mfi->session performSelectorOnMainThread:@selector(sessionRequestsAuthenticationWithParams:)
	                               withObject:params
	                            waitUntilDone:YES];
	// wait for UI request to be completed
	[[mfi->session uiRequestCompleted] lock];
	[[mfi->session uiRequestCompleted] wait];
	[[mfi->session uiRequestCompleted] unlock];

	if (![[params valueForKey:@"result"] boolValue])
	{
		mfi->unwanted = YES;
		return FALSE;
	}

	// Free old values
	free(*username);
	free(*password);
	free(*domain);
	// set values back
	*username = _strdup([[params objectForKey:@"username"] UTF8String]);
	*password = _strdup([[params objectForKey:@"password"] UTF8String]);
	*domain = _strdup([[params objectForKey:@"domain"] UTF8String]);

	if (!(*username) || !(*password) || !(*domain))
	{
		free(*username);
		free(*password);
		free(*domain);
		return FALSE;
	}

	return TRUE;
}

// Only explicit confirmation can store a host-specific FreeRDP certificate. Reject when
// no UI can answer (rather than waiting forever on uiRequestCompleted).
static DWORD ios_ui_prompt_certificate(freerdp *instance, const char *host, UINT16 port,
                                       const char *subject, const char *issuer,
                                       const char *fingerprint, const char *old_fingerprint,
                                       DWORD flags, BOOL changed)
{
	mfInfo *mfi = MFI_FROM_INSTANCE(instance);
	if (!mfi || !mfi->session) return 0;
	RDPSession *session = mfi->session;
	id<RDPSessionDelegate> delegate = [session delegate];
	// UIKit needs the main thread to process the alert. Never block that thread.
	if ([NSThread isMainThread] ||
	    ![delegate respondsToSelector:@selector(session:verifyCertificateWithParams:)] ||
	    ![session uiRequestCompleted] || !fingerprint || !*fingerprint ||
	    (changed && (!old_fingerprint || !*old_fingerprint)) ||
	    (flags & VERIFY_CERT_FLAG_FP_IS_PEM))
	{
		mfi->unwanted = YES;
		return 0;
	}

	NSMutableDictionary *params = [NSMutableDictionary dictionaryWithObjectsAndKeys:
	    subject ? [NSString stringWithUTF8String:subject] : @"", @"subject",
	    issuer ? [NSString stringWithUTF8String:issuer] : @"", @"issuer",
	    [NSString stringWithUTF8String:fingerprint], @"fingerprint",
	    host ? [NSString stringWithUTF8String:host] : @"", @"host",
	    [NSNumber numberWithUnsignedShort:port], @"port",
	    [NSNumber numberWithBool:changed], @"changed",
	    [NSNumber numberWithBool:(flags & VERIFY_CERT_FLAG_MISMATCH) != 0], @"nameMismatch",
	    nil];
	if (changed)
		[params setObject:[NSString stringWithUTF8String:old_fingerprint] forKey:@"oldFingerprint"];
	// A missing/dismissed prompt must never imply consent.
	[params setObject:[NSNumber numberWithBool:NO] forKey:@"result"];
	// Recheck on main: the assign delegate can disappear between the worker check
	// and presentation. Calling the session forwarder after that would wait forever.
	dispatch_sync(dispatch_get_main_queue(), ^{
		id<RDPSessionDelegate> current = [session delegate];
		if ([current respondsToSelector:@selector(session:verifyCertificateWithParams:)])
			[current session:session verifyCertificateWithParams:params];
		else
			[params setObject:@YES forKey:@"promptUnavailable"];
	});
	if ([[params objectForKey:@"promptUnavailable"] boolValue])
	{
		mfi->unwanted = YES;
		return 0;
	}
	[[session uiRequestCompleted] lock];
	while (![[params objectForKey:@"completed"] boolValue])
		[[session uiRequestCompleted] wait];
	[[session uiRequestCompleted] unlock];
	if (![[params objectForKey:@"result"] boolValue])
	{
		mfi->unwanted = YES;
		return 0;
	}
	return 1; // FreeRDP stores this host's certificate; never global/session-wide acceptance.
}

DWORD ios_ui_verify_certificate_ex(freerdp *instance, const char *host, UINT16 port,
                                   const char *common_name, const char *subject, const char *issuer,
                                   const char *fingerprint, DWORD flags)
{
	return ios_ui_prompt_certificate(instance, host, port, subject, issuer, fingerprint,
	                                 NULL, flags, NO);
}

DWORD ios_ui_verify_changed_certificate_ex(freerdp *instance, const char *host, UINT16 port,
                                           const char *common_name, const char *subject,
                                           const char *issuer, const char *fingerprint,
                                           const char *old_subject, const char *old_issuer,
                                           const char *old_fingerprint, DWORD flags)
{
	return ios_ui_prompt_certificate(instance, host, port, subject, issuer, fingerprint,
	                                 old_fingerprint, flags, YES);
}

#pragma mark -
#pragma mark Graphics updates

BOOL ios_ui_begin_paint(rdpContext *context)
{
	WINPR_ASSERT(context);

	rdpGdi *gdi = context->gdi;
	WINPR_ASSERT(gdi);
	WINPR_ASSERT(gdi->primary);

	HGDI_DC hdc = gdi->primary->hdc;
	WINPR_ASSERT(hdc);
	if (!hdc->hwnd)
		return TRUE;

	HGDI_WND hwnd = hdc->hwnd;
	if (!hwnd->invalid)
		return TRUE;
	hwnd->invalid->null = TRUE;
	return TRUE;
}

BOOL ios_ui_end_paint(rdpContext *context)
{
	WINPR_ASSERT(context);

	mfInfo *mfi = MFI_FROM_INSTANCE(context->instance);
	WINPR_ASSERT(mfi);

	rdpGdi *gdi = context->gdi;
	WINPR_ASSERT(gdi);
	WINPR_ASSERT(gdi->primary);

	HGDI_DC hdc = gdi->primary->hdc;
	WINPR_ASSERT(hdc);
	if (!hdc->hwnd)
		return TRUE;

	HGDI_WND hwnd = hdc->hwnd;
	WINPR_ASSERT(hwnd->invalid || (hwnd->ninvalid == 0));

	if (hwnd->invalid->null)
		return TRUE;

	CGRect dirty_rect =
	    CGRectMake(hwnd->invalid->x, hwnd->invalid->y, hwnd->invalid->w, hwnd->invalid->h);

	if (!hwnd->invalid->null)
		[mfi->session performSelectorOnMainThread:@selector(setNeedsDisplayInRectAsValue:)
		                               withObject:[NSValue valueWithCGRect:dirty_rect]
		                            waitUntilDone:NO];

	return TRUE;
}

BOOL ios_ui_resize_window(rdpContext *context)
{
	rdpSettings *settings;
	rdpGdi *gdi;

	if (!context || !context->settings)
		return FALSE;

	settings = context->settings;
	gdi = context->gdi;

	if (!gdi_resize(gdi, freerdp_settings_get_uint32(settings, FreeRDP_DesktopWidth),
	                freerdp_settings_get_uint32(settings, FreeRDP_DesktopHeight)))
		return FALSE;

	ios_resize_display_buffer(MFI_FROM_INSTANCE(context->instance));
	return TRUE;
}

#pragma mark -
#pragma mark Exported

static void ios_create_bitmap_context(mfInfo *mfi)
{
	[mfi->session performSelectorOnMainThread:@selector(sessionBitmapContextWillChange)
	                               withObject:nil
	                            waitUntilDone:YES];
	rdpGdi *gdi = mfi->instance->context->gdi;
	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();

	if (FreeRDPGetBytesPerPixel(gdi->dstFormat) == 2)
		mfi->bitmap_context = CGBitmapContextCreate(
		    gdi->primary_buffer, gdi->width, gdi->height, 5, gdi->stride, colorSpace,
		    kCGBitmapByteOrder16Little | kCGImageAlphaNoneSkipFirst);
	else
		mfi->bitmap_context = CGBitmapContextCreate(
		    gdi->primary_buffer, gdi->width, gdi->height, 8, gdi->stride, colorSpace,
		    kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst);

	CGColorSpaceRelease(colorSpace);
	[mfi->session performSelectorOnMainThread:@selector(sessionBitmapContextDidChange)
	                               withObject:nil
	                            waitUntilDone:YES];
}

void ios_allocate_display_buffer(mfInfo *mfi)
{
	ios_create_bitmap_context(mfi);
}

void ios_resize_display_buffer(mfInfo *mfi)
{
	// Release the old context in a thread-safe manner
	CGContextRef old_context = mfi->bitmap_context;
	mfi->bitmap_context = nullptr;
	CGContextRelease(old_context);
	// Create the new context
	ios_create_bitmap_context(mfi);
}
