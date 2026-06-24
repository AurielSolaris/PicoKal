#!/usr/bin/env lua
-- PicoKal interpreter entry point
-- Usage: lua picokal.lua <file.kal> [args...]
local _dir = debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"
package.path = _dir .. "?.lua;" .. package.path
local vm = require("vm")
local file = arg[1]
if not file then
    io.stderr:write("Usage: lua picokal.lua <file.kal> [args...]\n")
    os.exit(1)
end
local args = {}
for i = 2, #arg do table.insert(args, arg[i]) end
local ok, err = pcall(vm.run_file, file, args)
if not ok then
    io.stderr:write(tostring(err) .. "\n")
    os.exit(1)
end
