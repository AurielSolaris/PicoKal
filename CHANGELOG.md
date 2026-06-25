# Changelog

All notable changes to PicoKal are documented here. Dates are in YYYY-MM-DD.

---

## [0.1.0] - 2026-06-25

### Added — Embedding API

- `M.register(name, fn)` — register a host Lua function as a PicoKal builtin callable from scripts
- `M.new_context([args])` — create a persistent execution context (holds variable table, call stack, defer stack, and function table across multiple `eval` calls)
- `M.eval(ctx, source)` — evaluate a source string inside an existing context; functions defined in one `eval` call are visible in subsequent calls on the same context
- `M.pcall(ctx, source)` — protected evaluation; returns `ok, err` instead of raising a Lua error on script failure
- `M.value` table — value constructors for use inside `M.register` callbacks: `M.value.number(n)`, `M.value.string(s)`, `M.value.list(items)`, `M.value.dict(data, keys)`, `M.value.null()`

---

## [0.0.1] - 2026-06-24

Initial release.

### Language

**Variables**
- `var` — mutable, re-declares at current scope depth
- `const` — immutable, re-declares at current scope depth
- `static` — mutable, persists across function calls (skips re-declaration if already set)
- `inert` — immutable, persists across calls
- Multiple assignment on one line: `a = 1, b = 2.`
- Indexed assignment: `list[0] = x.`, `dict["key"] = x.`

**Types**
- `Number` — all numeric values, floating-point internally
- `String` — double-quoted; escape sequences `\n`, `\t`, `\\`, `\"`
- `List` — zero-indexed, heterogeneous, literal `[1, 2, 3]`
- `Dict` — ordered string-keyed map, literal `#(key: val, ...)`
- `Null` — absence of a value; unset variables return `null`
- `Fn` — first-class function values

**Operators**
- Arithmetic: `+`, `-`, `*`, `/`, `%`, `**` (exponentiation)
- Comparison: `==`, `!=`, `<`, `<=`, `>`, `>=` — return `1` or `0`
- Logical: `&&`, `||`, `!`
- Bitwise: `&`, `|`, `^`, `~`, `<<`, `>>`
- Ternary: `cond ? a : b`
- Null-coalescing: `a ?? b`
- Walrus (inline assign): `x := expr`
- Repetition: `n as val` (repeat string or list `n` times)
- Type cast keywords: `int`, `float`, `str` as postfix cast operators

**Control flow**
- `if expr {` / `elif expr {` / `else {`
- `loop expr {` — while-style; condition re-evaluated each iteration
- `loop in var collection {` — for-in over a List
- `break` — exit nearest loop
- `continue` — skip to next iteration
- `<- expr` — return from function
- `-> target` — capture return value into a variable

**Functions**
- `fn name -> param1, param2 { ... }` — definition
- Default parameters: `fn f -> x : "default" { ... }`
- Variadic: trailing `...name` collects remaining args into a List
- Call syntax: `:name arg1 arg2.`
- Call with capture: `:name arg -> result.`
- Functions are first-class values and can be stored in variables
- Recursion supported; each call gets an isolated parameter scope

**Expressions**
- `$(expr)` — expression substitution; evaluates inline
- `f("template {}", arg, ...)` — f-string with positional `{}` placeholders
- `...list` — spread List items at a call site or in a list literal
- `&var` — pass a variable by reference

**Defer**
- `defer expr` — schedules an expression to run when the enclosing function returns; multiple defers run in reverse order

**ARGS**
- `ARGS` — pre-set List of command-line arguments passed after the script path

### Builtins

**I/O**
- `stdout val...` — print to stdout (no separator added)
- `stdin [prompt]` — read a line from stdin, optionally printing a prompt first
- `exit [code]` — exit the process with an integer code

**Lists**
- `len list` — number of elements
- `first list` — first element
- `last list` — last element
- `push list val [index]` — append (or insert at index) in-place
- `pop list` — remove last element in-place
- `popFirst list` — remove first element in-place
- `remove list index` — remove element at index in-place
- `reverse list` — reverse in-place
- `rotate list` — move first element to end in-place
- `slice list start [end]` — return a new sub-list
- `extend list1 list2` — return a new concatenated list
- `flat list [depth]` — return a new flattened list (default depth 1)

**Dicts**
- `keys dict` — List of keys in insertion order
- `values dict` — List of values in insertion order
- `items dict` — List of `[key, value]` pairs
- `exists dict key` — `1` if key present, `0` otherwise
- `update dict1 dict2` — merge dict2 into dict1, return new dict

**Misc**
- `len str` — string length
- `type val` — type name as a String (`"Number"`, `"String"`, `"List"`, `"Dict"`, `"Null"`, `"Fn"`)
- `style name...` — emit ANSI escape codes (reset, bold, dim, red, green, yellow, blue, magenta, cyan, white, black)
- `defer expr` — (see Defer above)

### CLI

```
lua picokal.lua <file.kal> [args...]
```

### Files

| File | Purpose |
|------|---------|
| `lexer.lua` | Preprocessor and tokenizer |
| `vm.lua` | Evaluator, builtins, public API |
| `picokal.lua` | CLI entry point |
| `main.lua` | Alternate entry point |
