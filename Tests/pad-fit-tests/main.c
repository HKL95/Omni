#include "StrataPadFit.h"
#include <stdio.h>
#include <stdlib.h>
static void is(int line, bool fine) { if (!fine) { printf("line %d is wrong\n", line); exit(1); } }
#define IS(x) is(__LINE__, (x))
static bool near(double a, double b) { return fabs(a - b) < 0.01; }
int main(void) {
    // Over the whole screen everything stays exactly where it was put.
    StrataPadFit full = StrataPadFitMake(844, 390, 390, 844, 0.44, 0, true);
    IS(full.scale == 1 && !full.apart);
    for (double s = 0.02; s < 1; s += 0.07) { IS(near(StrataPadFitX(full, s), s * 844)); IS(near(StrataPadFitY(full, s, false), s * 390)); IS(near(StrataPadFitY(full, s, true), s * 390)); }
    StrataPadFit upright = StrataPadFitMake(390, 844, 390, 844, 0.44, 47, true);
    IS(upright.scale == 1 && upright.apart && upright.gameHeight >= 390 * 9 / 16.0);
    for (double s = 0.02; s < 1; s += 0.07) { IS(near(StrataPadFitX(upright, s), s * 390)); IS(near(StrataPadFitY(upright, s, true), s * 844)); }
    // A game that is only upright keeps the whole screen.
    IS(!StrataPadFitMake(390, 844, 390, 844, 0.44, 47, false).apart);
    // Wide window: smaller buttons, still at their own edges, and A stays as far from B as its size says.
    StrataPadFit wide = StrataPadFitMake(380, 214, 390, 844, 0.44, 0, true);
    IS(!wide.apart && near(wide.scale, 380 / 844.0));
    IS(near(StrataPadFitX(wide, 0.1), 0.1 * 380) && near(380 - StrataPadFitX(wide, 0.9), 0.1 * 380));
    IS(near(StrataPadFitY(wide, 0.71, false) - StrataPadFitY(wide, 0.57, false), 0.14 * 390 * wide.scale));
    IS(StrataPadFitY(wide, 0.09, true) < 20);
    // Any tall window: the lowest and the highest button are below the game and inside the window.
    int parted = 0;
    for (double w = 220; w <= 390; w += 17) for (double h = w * 1.25; h <= 800; h += 23) {
        StrataPadFit fit = StrataPadFitMake(w, h, 390, 844, 0.44, 0, true);
        IS(fit.scale > 0 && fit.scale <= 1);
        double top = StrataPadFitY(fit, 0.44, false);
        IS(top >= -0.01);
        if (!fit.apart) continue;
        parted++;
        IS(fit.gameHeight >= w * 9 / 16 - 0.01 && fit.gameHeight <= top + 0.01);
        IS(StrataPadFitX(fit, 0.05) > 0 && StrataPadFitX(fit, 0.95) < w);
    }
    IS(parted > 40);
    // Moving a button and reading it back gives the same place.
    StrataPadFit all[] = {full, upright, wide, StrataPadFitMake(300, 560, 390, 844, 0.44, 0, true), StrataPadFitMake(340, 340, 390, 844, 0.44, 0, true)};
    for (int i = 0; i < 5; i++) for (double s = 0.02; s < 1; s += 0.049) {
        IS(near(StrataPadFitShareX(all[i], StrataPadFitX(all[i], s)), s));
        if (all[i].height - (1 - s) * all[i].screenHeight * all[i].scale >= 0) IS(near(StrataPadFitShareY(all[i], StrataPadFitY(all[i], s, false), false), s));
    }
    IS(StrataPadFitMake(0, 0, 390, 844, 0.4, 0, true).scale == 1);
    puts("The controller fits every window.");
    return 0;
}
