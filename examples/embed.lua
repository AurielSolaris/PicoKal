-- embed.lua — demonstrates embedding PicoKal inside a Lua host
-- Usage: lua examples/embed.lua
local _dir = debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"
package.path = _dir .. "../?.lua;" .. package.path
local vm = require("vm")

-- 1. Register a native Lua function callable from Kal scripts.
--    The callback receives raw string tokens as args[i] and a -> target name.
vm.register("lua_greet", function(args, target, globals, functions, depth)
    local name = args[1] or "\"stranger\""
    if name:sub(1,1) == '"' then name = name:sub(2,-2) end
    io.write("Hello from Lua, " .. name .. "!\n")
    return vm.value.string("ok")
end)

-- 2. Create a persistent context and run two scripts that share state.
local ctx = vm.new_context({"world"})

vm.eval(ctx, [[
var hits = 0.
fn bump {
    hits = $(hits + 1).
}
]])

vm.eval(ctx, [[
:bump.
:bump.
:bump.
stdout "hits: " hits "\n".
]])

-- 3. Call the registered native function from within a context.
vm.eval(ctx, [[
lua_greet "PicoKal".
]])

-- 4. Protected eval: script errors return ok=false instead of raising.
local ok, err = vm.pcall(ctx, ":undefined_fn 1 2 3.")
if not ok then
    io.write("caught error: " .. err .. "\n")
end

-- 5. Context survives errors — still usable after a failed eval.
vm.eval(ctx, 'stdout "context still alive\\n".')
