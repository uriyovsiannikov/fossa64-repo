#ifdef HAVE_CONFIG_H
#include <kdrive-config.h>
#endif

#include <X11/keysym.h>
#include <errno.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#include "fossa64.h"
#include "kkeymap.h"
#include "abi/input.h"
#include "abi/ioctl.h"
#include <sys/fossa64.h>

#define FOSSA64_MAX_SCAN_CODE 0x6fU

static int fossa64InputClaimed;

static const KdCardFuncs fossa64Funcs = {
	fossa64CardInit,
	fossa64ScreenInit,
	0, fossa64FinishInitScreen, fossa64CreateResources,
	0, 0, 0, 0,
	fossa64ScreenFini, fossa64CardFini,
	0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
};

static void
fossa64SetKey(unsigned int scan, KeySym plain, KeySym shifted)
{
	KeySym *key = &kdKeymap[scan * KD_MAX_WIDTH];

	key[0] = plain;
	key[1] = shifted;
}

/* The kernel keeps the E0 prefix separate from the Set 1 scan code. KDrive's
 * event API only accepts one byte; use its navigation key codes for the E0
 * keys, and synthetic codes for Print Screen, modifiers, and keypad keys. */
static unsigned int
fossa64ScanCode(const struct os_keyboard_event *event)
{
	if (!event->extended)
		return event->scancode;
	switch (event->scancode) {
	case 0x1c: return 0x60; /* keypad enter */
	case 0x1d: return 0x61; /* right control */
	case 0x35: return 0x62; /* keypad divide */
	case 0x38: return 0x63; /* right alt */
	case 0x37: return 0x64; /* Print Screen */
	case OS_KEYBOARD_PAUSE_SCANCODE: return 0x65; /* synthetic Pause make */
	case 0x2a: return FOSSA64_MAX_SCAN_CODE + 1; /* fake shift */
	case 0x47: return 0x66; /* home */
	case 0x48: return 0x67; /* up */
	case 0x49: return 0x68; /* page up */
	case 0x4b: return 0x69; /* left */
	case 0x4d: return 0x6a; /* right */
	case 0x4f: return 0x6b; /* end */
	case 0x50: return 0x6c; /* down */
	case 0x51: return 0x6d; /* page down */
	case 0x52: return 0x6e; /* insert */
	case 0x53: return 0x6f; /* delete */
	default: return FOSSA64_MAX_SCAN_CODE + 1;
	}
}

