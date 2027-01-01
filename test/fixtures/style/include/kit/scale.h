/**
 * @file
 * Cuts values by a percentage, for C and C++.
 */
#pragma once

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Finds the part of a value that is left after a cut.
 *
 * @param value   what is cut
 * @param percent how many percent are cut off
 * @return what is left
 */
int scaleValue(int value, int percent);

#ifdef __cplusplus
}
#endif
