/**
 * @file
 * Names values for people to read.
 */
#include "kit/label.hpp"

/** */
std::string formatLabel(int value, const std::string &unit) {
    return std::to_string(value) + unit;
}
