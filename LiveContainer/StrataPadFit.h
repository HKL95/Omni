// Where the on-screen controller goes in a window of any size. Plain numbers only, so it can be tested anywhere.
#pragma once
#include <math.h>
#include <stdbool.h>

/// `scale` is 1 when the game fills the screen, and smaller in a window. A tall window has the game above and the controller below.
typedef struct { double width, height, screenWidth, screenHeight, scale, gameHeight; bool apart; } StrataPadFit;

/// `shorter` and `longer` are the screen's sides; `highest` is the top of the uppermost button as a share of the upright screen.
static inline StrataPadFit StrataPadFitMake(double width, double height, double shorter, double longer, double highest, double top, bool mayPart) {
    bool wide = width > height;
    StrataPadFit fit = {width, height, wide ? longer : shorter, wide ? shorter : longer, 1, height, false};
    if (width < 1 || height < 1 || shorter < 1 || longer < 1) { fit.screenWidth = fmax(1, width); fit.screenHeight = fmax(1, height); return fit; }
    double across = width / fit.screenWidth;
    if (wide) { fit.scale = fmin(1, fmin(across, height / fit.screenHeight)); return fit; }
    // Held upright only the part of the screen with buttons on it has to fit.
    double needs = fmax(0.2, 1 - fmin(0.8, fmax(0, highest))) * fit.screenHeight + 8;
    double least = width * 9 / 16, below = fmin(1, fmin(across, (height - top - least) / needs));
    if (mayPart && height >= width * 1.25 && below >= 0.5) {
        fit.apart = true; fit.scale = below;
        fit.gameHeight = fmin(width * 3 / 4, fmax(least, height - top - needs * below));
        return fit;
    }
    fit.scale = fmin(1, fmin(across, height / needs));
    return fit;
}
/// Each side keeps its distance to its own edge, so a group of buttons keeps its shape.
static inline double StrataPadFitX(StrataPadFit fit, double share) {
    double whole = fit.screenWidth * fit.scale;
    if (share < 0.36) return share * whole;
    if (share > 0.64) return fit.width - (1 - share) * whole;
    return fit.width / 2 + (share - 0.5) * whole;
}
/// `high` is for the small buttons at the upper edge of a wide screen.
static inline double StrataPadFitY(StrataPadFit fit, double share, bool high) {
    double whole = fit.screenHeight * fit.scale;
    return high && fit.width > fit.height && share < 0.25 ? share * whole : fit.height - (1 - share) * whole;
}
/// Back from a point to the shares above, after a button was moved.
static inline double StrataPadFitShareX(StrataPadFit fit, double x) {
    double whole = fit.screenWidth * fit.scale;
    if (x < fit.width / 2 - 0.14 * whole) return fmax(0, fmin(0.3599, x / whole));
    if (x > fit.width / 2 + 0.14 * whole) return fmin(1, fmax(0.6401, 1 - (fit.width - x) / whole));
    return 0.5 + (x - fit.width / 2) / whole;
}
static inline double StrataPadFitShareY(StrataPadFit fit, double y, bool high) {
    double whole = fit.screenHeight * fit.scale;
    if (high && fit.width > fit.height && y < fit.height / 2) return fmax(0, fmin(0.2499, y / whole));
    double share = fmax(0, fmin(1, 1 - (fit.height - y) / whole));
    return high && fit.width > fit.height ? fmax(0.25, share) : share;
}
