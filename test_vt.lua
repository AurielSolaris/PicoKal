local _dir = debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"
package.path = _dir .. "?.lua;" .. package.path
local vm = require("vm")

-- Access internal functions via debug.getupvalue
local execute = vm.execute
local vartable_set, vartable_get, new_vartable, eval_expr
for i = 1, 10 do
    local name, val = debug.getupvalue(execute, i)
    if name == "vartable_set" then vartable_set = val end
    if name == "vartable_get" then vartable_get = val end
    if name == "new_vartable" then new_vartable = val end
    if name == "eval_expr" then eval_expr = val end
end

if new_vartable then
    local vt = new_vartable()
    vartable_set(vt, "x", {type="Number", val="42"}, 0)
    local val = vartable_get(vt, "x", false, true, 0)
    print("x at depth 0 =", val and val.val or "nil")
    local val2 = vartable_get(vt, "x", false, true, 1)
    print("x at depth 1 =", val2 and val2.val or "nil")
    print("scopes[1] keys:")
    for k, v in pairs(vt.scopes[1]) do
        print("  ", k, "=", v and v.val or "nil")
    end
end
