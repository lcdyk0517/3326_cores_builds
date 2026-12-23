# Read after the upstream Makefile, which resets CFLAGS and LDFLAGS.
CFLAGS += $(SDK_CFLAGS)
LDFLAGS += $(SDK_LDFLAGS)
