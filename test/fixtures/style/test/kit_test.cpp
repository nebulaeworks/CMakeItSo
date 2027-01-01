/**
 * @file
 * Tries the kit.
 */
#include "kit/label.hpp"
#include "kit/scale.h"

/** */
int main() {
    const bool scale_correct = scaleValue(200, 25) == 150;
    const bool label_correct = formatLabel(3, "dB") == "3dB";
    return scale_correct && label_correct ? 0 : 1;
}
