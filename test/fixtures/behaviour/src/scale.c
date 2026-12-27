#include "kit/scale.h"

int scale(int value, int percent) {
    const int whole = 100;
    return value * (whole - percent) / whole;
}
