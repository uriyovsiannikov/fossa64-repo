AM_CPPFLAGS = \
	@KDRIVE_INCS@ \
	@KDRIVE_CFLAGS@ \
	-I$(abs_top_srcdir)/../../include

noinst_LIBRARIES = libfossa64.a
bin_PROGRAMS = X

libfossa64_a_SOURCES = fossa64.c fossa64.h
X_SOURCES = fossa64init.c
X_LDADD = @FOSSA64_CRT0@ libfossa64.a \
	@KDRIVE_LIBS@ @XSERVER_LIBS@
X_LDFLAGS = @FOSSA64_LDFLAGS@
X_DEPENDENCIES = @FOSSA64_CRT0@ libfossa64.a @KDRIVE_LIBS@ \
	$(filter %.a,@FOSSA64_LIBS@)
