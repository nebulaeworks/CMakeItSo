/**
 * @file
 * Names values for people to read.
 */
#pragma once

#include <string>

/**
 * Writes a value together with its unit.
 *
 * @param value what is written
 * @param unit  what follows it
 * @return the text, such as 3dB
 */
std::string formatLabel(int value, const std::string &unit);
