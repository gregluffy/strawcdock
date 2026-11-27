WAYLAND_PROTOCOLS := $(shell pkg-config --variable=pkgdatadir wayland-protocols)
WAYLAND_SCANNER := $(shell pkg-config --variable=wayland_scanner wayland-scanner 2>/dev/null || echo wayland-scanner)

CFLAGS ?= -O2 -Wall -Wextra -Wno-unused-parameter
LDLIBS := $(shell pkg-config --libs wayland-client)
CPPFLAGS += $(shell pkg-config --cflags wayland-client) -Ibuild

PROTOCOLS := \
	protocols/cosmic-toplevel-info-unstable-v1.xml \
	protocols/cosmic-toplevel-management-unstable-v1.xml \
	protocols/cosmic-workspace-unstable-v1.xml \
	$(WAYLAND_PROTOCOLS)/staging/ext-foreign-toplevel-list/ext-foreign-toplevel-list-v1.xml \
	$(WAYLAND_PROTOCOLS)/staging/ext-workspace/ext-workspace-v1.xml \
	$(WAYLAND_PROTOCOLS)/unstable/xdg-output/xdg-output-unstable-v1.xml

NAMES := $(basename $(notdir $(PROTOCOLS)))
HEADERS := $(NAMES:%=build/%-client-protocol.h)
SOURCES := $(NAMES:%=build/%-protocol.c)

all: build/strawc-cosmic

vpath %.xml protocols $(sort $(dir $(filter-out protocols/%,$(PROTOCOLS))))

build/%-client-protocol.h: %.xml
	@mkdir -p build
	$(WAYLAND_SCANNER) client-header $< $@

build/%-protocol.c: %.xml
	@mkdir -p build
	$(WAYLAND_SCANNER) private-code $< $@

build/strawc-cosmic: strawc-cosmic.c $(HEADERS) $(SOURCES)
	$(CC) $(CPPFLAGS) $(CFLAGS) -o $@ strawc-cosmic.c $(SOURCES) $(LDLIBS)

clean:
	rm -rf build

.PHONY: all clean
