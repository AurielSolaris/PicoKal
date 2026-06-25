# PicoKal Makefile
# GNU make required. Supports Windows (MSYS2/MinGW/Git Bash) and Linux/macOS.
# Override Lua at any time: make LUA=/path/to/lua54 run FILE=hello.kal

LUA ?=

# ---------------------------------------------------------------------------
# Platform detection and Lua discovery
# ---------------------------------------------------------------------------

ifeq ($(OS),Windows_NT)
    PLATFORM := windows
    ifeq ($(LUA),)
        _L1 := $(firstword $(shell where lua54  2>NUL))
        _L2 := $(firstword $(shell where lua5.4 2>NUL))
        _L3 := $(firstword $(shell where lua    2>NUL))
        LUA  := $(or $(_L1),$(_L2),$(_L3),lua)
    endif
    TESTS   := tests\run_tests.lua
    EXSEP   := \\
else
    PLATFORM := unix
    ifeq ($(LUA),)
        _L1 := $(shell which lua5.4 2>/dev/null)
        _L2 := $(shell which lua5.3 2>/dev/null)
        _L3 := $(shell which lua    2>/dev/null)
        LUA  := $(or $(_L1),$(_L2),$(_L3),lua)
    endif
    TESTS   := tests/run_tests.lua
    EXSEP   := /
endif

ENTRY := picokal.lua

# ---------------------------------------------------------------------------
# Targets
# ---------------------------------------------------------------------------

.PHONY: all run test examples embed check help

all: help

## run FILE=<path>  — Run a .kal program
run: check
ifndef FILE
	$(error Usage: make run FILE=path/to/program.kal)
endif
	$(LUA) $(ENTRY) $(FILE)

## test             — Run the full test suite
test: check
	$(LUA) $(TESTS)

## examples         — Run all programs in examples/
ifeq ($(PLATFORM),windows)
examples: check
	$(LUA) $(ENTRY) examples\hello.kal
	$(LUA) $(ENTRY) examples\fizzbuzz.kal
	$(LUA) $(ENTRY) examples\fibonacci.kal
	$(LUA) $(ENTRY) examples\functions.kal
	$(LUA) $(ENTRY) examples\strings.kal
	$(LUA) $(ENTRY) examples\lists.kal
	$(LUA) $(ENTRY) examples\dicts.kal
	$(LUA) $(ENTRY) examples\sort.kal
else
examples: check
	@for f in examples/*.kal; do \
	    echo "--- $$f ---"; \
	    $(LUA) $(ENTRY) "$$f"; \
	    echo; \
	done
endif

## embed            — Run the embedding API demo (examples/embed.lua)
embed: check
	$(LUA) examples/embed.lua

## check            — Verify the Lua interpreter is available
check:
	@$(LUA) -e "io.write('Lua OK: ' .. _VERSION .. '\n')" 2>/dev/null || \
	    (echo "ERROR: Lua interpreter not found: $(LUA)" && \
	     echo "Install lua5.4 or set: make LUA=/path/to/lua54" && false)

## help             — Show this message
help:
	@echo "PicoKal -- embeddable Kal VM in Lua 5.4"
	@echo ""
	@echo "  make run FILE=<path>   Run a .kal program"
	@echo "  make test              Run the test suite"
	@echo "  make examples          Run all example programs"
	@echo "  make embed             Run the embedding API demo"
	@echo "  make check             Verify Lua is found"
	@echo ""
	@echo "  Detected Lua : $(LUA)"
	@echo "  Platform     : $(PLATFORM)"
	@echo "  Override     : make LUA=/path/to/lua54 run FILE=hello.kal"
