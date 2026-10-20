#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, ModebiGnomadGlassTint) {
	ModebiGnomadGlassTintTangerine,
	ModebiGnomadGlassTintLavender,
	ModebiGnomadGlassTintPlum,
};

// GNOMAD's Liquid Glass: a hued, frosted background view -- a blurred
// UIVisualEffectView tinted with a GNOMAD palette color, not Apple's clear
// glass (docs/gnomad-redesign-spec.md's "Apple-Ubuntu merger" direction).
// Falls back to a flat opaque fill with no blur when Reduce Transparency is
// on. Returned view is sized to `frame`, corner-radius clipped, resizes
// with its superview, and ignores touches -- insert it as subview index 0
// so it sits behind the caller's own content.
UIView *ModebiGnomadGlassView(CGRect frame, ModebiGnomadGlassTint tint, CGFloat cornerRadius);

NS_ASSUME_NONNULL_END
