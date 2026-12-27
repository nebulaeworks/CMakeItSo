#include "kit/audio.h"
#include "frame.h"

int audio_mix(int left, int right) { return wire_put(left + right + FRAME_SIZE); }
