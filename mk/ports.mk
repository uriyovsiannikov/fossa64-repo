LIBZ_BUILD_DIR ?= $(BUILD_DIR)/libz
LIBFONTENC_BUILD_DIR ?= $(BUILD_DIR)/libfontenc
LIBXFONT_BUILD_DIR ?= $(BUILD_DIR)/libxfont
TINYX_BUILD_DIR ?= $(BUILD_DIR)/tinyx/target
TINYX_SOURCE_DIR ?= $(BUILD_DIR)/tinyx/source
TINYX_BINARY := $(TINYX_BUILD_DIR)/kdrive/fossa64/X
LIBZ_ARCHIVE := $(LIBZ_BUILD_DIR)/libz.a
LIBFONTENC_ARCHIVE := $(LIBFONTENC_BUILD_DIR)/libfontenc.a
LIBXFONT_ARCHIVE := $(LIBXFONT_BUILD_DIR)/libXfont.a
USER_ASFLAGS := -m64 -ffreestanding -fno-pic -fno-pie -mno-red-zone

X11_PREFIX ?= $(BUILD_DIR)/x11/prefix

# Reuse the existing PNG/FreeType recipe without building X11 applications.
$(X11_PREFIX)/lib/libfreetype.a: $(LIBC_ARCHIVE) $(LIBZ_ARCHIVE) \
		builders/build_feh.sh
	sh builders/build_feh.sh font-libraries

$(X11_PREFIX)/lib/libX11.a: $(LIBC_ARCHIVE) $(LIBZ_ARCHIVE) builders/build_x11_apps.sh
	sh builders/build_x11_apps.sh libraries

# PNG and JPEG from the existing static image recipe.
$(X11_PREFIX)/lib/libjpeg.a: $(LIBC_ARCHIVE) $(LIBZ_ARCHIVE) builders/build_feh.sh
	sh builders/build_feh.sh image-libraries

$(BUILD_DIR)/coreutils/fetch.o: ports/fetch/fetch.c $(LIBC_ARCHIVE) mk/ports.mk
	mkdir -p $(@D)
	$(CC) $(LIBC_CFLAGS) -c $< -o $@

$(BUILD_DIR)/coreutils/fetch.elf: $(BUILD_DIR)/coreutils/fetch.o $(DYNAMIC_CRT) $(SHARED_LIBC) mk/ports.mk
	$(CC) $(DYNAMIC_FLAGS) $(DYNAMIC_CRT) $(BUILD_DIR)/coreutils/fetch.o $(SHARED_LIBC) -lgcc -o $@

$(BUILD_DIR)/pkg/hello-system-stage/usr/bin/hello: ports/hello/hello.c \
		$(DYNAMIC_CRT) $(SHARED_LIBC)
	mkdir -p $(@D)
	$(CC) $(LIBC_CFLAGS) -c $< -o $(BUILD_DIR)/pkg/hello.o
	$(CC) $(DYNAMIC_FLAGS) $(DYNAMIC_CRT) \
		$(BUILD_DIR)/pkg/hello.o $(SHARED_LIBC) -o $@

$(ARCHIVES)/hello-1.0.0.spkg: $(BUILD_DIR)/pkg/hello-system-stage/usr/bin/hello \
		$(BUILD_DIR)/pkg/pkg-build
	$(BUILD_DIR)/pkg/pkg-build hello 1.0.0 $(BUILD_DIR)/pkg/hello-system-stage $@ \
		'Hello program for Fossa64'

# X11, NetSurf and Doom builds belong to package targets, not the base root graph.
# Doom (doomgeneric) with the X11 back-end from fossa64/.
DOOM_DIR := ports/doom
DOOM_BUILD_DIR := $(BUILD_DIR)/doom
DOOM_RESX ?= 320
DOOM_RESY ?= 200

DOOM_VENDOR_SOURCES := dummy am_map doomdef doomstat dstrings d_event d_items \
	d_iwad d_loop d_main d_mode d_net f_finale f_wipe g_game hu_lib hu_stuff \
	info i_cdmus i_endoom i_joystick i_scale i_sound i_system i_timer memio \
	m_argv m_bbox m_cheat m_config m_controls m_fixed m_menu m_misc m_random \
	p_ceilng p_doors p_enemy p_floor p_inter p_lights p_map p_maputl p_mobj \
	p_plats p_pspr p_saveg p_setup p_sight p_spec p_switch p_telept p_tick \
	p_user r_bsp r_data r_draw r_main r_plane r_segs r_sky r_things sha1 sounds \
	statdump st_lib st_stuff s_sound tables v_video wi_stuff w_checksum \
	w_file w_main w_wad z_zone w_file_stdc i_input i_video doomgeneric
DOOM_OBJECTS := $(addprefix $(DOOM_BUILD_DIR)/,$(addsuffix .o,$(DOOM_VENDOR_SOURCES))) \
	$(DOOM_BUILD_DIR)/doomgeneric_fossa64.o

# Upstream is C89-era code: keep its warnings visible but do not let them fail
# the build.  Doom prints floats through varargs, so SSE must stay enabled like
# the other X11 clients; only the kernel and the core libc are SSE-free.
DOOM_CFLAGS := $(filter-out -mno-sse -mno-sse2 -mno-mmx -msoft-float,$(LIBC_CFLAGS)) \
	-Wno-error -I$(DOOM_DIR)/doomgeneric -I$(X11_PREFIX)/include \
	-idirafter /usr/include -DFOSSA64 \
	-DDOOMGENERIC_RESX=$(DOOM_RESX) -DDOOMGENERIC_RESY=$(DOOM_RESY)

X11_DOOM_LIBS := $(X11_PREFIX)/lib/libX11.a $(X11_PREFIX)/lib/libxcb.a \
	$(X11_PREFIX)/lib/libXau.a

$(DOOM_BUILD_DIR):
	mkdir -p $@

# Never let -idirafter select host libc or X11 headers on a fresh parallel build.
$(DOOM_OBJECTS): $(LIBC_ARCHIVE) mk/ports.mk
$(DOOM_BUILD_DIR)/doomgeneric_fossa64.o: | $(BUILD_DIR)/x11/.apps-ready

