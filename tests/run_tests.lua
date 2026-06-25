-- PicoKal test runner
-- Usage: lua tests/run_tests.lua
local _dir = debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"
local _root = _dir .. "../"
package.path = _root .. "?.lua;" .. package.path
local vm = require("vm")

local passed = 0
local failed = 0

local function capture(source)
    local out = {}
    local old_write = io.write
    io.write = function(s) table.insert(out, s) end
    local ok, err = pcall(vm.run, source)
    io.write = old_write
    if not ok then return nil, err end
    return table.concat(out)
end

local function expect(name, source, expected)
    local got, err = capture(source)
    if got == nil then
        print("[FAIL] " .. name .. " -- ERROR: " .. tostring(err))
        failed = failed + 1
    elseif got == expected then
        print("[PASS] " .. name)
        passed = passed + 1
    else
        print("[FAIL] " .. name)
        print("  expected: " .. vim_repr(expected))
        print("  got:      " .. vim_repr(got))
        failed = failed + 1
    end
end

function vim_repr(s)
    return string.format("%q", s)
end

-- ============================================================
-- Arithmetic
-- ============================================================
expect("add", "stdout $(1 + 2) \"\\n\".", "3\n")
expect("sub", "stdout $(10 - 4) \"\\n\".", "6\n")
expect("mul", "stdout $(3 * 7) \"\\n\".", "21\n")
expect("div", "stdout $(10 / 4) \"\\n\".", "2.5\n")
expect("mod", "stdout $(10 % 3) \"\\n\".", "1\n")
expect("exp", "stdout $(2 ** 8) \"\\n\".", "256.0\n")
expect("neg", "stdout $(-5) \"\\n\".", "-5\n")
expect("precedence", "stdout $(2 + 3 * 4) \"\\n\".", "14\n")

-- ============================================================
-- Variables
-- ============================================================
expect("var_decl", [[
var x = 42.
stdout x "\n".
]], "42\n")

expect("var_reassign", [[
var x = 1.
x = x + 9.
stdout x "\n".
]], "10\n")

expect("multiple_vars", [[
var a = 1, b = 2, c = 3.
stdout $(a + b + c) "\n".
]], "6\n")

expect("null_var", [[
var x.
type x -> t.
stdout t "\n".
]], "Null\n")

-- ============================================================
-- Conditionals
-- ============================================================
expect("if_true", [[
if 1 == 1 {
    stdout "yes\n".
}
]], "yes\n")

expect("if_false", [[
if 1 == 2 {
    stdout "yes\n".
}
stdout "no\n".
]], "no\n")

expect("if_else_true", [[
if 1 == 1 {
    stdout "a\n".
}
else {
    stdout "b\n".
}
]], "a\n")

expect("if_else_false", [[
if 1 == 2 {
    stdout "a\n".
}
else {
    stdout "b\n".
}
]], "b\n")

expect("elif", [[
var x = 2.
if x == 1 {
    stdout "one\n".
}
elif x == 2 {
    stdout "two\n".
}
else {
    stdout "other\n".
}
]], "two\n")

-- ============================================================
-- Loops
-- ============================================================
expect("while_loop", [[
var i = 0.
loop i < 5 {
    stdout i "\n".
    i = i + 1.
}
]], "0\n1\n2\n3\n4\n")

expect("loop_break", [[
var i = 0.
loop i < 10 {
    if i == 3 {
        break.
    }
    stdout i "\n".
    i = i + 1.
}
]], "0\n1\n2\n")

expect("loop_continue", [[
var i = 0.
loop i < 5 {
    i = i + 1.
    if $(i % 2) == 0 {
        continue.
    }
    stdout i "\n".
}
]], "1\n3\n5\n")

-- ============================================================
-- Functions
-- ============================================================
expect("fn_basic", [[
fn double -> x {
    <- $(x * 2).
}
:double 5 -> r.
stdout r "\n".
]], "10\n")

expect("fn_default_arg", [[
fn greet -> name : "World" {
    stdout "Hello " name "\n".
}
:greet.
:greet "Kal".
]], "Hello World\nHello Kal\n")

expect("fn_recursive", [[
fn fact -> n {
    if n <= 1 {
        <- 1.
    }
    :fact $(n - 1) -> s.
    <- $(n * s).
}
:fact 5 -> r.
stdout r "\n".
]], "120\n")

expect("fn_returns_list", [[
fn make_list -> a, b, c {
    <- [a, b, c].
}
:make_list 1 2 3 -> lst.
stdout lst "\n".
]], "[1, 2, 3]\n")

-- ============================================================
-- Lists
-- ============================================================
expect("list_len", [[
stdout $(len [1,2,3,4]) "\n".
]], "4\n")
expect("list_index", [[
var lst = [10, 20, 30].
stdout lst[1] "\n".
]], "20\n")
expect("list_push_pop", [[
var lst = [1, 2].
push lst 3.
stdout $(len lst) "\n".
pop lst.
stdout $(len lst) "\n".
]], "3\n2\n")
expect("list_first_last", [[
var lst = [7, 8, 9].
stdout $(first lst) "\n".
stdout $(last lst) "\n".
]], "7\n9\n")
expect("list_reverse", [[
var lst = [1, 2, 3].
reverse lst.
stdout lst "\n".
]], "[3, 2, 1]\n")

