/**
 * @file
 * Cuts values by a percentage.
 */
#include "kit/scale.h"

/** */
int scaleValue(int value, int percent) {
    const int whole = 100;
    return value * (whole - percent) / whole;
}
