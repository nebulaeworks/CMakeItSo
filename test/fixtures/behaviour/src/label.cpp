#include "kit/label.hpp"

std::string label(int value, const std::string &unit) {
    return std::to_string(value) + unit;
}
