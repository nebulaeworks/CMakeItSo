#pragma once

#ifdef __cplusplus
extern "C" {
#endif

/* The part of a value that is left after a cut of this many percent. */
int scale(int value, int percent);

#ifdef __cplusplus
}
#endif
