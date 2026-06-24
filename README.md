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
- Loops: `loop` (while-style and C-style for)
- Functions: `fn`, default arguments, recursion
- Return values: `<-` and `->` target operator
- Lists and dicts with builtins
- String operations
- Expression substitution: `$(expr)`

## License

PicoKal is MIT licensed. See [LICENSE](LICENSE).

The original Kal language is licensed under GPL-2.0. See [LICENSE.kal](LICENSE.kal).