-- ============================================================
-- Dicts
-- ============================================================
expect("dict_access", [[
var d = #(x: 1, y: 2).
stdout d["x"] "\n".
stdout d["y"] "\n".
]], "1\n2\n")
expect("dict_keys", [[
var d = #(a: 1, b: 2).
keys d -> ks.
stdout $(len ks) "\n".
]], "2\n")
expect("dict_exists", [[
var d = #(foo: 1).
exists d "foo" -> r.
stdout r "\n".
exists d "bar" -> r2.
stdout r2 "\n".
]], "1\n0\n")

-- ============================================================
-- Strings
-- ============================================================
expect("string_len", [[
stdout $(len "hello") "\n".
]], "5\n")
expect("string_concat", [[
stdout $("hello" + " " + "world") "\n".
]], "hello world\n")
expect("string_eq", [[
if "abc" == "abc" {
    stdout "yes\n".
}
]], "yes\n")
expect("string_neq", [[
if "abc" != "xyz" {
    stdout "yes\n".
}
]], "yes\n")

-- ============================================================
-- Type system
-- ============================================================
expect("type_number", [[
type 42 -> t.
stdout t "\n".
]], "Number\n")
expect("type_string", [[
type "hi" -> t.
stdout t "\n".
]], "String\n")
expect("type_list", [[
type [1] -> t.
stdout t "\n".
]], "List\n")
expect("type_null", [[
var x.
type x -> t.
stdout t "\n".
]], "Null\n")

-- ============================================================
-- Embedding API
-- ============================================================

-- Like capture() but operates on a context instead of vm.run.
local function capture_ctx(ctx, source)
    local out = {}
    local old_write = io.write
    io.write = function(s) table.insert(out, s) end
    local ok, err = vm.pcall(ctx, source)
    io.write = old_write
    if not ok then return nil, err end
    return table.concat(out)
end

local function expect_true(name, val, msg)
    if val then
        print("[PASS] " .. name)
        passed = passed + 1
    else
        print("[FAIL] " .. name .. (msg and (" -- " .. msg) or ""))
        failed = failed + 1
    end
end

-- M.register: host registers a native builtin, script calls it
do
    vm.register("add_one", function(args, target, globals, functions, depth)
        local n = tonumber(args[1]) or 0
        return vm.value.number(n + 1)
    end)
    local ctx = vm.new_context()
    local got = capture_ctx(ctx, [[
add_one 41 -> r.
stdout r "\n".
]])
    if got == "42\n" then
        print("[PASS] embed_register")
        passed = passed + 1
    else
        print("[FAIL] embed_register -- got: " .. vim_repr(tostring(got)))
        failed = failed + 1
    end
end

-- M.new_context + M.eval: state persists across two eval calls
do
    local ctx = vm.new_context()
    local out1 = {}
    local old_write = io.write
    io.write = function(s) table.insert(out1, s) end
    vm.eval(ctx, "var counter = 10.")
    vm.eval(ctx, "stdout counter \"\\n\".")
    io.write = old_write
    local got = table.concat(out1)
    if got == "10\n" then
        print("[PASS] embed_context_persist")
        passed = passed + 1
    else
        print("[FAIL] embed_context_persist -- got: " .. vim_repr(got))
        failed = failed + 1
    end
end

-- M.new_context + M.eval: functions defined in one eval visible in next
do
    local ctx = vm.new_context()
    local got = capture_ctx(ctx, [[
fn triple -> x {
    <- $(x * 3).
}
]])
    -- now call it in a second eval
    got = capture_ctx(ctx, [[
:triple 7 -> r.
stdout r "\n".
]])
    if got == "21\n" then
        print("[PASS] embed_fn_persist")
        passed = passed + 1
    else
        print("[FAIL] embed_fn_persist -- got: " .. vim_repr(tostring(got)))
        failed = failed + 1
    end
end

-- M.pcall success: returns true, nil
do
    local ctx = vm.new_context()
    local ok, err = vm.pcall(ctx, "var x = 1.")
    expect_true("embed_pcall_ok", ok == true and err == nil,
        "ok=" .. tostring(ok) .. " err=" .. tostring(err))
end

-- M.pcall failure: returns false with an error string, does not raise
do
    local ctx = vm.new_context()
    local ok, err = vm.pcall(ctx, ":no_such_fn.")
    expect_true("embed_pcall_err",
        ok == false and type(err) == "string" and #err > 0,
        "ok=" .. tostring(ok) .. " err=" .. tostring(err))
end

-- M.pcall isolates errors: context still usable after a failed eval
do
    local ctx = vm.new_context()
    vm.pcall(ctx, ":boom.")         -- fails silently
    local got = capture_ctx(ctx, 'stdout "alive\\n".')
    if got == "alive\n" then
        print("[PASS] embed_pcall_isolation")
        passed = passed + 1
    else
        print("[FAIL] embed_pcall_isolation -- got: " .. vim_repr(tostring(got)))
        failed = failed + 1
    end
end

-- ============================================================
-- Summary
-- ============================================================
print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
