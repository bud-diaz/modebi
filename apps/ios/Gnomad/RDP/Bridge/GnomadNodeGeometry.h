#ifndef GNOMAD_NODE_GEOMETRY_H
#define GNOMAD_NODE_GEOMETRY_H
// UIKit-independent, source-local header: identical in both native bridge targets.
#include <math.h>
#include <stdbool.h>
typedef struct { double x, y; } MBPoint;
typedef struct { double x, y, width, height; } MBRect;
typedef enum { MBDockLeft, MBDockRight, MBDockTop, MBDockBottom,
               MBDockTopLeft, MBDockTopRight, MBDockBottomLeft, MBDockBottomRight } MBDock;
typedef struct { MBPoint center; MBDock dock; MBRect buttons[6]; bool fits; } MBNodeLayout;
static inline MBPoint MBPointMake(double x, double y) { return (MBPoint){x, y}; }
static inline MBRect MBRectMake(double x, double y, double w, double h) { return (MBRect){x, y, w, h}; }
static inline double MBClamp(double value, double lo, double hi) {
    if (!isfinite(value)) value = lo;
    return fmin(fmax(value, lo), hi);
}
static inline bool MBRectIntersects(MBRect a, MBRect b) {
    return a.x < b.x + b.width && b.x < a.x + a.width &&
           a.y < b.y + b.height && b.y < a.y + a.height;
}
static inline MBPoint MBNodeClamp(MBRect safe, MBPoint p) {
    return MBPointMake(MBClamp(p.x, safe.x + 27, safe.x + safe.width - 27),
                       MBClamp(p.y, safe.y + 27, safe.y + safe.height - 27));
}
static inline MBNodeLayout MBNodeCompute(MBRect safe, MBPoint projected) {
    MBNodeLayout result = {0};
    if (safe.width < 54 || safe.height < 54) return result;
    MBPoint p = MBNodeClamp(safe, projected);
    double left = safe.x + 27, right = safe.x + safe.width - 27;
    double top = safe.y + 27, bottom = safe.y + safe.height - 27;
    double distances[4] = {p.x-left, right-p.x, p.y-top, bottom-p.y};
    int closest = 0;
    for (int i = 1; i < 4; ++i) if (distances[i] < distances[closest]) closest = i;
    bool nearX = fmin(distances[0], distances[1]) <= 72;
    bool nearY = fmin(distances[2], distances[3]) <= 72;
    if (nearX && nearY) {
        bool isRight = distances[1] < distances[0], isBottom = distances[3] < distances[2];
        result.dock = isBottom ? (isRight ? MBDockBottomRight : MBDockBottomLeft)
                               : (isRight ? MBDockTopRight : MBDockTopLeft);
    } else result.dock = (MBDock)closest;
    bool onLeft = result.dock == MBDockLeft || result.dock == MBDockTopLeft || result.dock == MBDockBottomLeft;
    bool onRight = result.dock == MBDockRight || result.dock == MBDockTopRight || result.dock == MBDockBottomRight;
    bool onTop = result.dock == MBDockTop || result.dock == MBDockTopLeft || result.dock == MBDockTopRight;
    bool onBottom = result.dock == MBDockBottom || result.dock == MBDockBottomLeft || result.dock == MBDockBottomRight;
    result.center = MBPointMake(onLeft ? left : onRight ? right : p.x,
                                onTop ? top : onBottom ? bottom : p.y);
    const double stride = 50, first = 27 + 9 + 22;
    if (result.dock >= MBDockTopLeft) {
        for (int i = 0; i < 6; ++i) {
            double x = result.center.x, y = result.center.y;
            if (i < 3) x += (onLeft ? 1 : -1) * (first + i * stride);
            else y += (onTop ? 1 : -1) * (first + (i - 3) * stride);
            result.buttons[i] = MBRectMake(x - 22, y - 22, 44, 44);
        }
    } else {
        bool vertical = onLeft || onRight;
        // Try balanced 3+3 first, then progressively move icons to the side with room.
        int splits[] = {3, 2, 4, 1, 5, 0, 6};
        bool found = false;
        for (int candidate = 0; candidate < 7 && !found; ++candidate) {
            int before = splits[candidate];
            MBRect trial[6];
            found = true;
            for (int i = 0; i < 6; ++i) {
                double offset = i < before ? -(first + (before - 1 - i) * stride)
                                           : first + (i - before) * stride;
                trial[i] = MBRectMake((vertical ? result.center.x : result.center.x + offset) - 22,
                                       (vertical ? result.center.y + offset : result.center.y) - 22, 44, 44);
                if (vertical ? (trial[i].y < safe.y || trial[i].y + 44 > safe.y + safe.height)
                             : (trial[i].x < safe.x || trial[i].x + 44 > safe.x + safe.width)) found = false;
            }
            if (found) for (int i = 0; i < 6; ++i) result.buttons[i] = trial[i];
        }
        if (!found) return result;
    }
    for (int i = 0; i < 6; ++i) {
        MBRect b = result.buttons[i];
        if (b.x < safe.x || b.y < safe.y || b.x + 44 > safe.x + safe.width + .01 ||
            b.y + 44 > safe.y + safe.height + .01 ||
            MBRectIntersects(b, MBRectMake(result.center.x - 27, result.center.y - 27, 54, 54))) return result;
        for (int j = 0; j < i; ++j) if (MBRectIntersects(b, result.buttons[j])) return result;
    }
    result.fits = true;
    return result;
}
#endif
