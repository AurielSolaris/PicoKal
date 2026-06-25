# PicoKal Language Reference

PicoKal implements the [Kal programming language](https://github.com/KILLinefficiency/Kal/) in Lua 5.4. This document is a complete reference for the language as implemented in PicoKal.

---

## Table of Contents

1. [Syntax Basics](#syntax-basics)
2. [Comments](#comments)
3. [Variables](#variables)
4. [Data Types](#data-types)
5. [Operators](#operators)
6. [Expression Substitution](#expression-substitution)
7. [Output](#output)
8. [Conditionals](#conditionals)
9. [Loops](#loops)
10. [Functions](#functions)
11. [Lists](#lists)
12. [Dicts](#dicts)
13. [Strings](#strings)
14. [Builtins](#builtins)
15. [Type System](#type-system)
16. [Embedding API](#embedding-api)

---

## Syntax Basics

Every statement ends with a period (`.`). Statements span one logical line. Whitespace is not significant beyond separating tokens.

```kal
stdout "Hello, World!\n".
```

A block is opened with `{` at the end of a statement and closed with `}` on its own line followed by `.`:

```kal
if x > 0 {
    stdout "positive\n".
}.
```

---

## Comments

Lines beginning with `#` are comments. Inline comments are not supported.

```kal
# This is a comment.
var x = 10.  # NOT a comment — this crashes
```

---

## Variables

Kal has four declaration keywords, each controlling mutability and scope behavior.

| Keyword  | Mutable | Re-declares at current depth |
|----------|---------|------------------------------|
| `var`    | yes     | yes                          |
| `const`  | no      | yes                          |
| `static` | yes     | no (persists across calls)   |
| `inert`  | no      | no (persists, immutable)     |

### Declaration

```kal
var x = 10.
const PI = 3.14159.
```

### Re-assignment

Assignment without a keyword updates an existing variable:

```kal
var x = 10.
x = 20.
```

Multiple assignments on one line:

```kal
var a = 1.
var b = 2.
a = 10, b = 20.
```

---

## Data Types

| Type   | Example              | Notes                              |
|--------|----------------------|------------------------------------|
| Number | `42`, `3.14`, `-1`  | All numbers are floating-point     |
| String | `"hello"`           | Double-quoted, supports `\n`, `\t`, `\\` |
| List   | `[1, 2, 3]`         | Zero-indexed, heterogeneous        |
| Dict   | `#(key: val, ...)`  | Ordered insertion; string keys     |
| Null   | `null`              | Default unset value                |
| Fn     | (internal)          | First-class function values        |

### Numbers

Integer-looking numbers print without a decimal point. Arithmetic always uses floating-point.

```kal
var n = 7.
var pi = 3.14.
var neg = -5.
```

### Strings

Escape sequences inside strings:

| Sequence | Meaning        |
|----------|----------------|
| `\n`     | Newline        |
| `\t`     | Tab            |
| `\\`     | Literal `\`    |
| `\"`     | Literal `"`    |

### Null

`null` is the absence of a value. Variables that have never been set return `null`.

---

## Operators

### Arithmetic

| Op  | Meaning        |
|-----|----------------|
| `+` | Addition / string concat |
| `-` | Subtraction    |
| `*` | Multiplication |
| `/` | Division       |
| `%` | Modulo         |
| `^` | Exponentiation |

### Comparison

| Op   | Meaning           |
|------|-------------------|
| `==` | Equal             |
| `!=` | Not equal         |
| `>`  | Greater than      |
| `<`  | Less than         |
| `>=` | Greater or equal  |
| `<=` | Less or equal     |

Comparison returns `1` (true) or `0` (false).

### Logical

| Op    | Meaning |
|-------|---------|
| `and` | Logical AND |
| `or`  | Logical OR  |
| `not` | Logical NOT (prefix) |

### Precedence (high to low)

1. `^`
2. Unary `-`, `not`
3. `*`, `/`, `%`
4. `+`, `-`
5. `<`, `>`, `<=`, `>=`
6. `==`, `!=`
7. `and`
8. `or`

---

## Expression Substitution

`$()` evaluates an expression inline and splices its value into the surrounding context.

```kal
var x = 5.
stdout "x squared = " $(x * x) "\n".

var y = $(x + 1).
```

`$()` is required whenever an expression appears in a value position that would otherwise be read as a bare token — for example, passing a computed value to a function or using it in a variable initializer.

---

## Output

### `stdout`

Prints one or more values separated by spaces (no automatic separator is added between values).

```kal
stdout "Hello, " name "!\n".
stdout 42 "\n".
stdout list "\n".
```

### `stderr`

Same as `stdout` but writes to standard error.

```kal
stderr "Error: " msg "\n".
```

---

## Conditionals

### `if`

```kal
if condition {
    # body
}.
```

### `if / elif / else`

```kal
if x < 0 {
    stdout "negative\n".
}
elif x == 0 {
    stdout "zero\n".
}
else {
    stdout "positive\n".
}
```

There is no `then` keyword. The opening `{` must appear on the same line as `if`/`elif`/`else`. Each closing `}` closes the block; a `.` after the final `}` ends the entire if-chain.

---

## Loops

### While-style loop

```kal
var i = 0.
loop i < 10 {
    stdout i "\n".
    i = i + 1.
}
```

The condition is re-evaluated each iteration. The loop exits when the condition is falsy (zero or null).

### For-in loop

```kal
for item in list {
    stdout item "\n".
}
```

Iterates over a List. `item` is a new variable scoped to the loop body.

### `break`

Exits the nearest enclosing loop immediately.

```kal
loop true {
    var input = "done".
    if input == "done" {
        break.
    }
}
```

---

## Functions

### Definition

```kal
fn name -> param1, param2 {
    # body
    <- return_value.
}
```

### Default Arguments

```kal
fn greet -> name : "World" {
    stdout "Hello, " name "!\n".
}
```

### Return Value

`<-` returns a value from a function. Execution exits the function immediately.

```kal
fn square -> x {
    <- $(x * x).
}
```

A function without `<-` returns `null`.

### Calling a Function

```kal
:name arg1 arg2.
```

With a target (capture return value):

```kal
:square 5 -> result.
stdout result "\n".
```

Arguments are positional. Extra arguments beyond the parameter count are ignored. Missing arguments use their default value or `null`.

### Variadic Functions

A trailing `...` parameter collects all remaining arguments into a list:

```kal
fn sum -> ...nums {
    var total = 0.
    for n in nums {
        total = $(total + n).
    }
    <- total.
}
:sum 1 2 3 4 5 -> s.
stdout s "\n".
```

### Recursion

```kal
fn factorial -> n {
    if n <= 1 {
        <- 1.
    }
    :factorial $(n - 1) -> sub.
    <- $(n * sub).
}
```

Each recursive call gets its own copy of parameters, so parameters at outer scopes are not overwritten.

---

## Lists

### Literal

```kal
var nums = [1, 2, 3].
var empty = [].
var mixed = [1, "two", [3]].
```

### Access

Zero-indexed with `[n]`:

```kal
stdout nums[0] "\n".   # 1
stdout nums[2] "\n".   # 3
```

### Element Assignment

```kal
nums[0] = 99.
```

### List Builtins

| Builtin          | Description                          |
|------------------|--------------------------------------|
| `len list`       | Number of elements                   |
| `first list`     | First element                        |
| `last list`      | Last element                         |
| `push list val`  | Append val to list (in-place)        |
| `pop list`       | Remove and return last element        |
| `reverse list`   | Reverse list in-place                |
| `slice list a b` | Return new list of elements [a, b)   |
| `sort list`      | Sort list in-place (numbers/strings) |
| `contains list val` | `1` if val is in list, else `0`   |
| `join list sep`  | Join list items into string          |

Most builtins that return a value use `->` to capture it:

```kal
len nums -> n.
slice nums 1 3 -> part.
```

Or inline with `$()`:

```kal
stdout $(len nums) "\n".
```

---

## Dicts

### Literal

```kal
var person = #(name: "Alice", age: 30).
```

Keys are unquoted identifiers in the literal; they are stored as strings internally.

### Access

```kal
stdout person["name"] "\n".
```

### Dict Builtins

| Builtin                | Description                              |
|------------------------|------------------------------------------|
| `keys dict`            | List of keys in insertion order          |
| `values dict`          | List of values in insertion order        |
| `exists dict key`      | `1` if key exists, `0` otherwise         |
| `delete dict key`      | Remove key from dict (in-place)          |
| `update dict1 dict2`   | Merge dict2 into dict1, return new dict  |

```kal
keys person -> ks.
exists person "age" -> has_age.
```

---

## Strings

### Access

Characters are accessed with `[n]` (zero-indexed), returning a single-character string:

```kal
var s = "Hello".
stdout s[0] "\n".   # H
```

### f-strings

`f()` formats a string with positional `{}` placeholders:

```kal
var name = "Kal".
var ver = 2.
stdout f("PicoKal {} version {}", name, ver) "\n".
```

### String Builtins

| Builtin           | Description                              |
|-------------------|------------------------------------------|
| `len str`         | Length in characters                     |
| `upper str`       | Uppercase string                         |
| `lower str`       | Lowercase string                         |
| `split str sep`   | Split into list by separator             |
| `trim str`        | Strip leading/trailing whitespace        |
| `replace str a b` | Replace all occurrences of `a` with `b`  |

---

## Builtins

### I/O

| Builtin        | Description                      |
|----------------|----------------------------------|
| `stdout ...`   | Print to stdout                  |
| `stderr ...`   | Print to stderr                  |
| `input prompt` | Read a line from stdin           |

```kal
input "Enter name: " -> name.
stdout "Hello, " name "\n".
```

### Math

| Builtin        | Description               |
|----------------|---------------------------|
| `sqrt x`       | Square root               |
| `abs x`        | Absolute value            |
| `floor x`      | Floor (round down)        |
| `ceil x`       | Ceiling (round up)        |
| `round x`      | Round to nearest integer  |
| `max a b`      | Larger of two values      |
| `min a b`      | Smaller of two values     |
| `random`       | Random float in [0, 1)    |
| `randint a b`  | Random integer in [a, b]  |

### Conversion

| Builtin      | Description                     |
|--------------|---------------------------------|
| `num x`      | Convert string to number        |
| `str x`      | Convert value to string         |
| `type x`     | Return type name as string      |

```kal
type 42 -> t.
stdout t "\n".   # Number
```

### System

| Builtin        | Description                        |
|----------------|------------------------------------|
| `exit code`    | Exit with integer code             |
| `args`         | Command-line arguments as a list   |

---

## Type System

Kal is dynamically typed. Type names returned by `type`:

| Value   | Type name  |
|---------|------------|
| `42`    | `"Number"` |
| `"hi"`  | `"String"` |
| `[1,2]` | `"List"`   |
| `#(...)`| `"Dict"`   |
| `null`  | `"Null"`   |
| fn ref  | `"Fn"`     |

### Truthiness

| Value       | Truthy? |
|-------------|---------|
| `0`         | false   |
| any non-zero number | true |
| `""`        | false   |
| any non-empty string | true |
| `null`      | false   |
| List/Dict   | true    |

---

## Full Example

```kal
# Bubble sort and print.
fn sort -> data {
    var i = 0.
    loop i < $(len data) {
        var j = i.
        loop j < $(len data) {
            if data[i] > data[j] {
                var tmp = data[i].
                data[i] = data[j].
                data[j] = tmp.
            }
            j = j + 1.
        }
        i = i + 1.
    }
    <- data.
}

:sort [3, 1, 5, 4, 2] -> result.
stdout "Sorted: " result "\n".
```

Output:
```
Sorted: [1, 2, 3, 4, 5]
```

---

## Embedding API

PicoKal is designed to be embedded inside a Lua 5.4 host. `require("vm")` returns the VM module, which exposes the following API.

### `M.register(name, fn)`

Register a native Lua function as a PicoKal builtin, callable from any script.

```lua
vm.register("multiply", function(args, target, globals, functions, depth)
    local a = tonumber(args[1]) or 0
    local b = tonumber(args[2]) or 0
    return vm.value.number(a * b)
end)
```

The callback signature matches the internal builtin convention:

| Parameter   | Type   | Description                                      |
|-------------|--------|--------------------------------------------------|
| `args`      | table  | Raw string tokens from the script (e.g. `{"5", "3"}`) |
| `target`    | string | The `->` capture variable name, or `""`          |
| `globals`   | table  | The active execution context's globals struct    |
| `functions` | table  | The active function table                        |
| `depth`     | number | Current scope depth                              |

If the callback returns a PicoKal value (built with `M.value.*`), it is automatically stored into the `->` target variable. Callbacks that only produce side-effects (like `stdout`) return nothing.

From a Kal script the function is called like any other builtin:

```kal
multiply 6 7 -> r.
stdout r "\n".        # 42
```

### `M.new_context([args])`

Create a fresh, persistent execution context. The context holds the variable table, call stack, defer stack, and function table — all of which survive across multiple `M.eval` calls.

```lua
local ctx = vm.new_context({"arg1", "arg2"})
```

`args` is an optional Lua sequence of strings that become the `ARGS` list inside the script. If omitted, `ARGS` is an empty list.

### `M.eval(ctx, source)`

Evaluate a Kal source string inside an existing context. Variables and functions declared in one call are visible in all subsequent calls on the same context.

```lua
local ctx = vm.new_context()
vm.eval(ctx, "var x = 10.")
vm.eval(ctx, 'stdout x "\\n".')   -- prints: 10
```

Raises a Lua error on script failure. Use `M.pcall` if you need to handle errors gracefully.

### `M.pcall(ctx, source)`

Protected evaluation. Returns `ok, err` instead of raising.

```lua
local ok, err = vm.pcall(ctx, source)
if not ok then
    print("script error: " .. err)
end
```

| Return    | Type    | Meaning                            |
|-----------|---------|------------------------------------|
| `ok`      | boolean | `true` on success, `false` on failure |
| `err`     | string or nil | Error message on failure, `nil` on success |

On failure the context is automatically reset to a clean state: depth is set to 0, call and defer stacks are cleared, and any open variable scopes above the global scope are dropped. The global scope (depth 0) — including all variables declared before the failure — is preserved, so the context remains fully usable.

### `M.value`

A table of constructors for building PicoKal values inside `M.register` callbacks.

| Constructor              | PicoKal type | Example                           |
|--------------------------|--------------|-----------------------------------|
| `M.value.number(n)`      | `Number`     | `M.value.number(42)`              |
| `M.value.string(s)`      | `String`     | `M.value.string("hello")`         |
| `M.value.list(items)`    | `List`       | `M.value.list({M.value.number(1)})` |
| `M.value.dict(data, keys)` | `Dict`    | `M.value.dict({x=v}, {"x"})`      |
| `M.value.null()`         | `Null`       | `M.value.null()`                  |

`items` for `list` is a Lua sequence of PicoKal values. `data` for `dict` is a Lua table keyed by string, and `keys` is a Lua sequence of those keys in insertion order.

### Full embedding example

```lua
local vm = require("vm")

-- Native function: wraps Lua's os.date
vm.register("today", function(args, target, globals, functions, depth)
    return vm.value.string(os.date("%Y-%m-%d"))
end)

local ctx = vm.new_context()

vm.eval(ctx, [[
fn greet -> name {
    stdout "Hello, " name "!\n".
}
]])

vm.eval(ctx, [[
today -> d.
:greet d.
]])

local ok, err = vm.pcall(ctx, ":no_such_fn.")
if not ok then
    io.write("caught: " .. err .. "\n")
end

vm.eval(ctx, 'stdout "done\\n".')
```
