local M = {}

-- Utility functions
local function trim(s)
    return s:match("^%s*(.-)%s*$")
end

local function split_lines(source)
    local lines = {}
    for line in source:gmatch("([^\r\n]+)") do
        table.insert(lines, line)
    end
    return lines
end

local function is_alpha(c)
    return c and ((c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z'))
end

local function is_digit(c)
    return c and (c >= '0' and c <= '9')
end

local function is_alnum_or_underscore(c)
    return c and (is_alpha(c) or is_digit(c) or c == '_')
end

local function is_whitespace(c)
    return c == ' ' or c == '\t' or c == '\n' or c == '\r'
end

-- Token structure
local function new_token()
    return {
        head = "",
        target = "",
        init = {},
        values = {},
        line = 0,
        text = ""
    }
end

-- Config groups (matching original C++ config.hpp)
local group_0 = { id = 0, init_list = true }  -- re-assignment
local group_1 = { id = 1, head = true, optional_arg = true, single_arg = true }  -- exit, warn, break, continue
local group_2 = { id = 2, head = true, init_list = true }  -- var, const, static, inert
local group_3 = { id = 3, head = true, multiple_args = true, target = true }  -- builtins with target
local group_4 = { id = 4, tri = true }  -- if, else, elif, loop, }
local group_5 = { id = 5, head = true }  -- fn
local group_6 = { id = 6, head = true, single_arg = true }  -- <-
local group_7 = { id = 7, head = true }  -- {
local group_8 = { id = 8, head = true, multiple_args = true, target = false }  -- stdout, defer

local all_config = {
    ["exit"] = group_1, ["warn"] = group_1, ["break"] = group_1, ["continue"] = group_1,
    ["var"] = group_2, ["const"] = group_2, ["static"] = group_2, ["inert"] = group_2,
    ["stdin"] = group_3, ["style"] = group_3, ["type"] = group_3,
    ["push"] = group_3, ["len"] = group_3, ["first"] = group_3, ["last"] = group_3,
    ["pop"] = group_3, ["popFirst"] = group_3, ["reverse"] = group_3,
    ["extend"] = group_3, ["remove"] = group_3, ["rotate"] = group_3,
    ["flat"] = group_3, ["slice"] = group_3, ["keys"] = group_3,
    ["values"] = group_3, ["items"] = group_3, ["update"] = group_3,
    ["exists"] = group_3, ["binWrite"] = group_3, ["binRead"] = group_3,
    ["if"] = group_4, ["else"] = group_4, ["elif"] = group_4, ["loop"] = group_4, ["}"] = group_4,
    ["fn"] = group_5, ["<-"] = group_6, ["{"] = group_7,
    ["stdout"] = group_8, ["defer"] = group_8,
}

local function get_config(line, cmd)
    if cmd:sub(1,1) == ":" then
        return group_3
    end
    local config = all_config[cmd]
    if config then
        return config
    end
    return group_0
end

-- Read a full expression up to the next unparenthesised comma (or end of string).
-- Returns (expr_string, new_index_after_comma_or_end).
local function parse_expr_to_comma(text, index)
    local start = index
    local depth = 0
    while index <= #text do
        local c = text:sub(index, index)
        if c == '"' then
            index = index + 1
            while index <= #text do
                if text:sub(index, index) == '"' then break end
                if text:sub(index, index) == '\\' then index = index + 1 end
                index = index + 1
            end
        elseif c == '[' or c == '(' then
            depth = depth + 1
        elseif c == ']' or c == ')' then
            depth = depth - 1
        elseif c == ',' and depth == 0 then
            local expr = text:sub(start, index - 1):gsub("^%s*(.-)%s*$", "%1")
            return expr, index + 1
        end
        index = index + 1
    end
    local expr = text:sub(start, index - 1):gsub("^%s*(.-)%s*$", "%1")
    return expr, index
end

-- String parsing helpers
local function skip_string(text, index)
    index = index + 1
    while index <= #text do
        if text:sub(index, index) == '"' then
            return index
        elseif text:sub(index, index) == '\\' then
            index = index + 1
        end
        index = index + 1
    end
    return index
end

local function extract_list(text, open_char, index, for_access)
    local close_char
    if open_char == '[' then close_char = ']' end
    if open_char == '(' then close_char = ')' end
    local depth = 0
    local start_idx = index
    while index <= #text do
        local c = text:sub(index, index)
        if c == '"' then
            index = skip_string(text, index)
        elseif c == open_char then
            depth = depth + 1
        elseif c == close_char then
            depth = depth - 1
            if depth == 0 then
                return text:sub(start_idx, index), index
            end
        elseif for_access and c == ',' and depth == 1 then
            error("Access commas not allowed in list access at index " .. index)
        end
        index = index + 1
    end
    error("Unclosed list/dict starting at " .. start_idx)
end

local function parse_value(text, index)
    local c = text:sub(index, index)
    if c == '"' then
        -- String
        local start = index
        index = skip_string(text, index)
        return text:sub(start, index), index + 1
    elseif c == '[' then
        -- List
        local val, new_idx = extract_list(text, '[', index, false)
        return val, new_idx + 1
    elseif c == '#' and text:sub(index+1, index+1) == '(' then
        -- Dict
        local val, new_idx = extract_list(text, '(', index+1, false)
        return '#' .. val, new_idx + 1
    elseif c == '(' then
        -- Expression
        local val, new_idx = extract_list(text, '(', index, false)
        return val, new_idx + 1
    elseif c == 'f' and text:sub(index+1, index+1) == '(' then
        -- f-string
        local val, new_idx = extract_list(text, '(', index+1, false)
        return 'f' .. val, new_idx + 1
    elseif c == '$' and text:sub(index+1, index+1) == '(' then
        -- Substitution
        local val, new_idx = extract_list(text, '(', index+1, false)
        return '$' .. val, new_idx + 1
    elseif is_digit(c) or (c == '-' and is_digit(text:sub(index+1, index+1))) then
        -- Number
        local start = index
        index = index + 1
        while index <= #text and (is_digit(text:sub(index, index)) or text:sub(index, index) == '.') do
            index = index + 1
        end
        return text:sub(start, index - 1), index
    elseif is_alpha(c) or c == '_' or c == '&' or c == '$' then
        -- Variable or keyword
        local start = index
        if c == '&' then
            index = index + 1
        end
        while index <= #text and is_alnum_or_underscore(text:sub(index, index)) do
            index = index + 1
        end
        local var = text:sub(start, index - 1)
        -- Check for bracket access
        while index <= #text and text:sub(index, index) == '[' do
            local val, new_idx = extract_list(text, '[', index, false)
            var = var .. val
            index = new_idx + 1
        end
        return var, index
    else
        return nil, index + 1
    end
end

local function parse_line(line_text, config, head)
    local token = new_token()
    token.head = head
    token.text = line_text

    local index = #head + 1
    local text = line_text

    -- Skip whitespace after head
    while index <= #text and is_whitespace(text:sub(index, index)) do
        index = index + 1
    end

    -- Special case: return statement <-
    if config.id == 6 then
        token.target = text:sub(index)
        return token
    end

    -- Special case: function definition fn
    if config.id == 5 then
        -- Parse function name until ->
        local fn_name_start = index
        local fn_name_end = fn_name_start
        while fn_name_end <= #text - 1 do
            if text:sub(fn_name_end, fn_name_end + 1) == "->" then
                break
            end
            fn_name_end = fn_name_end + 1
        end
        local fn_name = text:sub(fn_name_start, fn_name_end - 1):gsub("^%s*(.-)%s*$", "%1")
        table.insert(token.values, fn_name)
        -- Skip ->
        index = fn_name_end + 2
        -- Parse args with : defaults
        while index <= #text do
            if is_whitespace(text:sub(index, index)) then
                index = index + 1
            elseif text:sub(index, index + 2) == "..." then
                local spread_start = index
                index = index + 3
                while index <= #text and is_whitespace(text:sub(index, index)) do
                    index = index + 1
                end
                local var_name, new_idx = parse_value(text, index)
                if var_name then
                    table.insert(token.values, "..." .. var_name)
                    index = new_idx
                end
                break
            else
                local var_name, new_idx = parse_value(text, index)
                if not var_name then break end
                table.insert(token.values, var_name)
                index = new_idx
                while index <= #text and is_whitespace(text:sub(index, index)) do
                    index = index + 1
                end
                if index <= #text and text:sub(index, index) == ":" then
                    index = index + 1
                    while index <= #text and is_whitespace(text:sub(index, index)) do
                        index = index + 1
                    end
                    local default_val, def_new_idx = parse_value(text, index)
                    if default_val then
                        table.insert(token.values, default_val)
                        index = def_new_idx
                    else
                        table.insert(token.values, "undef")
                    end
                else
                    table.insert(token.values, "undef")
                end
                -- skip comma separator between params
                while index <= #text and (is_whitespace(text:sub(index, index)) or text:sub(index, index) == ',') do
                    index = index + 1
                end
            end
        end
        -- Check for trailing {
        if text:sub(-1, -1) == "{" then
            table.insert(token.values, "{")
        end
        return token
    end

    -- Special case: loop with -- segments
    if head == "loop" and config.tri then
        local mid_line = text:sub(index):gsub("%s*{%s*$", "")
        -- Check for for-in loop
        local in_match = mid_line:match("^%s*in%s")
        if in_match then
            table.insert(token.values, "in")
            local rest = mid_line:gsub("^%s*in%s*", "")
            local collection = rest:gsub("%s*{%s*$", "")
            table.insert(token.values, collection)
            table.insert(token.values, "{")
            return token
        end
        -- Parse -- segments
        local segments = {}
        local i = 1
        local n = #mid_line
        local seg_start = 1
        while i <= n do
            if mid_line:sub(i, i) == '"' then
                local j = i + 1
                while j <= n do
                    if mid_line:sub(j, j) == '"' then break end
                    if mid_line:sub(j, j) == '\\' then j = j + 1 end
                    j = j + 1
                end
                i = j + 1
            elseif mid_line:sub(i, i + 1) == "--" then
                local seg = mid_line:sub(seg_start, i - 1):gsub("^%s*(.-)%s*$", "%1")
                table.insert(segments, seg)
                i = i + 2
                seg_start = i
            else
                i = i + 1
            end
        end
        -- Last segment (or only segment)
        local last_seg = mid_line:sub(seg_start):gsub("^%s*(.-)%s*$", "%1")
        if last_seg ~= "" then
            table.insert(segments, last_seg)
        end
        for _, seg in ipairs(segments) do
            table.insert(token.values, seg)
        end
        table.insert(token.values, "{")
        return token
    end

    -- Special case: if / elif / else with {
    if config.tri and head ~= "loop" then
        if head == "else" then
            table.insert(token.values, "{")
            return token
        end
        if text:sub(-1, -1) == "{" then
            local cond = text:sub(index, -2):gsub("^%s*(.-)%s*$", "%1")
            table.insert(token.values, cond)
            table.insert(token.values, "{")
        else
            table.insert(token.values, text:sub(index))
        end
        return token
    end

    -- Handle init list (var, const, etc.) and bare reassignment (group_0)
    if config.init_list then
        -- For bare reassignment (group_0), the head is the LHS variable.
        -- Re-start from index=1 so the LHS name is parsed as a token.
        -- Also clear head to "" so VM dispatches it as a reassignment.
        if config.id == 0 then
            index = 1
            token.head = ""
        end

        while index <= #text do
            -- skip whitespace before variable name
            while index <= #text and is_whitespace(text:sub(index, index)) do
                index = index + 1
            end
            if index > #text then break end

            local var_name, new_idx = parse_value(text, index)
            if not var_name then break end
            table.insert(token.init, var_name)
            index = new_idx

            while index <= #text and is_whitespace(text:sub(index, index)) do
                index = index + 1
            end
            if index <= #text and text:sub(index, index) == '=' then
                -- skip possible second '=' (part of ==), but single '=' is assignment
                if text:sub(index + 1, index + 1) == '=' then
                    -- == operator in value position, treat as no assignment
                    table.insert(token.init, "undef")
                else
                    index = index + 1
                    while index <= #text and is_whitespace(text:sub(index, index)) do
                        index = index + 1
                    end
                    -- Read full expression until comma or end
                    local val, new_idx2 = parse_expr_to_comma(text, index)
                    table.insert(token.init, val ~= "" and val or "undef")
                    index = new_idx2
                end
            else
                table.insert(token.init, "undef")
            end

            -- parse_expr_to_comma already advanced past the comma when present;
            -- if index > #text the while loop condition ends naturally.
        end
        return token
    end

    -- Parse values
    while index <= #text do
        -- Check for target operator ->
        if text:sub(index, index+1) == "->" then
            index = index + 2
            while index <= #text and is_whitespace(text:sub(index, index)) do
                index = index + 1
            end
            local target, new_idx = parse_value(text, index)
            if target then
                token.target = target
                index = new_idx
            end
            break
        end

        local val, new_idx = parse_value(text, index)
        if not val then
            index = index + 1
            -- Skip unknown char
        else
            table.insert(token.values, val)
            index = new_idx
        end

        -- Skip whitespace and commas
        while index <= #text and (is_whitespace(text:sub(index, index)) or text:sub(index, index) == ',') do
            index = index + 1
        end
    end

    return token
end

local function get_head(line)
    local line_size = #line
    if line:sub(1, 2) == "if" then return "if" end
    if line:sub(1, 4) == "else" then return "else" end
    if line:sub(1, 4) == "elif" then return "elif" end
    if line:sub(1, 4) == "loop" then return "loop" end
    if line:sub(1, 2) == "<-" then return "<-" end

    local head_pos = 1
    while head_pos <= line_size do
        local c = line:sub(head_pos, head_pos)
        if c == ' ' or c == '\t' or c == '\n' or c == '=' then
            break
        end
        head_pos = head_pos + 1
    end
    return line:sub(1, head_pos - 1)
end

function M.tokenize(source)
    local lines = split_lines(source)
    local tokens = {}
    local functions = {}

    local line = 1
    while line <= #lines do
        local current_line = lines[line]
        local head = get_head(current_line)
        local config = get_config(current_line, head)
        local token = parse_line(current_line, config, head)
        token.line = line

        if token.head == "fn" then
            -- Parse function body
            local fn_name = token.values[1] or ""
            local fn_init = {}
            -- token.values is [name, arg1, default1, arg2, default2, ..., "{"]
            -- fn_init should be [arg1, default1, arg2, default2, ...] (like C++ init)
            for i = 2, #token.values - 1 do
                table.insert(fn_init, token.values[i])
            end

            local fn_body = {}
            local fn_depth = 1
            line = line + 1
            while fn_depth ~= 0 and line <= #lines do
                local inner_head = get_head(lines[line])
                local inner_config = get_config(lines[line], inner_head)
                local fn_line = parse_line(lines[line], inner_config, inner_head)
                fn_line.line = line
                local values_size = #fn_line.values
                if values_size > 0 and fn_line.values[values_size] == "{" then
                    fn_depth = fn_depth + 1
                end
                if fn_line.head == "}" then
                    fn_depth = fn_depth - 1
                end
                if fn_depth ~= 0 or fn_line.head ~= "}" then
                    table.insert(fn_body, fn_line)
                end
                line = line + 1
            end
            functions[fn_name] = { name = fn_name, init = fn_init, body = fn_body }
        else
            table.insert(tokens, token)
            line = line + 1
        end
    end

    return tokens, functions
end

function M.preprocess(source)
    local lines = split_lines(source)
    local processed = {}
    for _, line in ipairs(lines) do
        local trimmed = trim(line)
        if trimmed ~= "" and trimmed:sub(1,1) ~= "#" then
            -- Strip trailing statement terminator '.'
            if trimmed:sub(-1, -1) == "." then
                trimmed = trimmed:sub(1, -2)
            end
            table.insert(processed, trimmed)
        end
    end
    return processed
end

function M.tokenize_lines(lines)
    local source = table.concat(lines, "\n")
    return M.tokenize(source)
end

-- Allow the VM (or any embedder) to register new command names so the parser
-- knows how to dispatch them: multiple space-separated args, optional -> target.
function M.register_command(name)
    all_config[name] = group_3
end

M.get_head = get_head
M.parse_line = parse_line
M.get_config = get_config

return M
