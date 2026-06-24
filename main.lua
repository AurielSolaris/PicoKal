#!/usr/bin/env lua

local _dir = debug.getinfo(1, "S").source:match("@?(.*[/\\])") or "./"
package.path = _dir .. "?.lua;" .. package.path

local vm = require("vm")

local function show_usage()
    print("PicoKal - Kal Language Interpreter in Lua")
    print("Usage: lua main.lua <file.kal> [args...]")
    print("")
    print("Options:")
    print("  --help, -h     Show this help message")
end

local args = {...}
if #args == 0 then
    show_usage()
    os.exit(1)
end

if args[1] == "--help" or args[1] == "-h" then
    show_usage()
    os.exit(0)
end

local file_path = args[1]
local script_args = {}
for i = 2, #args do
    table.insert(script_args, args[i])
end

vm.run_file(file_path, script_args)