$(DOOM_BUILD_DIR)/%.o: $(DOOM_DIR)/doomgeneric/%.c \
		$(wildcard $(DOOM_DIR)/doomgeneric/*.h) | $(DOOM_BUILD_DIR)
	$(CC) $(DOOM_CFLAGS) -c $< -o $@

$(DOOM_BUILD_DIR)/doomgeneric_fossa64.o: \
		$(DOOM_DIR)/fossa64/doomgeneric_fossa64.c \
		$(wildcard $(DOOM_DIR)/doomgeneric/*.h) | $(DOOM_BUILD_DIR)
	$(CC) $(DOOM_CFLAGS) -c $< -o $@

# The X11 client libraries come from the shared X11 build prefix.
$(BUILD_DIR)/doom/doom: $(DOOM_OBJECTS) $(DYNAMIC_CRT) $(SHARED_LIBC) \
		$(BUILD_DIR)/x11/.apps-ready
	$(CC) $(DYNAMIC_EXEC_FLAGS) $(DYNAMIC_CRT) $(DOOM_OBJECTS) \
		-Wl,--start-group $(SHARED_LIBC) $(X11_DOOM_LIBS) -lgcc -Wl,--end-group -o $@

LIBZ_SOURCES := gzlib gzread gzclose compress uncompr adler32 crc32 deflate trees inflate inffast inftrees zutil
LIBZ_OBJECTS := $(addprefix $(LIBZ_BUILD_DIR)/,$(addsuffix .o,$(LIBZ_SOURCES)))

$(LIBZ_BUILD_DIR):
	mkdir -p $@

$(LIBZ_BUILD_DIR)/%.o: ports/twm/deps/libz/%.c $(wildcard ports/twm/deps/libz/*.h) \
		$(wildcard $(SYSROOT)/include/*.h $(SYSROOT)/include/sys/*.h) mk/sdk.mk $(LIBC_ARCHIVE) | $(LIBZ_BUILD_DIR)
	$(CC) $(LIBC_CFLAGS) -DDYNAMIC_CRC_TABLE -DNO_GZCOMPRESS -DZ_HAVE_UNISTD_H \
		-Iports/twm/deps/libz -c $< -o $@

$(LIBZ_ARCHIVE): $(LIBZ_OBJECTS)
	ar rcs $@ $^

LIBFONTENC_CPPFLAGS := -D_POSIX_C_SOURCE=200809L -nostdinc -I$(abspath $(SYSROOT)/include) \
	-I$(abspath ports/twm/tinyx/include) -I$(abspath ports/twm/deps/libfontenc/include) \
	-isystem $(shell $(CC) -print-file-name=include) -idirafter /usr/include \
	-DFONT_ENCODINGS_DIRECTORY=\"/usr/share/fonts/encodings\"
LIBFONTENC_CFLAGS := -std=c11 -O2 -ffreestanding -fno-builtin \
	-fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone -Wall -Wextra
LIBFONTENC_OBJECTS := $(addprefix $(LIBFONTENC_BUILD_DIR)/,fontenc.o encparse.o reallocarray.o)
LIBFONTENC_PKGCONFIG := $(LIBFONTENC_BUILD_DIR)/pkgconfig
LIBFONTENC_PC := $(LIBFONTENC_PKGCONFIG)/fontenc.pc
XORGPROTO_BUILD_DIR := $(BUILD_DIR)/x11/xorgproto
XORGPROTO_ARCHIVE := $(XORGPROTO_BUILD_DIR)/download/xorgproto-2024.1.tar.xz
XORGPROTO_SOURCE_DIR := $(XORGPROTO_BUILD_DIR)/source
XORGPROTO_CONFIG_DIR := $(XORGPROTO_BUILD_DIR)/build
XORGPROTO_INSTALL_STAMP := $(XORGPROTO_BUILD_DIR)/.installed
XORGPROTO_SHA256 := 372225fd40815b8423547f5d890c5debc72e88b91088fbfb13158c20495ccb59
MESON ?= meson

$(LIBFONTENC_BUILD_DIR):
	mkdir -p $@

$(LIBFONTENC_BUILD_DIR)/%.o: ports/twm/deps/libfontenc/src/%.c \
		$(wildcard ports/twm/deps/libfontenc/src/*.h) \
		$(wildcard ports/twm/deps/libfontenc/include/X11/fonts/*.h) | $(LIBFONTENC_BUILD_DIR)
	$(CC) $(LIBFONTENC_CPPFLAGS) $(LIBFONTENC_CFLAGS) -c $< -o $@

$(LIBFONTENC_ARCHIVE): $(LIBFONTENC_OBJECTS)
	ar rcs $@ $^

# libXfont's configure checks libfontenc with pkg-config. Publish metadata for
# the target archive built here instead of requiring a host development package.
$(LIBFONTENC_PC): $(LIBFONTENC_ARCHIVE)
	mkdir -p $(LIBFONTENC_PKGCONFIG)
	printf '%s\n' \
		'prefix=$(abspath $(LIBFONTENC_BUILD_DIR))' \
		'exec_prefix=$${prefix}' \
		'libdir=$${prefix}' \
		'includedir=$(abspath ports/twm/deps/libfontenc/include)' \
		'' \
		'Name: fontenc' \
		'Description: X11 font encoding library for Fossa64' \
		'Version: 1.1.8' \
		'Libs: $${libdir}/libfontenc.a' \
		'Cflags: -I$${includedir}' > $@

$(XORGPROTO_ARCHIVE):
	mkdir -p $(@D)
	curl --fail --location --silent --show-error \
		https://xorg.freedesktop.org/archive/individual/proto/xorgproto-2024.1.tar.xz \
		-o $@.tmp
	printf '%s  %s\n' $(XORGPROTO_SHA256) $@.tmp | sha256sum -c -
	mv $@.tmp $@

$(XORGPROTO_INSTALL_STAMP): $(XORGPROTO_ARCHIVE)
	mkdir -p $(XORGPROTO_SOURCE_DIR)
	printf '%s  %s\n' $(XORGPROTO_SHA256) $(XORGPROTO_ARCHIVE) | sha256sum -c -
	tar -xf $(XORGPROTO_ARCHIVE) -C $(XORGPROTO_SOURCE_DIR) --strip-components=1
	if test -f $(XORGPROTO_CONFIG_DIR)/build.ninja; then \
		$(MESON) setup --reconfigure $(XORGPROTO_CONFIG_DIR) $(XORGPROTO_SOURCE_DIR) \
			--prefix=$(abspath $(X11_PREFIX)) --buildtype=release -Dlegacy=true; \
	else \
		$(MESON) setup $(XORGPROTO_CONFIG_DIR) $(XORGPROTO_SOURCE_DIR) \
			--prefix=$(abspath $(X11_PREFIX)) --buildtype=release -Dlegacy=true; \
	fi
	$(MESON) install -C $(XORGPROTO_CONFIG_DIR)
	touch $@

LIBXFONT_CPPFLAGS := -nostdinc -I$(abspath $(SYSROOT)/include) \
	-I$(abspath ports/twm/deps/libz) -I$(abspath ports/twm/tinyx/include) \
	-I$(abspath ports/twm/deps/libxfont/include) \
	-isystem $(shell $(CC) -print-file-name=include) \
	-idirafter /usr/include -DFOSSA64
LIBXFONT_CFLAGS := -std=c11 -O2 -ffreestanding -fno-builtin \
	-fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone -mno-mmx \
	-msse2 -mfpmath=sse -Wall -Wextra

$(LIBXFONT_BUILD_DIR):
	mkdir -p $@

# libXfont needs the Xtrans headers and pkg-config file before client builds.
XTRANS_PC := $(X11_PREFIX)/share/pkgconfig/xtrans.pc
$(X11_PREFIX)/lib/libX11.a: $(XTRANS_PC)
$(XTRANS_PC): ports/twm/deps/libxtrans/configure $(XORGPROTO_INSTALL_STAMP)
	mkdir -p $(BUILD_DIR)/x11/libxtrans
	cd $(BUILD_DIR)/x11/libxtrans && \
		$(abspath $<) --host=x86_64-elf --prefix=$(abspath $(X11_PREFIX)) --disable-tcp-transport
	$(MAKE) -C $(BUILD_DIR)/x11/libxtrans install ACLOCAL=true AUTOMAKE=true AUTOCONF=true AUTOHEADER=true
	test -f $@

$(LIBXFONT_ARCHIVE): $(XTRANS_PC) $(LIBZ_ARCHIVE) $(LIBFONTENC_ARCHIVE) $(LIBFONTENC_PC) \
		ports/twm/deps/libxfont/configure ports/twm/deps/libxfont/configure.ac \
		$(wildcard ports/twm/deps/libxfont/src/*.[ch]) \
		$(wildcard ports/twm/deps/libxfont/src/*/*.[ch]) \
		$(wildcard ports/twm/deps/libxfont/include/X11/fonts/*.h) | $(LIBXFONT_BUILD_DIR)
	cd $(LIBXFONT_BUILD_DIR) && \
		ac_cv_func_readlink=no ac_cv_lib_z_inflateInit2_=yes \
		ac_cv_lib_m_hypot=yes \
		CPPFLAGS='$(LIBXFONT_CPPFLAGS)' CFLAGS='$(LIBXFONT_CFLAGS)' \
		PKG_CONFIG_PATH=$(abspath $(LIBFONTENC_PKGCONFIG)):$(abspath $(X11_PREFIX)/share/pkgconfig):/usr/lib64/pkgconfig:/usr/share/pkgconfig \
		$(abspath ports/twm/deps/libxfont/configure) --host=x86_64-elf \
		--disable-freetype --disable-fc --enable-bdfformat \
		--disable-shared --enable-static
	$(MAKE) -C $(LIBXFONT_BUILD_DIR) ACLOCAL=true AUTOMAKE=true \
		AUTOCONF=true AUTOHEADER=true
	cp $(LIBXFONT_BUILD_DIR)/src/.libs/libXfont.a $@

TINYX_CPPFLAGS := -nostdinc -I$(abspath $(OS)/src/include) \
	-I$(abspath $(SYSROOT)/include) -I$(abspath ports/twm/deps/libz) \
	-I$(abspath ports/twm/deps/libfontenc/include) -I$(abspath ports/twm/deps/libxfont/include) \
	-I$(abspath $(TINYX_SOURCE_DIR)/include) \
	-I$(abspath $(TINYX_BUILD_DIR)/include) \
	-isystem $(shell $(CC) -print-file-name=include) -idirafter /usr/include \
	-DFOSSA64
TINYX_CFLAGS := -std=gnu11 -O2 -ffreestanding -fno-builtin \
	-fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone \
	-msse2 -mfpmath=sse -Wno-unused-parameter
TINYX_FONT_LIBS := -Wl,--start-group $(abspath $(LIBXFONT_ARCHIVE)) \
	$(abspath $(LIBFONTENC_ARCHIVE)) $(abspath $(LIBZ_ARCHIVE)) \
	$(abspath $(SHARED_LIBC)) -Wl,--end-group
TINYX_SOURCES := $(shell find ports/twm/tinyx -type f ! -path '*/.git/*' -print)

# Configure only when sources or the build configuration change. Runtime
# archives are link inputs; changing libc must not regenerate the source tree.
TINYX_CONFIG_STAMP := $(TINYX_BUILD_DIR)/.fossa64-configured
$(TINYX_CONFIG_STAMP): $(TINYX_SOURCES) mk/ports.mk mk/sdk.mk \
        $(wildcard $(SYSROOT)/include/*.h $(SYSROOT)/include/sys/*.h) \
        $(wildcard $(OS)/src/include/abi/*.h) \
		$(XORGPROTO_INSTALL_STAMP) | $(LIBXFONT_ARCHIVE) \
        $(SHARED_LIBC) $(DYNAMIC_CRT)
	mkdir -p $(TINYX_SOURCE_DIR) $(TINYX_BUILD_DIR)
	tar --exclude=.git -cf - -C ports/twm/tinyx . | tar -xf - -C $(TINYX_SOURCE_DIR)
	find $(TINYX_SOURCE_DIR) -name Makefile.am -exec touch {} +
	touch $(TINYX_SOURCE_DIR)/configure.ac
	cd $(TINYX_SOURCE_DIR) && autoreconf -fi
	cd $(TINYX_BUILD_DIR) && \
		FOSSA64_LIBS='$(TINYX_FONT_LIBS)' \
		FOSSA64_CRT0='$(abspath $(DYNAMIC_CRT))' \
		FOSSA64_LDFLAGS='$(DYNAMIC_EXEC_FLAGS)' \
		CPPFLAGS='$(TINYX_CPPFLAGS)' CFLAGS='$(TINYX_CFLAGS)' \
		PKG_CONFIG_PATH='$(abspath $(LIBXFONT_BUILD_DIR)):$(abspath $(LIBFONTENC_PKGCONFIG)):$(abspath $(X11_PREFIX)/share/pkgconfig)'$${PKG_CONFIG_PATH:+:"$$PKG_CONFIG_PATH"} \
		ac_cv_func_readlink=no \
		ac_cv_lib_z_inflateInit2_=yes ac_cv_lib_m_hypot=yes \
		$(abspath $(TINYX_SOURCE_DIR))/configure --host=x86_64-elf \
		--enable-kdrive --enable-xfossa64 \
				--with-fontdir=/usr/share/fonts \
		--with-default-font-path=built-ins,/usr/share/fonts/misc
	touch $@

$(TINYX_BINARY): $(TINYX_CONFIG_STAMP) $(SHARED_LIBC) $(LIBZ_ARCHIVE) \
        $(LIBFONTENC_ARCHIVE) $(LIBXFONT_ARCHIVE) $(DYNAMIC_CRT)
	$(MAKE) -C $(TINYX_BUILD_DIR)
	test -x "$@"

$(TINYX_BINARY): | $(BUILD_DIR)

$(BUILD_DIR)/startx.o: ports/twm/startx/startx.c \
		$(OS)/src/include/abi/ioctl.h $(LIBC_ARCHIVE) | $(BUILD_DIR)
	$(CC) $(LIBC_CFLAGS) -c $< -o $@

$(BUILD_DIR)/startx.elf: $(BUILD_DIR)/startx.o $(DYNAMIC_CRT) $(SHARED_LIBC)
	$(CC) $(DYNAMIC_FLAGS) $(DYNAMIC_CRT) \
		$(BUILD_DIR)/startx.o $(SHARED_LIBC) -o $@

.PHONY: $(BUILD_DIR)/x11/.apps-ready
$(BUILD_DIR)/x11/.apps-ready: $(TINYX_BINARY) $(LIBC_ARCHIVE) $(LIBZ_ARCHIVE) \
		$(LIBFONTENC_ARCHIVE) $(LIBXFONT_ARCHIVE) $(NCURSES_ARCHIVE)
	sh builders/build_x11_if_needed.sh

.PHONY: $(BUILD_DIR)/netsurf/.ready
$(BUILD_DIR)/netsurf/.ready: $(BUILD_DIR)/x11/.apps-ready $(SHARED_LIBC) $(DYNAMIC_CRT)
	sh builders/build_netsurf.sh

# Desktop applications are built on demand as packages. The root image does
# not depend on these targets, so none of their binaries or resources ship in
# the base system.
XORG_BINS := $(BUILD_DIR)/x11/.apps-ready $(TINYX_BINARY) $(BUILD_DIR)/startx.elf
XORG_FONTS := $(wildcard ports/twm/fonts/truetype/liberation/*)
XORG_STAGE := $(BUILD_DIR)/pkg/xorg-stage
NETSURF_STAGE := $(BUILD_DIR)/pkg/netsurf-stage
DOOM_STAGE := $(BUILD_DIR)/pkg/doom-stage

$(BUILD_DIR)/pkg/xorg-stage.ready: $(XORG_BINS) $(XORG_FONTS) \
		ports/twm/fonts/gallant.bdf \
		ports/twm/fonts/fonts.dir \
		ports/twm/startx/system.twmrc \
		ports/twm/feh/share/fonts/yudit.ttf \
		ports/twm/feh/share/fonts/NotoSans-Medium.ttf \
		ports/twm/feh/share/images/feh.png \
		ports/twm/startx/background.jpg
	rm -rf $(XORG_STAGE)
	mkdir -p $(XORG_STAGE)/usr/bin $(XORG_STAGE)/usr/etc \
		$(XORG_STAGE)/usr/share/fonts/misc \
		$(XORG_STAGE)/usr/share/fonts/truetype/liberation \
		$(XORG_STAGE)/usr/share/feh/fonts $(XORG_STAGE)/usr/share/feh/images \
		$(XORG_STAGE)/usr/share/xorg
	cp $(TINYX_BINARY) $(XORG_STAGE)/usr/bin/X
	cp $(BUILD_DIR)/startx.elf $(XORG_STAGE)/usr/bin/startx
	cp $(BUILD_DIR)/x11/twm/src/twm $(XORG_STAGE)/usr/bin/twm
	cp $(BUILD_DIR)/x11/xterm/xterm $(XORG_STAGE)/usr/bin/xterm
	cp $(BUILD_DIR)/x11/feh/src/feh $(XORG_STAGE)/usr/bin/feh
	cp ports/twm/startx/system.twmrc $(XORG_STAGE)/usr/etc/twmrc
	cp ports/twm/fonts/gallant.bdf ports/twm/fonts/fonts.dir $(XORG_STAGE)/usr/share/fonts/misc/
	cp $(XORG_FONTS) $(XORG_STAGE)/usr/share/fonts/truetype/liberation/
	cp ports/twm/feh/share/fonts/yudit.ttf ports/twm/feh/share/fonts/NotoSans-Medium.ttf $(XORG_STAGE)/usr/share/feh/fonts/
	cp ports/twm/feh/share/images/feh.png $(XORG_STAGE)/usr/share/feh/images/
	cp ports/twm/startx/background.jpg $(XORG_STAGE)/usr/share/xorg/background.jpg
	touch $@

TWM_PACKAGE := $(ARCHIVES)/twm-1.0.2.spkg
$(TWM_PACKAGE): $(BUILD_DIR)/pkg/xorg-stage.ready $(BUILD_DIR)/pkg/pkg-build
	mkdir -p $(@D)
	$(BUILD_DIR)/pkg/pkg-build twm 1.0.2 $(XORG_STAGE) $@ 'TinyX desktop with twm, X11 clients and fonts'

X11_CLIENT_PREFIX := $(BUILD_DIR)/x11/prefix
X11_CLIENT_CFLAGS := -std=c11 -O2 -ffreestanding -fno-builtin -fno-strict-aliasing \
	-fno-stack-protector -fno-pic -fno-pie -m64 -mno-red-zone -DFOSSA64 \
	-nostdinc -I$(SYSROOT)/include -I$(X11_CLIENT_PREFIX)/include \
	-I$(BUILD_DIR)/x11/libX11/include \
	-isystem $(shell $(CC) -print-file-name=include) -idirafter /usr/include
X11_CLIENT_LIBS := -lXaw7 -lXpm -lXmu -lXt -lSM -lICE -lXext -lX11 -lxcb -lXau
X11_CLIENT_SOURCE := ports

$(BUILD_DIR)/x11/clients/xeyes: private CLIENT_FLAGS := -DPACKAGE_STRING='"xeyes 1.3.1"'
$(BUILD_DIR)/x11/clients/xeyes: private CLIENT_LIBS := -lXi -lXfixes
$(BUILD_DIR)/x11/clients/xeyes: $(wildcard $(X11_CLIENT_SOURCE)/xeyes/*.[ch] $(X11_CLIENT_SOURCE)/xeyes/*.bit)
$(BUILD_DIR)/x11/clients/xclock: private CLIENT_FLAGS := -DNO_I18N -DHAVE_GETPID -DPACKAGE_STRING='"xclock 1.2.0"'
$(BUILD_DIR)/x11/clients/xclock: $(wildcard $(X11_CLIENT_SOURCE)/xclock/*.[ch] $(X11_CLIENT_SOURCE)/xclock/*.bit)

$(addprefix $(BUILD_DIR)/x11/clients/,xeyes xclock): $(BUILD_DIR)/x11/.apps-ready \
		$(SHARED_LIBC) $(DYNAMIC_CRT) mk/ports.mk
	mkdir -p $(@D)
	$(CC) $(X11_CLIENT_CFLAGS) $(CLIENT_FLAGS) $(filter %.c,$^) \
		$(DYNAMIC_EXEC_FLAGS) $(DYNAMIC_CRT) -L$(X11_CLIENT_PREFIX)/lib \
		-Wl,--start-group $(CLIENT_LIBS) $(X11_CLIENT_LIBS) $(X11_CLIENT_PREFIX)/lib/libi18n.a \
		$(SHARED_LIBC) -Wl,--end-group -lgcc -o $@

define X11_CLIENT_PACKAGE
$(ARCHIVES)/$(1)-$(2).spkg: $(BUILD_DIR)/x11/clients/$(1) \
		$(X11_CLIENT_SOURCE)/$(1)/COPYING $(BUILD_DIR)/pkg/pkg-build
	install -D -m 755 $$< $(BUILD_DIR)/pkg/$(1)-stage/usr/bin/$(1)
	install -D -m 644 $(X11_CLIENT_SOURCE)/$(1)/COPYING \
		$(BUILD_DIR)/pkg/$(1)-stage/usr/share/licenses/$(1)/COPYING
	$(BUILD_DIR)/pkg/pkg-build $(1) $(2) $(BUILD_DIR)/pkg/$(1)-stage $$@ '$(3)'
endef

$(eval $(call X11_CLIENT_PACKAGE,xeyes,1.3.1,X11 eyes that follow the pointer))
$(eval $(call X11_CLIENT_PACKAGE,xclock,1.2.0,Analog and digital clock for X11))

FETCH_STAGE := $(BUILD_DIR)/fetch/stage
$(ARCHIVES)/fetch-1.0.0.spkg: $(BUILD_DIR)/coreutils/fetch.elf \
		mk/ports.mk $(BUILD_DIR)/pkg/pkg-build
	rm -rf $(FETCH_STAGE)
	install -D -m 755 $(BUILD_DIR)/coreutils/fetch.elf $(FETCH_STAGE)/usr/bin/fetch
	$(BUILD_DIR)/pkg/pkg-build fetch 1.0.0 $(FETCH_STAGE) $@ 'Fossa64 system information command'

NANO_DIR := ports/nano
NANO_STAGE := $(BUILD_DIR)/nano/stage
NANO_NCURSES_COPYING := $(NCURSES_LICENSE)
NANO_SOURCES := $(shell find $(NANO_DIR)/upstream/src -type f ! -path '*/.git/*'; find $(NANO_DIR)/upstream -maxdepth 1 -type f ! -path '*/.git/*')

$(BUILD_DIR)/nano/nano: $(NANO_SOURCES) $(NANO_DIR)/build.sh $(NCURSES_ARCHIVE) \
		$(SHARED_LIBC) $(DYNAMIC_CRT)
	sh $(NANO_DIR)/build.sh

$(ARCHIVES)/nano-9.3.1.spkg: $(BUILD_DIR)/nano/nano \
		$(NANO_DIR)/upstream/README.md $(NANO_DIR)/GPL-3.0.txt $(NANO_NCURSES_COPYING) \
		$(BUILD_DIR)/pkg/pkg-build
	rm -rf $(NANO_STAGE)
	install -D -m 755 $(BUILD_DIR)/nano/nano $(NANO_STAGE)/usr/bin/nano
	install -D -m 644 $(NANO_DIR)/GPL-3.0.txt $(NANO_STAGE)/usr/share/licenses/nano/GPL-3.0.txt
	install -D -m 644 $(NANO_NCURSES_COPYING) $(NANO_STAGE)/usr/share/licenses/nano/ncurses-COPYING
	install -D -m 644 $(NANO_DIR)/upstream/README.md $(NANO_STAGE)/usr/share/doc/nano/README.md
	$(BUILD_DIR)/pkg/pkg-build nano 9.3.1 $(NANO_STAGE) $@ 'GNU nano text editor for Fossa64'

HTOP_DIR := ports/htop
HTOP_STAGE := $(BUILD_DIR)/htop/stage
HTOP_NCURSES_COPYING := $(NCURSES_LICENSE)
HTOP_SOURCES := $(wildcard $(HTOP_DIR)/upstream/*.[ch] \
	$(HTOP_DIR)/upstream/generic/*.[ch] $(HTOP_DIR)/upstream/unsupported/*.[ch] \
	$(HTOP_DIR)/fossa64/*.[ch]) $(HTOP_DIR)/upstream/Makefile.am

$(BUILD_DIR)/htop/htop: $(HTOP_SOURCES) $(HTOP_DIR)/build.sh $(NCURSES_ARCHIVE) \
		$(SHARED_LIBC) $(DYNAMIC_CRT) \
		$(OS)/src/include/abi/process_info.h $(OS)/src/include/abi/syscall.h
	sh $(HTOP_DIR)/build.sh

$(ARCHIVES)/htop-3.5.3.1.spkg: $(BUILD_DIR)/htop/htop \
		$(HTOP_DIR)/README.md $(HTOP_DIR)/upstream/COPYING \
		$(HTOP_NCURSES_COPYING) $(BUILD_DIR)/pkg/pkg-build
	rm -rf $(HTOP_STAGE)
	install -D -m 755 $(BUILD_DIR)/htop/htop $(HTOP_STAGE)/usr/bin/htop
	install -D -m 644 $(HTOP_DIR)/upstream/COPYING $(HTOP_STAGE)/usr/share/licenses/htop/COPYING
	install -D -m 644 $(HTOP_NCURSES_COPYING) $(HTOP_STAGE)/usr/share/licenses/htop/ncurses-COPYING
	install -D -m 644 $(HTOP_DIR)/README.md $(HTOP_STAGE)/usr/share/doc/htop/README.md
	$(BUILD_DIR)/pkg/pkg-build htop 3.5.3.1 $(HTOP_STAGE) $@ 'Interactive process viewer for Fossa64'

QUAKE_DIR := ports/quake
QUAKE_BUILD := $(BUILD_DIR)/quake
QUAKE_STAGE := $(QUAKE_BUILD)/stage
QUAKE_ENGINE := $(wildcard $(QUAKE_DIR)/WinQuake/*.c)
QUAKE_PORT := $(wildcard $(QUAKE_DIR)/fossa64/*.c)
QUAKE_HEADERS := $(wildcard $(QUAKE_DIR)/WinQuake/*.h $(QUAKE_DIR)/fossa64/*.h) \
	$(QUAKE_DIR)/WinQuake/progdefs.q1
QUAKE_OBJECTS := $(addprefix $(QUAKE_BUILD)/,$(notdir $(QUAKE_ENGINE:.c=.o) $(QUAKE_PORT:.c=.o)))
QUAKE_CFLAGS := $(X11_CLIENT_CFLAGS) -std=gnu11 -fcommon -Dstricmp=strcasecmp \
	-I$(QUAKE_DIR)/WinQuake -I$(QUAKE_DIR)/fossa64

$(QUAKE_BUILD)/%.o: $(QUAKE_DIR)/WinQuake/%.c $(QUAKE_HEADERS) mk/ports.mk
	mkdir -p $(@D)
	$(CC) $(QUAKE_CFLAGS) -include format.h -c $< -o $@

$(QUAKE_BUILD)/%.o: $(QUAKE_DIR)/fossa64/%.c $(QUAKE_HEADERS) mk/ports.mk
	mkdir -p $(@D)
	$(CC) $(QUAKE_CFLAGS) -c $< -o $@

$(QUAKE_OBJECTS): $(LIBC_ARCHIVE)
$(QUAKE_BUILD)/vid_x11.o: | $(BUILD_DIR)/x11/.apps-ready

$(QUAKE_BUILD)/quake: $(QUAKE_OBJECTS) $(BUILD_DIR)/x11/.apps-ready \
		$(SHARED_LIBC) $(DYNAMIC_CRT)
	$(CC) $(DYNAMIC_EXEC_FLAGS) $(DYNAMIC_CRT) $(QUAKE_OBJECTS) \
		-Wl,--start-group $(X11_DOOM_LIBS) $(X11_PREFIX)/lib/libi18n.a \
		$(SHARED_LIBC) -Wl,--end-group -lgcc -o $@

$(ARCHIVES)/quake-1.09.spkg: $(QUAKE_BUILD)/quake $(QUAKE_DIR)/COPYING \
		$(QUAKE_DIR)/README.md $(BUILD_DIR)/pkg/pkg-build
	install -D -m 755 $< $(QUAKE_STAGE)/usr/bin/quake
	install -D -m 644 $(QUAKE_DIR)/COPYING $(QUAKE_STAGE)/usr/share/licenses/quake/COPYING
	install -D -m 644 $(QUAKE_DIR)/README.md $(QUAKE_STAGE)/usr/share/doc/quake/README.md
	$(BUILD_DIR)/pkg/pkg-build quake 1.09 $(QUAKE_STAGE) $@ 'Quake software renderer for TinyX'

JAVAC ?= javac
JAR ?= jar
MINIJVM_DIR := ports/minijvm
MINIJVM_BUILD := $(BUILD_DIR)/minijvm
MINIJVM_STAGE := $(MINIJVM_BUILD)/stage
MINIJVM_SOURCES := $(shell find $(MINIJVM_DIR)/vendor $(MINIJVM_DIR)/fossa64 -type f)
MINIJVM_CLASSES := $(shell find $(MINIJVM_DIR)/classlib -type f)
MINIJVM_LWJGL_CLASSES := $(shell find $(MINIJVM_DIR)/lwjgl/java -type f)
MINIJVM_MESA_ARCHIVE := $(MINIJVM_BUILD)/mesa/MesaLib-7.8.2.tar.bz2
MINIJVM_MESA := $(MINIJVM_BUILD)/mesa/Mesa-7.8.2
MINIJVM_OSMESA := $(MINIJVM_MESA)/lib/libOSMesa.a

$(MINIJVM_MESA_ARCHIVE):
	mkdir -p $(@D)
	curl --fail --location --silent --show-error --max-time 120 \
		https://archive.mesa3d.org/older-versions/7.x/7.8.2/MesaLib-7.8.2.tar.bz2 -o $@.tmp
	printf '%s  %s\n' 505bf418dceba05837f4ea1b1972b9620c35f8cb94bc4d1e6d573c15f562576d $@.tmp | sha256sum -c -
	mv $@.tmp $@

$(MINIJVM_OSMESA): $(MINIJVM_MESA_ARCHIVE) $(MINIJVM_DIR)/fossa64/build-mesa.sh $(LIBC_ARCHIVE)
	+sh $(MINIJVM_DIR)/fossa64/build-mesa.sh $(abspath $<) $(abspath $(dir $<)) \
		$(abspath $(SYSROOT)/include) "$(CC)" "$(HOST_CC)"

$(MINIJVM_BUILD)/java: $(MINIJVM_SOURCES) $(SHARED_LIBC) $(BUILD_DIR)/x11/.apps-ready \
		$(MINIJVM_OSMESA) target-tls $(DYNAMIC_CRT)
	sh $(MINIJVM_DIR)/fossa64/build.sh $(MINIJVM_DIR) $(MINIJVM_BUILD) \
		$(CC) $(SHARED_LIBC) $(DYNAMIC_CRT) $(X11_PREFIX) $(MINIJVM_MESA) \
		$(MINIJVM_OSMESA) $(X11_DOOM_LIBS) $(X11_PREFIX)/lib/libi18n.a \
		$(X11_PREFIX)/lib/libpng16.a $(LIBZ_ARCHIVE) $(OS_BUILD)/mbedtls/libmbedcrypto.a

$(MINIJVM_BUILD)/minijvm_rt.jar: $(MINIJVM_CLASSES) $(MINIJVM_DIR)/fossa64/build-classlib.sh
	sh $(MINIJVM_DIR)/fossa64/build-classlib.sh $(MINIJVM_DIR)/classlib $@ $(JAVAC) $(JAR)

$(MINIJVM_BUILD)/lwjgl.jar: $(MINIJVM_LWJGL_CLASSES) $(MINIJVM_DIR)/fossa64/build-classlib.sh
	sh $(MINIJVM_DIR)/fossa64/build-classlib.sh $(MINIJVM_DIR)/lwjgl $@ $(JAVAC) $(JAR)

$(ARCHIVES)/minijvm-2021.12.4.spkg: $(MINIJVM_BUILD)/java \
		$(MINIJVM_BUILD)/minijvm_rt.jar $(MINIJVM_BUILD)/lwjgl.jar $(MINIJVM_DIR)/LICENSE \
		ports/twm/deps/libpng/LICENSE \
		$(MINIJVM_DIR)/licenses/mbedtls.Apache-2.0.txt $(BUILD_DIR)/pkg/pkg-build
	install -D -m 755 $< $(MINIJVM_STAGE)/usr/bin/java
	install -D -m 644 $(MINIJVM_BUILD)/minijvm_rt.jar $(MINIJVM_STAGE)/usr/share/minijvm/minijvm_rt.jar
	install -D -m 644 $(MINIJVM_BUILD)/lwjgl.jar $(MINIJVM_STAGE)/usr/share/minijvm/lwjgl.jar
	install -D -m 644 $(MINIJVM_DIR)/LICENSE $(MINIJVM_STAGE)/usr/share/licenses/minijvm/LICENSE
	install -D -m 644 $(MINIJVM_MESA)/docs/license.html $(MINIJVM_STAGE)/usr/share/licenses/minijvm/mesa.html
	install -D -m 644 ports/twm/deps/libpng/LICENSE $(MINIJVM_STAGE)/usr/share/licenses/minijvm/libpng.LICENSE
	install -D -m 644 $(MINIJVM_DIR)/licenses/mbedtls.Apache-2.0.txt $(MINIJVM_STAGE)/usr/share/licenses/minijvm/mbedtls.Apache-2.0.txt
	$(BUILD_DIR)/pkg/pkg-build minijvm 2021.12.4 $(MINIJVM_STAGE) $@ 'miniJVM with a Java 8 class library subset'

MINECRAFT_DIR := ports/minecraft
MINECRAFT_BUILD := $(BUILD_DIR)/minecraft
MINECRAFT_STAGE := $(MINECRAFT_BUILD)/stage
MINECRAFT_CLIENT_JAR ?= $(MINECRAFT_DIR)/client.jar
MINECRAFT_SUPPORT_JARS := \
	$(BUILD_DIR)/minecraft-package-input/lwjgl-2.9.0.jar \
	$(BUILD_DIR)/minecraft-package-input/lwjgl_util-2.9.0.jar \
	$(BUILD_DIR)/minecraft-package-input/jinput-2.0.5.jar \
	$(BUILD_DIR)/minecraft-package-input/jutils-1.0.0.jar

$(MINECRAFT_BUILD)/minecraft: $(MINECRAFT_DIR)/minecraft.c $(SHARED_LIBC) $(DYNAMIC_CRT)
	mkdir -p $(@D)
	$(CC) $(LIBC_CFLAGS) -c $< -o $(MINECRAFT_BUILD)/minecraft.o
	$(CC) $(DYNAMIC_FLAGS) $(DYNAMIC_CRT) $(MINECRAFT_BUILD)/minecraft.o $(SHARED_LIBC) -lgcc -o $@

$(MINECRAFT_BUILD)/compat.jar: $(MINECRAFT_DIR)/compat/ahy.java $(MINECRAFT_CLIENT_JAR)
	mkdir -p $(MINECRAFT_BUILD)/compat
	$(JAVAC) --release 8 -encoding UTF-8 -cp $(MINECRAFT_CLIENT_JAR) -d $(MINECRAFT_BUILD)/compat $<
	$(JAR) cf $@ -C $(MINECRAFT_BUILD)/compat .

$(ARCHIVES)/minecraft-1.0.0.spkg: $(MINECRAFT_BUILD)/minecraft $(MINECRAFT_BUILD)/compat.jar \
		$(MINECRAFT_DIR)/README.md $(MINECRAFT_CLIENT_JAR) $(MINECRAFT_SUPPORT_JARS) \
		$(BUILD_DIR)/pkg/pkg-build
	@test -f "$(MINECRAFT_CLIENT_JAR)" || { echo 'Minecraft 1.0.0 client JAR is missing; set MINECRAFT_CLIENT_JAR=...' >&2; exit 1; }
	install -D -m 755 $(MINECRAFT_BUILD)/minecraft $(MINECRAFT_STAGE)/usr/bin/minecraft
	install -D -m 644 $(MINECRAFT_BUILD)/compat.jar $(MINECRAFT_STAGE)/usr/share/minecraft/compat.jar
	install -D -m 644 $(MINECRAFT_CLIENT_JAR) $(MINECRAFT_STAGE)/usr/share/minecraft/client.jar
	install -D -m 644 $(BUILD_DIR)/minecraft-package-input/lwjgl-2.9.0.jar $(MINECRAFT_STAGE)/usr/share/minecraft/lwjgl-2.9.0.jar
	install -D -m 644 $(BUILD_DIR)/minecraft-package-input/lwjgl_util-2.9.0.jar $(MINECRAFT_STAGE)/usr/share/minecraft/lwjgl_util-2.9.0.jar
	install -D -m 644 $(BUILD_DIR)/minecraft-package-input/jinput-2.0.5.jar $(MINECRAFT_STAGE)/usr/share/minecraft/jinput-2.0.5.jar
	install -D -m 644 $(BUILD_DIR)/minecraft-package-input/jutils-1.0.0.jar $(MINECRAFT_STAGE)/usr/share/minecraft/jutils-1.0.0.jar
	install -D -m 644 $(MINECRAFT_DIR)/README.md $(MINECRAFT_STAGE)/usr/share/doc/minecraft/README.md
	$(BUILD_DIR)/pkg/pkg-build minecraft 1.0.0 $(MINECRAFT_STAGE) $@ 'Minecraft 1.0.0 client for Fossa64'

TCC_PACKAGE_DIR := ports/tcc
TCC_SOURCE := $(TCC_PACKAGE_DIR)/tinycc
TCC_PORT := $(TCC_PACKAGE_DIR)/fossa64
TCC_BUILD := $(BUILD_DIR)/tcc
TCC_STAGE := $(TCC_BUILD)/stage
TCC_HEADERS := $(shell find $(SYSROOT)/include -type f -name '*.h' 2>/dev/null)
TCC_BUILTIN_HEADERS := $(wildcard $(TCC_SOURCE)/include/*.h)
TCC_RUNTIME := $(addprefix $(TCC_BUILD)/,libtcc1.o va_list.o alloca86_64.o)
TCC_CFLAGS := -std=gnu11 -O2 -ffreestanding -fno-builtin -fno-stack-protector \
	-fno-pie -mno-red-zone -nostdinc -I$(SYSROOT)/include \
	-isystem $(shell $(CC) -print-file-name=include)

$(TCC_BUILD)/tcc: $(wildcard $(TCC_SOURCE)/*.[ch] $(TCC_SOURCE)/*.def) \
		$(TCC_PORT)/config.h $(TCC_HEADERS) $(SHARED_LIBC) \
		$(DYNAMIC_CRT) mk/ports.mk
	mkdir -p $(@D)
	$(CC) $(TCC_CFLAGS) -fPIC -I$(TCC_PORT) \
		$(DYNAMIC_FLAGS) $(DYNAMIC_CRT) \
		$(TCC_SOURCE)/tcc.c $(SHARED_LIBC) -lgcc -o $@

$(TCC_BUILD)/%.o: $(TCC_SOURCE)/lib/%.c mk/ports.mk $(LIBC_ARCHIVE)
	mkdir -p $(@D)
	$(CC) $(TCC_CFLAGS) -c $< -o $@

$(TCC_BUILD)/alloca86_64.o: $(TCC_SOURCE)/lib/alloca86_64.S
	mkdir -p $(@D)
	$(CC) $(USER_ASFLAGS) -c $< -o $@

$(TCC_BUILD)/libtcc1.a: $(TCC_RUNTIME)
	$(AR) rcs $@ $^

$(ARCHIVES)/tcc-0.9.27.spkg: $(TCC_BUILD)/tcc $(TCC_BUILD)/libtcc1.a \
		$(TCC_BUILTIN_HEADERS) $(TCC_PORT)/include/stdint.h $(TCC_HEADERS) $(OS)/src/include/abi/disk.h \
		$(TCC_SOURCE)/COPYING $(BUILD_DIR)/pkg/pkg-build
	rm -rf $(TCC_STAGE)
	install -D -m 755 $(TCC_BUILD)/tcc $(TCC_STAGE)/usr/bin/tcc
	install -D -m 644 $(LIBC_ARCHIVE) $(TCC_STAGE)/usr/lib/tcc/lib/libc.a
	install -D -m 644 $(TCC_BUILD)/libtcc1.a $(TCC_STAGE)/usr/lib/tcc/lib/libtcc1.a
	install -D -m 644 $(LIBC_BUILD_DIR)/crt1.o $(TCC_STAGE)/usr/lib/tcc/lib/crt0.o
	install -D -m 644 $(OS)/src/include/abi/disk.h $(TCC_STAGE)/usr/lib/tcc/include/abi/disk.h
	cp -R $(SYSROOT)/include/. $(TCC_STAGE)/usr/lib/tcc/include/
	install -m 644 $(TCC_BUILTIN_HEADERS) $(TCC_PORT)/include/stdint.h $(TCC_STAGE)/usr/lib/tcc/include/
	install -D -m 644 $(TCC_SOURCE)/COPYING $(TCC_STAGE)/usr/share/licenses/tcc/COPYING
	$(BUILD_DIR)/pkg/pkg-build tcc 0.9.27 $(TCC_STAGE) $@ 'Tiny C Compiler for Fossa64'

NETSURF_RESOURCES := adblock.css credits.html default.css internal.css \
	licence.html netsurf.png quirks.css welcome.html Messages
$(BUILD_DIR)/pkg/netsurf-stage.ready: $(BUILD_DIR)/netsurf/.ready \
		ports/netsurf/fossa64/Choices \
		ports/netsurf/netsurf/COPYING
	rm -rf $(NETSURF_STAGE)
	mkdir -p $(NETSURF_STAGE)/usr/bin $(NETSURF_STAGE)/usr/etc/netsurf \
		$(NETSURF_STAGE)/usr/share/netsurf
	cp $(BUILD_DIR)/netsurf/netsurf $(NETSURF_STAGE)/usr/bin/netsurf
	cp ports/netsurf/fossa64/Choices $(NETSURF_STAGE)/usr/etc/netsurf/Choices
	for resource in $(NETSURF_RESOURCES); do cp $(BUILD_DIR)/netsurf/resources/$$resource $(NETSURF_STAGE)/usr/share/netsurf/$$resource; done
	cp ports/netsurf/netsurf/COPYING $(NETSURF_STAGE)/usr/share/netsurf/COPYING
	touch $@

$(ARCHIVES)/netsurf-1.0.0.spkg: $(BUILD_DIR)/pkg/netsurf-stage.ready $(BUILD_DIR)/pkg/pkg-build
	$(BUILD_DIR)/pkg/pkg-build netsurf 1.0.0 $(NETSURF_STAGE) $@ 'NetSurf web browser for X11'

$(BUILD_DIR)/pkg/doom-stage.ready: $(BUILD_DIR)/doom/doom \
		ports/doom/doom1.wad
	rm -rf $(DOOM_STAGE)
	mkdir -p $(DOOM_STAGE)/usr/bin $(DOOM_STAGE)/usr/share/doom
	cp $(BUILD_DIR)/doom/doom $(DOOM_STAGE)/usr/bin/doom
	cp ports/doom/doom1.wad $(DOOM_STAGE)/usr/share/doom/doom.wad
	touch $@

$(ARCHIVES)/doom-1.0.0.spkg: $(BUILD_DIR)/pkg/doom-stage.ready $(BUILD_DIR)/pkg/pkg-build
	$(BUILD_DIR)/pkg/pkg-build doom 1.0.0 $(DOOM_STAGE) $@ 'Doom with shareware game data'

XMMS_DIR := ports/xmms
XMMS_BUILD := $(BUILD_DIR)/xmms
XMMS_STAGE := $(XMMS_BUILD)/stage
XMMS_SOURCES := $(shell find $(XMMS_DIR) -type f)

# The release includes these manuals. Avoid make's implicit makeinfo rule.
$(filter %.info,$(XMMS_SOURCES)): ;

$(XMMS_BUILD)/xmms: $(XMMS_SOURCES) $(SHARED_LIBC) $(LIBZ_ARCHIVE) \
		$(BUILD_DIR)/x11/.apps-ready $(DYNAMIC_CRT)
	python3 $(XMMS_DIR)/fossa64/build.py

$(XMMS_BUILD)/sources.tar.gz: $(XMMS_SOURCES)
	mkdir -p $(@D)
	tar -czf $@ -C $(dir $(XMMS_DIR)) xmms

$(ARCHIVES)/xmms-1.2.11.spkg: $(XMMS_BUILD)/xmms \
		$(XMMS_BUILD)/sources.tar.gz $(BUILD_DIR)/pkg/pkg-build
	install -D -m 755 $< $(XMMS_STAGE)/usr/bin/xmms
	strip --strip-debug $(XMMS_STAGE)/usr/bin/xmms
	install -D -m 644 $(XMMS_DIR)/README.md $(XMMS_STAGE)/usr/share/doc/xmms/README.md
	install -D -m 644 $(XMMS_DIR)/upstream/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/COPYING
	install -D -m 644 $(XMMS_DIR)/deps/glib-1.2.10/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/GLib.COPYING
	install -D -m 644 $(XMMS_DIR)/deps/gtk+-1.2.10/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/GTK.COPYING
	install -D -m 644 ports/twm/deps/libX11/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/libX11.COPYING
	install -D -m 644 ports/twm/deps/libXext/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/libXext.COPYING
	install -D -m 644 ports/twm/deps/libXau/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/libXau.COPYING
	install -D -m 644 ports/twm/deps/libxcb/COPYING $(XMMS_STAGE)/usr/share/licenses/xmms/libxcb.COPYING
	install -D -m 644 ports/twm/deps/libz/LICENSE $(XMMS_STAGE)/usr/share/licenses/xmms/libz.LICENSE
	install -D -m 644 $(XMMS_BUILD)/sources.tar.gz $(XMMS_STAGE)/usr/share/doc/xmms/sources.tar.gz
	$(BUILD_DIR)/pkg/pkg-build xmms 1.2.11 $(XMMS_STAGE) $@ 'XMMS music player with native HDA output and WAV/MP3 decoders'