static void
fossa64KeyboardLoad(void)
{
	static const KeySym letters[26] = {
		XK_a, XK_b, XK_c, XK_d, XK_e, XK_f, XK_g, XK_h, XK_i,
		XK_j, XK_k, XK_l, XK_m, XK_n, XK_o, XK_p, XK_q, XK_r,
		XK_s, XK_t, XK_u, XK_v, XK_w, XK_x, XK_y, XK_z
	};
	static const uint8_t letter_scans[26] = {
		0x1e, 0x30, 0x2e, 0x20, 0x12, 0x21, 0x22, 0x23, 0x17,
		0x24, 0x25, 0x26, 0x32, 0x31, 0x18, 0x19, 0x10, 0x13,
		0x1f, 0x14, 0x16, 0x2f, 0x11, 0x2d, 0x15, 0x2c
	};
	static const KeySym digits[10] = {
		XK_0, XK_1, XK_2, XK_3, XK_4, XK_5, XK_6, XK_7, XK_8, XK_9
	};
	static const KeySym shifted_digits[10] = {
		XK_parenright, XK_exclam, XK_at, XK_numbersign, XK_dollar,
		XK_percent, XK_asciicircum, XK_ampersand, XK_asterisk, XK_parenleft
	};
	static const uint8_t digit_scans[10] = {
		0x0b, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0a
	};
	static const KeySym punctuation[11][2] = {
		{ XK_minus, XK_underscore }, { XK_equal, XK_plus },
		{ XK_bracketleft, XK_braceleft }, { XK_bracketright, XK_braceright },
		{ XK_semicolon, XK_colon }, { XK_apostrophe, XK_quotedbl },
		{ XK_grave, XK_asciitilde }, { XK_backslash, XK_bar },
		{ XK_comma, XK_less }, { XK_period, XK_greater },
		{ XK_slash, XK_question }
	};
	static const uint8_t punctuation_scans[11] = {
		0x0c, 0x0d, 0x1a, 0x1b, 0x27, 0x28, 0x29, 0x2b, 0x33, 0x34, 0x35
	};
	static const struct {
		uint8_t scan;
		KeySym symbol;
	} keypad[] = {
		{ 0x37, XK_KP_Multiply }, { 0x47, XK_KP_7 },
		{ 0x48, XK_KP_8 }, { 0x49, XK_KP_9 },
		{ 0x4a, XK_KP_Subtract }, { 0x4b, XK_KP_4 },
		{ 0x4c, XK_KP_5 }, { 0x4d, XK_KP_6 },
		{ 0x4e, XK_KP_Add }, { 0x4f, XK_KP_1 },
		{ 0x50, XK_KP_2 }, { 0x51, XK_KP_3 },
		{ 0x52, XK_KP_0 }, { 0x53, XK_KP_Decimal }
	};

	for (unsigned int i = 0; i < KD_MAX_LENGTH * KD_MAX_WIDTH; i++)
		kdKeymap[i] = NoSymbol;
	for (unsigned int i = 0; i < 26; i++)
		fossa64SetKey(letter_scans[i], letters[i], letters[i] -
		    (XK_a - XK_A));
	for (unsigned int i = 0; i < 10; i++)
		fossa64SetKey(digit_scans[i], digits[i], shifted_digits[i]);
	for (unsigned int i = 0; i < 11; i++)
		fossa64SetKey(punctuation_scans[i], punctuation[i][0],
		    punctuation[i][1]);
	for (unsigned int i = 0; i < sizeof(keypad) / sizeof(keypad[0]); i++)
		fossa64SetKey(keypad[i].scan, keypad[i].symbol,
		    keypad[i].symbol);
	fossa64SetKey(0x01, XK_Escape, NoSymbol);
	fossa64SetKey(0x0e, XK_BackSpace, NoSymbol);
	fossa64SetKey(0x0f, XK_Tab, NoSymbol);
	fossa64SetKey(0x1c, XK_Return, NoSymbol);
	fossa64SetKey(0x1d, XK_Control_L, NoSymbol);
	fossa64SetKey(0x2a, XK_Shift_L, NoSymbol);
	fossa64SetKey(0x36, XK_Shift_R, NoSymbol);
	fossa64SetKey(0x38, XK_Alt_L, NoSymbol);
	fossa64SetKey(0x39, XK_space, NoSymbol);
	fossa64SetKey(0x3a, XK_Caps_Lock, NoSymbol);
	fossa64SetKey(0x3b, XK_F1, NoSymbol);
	fossa64SetKey(0x3c, XK_F2, NoSymbol);
	fossa64SetKey(0x3d, XK_F3, NoSymbol);
	fossa64SetKey(0x3e, XK_F4, NoSymbol);
	fossa64SetKey(0x3f, XK_F5, NoSymbol);
	fossa64SetKey(0x40, XK_F6, NoSymbol);
	fossa64SetKey(0x41, XK_F7, NoSymbol);
	fossa64SetKey(0x42, XK_F8, NoSymbol);
	fossa64SetKey(0x43, XK_F9, NoSymbol);
	fossa64SetKey(0x44, XK_F10, NoSymbol);
	fossa64SetKey(0x45, XK_Num_Lock, NoSymbol);
	fossa64SetKey(0x46, XK_Scroll_Lock, NoSymbol);
	fossa64SetKey(0x60, XK_KP_Enter, NoSymbol);
	fossa64SetKey(0x61, XK_Control_R, NoSymbol);
	fossa64SetKey(0x62, XK_KP_Divide, NoSymbol);
	fossa64SetKey(0x63, XK_Alt_R, NoSymbol);
	fossa64SetKey(0x64, XK_Print, NoSymbol);
	fossa64SetKey(0x65, XK_Pause, NoSymbol);
	/* These codes match KDrive's keypad-to-navigation remapping table. */
	fossa64SetKey(0x66, XK_Home, NoSymbol);
	fossa64SetKey(0x67, XK_Up, NoSymbol);
	fossa64SetKey(0x68, XK_Page_Up, NoSymbol);
	fossa64SetKey(0x69, XK_Left, NoSymbol);
	fossa64SetKey(0x6a, XK_Right, NoSymbol);
	fossa64SetKey(0x6b, XK_End, NoSymbol);
	fossa64SetKey(0x6c, XK_Down, NoSymbol);
	fossa64SetKey(0x6d, XK_Page_Down, NoSymbol);
	fossa64SetKey(0x6e, XK_Insert, NoSymbol);
	fossa64SetKey(0x6f, XK_Delete, NoSymbol);
	fossa64SetKey(0x57, XK_F11, NoSymbol);
	fossa64SetKey(0x58, XK_F12, NoSymbol);
	kdMinScanCode = 0;
	kdMaxScanCode = 0x6f;
}

