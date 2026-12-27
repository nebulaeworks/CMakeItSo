#include "kit/card.h"
#include "driver.h"
#include "kit/audio.h"
#include "kit/rates.h"
#ifdef NOT_ON_THIS_TARGET
#include "kit/wire.h"
#endif

int card_start(void) { return driver_start() + audio_mix(KIT_RATE, KIT_CHANNELS); }
