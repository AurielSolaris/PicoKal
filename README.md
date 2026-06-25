# PicoKal

A Lua 5.4 re-implementation of the [Kal programming language](https://github.com/KILLinefficiency/Kal/).

The name "PicoKal" is inspired by [MuJS](https://mujs.com/) — just as MuJS is not a full JavaScript runtime but a lightweight embeddable JS interpreter, PicoKal is not a full Kal runtime but a minimal embeddable Kal VM. It is designed to be dropped into a Lua 5.4 host and driven programmatically, rather than being a standalone toolchain.

Kal is a simple interpreted language with a clean, dot-terminated syntax. PicoKal is a VM-only interpreter (no bytecode) written entirely in Lua 5.4.

## Requirements

- Lua 5.4

## Usage

```
lua picokal.lua <file.kal> [args...]
```

## Hello World

```kal
stdout "Hello, World!\n".
```

## Features

- Variables: `var`, `const`, `static`, `inert`
- Conditionals: `if`, `elif`, `else`
- Loops: `loop` (while-style and for-in)
- Functions: `fn`, default arguments, variadic, recursion
- Return values: `<-` and `->` target operator
- Lists and dicts with builtins
- String operations and f-strings
- Expression substitution: `$(expr)`
- Defer: `defer expr`

## Embedding

PicoKal is designed to be embedded inside a Lua 5.4 host. `require("vm")` gives you a context-based API:

```lua
local vm = require("vm")

-- Register a native Lua function callable from Kal scripts.
vm.register("add", function(args, target, globals, functions, depth)
    local a = tonumber(args[1]) or 0
    local b = tonumber(args[2]) or 0
    return vm.value.number(a + b)
end)

-- Create a persistent context (state survives across eval calls).
local ctx = vm.new_context()

vm.eval(ctx, [[
    add 10 32 -> result.
    stdout result "\n".
]])
-- prints: 42

-- Protected eval: returns ok, err instead of raising on script error.
local ok, err = vm.pcall(ctx, ":undefined_fn.")
if not ok then
    print("caught: " .. err)
end

-- Context is still usable after a failed pcall.
vm.eval(ctx, 'stdout "still alive\\n".')
```

See [examples/embed.lua](examples/embed.lua) for a full demo and [DOCS.md](DOCS.md) for the complete embedding API reference.

## License

PicoKal is MIT licensed. See [LICENSE](LICENSE).

The original Kal language is licensed under GPL-2.0. See [LICENSE.kal](LICENSE.kal).
