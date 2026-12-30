/* Native console backend for the X.Org framebuffer DDX. */
#include "dix-config.h"
#include "scrnintstr.h"
#include "pixmapstr.h"
#include "inputstr.h"
#include "damage.h"
#include "os.h"
#include <signal.h>
#include <sys/ioctl.h>
#include <sys/fossa64.h>
#include <abi/ioctl.h>
#include "fossa-keycodes.h"

static DamagePtr damage;
static PixmapPtr pixels;
static DeviceIntPtr mouse, keyboard;
static OsTimerPtr timer;
static ValuatorMask *motion;
static int buttons;

static void present(const BoxRec *box)
{
    struct os_framebuffer_rect rect = {
        .x = box->x1, .y = box->y1,
        .width = box->x2 - box->x1, .height = box->y2 - box->y1,
        .source_pitch = pixels->devKind,
        .source = (uintptr_t)pixels->devPrivate.ptr +
                  box->y1 * pixels->devKind + box->x1 * 4
    };
    if (os_framebuffer_present_rect(&rect))
        FatalError("Fossa64: cannot present framebuffer\n");
}

static CARD32 tick(OsTimerPtr t, CARD32 now, void *data)
{
    /* Set 1 and XKB evdev differ by 8 except for the extended keys. */
    static const unsigned char extended[128] = {
        [0x1c]=XKB_CODE_KPEN, [0x1d]=XKB_CODE_RCTL, [0x35]=XKB_CODE_KPDV,
        [0x37]=XKB_CODE_PRSC, [0x38]=XKB_CODE_RALT, [0x47]=XKB_CODE_HOME,
        [0x48]=XKB_CODE_UP, [0x49]=XKB_CODE_PGUP, [0x4b]=XKB_CODE_LEFT,
        [0x4d]=XKB_CODE_RGHT, [0x4f]=XKB_CODE_END, [0x50]=XKB_CODE_DOWN,
        [0x51]=XKB_CODE_PGDN, [0x52]=XKB_CODE_INS, [0x53]=XKB_CODE_DELE,
        [0x5b]=XKB_CODE_LWIN, [0x5c]=XKB_CODE_RWIN, [0x5d]=XKB_CODE_COMP,
    };
    static const int button_map[] = {1, 3, 2};
    struct os_keyboard_event k;
    struct os_mouse_event m;
    for (int i = 0; i < 64 && os_keyboard_poll(&k) == 1; i++) {
        if (!k.scancode || k.scancode >= 128)
            continue;
        int code = k.extended ? extended[k.scancode] : k.scancode + 8;
        if (code == XKB_CODE_FK12 && k.pressed) {
            GiveUp(SIGTERM);
            return 0;
        }
        if (code)
            QueueKeyboardEvents(keyboard, k.pressed ? KeyPress : KeyRelease, code);
    }
    for (int i = 0; i < 64 && os_mouse_poll(&m) == 1; i++) {
        if (m.dx || m.dy) {
            valuator_mask_set(motion, 0, m.dx);
            valuator_mask_set(motion, 1, m.dy);
            QueuePointerEvents(mouse, MotionNotify, 0, POINTER_RELATIVE, motion);
        }
        for (int b = 0; b < 3; b++)
            if ((buttons ^ m.buttons) & (1 << b))
                QueuePointerEvents(mouse, (m.buttons & (1 << b)) ?
                    ButtonPress : ButtonRelease, button_map[b], 0, NULL);
        buttons = m.buttons;
    }
    RegionPtr region = DamageRegion(damage);
    int n = RegionNumRects(region);
    if (n > 64)
        present(RegionExtents(region));
    else
        for (int i = 0; i < n; i++)
            present(RegionRects(region) + i);
    DamageEmpty(damage);
    return 16;
}

void fossa_start(DeviceIntPtr p, DeviceIntPtr k)
{
    ScreenPtr screen = screenInfo.screens[0];
    struct os_framebuffer_info fb;
    int zero = 0, one = 1;
    pixels = screen->GetScreenPixmap(screen);
    if (os_framebuffer_info(&fb) || screenInfo.numScreens != 1 ||
        fb.width != screen->width || fb.height != screen->height ||
        pixels->drawable.bitsPerPixel != 32 || screen->rootDepth != 24 ||
        fb.bits_per_pixel != 32 || fb.red_mask_shift != 16 ||
        fb.green_mask_shift != 8 || fb.blue_mask_shift ||
        fb.red_mask_size != 8 || fb.green_mask_size != 8 || fb.blue_mask_size != 8)
        FatalError("Fossa64: expected a matching XRGB8888 screen\n");
    motion = valuator_mask_new(2);
    mouse = p;
    keyboard = k;
    buttons = 0;
    damage = DamageCreate(NULL, NULL, DamageReportNone, TRUE, screen, NULL);
    if (!motion || !damage || ioctl(1, OS_TIOCSFB, &zero) ||
        ioctl(0, OS_TIOCSINPUT, &one))
        FatalError("Fossa64: cannot acquire console\n");
    DamageRegister(&pixels->drawable, damage);
    BoxRec full = {0, 0, screen->width, screen->height};
    present(&full);
    timer = TimerSet(NULL, 0, 16, tick, NULL);
    if (!timer)
        FatalError("Fossa64: cannot schedule input\n");
    ErrorF("X.Org Fossa64 %dx%d (F12 exits)\n", screen->width, screen->height);
}

void fossa_stop(void)
{
    int zero = 0, one = 1;
    TimerFree(timer);
    DamageDestroy(damage);
    valuator_mask_free(&motion);
    ioctl(0, OS_TIOCSINPUT, &zero);
    ioctl(1, OS_TIOCSFB, &one);
}
