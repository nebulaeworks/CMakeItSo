#include "kit/wire.h"
#include "detail.h"
#include "frame.h"

int wire_put(int value) { return value % (FRAME_SIZE + WIRE_DETAIL); }
