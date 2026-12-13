CC      ?= gcc
CFLAGS  ?= -O2 -fPIC -Wall -Wextra
LDFLAGS ?= -shared -ldl

all: RaotPerfNative.so

RaotPerfNative.so: RaotPerfNative.c
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $<

clean:
	rm -f RaotPerfNative.so

.PHONY: all clean
