#import "ModebiGnomadGlass.h"

// Duplicated from ModebiFreeRDPDiagnosticSessionViewController.m's own
// static color helper rather than shared across files -- each .m in this
// bridge compiles independently with -fno-objc-arc and no shared Swift
// package (see that file's own comment on ModebiGnomadColor).
static UIColor *ModebiGnomadGlassColor(uint32_t hex, CGFloat alpha)
{
	return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
	                       green:((hex >> 8) & 0xFF) / 255.0
	                        blue:(hex & 0xFF) / 255.0
	                       alpha:alpha];
}

static UIColor *ModebiGnomadGlassTintColor(ModebiGnomadGlassTint tint)
{
	switch (tint)
	{
		case ModebiGnomadGlassTintTangerine:
			return ModebiGnomadGlassColor(0xFF9A55, 1.0);
		case ModebiGnomadGlassTintLavender:
			return ModebiGnomadGlassColor(0xB6A3E3, 1.0);
		case ModebiGnomadGlassTintPlum:
			return ModebiGnomadGlassColor(0x241B31, 1.0);
	}
	return ModebiGnomadGlassColor(0xB6A3E3, 1.0);
}

// CALayer has no `autoresizingMask` on iOS (AppKit/macOS-only API), so the
// top-edge highlight is a tiny UIView whose own backing layer IS a
// CAGradientLayer -- a plain UIView autoresizing mask then tracks it for
// free, no manual layout pass needed.
@interface ModebiGnomadGlassHighlightView : UIView
@end
@implementation ModebiGnomadGlassHighlightView
+ (Class)layerClass
{
	return [CAGradientLayer class];
}
@end

UIView *ModebiGnomadGlassView(CGRect frame, ModebiGnomadGlassTint tint, CGFloat cornerRadius)
{
	UIColor *tintColor = ModebiGnomadGlassTintColor(tint);

	if (UIAccessibilityIsReduceTransparencyEnabled())
	{
		// No blur at all when the setting is on: a flat, opaque fill in the
		// same hue family as the glass it replaces.
		UIView *flat = [[[UIView alloc] initWithFrame:frame] autorelease];
		[flat setUserInteractionEnabled:NO];
		[flat setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
		[flat setBackgroundColor:[tintColor colorWithAlphaComponent:(tint == ModebiGnomadGlassTintPlum) ? 0.94 : 0.9]];
		CALayer *layer = [flat layer];
		[layer setCornerRadius:cornerRadius];
		[layer setMasksToBounds:YES];
		return flat;
	}

	UIBlurEffect *effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
	UIVisualEffectView *blur = [[[UIVisualEffectView alloc] initWithEffect:effect] autorelease];
	[blur setFrame:frame];
	[blur setUserInteractionEnabled:NO];
	[blur setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	CALayer *blurLayer = [blur layer];
	[blurLayer setCornerRadius:cornerRadius];
	[blurLayer setMasksToBounds:YES];

	UIView *contentView = [blur contentView];
	CGRect contentBounds = [contentView bounds];

	UIView *tintView = [[[UIView alloc] initWithFrame:contentBounds] autorelease];
	[tintView setUserInteractionEnabled:NO];
	[tintView setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight)];
	[tintView setBackgroundColor:[tintColor colorWithAlphaComponent:0.28]];
	[contentView addSubview:tintView];

	// Thin top-edge highlight: the "light catching the material" cue. Keeps
	// its own height (half the view at construction time) and only
	// stretches horizontally, rather than proportionally redrawing a wash
	// across the whole surface if the view later grows taller.
	CGRect highlightFrame = CGRectMake(0, 0, contentBounds.size.width, MAX(contentBounds.size.height / 2.0, 1.0));
	ModebiGnomadGlassHighlightView *highlightView =
	    [[[ModebiGnomadGlassHighlightView alloc] initWithFrame:highlightFrame] autorelease];
	[highlightView setUserInteractionEnabled:NO];
	[highlightView setAutoresizingMask:(UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleBottomMargin)];
	CAGradientLayer *highlightLayer = (CAGradientLayer *)[highlightView layer];
	[highlightLayer setColors:@[
		(id)[[UIColor colorWithWhite:1.0 alpha:0.35] CGColor],
		(id)[[UIColor colorWithWhite:1.0 alpha:0.0] CGColor],
	]];
	[contentView addSubview:highlightView];

	return blur;
}
