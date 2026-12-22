CC ?= cc
CFLAGS ?= -O2 -Wall -Wextra -Werror -pedantic
NVML_INCLUDE ?= /opt/cuda/include
SHELL := /usr/bin/bash

.PHONY: all test lint clean
all: build/port-watch build/idle-check

build:
	mkdir -p $@

build/port-watch: src/port-watch.c | build
	$(CC) -std=c17 $(CFLAGS) $< -o $@

build/idle-check: src/idle-check.c | build
	$(CC) -std=c17 $(CFLAGS) -isystem $(NVML_INCLUDE) $< -lnvidia-ml -o $@

test: build/port-watch
	@for f in src/gc34x src/gc34x-boot systemd/gc34x-generator install.sh tests/*.sh; do bash -n "$$f" || exit 1; done
	bash tests/integration.sh 0-3
	bash tests/integration.sh 0-1
	bash tests/boot.sh
	bash tests/install.sh

lint:
	shellcheck -s bash -S warning -x -P tests src/gc34x src/gc34x-boot systemd/gc34x-generator install.sh tests/*.sh

clean:
	rm -f build/port-watch build/idle-check
