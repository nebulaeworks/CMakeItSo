#include "kit/label.hpp"
#include "kit/scale.h"

int main() {
    const bool scales = scale(200, 25) == 150;
    const bool labels = label(3, "dB") == "3dB";
    return scales && labels ? 0 : 1;
}
