// Linux-runnable pure geometry contract; clang -std=c11 -Wall -Wextra -Werror -lm ...
#include "../Gnomad/RDP/Bridge/GnomadNodeGeometry.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>

static void verify_layout(MBRect viewport, MBPoint projected, MBDock expected) {
    MBNodeLayout layout = MBNodeCompute(viewport, projected);
    assert(layout.dock == expected);
    assert(layout.fits);
    for (int i = 0; i < 6; ++i) {
        MBRect button = layout.buttons[i];
        assert(button.width == 44 && button.height == 44);
        assert(button.x >= viewport.x && button.y >= viewport.y);
        assert(button.x + button.width <= viewport.x + viewport.width + .01);
        assert(button.y + button.height <= viewport.y + viewport.height + .01);
        assert(!MBRectIntersects(button, MBRectMake(layout.center.x - 27, layout.center.y - 27, 54, 54)));
        for (int j = 0; j < i; ++j) assert(!MBRectIntersects(button, layout.buttons[j]));
    }
    if (expected == MBDockLeft || expected == MBDockRight)
        for (int i = 1; i < 6; ++i) assert(layout.buttons[i].x == layout.buttons[0].x);
    if (expected == MBDockTop || expected == MBDockBottom)
        for (int i = 1; i < 6; ++i) assert(layout.buttons[i].y == layout.buttons[0].y);
    if (expected >= MBDockTopLeft) {
        for (int i = 1; i < 3; ++i) assert(layout.buttons[i].y == layout.buttons[0].y);
        for (int i = 4; i < 6; ++i) assert(layout.buttons[i].x == layout.buttons[3].x);
    }
}

int main(void) {
    MBRect portrait = MBRectMake(8, 67, 374, 694);
    verify_layout(portrait, MBPointMake(30, 420), MBDockLeft);
    verify_layout(portrait, MBPointMake(360, 420), MBDockRight);
    verify_layout(portrait, MBPointMake(195, 75), MBDockTop);
    verify_layout(portrait, MBPointMake(195, 755), MBDockBottom);
    verify_layout(portrait, MBPointMake(8, 67), MBDockTopLeft);
    verify_layout(portrait, MBPointMake(382, 67), MBDockTopRight);
    verify_layout(portrait, MBPointMake(8, 761), MBDockBottomLeft);
    verify_layout(portrait, MBPointMake(382, 761), MBDockBottomRight);
    // Narrow 320pt display: top row cannot fit; never drop an action.
    assert(!MBNodeCompute(MBRectMake(8, 67, 304, 600), MBPointMake(160, 67)).fits);
    // Keyboard raises usable bottom; node must snap above it.
    MBNodeLayout keyboard = MBNodeCompute(MBRectMake(8, 67, 374, 330), MBPointMake(380, 800));
    assert(keyboard.center.y <= 397 - 27);
    // Legacy out-of-range stored center safely clamps; nonfinite input cannot escape.
    MBNodeLayout legacy = MBNodeCompute(portrait, MBPointMake(-1000, INFINITY));
    assert(isfinite(legacy.center.x) && isfinite(legacy.center.y));
    puts("GnomadNodeGeometryTests: PASS");
    return 0;
}
