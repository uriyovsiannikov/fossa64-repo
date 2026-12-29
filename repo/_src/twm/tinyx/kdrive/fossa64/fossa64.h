#ifndef TINYX_FOSSA64_H
#define TINYX_FOSSA64_H

#include "kdrive.h"
#include "abi/framebuffer.h"

typedef struct {
	struct os_framebuffer_info info;
	CARD8 *pixels;
} Fossa64Card;

Bool fossa64CardInit(KdCardInfo *card);
Bool fossa64ScreenInit(KdScreenInfo *screen);
Bool fossa64FinishInitScreen(ScreenPtr screen);
Bool fossa64CreateResources(ScreenPtr screen);
void fossa64ScreenFini(KdScreenInfo *screen);
void fossa64CardFini(KdCardInfo *card);

#endif