static int
fossa64KeyboardInit(void)
{
	return 1;
}

static void
fossa64KeyboardNoop(void)
{
}

static void
fossa64KeyboardLeds(int leds)
{
	(void)leds;
}

static void
fossa64KeyboardBell(int volume, int pitch, int duration)
{
	(void)volume;
	(void)pitch;
	(void)duration;
}

static const KdKeyboardFuncs fossa64KeyboardFuncs = {
	fossa64KeyboardLoad,
	fossa64KeyboardInit,
	fossa64KeyboardLeds,
	fossa64KeyboardBell,
	fossa64KeyboardNoop,
	0
};

static int
fossa64MouseInit(void)
{
	return 1;
}

static void
fossa64MouseFini(void)
{
}

static const KdMouseFuncs fossa64MouseFuncs = {
	fossa64MouseInit,
	fossa64MouseFini
};

static void
fossa64PollEvents(void)
{
	struct os_keyboard_event event;
	struct os_mouse_event mouse_event;
	unsigned int scan;
	int result;

	for (unsigned int count = 0; count < 32; count++) {
		result = os_keyboard_poll(&event);
		if (result < 0)
			FatalError("Fossa64: keyboard polling failed (errno %d)\n", errno);
		if (result != 1)
			break;
		scan = fossa64ScanCode(&event);
		if (scan <= FOSSA64_MAX_SCAN_CODE) {
			KdEnqueueKeyboardEvent((unsigned char)scan,
			    event.pressed ? 0 : 0x80);
			/* Pause has no PS/2 break code; synthesize its X release. */
			if (event.extended &&
			    event.scancode == OS_KEYBOARD_PAUSE_SCANCODE &&
			    event.pressed)
				KdEnqueueKeyboardEvent((unsigned char)scan, 0x80);
		}
	}
	for (unsigned int count = 0; count < 32; count++) {
		result = os_mouse_poll(&mouse_event);
		if (result < 0 && errno != ENODEV)
			FatalError("Fossa64: mouse polling failed (errno %d)\n", errno);
		if (result != 1)
			break;
		if (kdMouseInfo != NULL) {
			unsigned long buttons = 0;
			if (mouse_event.buttons & 0x01U)
				buttons |= KD_BUTTON_1;
			if (mouse_event.buttons & 0x04U)
				buttons |= KD_BUTTON_2;
			if (mouse_event.buttons & 0x02U)
				buttons |= KD_BUTTON_3;
			KdEnqueueMouseEvent(kdMouseInfo, KD_MOUSE_DELTA | buttons,
			    mouse_event.dx, mouse_event.dy);
		}
	}
}

static int
fossa64OsInit(void)
{
	int acquire = 1;
	if (ioctl(STDIN_FILENO, OS_TIOCSINPUT, &acquire) == 0)
		fossa64InputClaimed = 1;
	else if (geteuid() != 0)
		FatalError("Fossa64: cannot acquire console input: %s; use startx\n",
		    strerror(errno));
	return 0;
}

static void
fossa64OsFini(void)
{
	if (fossa64InputClaimed) {
		int acquire = 0;
		(void)ioctl(STDIN_FILENO, OS_TIOCSINPUT, &acquire);
		fossa64InputClaimed = 0;
	}
}

static const KdOsFuncs fossa64OsFuncs = {
	fossa64OsInit,
	0,
	0,
	0,
	fossa64OsFini,
	fossa64PollEvents
};

void
OsVendorInit(void)
{
	KdOsInit(&fossa64OsFuncs);
}

void
InitCard(char *name)
{
	(void)name;
	KdCardInfoAdd(&fossa64Funcs, NULL);
}

void
InitOutput(ScreenInfo *screenInfo, int argc, char **argv)
{
	KdInitOutput(screenInfo, argc, argv);
}

void
InitInput(int argc, char **argv)
{
	(void)argc;
	(void)argv;
	KdInitInput(&fossa64MouseFuncs, &fossa64KeyboardFuncs);
}

void
ddxUseMsg(void)
{
	KdUseMsg();
	ErrorF("\nX uses the boot framebuffer.\n");
}

int
ddxProcessArgument(int argc, char **argv, int i)
{
	return KdProcessArgument(argc, argv, i);
}
