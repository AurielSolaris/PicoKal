local M = {}
local lexer = require("lexer")

-- Forward declarations
local eval_expr
local builtins

-- ============================================================
-- Value Types
-- ============================================================

local function new_value(type_name)
    return { type = type_name }
end

local function make_number(val)
    local v = new_value("Number")
    v.val = tostring(val)
    v.print = function(self) return self.val end
    return v
end

local function make_string(val)
    local v = new_value("String")
    v.val = val
    v.print = function(self) return '"' .. self.val .. '"' end
    v.raw = function(self) return self.val end
    return v
end

local function make_list(items)
    local v = new_value("List")
    v.items = items or {}
    v.print = function(self)
        local parts = {}
        for _, item in ipairs(self.items) do
            table.insert(parts, item:print())
        end
        return "[" .. table.concat(parts, ", ") .. "]"
    end
    return v
end

local function make_dict(dict_data, keys)
    local v = new_value("Dict")
    v.dict = dict_data or {}
    v.keys = keys or {}
    v.print = function(self)
        local parts = {}
        for _, key in ipairs(self.keys) do
            table.insert(parts, key .. ": " .. self.dict[key]:print())
        end
        return "#(" .. table.concat(parts, ", ") .. ")"
    end
    return v
end

local function make_null()
    local v = new_value("Null")
    v.print = function(self) return "null" end
    return v
end

local function make_fn(name, init, body)
    local v = new_value("Fn")
    v.name = name or ""
    v.init = init or {}
    v.body = body or {}
    v.print = function(self)
        return "(" .. self.name .. " -> " .. table.concat(self.init, ", ") .. ")"
    end
    return v
end

local function make_ref(ref_val, parent)
    local v = new_value("Ref")
    v.ref = ref_val
    v.parent = parent
    v.print = function(self) return self.ref:print() end
    return v
end

-- ============================================================
-- Variable Table
-- ============================================================

local function new_vartable()
    return {
        scopes = { {} },  -- depth 0 is global
        depth = 0
    }
end

local function vartable_set(vt, name, value, set_depth, allow_shadowing)
    set_depth = set_depth or 0
    if not allow_shadowing then
        local d = set_depth
        while d >= 0 do
            if vt.scopes[d + 1] and vt.scopes[d + 1][name] ~= nil then
                vt.scopes[d + 1][name] = value
                return
            end
            d = d - 1
        end
    end
    -- Create new variable at set_depth (shadowing or first declaration)
    if not vt.scopes[set_depth + 1] then
        vt.scopes[set_depth + 1] = {}
    end
    vt.scopes[set_depth + 1][name] = value
end

local function vartable_get(vt, name, current_only, up_to_current, exact_depth)
    local start = exact_depth or 0
    local stop = 0
    if current_only then
        stop = start
    end
    if up_to_current then
        stop = 0
    end
    for d = start, stop, -1 do
        if vt.scopes[d + 1] and vt.scopes[d + 1][name] ~= nil then
            return vt.scopes[d + 1][name]
        end
    end
    return nil
end

local function vartable_gc(vt, depth)
    depth = depth or vt.depth
    if vt.scopes[depth + 1] then
        vt.scopes[depth + 1] = {}
    end
end

local function vartable_gc_by_names(vt, names, depth)
    depth = depth or vt.depth
    if not vt.scopes[depth + 1] then return end
    for _, name in ipairs(names) do
        vt.scopes[depth + 1][name] = nil
    end
end

-- ============================================================
-- Expression Parser / Evaluator
-- ============================================================

local ops = {
    negative = "0n", log_not = "!", bit_not = "~",
    exp = "**", mod = "%", div = "/", mul = "*", sub = "-", add = "+",
    l_shift = "<<", r_shift = ">>",
    lt = "<", lte = "<=", gt = ">", gte = ">=",
    eq = "==", neq = "!=",
    bit_and = "&", bit_xor = "^", bit_or = "|",
    log_and = "&&", log_or = "||",
    if_null = "??",
    t_if = "?", t_else = ":",
    left = "(", right = ")",
    as = "as", walrus = ":=",
    integer = "int", floating = "float", string = "str"
}

local op_order = {
    [ops.as] = 16,
    [ops.if_null] = 15,
    [ops.negative] = 14, [ops.log_not] = 14, [ops.bit_not] = 14,
    [ops.exp] = 13,
    [ops.mul] = 12, [ops.div] = 12, [ops.mod] = 12,
    [ops.add] = 11, [ops.sub] = 11,
    [ops.l_shift] = 10, [ops.r_shift] = 10,
    [ops.lt] = 9, [ops.lte] = 9, [ops.gt] = 9, [ops.gte] = 9,
    [ops.eq] = 8, [ops.neq] = 8,
    [ops.bit_and] = 7,
    [ops.bit_xor] = 6,
    [ops.bit_or] = 5,
    [ops.log_and] = 4,
    [ops.log_or] = 3,
    [ops.t_if] = 2, [ops.t_else] = 2,
    [ops.walrus] = 1,
}

local function is_operator(token)
    return op_order[token] ~= nil
end

local function tokenize_expr(expr)
    local tokens = {}
    local i = 1
    local n = #expr

    while i <= n do
        local c = expr:sub(i, i)

        if c == ' ' or c == '\t' or c == '\n' or c == '\r' then
            i = i + 1
        elseif c == '"' then
            -- String literal
            local start = i
            i = i + 1
            while i <= n do
                if expr:sub(i, i) == '"' then
                    break
                elseif expr:sub(i, i) == '\\' then
                    i = i + 1
                end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif c == '[' then
            -- List literal
            local depth = 0
            local start = i
            while i <= n do
                if expr:sub(i, i) == '"' then
                    local j = i + 1
                    while j <= n do
                        if expr:sub(j, j) == '"' then break end
                        if expr:sub(j, j) == '\\' then j = j + 1 end
                        j = j + 1
                    end
                    i = j
                end
                if expr:sub(i, i) == '[' then depth = depth + 1 end
                if expr:sub(i, i) == ']' then depth = depth - 1 end
                if depth == 0 then break end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif c == '#' and expr:sub(i+1, i+1) == '(' then
            -- Dict literal
            local depth = 0
            local start = i
            i = i + 1  -- skip #
            while i <= n do
                if expr:sub(i, i) == '"' then
                    local j = i + 1
                    while j <= n do
                        if expr:sub(j, j) == '"' then break end
                        if expr:sub(j, j) == '\\' then j = j + 1 end
                        j = j + 1
                    end
                    i = j
                end
                if expr:sub(i, i) == '(' then depth = depth + 1 end
                if expr:sub(i, i) == ')' then depth = depth - 1 end
                if depth == 0 then break end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif c == '(' then
            -- Sub-expression or dict literal
            local depth = 0
            local start = i
            while i <= n do
                if expr:sub(i, i) == '"' then
                    local j = i + 1
                    while j <= n do
                        if expr:sub(j, j) == '"' then break end
                        if expr:sub(j, j) == '\\' then j = j + 1 end
                        j = j + 1
                    end
                    i = j
                end
                if expr:sub(i, i) == '(' then depth = depth + 1 end
                if expr:sub(i, i) == ')' then depth = depth - 1 end
                if depth == 0 then break end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif (c >= '0' and c <= '9') or (c == '-' and (expr:sub(i+1, i+1) >= '0' and expr:sub(i+1, i+1) <= '9')) then
            -- Number
            local start = i
            if c == '-' then i = i + 1 end
            while i <= n and ((expr:sub(i, i) >= '0' and expr:sub(i, i) <= '9') or expr:sub(i, i) == '.') do
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i - 1))
        elseif c == 'f' and expr:sub(i+1, i+1) == '(' then
            -- f-string
            local depth = 0
            local start = i
            i = i + 1  -- skip f
            while i <= n do
                if expr:sub(i, i) == '"' then
                    local j = i + 1
                    while j <= n do
                        if expr:sub(j, j) == '"' then break end
                        if expr:sub(j, j) == '\\' then j = j + 1 end
                        j = j + 1
                    end
                    i = j
                end
                if expr:sub(i, i) == '(' then depth = depth + 1 end
                if expr:sub(i, i) == ')' then depth = depth - 1 end
                if depth == 0 then break end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif c == '$' and expr:sub(i+1, i+1) == '(' then
            -- Substitution
            local depth = 0
            local start = i
            i = i + 1  -- skip $
            while i <= n do
                if expr:sub(i, i) == '"' then
                    local j = i + 1
                    while j <= n do
                        if expr:sub(j, j) == '"' then break end
                        if expr:sub(j, j) == '\\' then j = j + 1 end
                        j = j + 1
                    end
                    i = j
                end
                if expr:sub(i, i) == '(' then depth = depth + 1 end
                if expr:sub(i, i) == ')' then depth = depth - 1 end
                if depth == 0 then break end
                i = i + 1
            end
            table.insert(tokens, expr:sub(start, i))
            i = i + 1
        elseif (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_' or c == '&' then
            -- Variable or keyword operator
            local start = i
            if c == '&' then i = i + 1 end
            while i <= n and ((expr:sub(i, i) >= 'a' and expr:sub(i, i) <= 'z') or (expr:sub(i, i) >= 'A' and expr:sub(i, i) <= 'Z') or (expr:sub(i, i) >= '0' and expr:sub(i, i) <= '9') or expr:sub(i, i) == '_') do
                i = i + 1
            end
            local word = expr:sub(start, i - 1)
            -- Check for bracket access
            while i <= n and expr:sub(i, i) == '[' do
                local bdepth = 0
                local bstart = i
                while i <= n do
                    if expr:sub(i, i) == '"' then
                        local j = i + 1
                        while j <= n do
                            if expr:sub(j, j) == '"' then break end
                            if expr:sub(j, j) == '\\' then j = j + 1 end
                            j = j + 1
                        end
                        i = j
                    end
                    if expr:sub(i, i) == '[' then bdepth = bdepth + 1 end
                    if expr:sub(i, i) == ']' then bdepth = bdepth - 1 end
                    if bdepth == 0 then break end
                    i = i + 1
                end
                word = word .. expr:sub(bstart, i)
                i = i + 1
            end
            table.insert(tokens, word)
        elseif c == '<' and expr:sub(i+1, i+1) == '<' then
            table.insert(tokens, "<<"); i = i + 2
        elseif c == '>' and expr:sub(i+1, i+1) == '>' then
            table.insert(tokens, ">>"); i = i + 2
        elseif c == '=' and expr:sub(i+1, i+1) == '=' then
            table.insert(tokens, "=="); i = i + 2
        elseif c == '!' and expr:sub(i+1, i+1) == '=' then
            table.insert(tokens, "!="); i = i + 2
        elseif c == '<' and expr:sub(i+1, i+1) == '=' then
            table.insert(tokens, "<="); i = i + 2
        elseif c == '>' and expr:sub(i+1, i+1) == '=' then
            table.insert(tokens, ">="); i = i + 2
        elseif c == '*' and expr:sub(i+1, i+1) == '*' then
            table.insert(tokens, "**"); i = i + 2
        elseif c == '&' and expr:sub(i+1, i+1) == '&' then
            table.insert(tokens, "&&"); i = i + 2
        elseif c == '|' and expr:sub(i+1, i+1) == '|' then
            table.insert(tokens, "||"); i = i + 2
        elseif c == '?' and expr:sub(i+1, i+1) == '?' then
            table.insert(tokens, "??"); i = i + 2
        elseif c == ':' and expr:sub(i+1, i+1) == '=' then
            table.insert(tokens, ":="); i = i + 2
        else
            table.insert(tokens, c)
            i = i + 1
        end
    end

    return tokens
end

local function resolve_string(s)
    if s:sub(1, 1) == '"' and s:sub(-1, -1) == '"' then
        local inner = s:sub(2, -2)
        inner = inner:gsub("\\n", "\n")
        inner = inner:gsub("\\t", "\t")
        inner = inner:gsub("\\\\", "\\")
        inner = inner:gsub("\\\"", "\"")
        return inner
    end
    return s
end

local function is_var(token)
    if token == "" then return false end
    local c = token:sub(1, 1)
    if not ((c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or c == '_' or c == '&') then
        return false
    end
    local i = (c == '&') and 2 or 1
    while i <= #token do
        local ch = token:sub(i, i)
        if ch == '[' then
            -- Scan through balanced brackets; anything after ] (other than another [) is invalid
            local bdepth = 0
            while i <= #token do
                local bc = token:sub(i, i)
                if bc == '[' then bdepth = bdepth + 1
                elseif bc == ']' then
                    bdepth = bdepth - 1
                    if bdepth == 0 then i = i + 1; break end
                end
                i = i + 1
            end
            -- After ], must be end or another [
            if i <= #token and token:sub(i, i) ~= '[' then return false end
        elseif not ((ch >= 'a' and ch <= 'z') or (ch >= 'A' and ch <= 'Z') or
                (ch >= '0' and ch <= '9') or ch == '_') then
            return false
        else
            i = i + 1
        end
    end
    return true
end

local function is_number(token)
    if type(token) ~= "string" then return false end
    return token:match("^-?%d+%.?%d*$") ~= nil
end

local function is_string(token)
    if type(token) ~= "string" then return false end
    if token:sub(1, 1) ~= '"' then return false end
    local i = 2
    while i <= #token do
        local c = token:sub(i, i)
        if c == '\\' then i = i + 2
        elseif c == '"' then return i == #token
        else i = i + 1
        end
    end
    return false
end

local function to_number(val)
    if type(val) == "number" then return val end
    if type(val) == "string" then
        local n = tonumber(val)
        if n then return n end
        if val:sub(1,1) == '"' and val:sub(-1,-1) == '"' then
            n = tonumber(val:sub(2, -2))
            if n then return n end
        end
    end
    if type(val) == "table" and val.type == "Number" then
        return tonumber(val.val)
    end
    if type(val) == "table" and val.type == "String" then
        return tonumber(val.val)
    end
    return 0
end

local function to_str_val(val)
    if type(val) == "string" then return val end
    if type(val) == "number" then return tostring(val) end
    if type(val) == "table" then
        if val.type == "String" then return val.val end
        if val.type == "Number" then return val.val end
        return val:print()
    end
    return tostring(val)
end

-- Shunting-yard expression evaluator
eval_expr = function(expr_str, globals, functions, depth, allow_ref)
    -- Already-evaluated Value object (from RPN stack intermediate)
    if type(expr_str) == "table" then return expr_str end

    if expr_str == nil or expr_str == "" then
        return make_null()
    end

    -- Direct literal handling
    if is_number(expr_str) then
        return make_number(expr_str)
    end
    if is_string(expr_str) then
        return make_string(resolve_string(expr_str))
    end

    -- Direct variable lookup
    if is_var(expr_str) then
        local var_name = expr_str
        local indices = {}
        local bracket_start = var_name:find("%[")
        if bracket_start then
            local base = var_name:sub(1, bracket_start - 1)
            local idx_str = var_name:sub(bracket_start)
            -- Parse all bracket indices
            local i = 1
            while i <= #idx_str do
                if idx_str:sub(i, i) == '[' then
                    local bdepth = 0
                    local bstart = i
                    while i <= #idx_str do
                        if idx_str:sub(i, i) == '[' then bdepth = bdepth + 1 end
                        if idx_str:sub(i, i) == ']' then bdepth = bdepth - 1 end
                        if bdepth == 0 then break end
                        i = i + 1
                    end
                    local inner = idx_str:sub(bstart + 1, i - 1)
                    table.insert(indices, eval_expr(inner, globals, functions, depth))
                    i = i + 1
                else
                    i = i + 1
                end
            end
            var_name = base
        end

        local val = vartable_get(globals.vt, var_name, false, true, depth)
        if val == nil then
            return make_null()
        end
        if val.type == "Ref" then
            val = val.ref
        end
        -- Apply indices
        for _, idx in ipairs(indices) do
            local idx_val = to_str_val(idx)
            if val.type == "List" then
                local n = tonumber(idx_val) or 0
                val = val.items[n + 1] or make_null()
            elseif val.type == "Dict" then
                local key = idx_val
                if key:sub(1,1) == '"' then key = key:sub(2, -2) end
                val = val.dict[key] or make_null()
            elseif val.type == "String" then
                local n = tonumber(idx_val) or 0
                val = make_string(val.val:sub(n + 1, n + 1))
            end
        end
        if allow_ref and expr_str:sub(1,1) == '&' then
            return make_ref(val)
        end
        if val.type == "Ref" then val = val.ref end
        return val
    end

    -- f-string
    if expr_str:sub(1, 1) == 'f' and expr_str:sub(2, 2) == '(' then
        local inner = expr_str:sub(3, -2)
        -- Parse f-string components: format string, args...
        local parts = {}
        local i = 1
        local n = #inner
        local in_string = false
        local current = ""
        while i <= n do
            local c = inner:sub(i, i)
            if c == '"' and not in_string then
                in_string = true
                current = current .. c
            elseif c == '"' and in_string then
                current = current .. c
                in_string = false
            elseif c == ',' and not in_string then
                table.insert(parts, current)
                current = ""
            else
                current = current .. c
            end
            i = i + 1
        end
        if current ~= "" then
            table.insert(parts, current)
        end
        if #parts == 0 then return make_string("") end
        local fmt = to_str_val(eval_expr(parts[1], globals, functions, depth))
        local result = fmt
        for i = 2, #parts do
            local arg = to_str_val(eval_expr(parts[i], globals, functions, depth))
            result = result:gsub("{}", arg, 1)
        end
        return make_string(result)
    end

    -- $(expr) substitution — handles builtins, function calls, and expressions
    -- Only when the ENTIRE token is a single $() substitution (balanced parens end at last char).
    if expr_str:sub(1, 1) == '$' and expr_str:sub(2, 2) == '(' then
        local pdepth = 0
        local full_subst = false
        for k = 2, #expr_str do
            local ch = expr_str:sub(k, k)
            if ch == '(' then pdepth = pdepth + 1
            elseif ch == ')' then
                pdepth = pdepth - 1
                if pdepth == 0 then
                    full_subst = (k == #expr_str)
                    break
                end
            end
        end
        if not full_subst then goto not_subst end
        local inner = expr_str:sub(3, -2):gsub("^%s*(.-)%s*$", "%1")

        -- Check if inner starts with a known builtin name
        local bi_name = inner:match("^([%a][%w_]*)")
        if bi_name and builtins[bi_name] then
            -- Parse args: everything after builtin name, split by spaces/commas (depth-aware)
            local rest = inner:sub(#bi_name + 1):gsub("^%s+", "")
            local target = ""
            local arrow = rest:find("%s*%->%s*")
            if arrow then
                target = rest:sub(arrow):match("->%s*(.+)") or ""
                rest = rest:sub(1, arrow - 1)
            end
            local args = {}
            local i = 1
            while i <= #rest do
                while i <= #rest and (rest:sub(i,i) == ' ' or rest:sub(i,i) == ',') do i = i + 1 end
                if i > #rest then break end
                -- Read one value token
                local c = rest:sub(i, i)
                local val_end = i
                if c == '"' then
                    val_end = i + 1
                    while val_end <= #rest do
                        if rest:sub(val_end,val_end) == '"' then break end
                        if rest:sub(val_end,val_end) == '\\' then val_end = val_end + 1 end
                        val_end = val_end + 1
                    end
                    table.insert(args, rest:sub(i, val_end))
                    i = val_end + 1
                elseif c == '[' or c == '(' or (c == '#' and rest:sub(i+1,i+1) == '(') then
                    local open = (c == '#') and '(' or c
                    local close = (open == '[') and ']' or ')'
                    local start = (c == '#') and i + 1 or i
                    local d = 0
                    local j = start
                    while j <= #rest do
                        if rest:sub(j,j) == open then d = d + 1
                        elseif rest:sub(j,j) == close then d = d - 1; if d == 0 then break end
                        end
                        j = j + 1
                    end
                    table.insert(args, rest:sub(i, j))
                    i = j + 1
                else
                    -- read until whitespace
                    local start = i
                    while i <= #rest and rest:sub(i,i) ~= ' ' and rest:sub(i,i) ~= ',' do
                        i = i + 1
                    end
                    table.insert(args, rest:sub(start, i - 1))
                end
            end
            return builtins[bi_name](args, target, globals, functions, depth) or make_null()
        end

        -- Function call inside $()
        if inner:sub(1,1) == ':' then
            local fn_name = inner:match("^:([%a_][%w_]*)")
            if fn_name and functions[fn_name] then
                local rest = inner:sub(#fn_name + 2):gsub("^%s+", "")
                -- quick single-arg parse
                local args = {}
                if rest ~= "" then table.insert(args, rest) end
                local fake_token = { head = inner:sub(1, #fn_name+1), values = args, target = "", init = {} }
                -- Just evaluate the arg expressions
                local evaled = {}
                for _, a in ipairs(args) do table.insert(evaled, to_str_val(eval_expr(a, globals, functions, depth))) end
                -- build mini-call (simplified)
            end
        end

        -- Fall through: evaluate as a mathematical expression
        return eval_expr(inner, globals, functions, depth)
    end
    ::not_subst::

    -- List literal
    if expr_str:sub(1, 1) == '[' then
        local inner = expr_str:sub(2, -2)
        local items = {}
        if inner:gsub("%s", "") == "" then
            return make_list(items)
        end
        local parts = {}
        local i = 1
        local n = #inner
        local brace_depth = 0
        local current = ""
        while i <= n do
            local c = inner:sub(i, i)
            if c == '"' then
                local j = i + 1
                while j <= n do
                    if inner:sub(j, j) == '"' then break end
                    if inner:sub(j, j) == '\\' then j = j + 1 end
                    j = j + 1
                end
                current = current .. inner:sub(i, j)
                i = j + 1
            elseif c == '[' or c == '(' then
                brace_depth = brace_depth + 1
                current = current .. c
                i = i + 1
            elseif c == ']' or c == ')' then
                brace_depth = brace_depth - 1
                current = current .. c
                i = i + 1
            elseif c == ',' and brace_depth == 0 then
                table.insert(parts, current)
                current = ""
                i = i + 1
            else
                current = current .. c
                i = i + 1
            end
        end
        if current ~= "" then
            table.insert(parts, current)
        end
        for _, p in ipairs(parts) do
            p = p:gsub("^%s*(.-)%s*$", "%1")
            if p ~= "" then
                table.insert(items, eval_expr(p, globals, functions, depth))
            end
        end
        return make_list(items)
    end

    -- Dict literal
    if expr_str:sub(1, 1) == '#' and expr_str:sub(2, 2) == '(' then
        local inner = expr_str:sub(3, -2)
        local dict = {}
        local keys = {}
        if inner:gsub("%s", "") == "" then
            return make_dict(dict, keys)
        end
        local parts = {}
        local i = 1
        local n = #inner
        local brace_depth = 0
        local current = ""
        while i <= n do
            local c = inner:sub(i, i)
            if c == '"' then
                local j = i + 1
                while j <= n do
                    if inner:sub(j, j) == '"' then break end
                    if inner:sub(j, j) == '\\' then j = j + 1 end
                    j = j + 1
                end
                current = current .. inner:sub(i, j)
                i = j + 1
            elseif c == '(' or c == '[' then
                brace_depth = brace_depth + 1
                current = current .. c
                i = i + 1
            elseif c == ')' or c == ']' then
                brace_depth = brace_depth - 1
                current = current .. c
                i = i + 1
            elseif c == ',' and brace_depth == 0 then
                table.insert(parts, current)
                current = ""
                i = i + 1
            else
                current = current .. c
                i = i + 1
            end
        end
        if current ~= "" then
            table.insert(parts, current)
        end
        for _, p in ipairs(parts) do
            p = p:gsub("^%s*(.-)%s*$", "%1")
            if p ~= "" then
                local colon_pos = p:find(":")
                if colon_pos then
                    local key = p:sub(1, colon_pos - 1):gsub("^%s*(.-)%s*$", "%1")
                    local val = p:sub(colon_pos + 1):gsub("^%s*(.-)%s*$", "%1")
                    if key:sub(1,1) == '"' then key = key:sub(2, -2) end
                    table.insert(keys, key)
                    dict[key] = eval_expr(val, globals, functions, depth)
                end
            end
        end
        return make_dict(dict, keys)
    end

    -- General expression - tokenize and evaluate
    local tokens = tokenize_expr(expr_str)
    if #tokens == 0 then return make_null() end
    if #tokens == 1 then
        return eval_expr(tokens[1], globals, functions, depth)
    end

    -- Shunting-yard algorithm
    local output = {}
    local op_stack = {}

    local function push_op(op)
        while #op_stack > 0 do
            local top = op_stack[#op_stack]
            if top == "(" then break end
            if (op_order[top] or 0) >= (op_order[op] or 0) then
                table.insert(output, table.remove(op_stack))
            else
                break
            end
        end
        table.insert(op_stack, op)
    end

    for i, token in ipairs(tokens) do
        if token == "(" then
            table.insert(op_stack, token)
        elseif token == ")" then
            while #op_stack > 0 and op_stack[#op_stack] ~= "(" do
                table.insert(output, table.remove(op_stack))
            end
            if #op_stack > 0 then table.remove(op_stack) end
        elseif is_operator(token) then
            -- Handle unary minus and unary operators
            if token == "-" and (i == 1 or is_operator(tokens[i-1]) or tokens[i-1] == "(") then
                token = ops.negative
            end
            push_op(token)
        else
            table.insert(output, token)
        end
    end

    while #op_stack > 0 do
        table.insert(output, table.remove(op_stack))
    end

    -- Evaluate RPN
    local stack = {}
    for _, token in ipairs(output) do
        if is_operator(token) then
            if token == ops.negative then
                local a = table.remove(stack)
                local av = to_number(eval_expr(a, globals, functions, depth))
                table.insert(stack, make_number(-av))
            elseif token == ops.log_not then
                local a = table.remove(stack)
                local av = to_number(eval_expr(a, globals, functions, depth))
                table.insert(stack, av ~= 0 and make_number(0) or make_number(1))
            elseif token == ops.bit_not then
                local a = table.remove(stack)
                local av = to_number(eval_expr(a, globals, functions, depth))
                table.insert(stack, make_number(~math.floor(av)))
            elseif token == ops.string or token == ops.integer or token == ops.floating then
                local a = table.remove(stack)
                local av = eval_expr(a, globals, functions, depth)
                if token == ops.string then
                    table.insert(stack, make_string(to_str_val(av)))
                elseif token == ops.integer then
                    table.insert(stack, make_number(math.floor(to_number(av))))
                elseif token == ops.floating then
                    table.insert(stack, make_number(to_number(av)))
                end
            elseif token == ops.as then
                local a = table.remove(stack)
                local b = table.remove(stack)
                local bv = to_number(eval_expr(b, globals, functions, depth))
                local av = eval_expr(a, globals, functions, depth)
                if av.type == "String" then
                    table.insert(stack, make_string(av.val:rep(math.floor(bv))))
                elseif av.type == "List" then
                    local items = {}
                    for i = 1, math.floor(bv) do
                        for _, item in ipairs(av.items) do
                            table.insert(items, item)
                        end
                    end
                    table.insert(stack, make_list(items))
                else
                    table.insert(stack, make_number(to_number(av) * bv))
                end
            elseif token == ops.if_null then
                local a = table.remove(stack)
                local b = table.remove(stack)
                local av = eval_expr(a, globals, functions, depth)
                if av.type == "Null" or (av.type == "String" and av.val == "") or (av.type == "Number" and av.val == "0") then
                    table.insert(stack, eval_expr(b, globals, functions, depth))
                else
                    table.insert(stack, av)
                end
            elseif token == ops.t_if or token == ops.t_else then
                local a = table.remove(stack)
                local b = table.remove(stack)
                local c = table.remove(stack)
                local cv = eval_expr(c, globals, functions, depth)
                local cond = cv.type ~= "Null" and not (cv.type == "Number" and cv.val == "0") and not (cv.type == "String" and cv.val == "")
                if token == ops.t_else then cond = not cond end
                if cond then
                    table.insert(stack, eval_expr(b, globals, functions, depth))
                else
                    table.insert(stack, eval_expr(a, globals, functions, depth))
                end
            elseif token == ops.walrus then
                local a = table.remove(stack)
                local b = table.remove(stack)
                local val = eval_expr(b, globals, functions, depth)
                vartable_set(globals.vt, a, val, depth)
                table.insert(stack, val)
            else
                -- a = right operand (popped first), b = left operand
                local a = table.remove(stack)
                local b = table.remove(stack)
                local rv = eval_expr(a, globals, functions, depth)  -- right
                local lv = eval_expr(b, globals, functions, depth)  -- left
                local rn = to_number(rv)
                local ln = to_number(lv)

                if token == ops.add then
                    if lv.type == "String" or rv.type == "String" then
                        table.insert(stack, make_string(to_str_val(lv) .. to_str_val(rv)))
                    elseif lv.type == "List" and rv.type == "List" then
                        local items = {}
                        for _, item in ipairs(lv.items) do table.insert(items, item) end
                        for _, item in ipairs(rv.items) do table.insert(items, item) end
                        table.insert(stack, make_list(items))
                    else
                        table.insert(stack, make_number(ln + rn))
                    end
                elseif token == ops.sub then
                    table.insert(stack, make_number(ln - rn))
                elseif token == ops.mul then
                    if lv.type == "String" and rv.type == "Number" then
                        table.insert(stack, make_string(lv.val:rep(math.floor(rn))))
                    elseif lv.type == "List" and rv.type == "Number" then
                        local items = {}
                        for i = 1, math.floor(rn) do
                            for _, item in ipairs(lv.items) do table.insert(items, item) end
                        end
                        table.insert(stack, make_list(items))
                    else
                        table.insert(stack, make_number(ln * rn))
                    end
                elseif token == ops.div then
                    table.insert(stack, make_number(ln / rn))
                elseif token == ops.mod then
                    table.insert(stack, make_number(ln % rn))
                elseif token == ops.exp then
                    table.insert(stack, make_number(ln ^ rn))
                elseif token == ops.l_shift then
                    table.insert(stack, make_number(math.floor(ln) << math.floor(rn)))
                elseif token == ops.r_shift then
                    table.insert(stack, make_number(math.floor(ln) >> math.floor(rn)))
                elseif token == ops.lt then
                    table.insert(stack, make_number(ln < rn and 1 or 0))
                elseif token == ops.lte then
                    table.insert(stack, make_number(ln <= rn and 1 or 0))
                elseif token == ops.gt then
                    table.insert(stack, make_number(ln > rn and 1 or 0))
                elseif token == ops.gte then
                    table.insert(stack, make_number(ln >= rn and 1 or 0))
                elseif token == ops.eq then
                    table.insert(stack, make_number(to_str_val(lv) == to_str_val(rv) and 1 or 0))
                elseif token == ops.neq then
                    table.insert(stack, make_number(to_str_val(lv) ~= to_str_val(rv) and 1 or 0))
                elseif token == ops.bit_and then
                    table.insert(stack, make_number(math.floor(ln) & math.floor(rn)))
                elseif token == ops.bit_xor then
                    table.insert(stack, make_number(math.floor(ln) ~ math.floor(rn)))
                elseif token == ops.bit_or then
                    table.insert(stack, make_number(math.floor(ln) | math.floor(rn)))
                elseif token == ops.log_and then
                    table.insert(stack, make_number((ln ~= 0 and rn ~= 0) and 1 or 0))
                elseif token == ops.log_or then
                    table.insert(stack, make_number((ln ~= 0 or rn ~= 0) and 1 or 0))
                end
            end
        else
            table.insert(stack, token)
        end
    end

    if #stack == 0 then return make_null() end
    local result = stack[#stack]
    if type(result) == "string" then
        return eval_expr(result, globals, functions, depth)
    end
    return result
end

-- ============================================================
-- Built-in Functions
-- ============================================================

builtins = {}

builtins["stdout"] = function(args, target, globals, functions, depth)
    for _, arg in ipairs(args) do
        local val = eval_expr(arg, globals, functions, depth)
        local s = to_str_val(val)
        if val.type == "String" then
            s = resolve_string(val:print())
        elseif val.type == "Number" then
            s = val.val
        end
        io.write(s)
    end
end

builtins["stdin"] = function(args, target, globals, functions, depth)
    if #args > 0 then
        local prompt = to_str_val(eval_expr(args[1], globals, functions, depth))
        io.write(prompt)
    end
    local input = io.read()
    local val = make_string(input)
    if target and target ~= "" then
        vartable_set(globals.vt, target, val, depth)
    end
    return val
end

builtins["exit"] = function(args, target, globals, functions, depth)
    local code = 0
    if #args > 0 then
        code = math.floor(to_number(eval_expr(args[1], globals, functions, depth)))
    end
    os.exit(code)
end

builtins["warn"] = function(args, target, globals, functions, depth)
    -- Simplified: just toggle warnings
end

builtins["len"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_number(0) end
    local val = eval_expr(args[1], globals, functions, depth)
    local n = 0
    if val.type == "List" then
        n = #val.items
    elseif val.type == "Dict" then
        n = #val.keys
    elseif val.type == "String" then
        n = #val.val
    end
    local result = make_number(n)
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["push"] = function(args, target, globals, functions, depth)
    if #args < 2 then return end
    local list_val = eval_expr(args[1], globals, functions, depth)
    local item = eval_expr(args[2], globals, functions, depth)
    local insert_index = nil
    if #args >= 3 then
        insert_index = math.floor(to_number(eval_expr(args[3], globals, functions, depth)))
    end
    if list_val.type == "List" then
        if insert_index then
            table.insert(list_val.items, insert_index + 1, item)
        else
            table.insert(list_val.items, item)
        end
    end
end

builtins["first"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_null()
    if val.type == "List" and #val.items > 0 then
        result = val.items[1]
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["last"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_null()
    if val.type == "List" and #val.items > 0 then
        result = val.items[#val.items]
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["pop"] = function(args, target, globals, functions, depth)
    if #args < 1 then return end
    local val = eval_expr(args[1], globals, functions, depth)
    if val.type == "List" and #val.items > 0 then
        table.remove(val.items)
    end
end

builtins["popFirst"] = function(args, target, globals, functions, depth)
    if #args < 1 then return end
    local val = eval_expr(args[1], globals, functions, depth)
    if val.type == "List" and #val.items > 0 then
        table.remove(val.items, 1)
    end
end

builtins["reverse"] = function(args, target, globals, functions, depth)
    if #args < 1 then return end
    local val = eval_expr(args[1], globals, functions, depth)
    if val.type == "List" then
        local reversed = {}
        for i = #val.items, 1, -1 do
            table.insert(reversed, val.items[i])
        end
        val.items = reversed
    end
end

builtins["extend"] = function(args, target, globals, functions, depth)
    if #args < 2 then return make_null() end
    local a = eval_expr(args[1], globals, functions, depth)
    local b = eval_expr(args[2], globals, functions, depth)
    local items = {}
    if a.type == "List" then
        for _, item in ipairs(a.items) do table.insert(items, item) end
    end
    if b.type == "List" then
        for _, item in ipairs(b.items) do table.insert(items, item) end
    end
    local result = make_list(items)
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["flat"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local level = 1
    if #args >= 2 then
        level = math.floor(to_number(eval_expr(args[2], globals, functions, depth)))
    end
    local function flatten(list, l)
        local result = {}
        for _, item in ipairs(list) do
            if item.type == "List" and l > 0 then
                local sub = flatten(item.items, l - 1)
                for _, subitem in ipairs(sub) do
                    table.insert(result, subitem)
                end
            else
                table.insert(result, item)
            end
        end
        return result
    end
    local result = make_null()
    if val.type == "List" then
        result = make_list(flatten(val.items, level))
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["keys"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_null()
    if val.type == "Dict" then
        local items = {}
        for _, key in ipairs(val.keys) do
            table.insert(items, make_string(key))
        end
        result = make_list(items)
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["values"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_null()
    if val.type == "Dict" then
        local items = {}
        for _, key in ipairs(val.keys) do
            table.insert(items, val.dict[key])
        end
        result = make_list(items)
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["items"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_null()
    if val.type == "Dict" then
        local items = {}
        for _, key in ipairs(val.keys) do
            local pair = make_list({make_string(key), val.dict[key]})
            table.insert(items, pair)
        end
        result = make_list(items)
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["update"] = function(args, target, globals, functions, depth)
    if #args < 2 then return make_null() end
    local a = eval_expr(args[1], globals, functions, depth)
    local b = eval_expr(args[2], globals, functions, depth)
    local result = make_null()
    if a.type == "Dict" and b.type == "Dict" then
        local dict = {}
        local keys = {}
        for _, key in ipairs(a.keys) do
            dict[key] = a.dict[key]
            table.insert(keys, key)
        end
        for _, key in ipairs(b.keys) do
            if dict[key] == nil then table.insert(keys, key) end
            dict[key] = b.dict[key]
        end
        result = make_dict(dict, keys)
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["exists"] = function(args, target, globals, functions, depth)
    if #args < 2 then return make_number(0) end
    local dict_val = eval_expr(args[1], globals, functions, depth)
    local key = to_str_val(eval_expr(args[2], globals, functions, depth))
    local result = make_number(0)
    if dict_val.type == "Dict" then
        if dict_val.dict[key] ~= nil then
            result = make_number(1)
        end
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["type"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_string("null") end
    local val = eval_expr(args[1], globals, functions, depth)
    local result = make_string(val.type or "null")
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["style"] = function(args, target, globals, functions, depth)
    -- ANSI styles - simplified
    local styles = {
        reset = "\27[0m", bold = "\27[1m", dim = "\27[2m",
        red = "\27[31m", green = "\27[32m", yellow = "\27[33m",
        blue = "\27[34m", magenta = "\27[35m", cyan = "\27[36m",
        white = "\27[37m", black = "\27[30m"
    }
    for _, arg in ipairs(args) do
        local s = to_str_val(eval_expr(arg, globals, functions, depth))
        if s:sub(1,1) == '"' then s = s:sub(2, -2) end
        if styles[s] then
            io.write(styles[s])
        end
    end
end

builtins["defer"] = function(args, target, globals, functions, depth)
    if depth == 0 then
        error("defer outside function")
    end
    for i = #args, 1, -1 do
        table.insert(globals.defer_stack, {args[i], depth})
    end
end

builtins["slice"] = function(args, target, globals, functions, depth)
    if #args < 1 then return make_null() end
    local val = eval_expr(args[1], globals, functions, depth)
    local start_idx = 0
    local end_idx = nil
    if #args >= 2 then start_idx = math.floor(to_number(eval_expr(args[2], globals, functions, depth))) end
    if #args >= 3 then end_idx = math.floor(to_number(eval_expr(args[3], globals, functions, depth))) end
    local result = make_null()
    if val.type == "List" then
        local items = {}
        local s = start_idx + 1
        local e = end_idx or #val.items
        for i = s, e do
            if val.items[i] then table.insert(items, val.items[i]) end
        end
        result = make_list(items)
    elseif val.type == "String" then
        result = make_string(val.val:sub(start_idx + 1, end_idx))
    end
    if target and target ~= "" then
        vartable_set(globals.vt, target, result, depth)
    end
    return result
end

builtins["remove"] = function(args, target, globals, functions, depth)
    if #args < 2 then return end
    local val = eval_expr(args[1], globals, functions, depth)
    local idx = math.floor(to_number(eval_expr(args[2], globals, functions, depth)))
    if val.type == "List" then
        table.remove(val.items, idx + 1)
    end
end

builtins["rotate"] = function(args, target, globals, functions, depth)
    if #args < 1 then return end
    local val = eval_expr(args[1], globals, functions, depth)
    if val.type == "List" and #val.items > 0 then
        local first = table.remove(val.items, 1)
        table.insert(val.items, first)
    end
end

-- ============================================================
-- Line Execution (The VM)
-- ============================================================

function M.execute(tokens, functions, globals, auto_return, fn_defer, top_return)
    globals = globals or {
        vt = new_vartable(),
        depth = 0,
        defer_stack = {},
        call_stack = {}
    }
    auto_return = auto_return or false
    fn_defer = fn_defer or true
    top_return = top_return or false

    local depth = globals.depth
    local total_tokens = #tokens
    local line = 1
    local conditional_stack = {}
    local loop_stack = {}
    local range_stack = {}
    local init_loop = {}

    while line <= total_tokens do
        local cmd = tokens[line]
        globals.current_line = cmd.line
        local ins = cmd.head
        local cmd_values = cmd.values
        local cmd_size = #cmd_values

        -- Spread values (...list)
        for i = cmd_size, 1, -1 do
            if cmd_values[i] and cmd_values[i]:sub(1, 3) == "..." then
                local operand = cmd_values[i]:sub(4)
                local spread_val = eval_expr(operand, globals, functions, depth)
                if spread_val.type == "List" then
                    table.remove(cmd_values, i)
                    for j = #spread_val.items, 1, -1 do
                        table.insert(cmd_values, i, spread_val.items[j]:print())
                    end
                end
            end
        end
        cmd_size = #cmd_values

        -- Return statement
        if ins == "<-" then
            if #globals.call_stack == 0 and not top_return then
                error("return outside function at line " .. cmd.line)
            end
            -- Execute defer
            while #globals.defer_stack > 0 and globals.defer_stack[#globals.defer_stack][2] >= depth do
                local defer_expr = table.remove(globals.defer_stack)[1]
                eval_expr(defer_expr, globals, functions, depth)
            end
            local result = eval_expr(cmd.target, globals, functions, depth)
            -- Pop call stack depth
            if #globals.call_stack > 0 then
                local original_depth = globals.call_stack[#globals.call_stack][2]
                while depth ~= original_depth do
                    vartable_gc(globals.vt, depth)
                    depth = depth - 1
                end
            end
            globals.depth = depth
            return result
        end

        -- Block open
        if ins == "{" then
            depth = depth + 1
        end

        -- Function call
        if ins:sub(1, 1) == ":" then
            local fn_name = ins:sub(2)
            local fn = functions[fn_name]
            if not fn then
                -- Try to find as a variable holding a function
                local fn_val = vartable_get(globals.vt, fn_name, false, true)
                if fn_val and fn_val.type == "Fn" then
                    fn = fn_val
                else
                    error("undefined function: " .. fn_name .. " at line " .. cmd.line)
                end
            end
            local args_size = cmd_size
            local is_variadic = false
            local last_arg = math.floor(#fn.init / 2)
            if last_arg >= 1 and fn.init[(last_arg - 1) * 2 + 1] and fn.init[(last_arg - 1) * 2 + 1]:sub(1, 3) == "..." then
                is_variadic = true
            end

            depth = depth + 1
            if not globals.vt.scopes[depth + 1] then
                globals.vt.scopes[depth + 1] = {}
            end

            local arg = 1
            local all = math.floor(#fn.init / 2)
            if not is_variadic and args_size > all then
                error("too many arguments to function " .. fn_name)
            end
            for a = 1, args_size do
                local arg_idx = (a - 1) * 2 + 1
                if fn.init[arg_idx] and fn.init[arg_idx]:sub(1, 3) == "..." then
                    break
                end
                if is_variadic and a > last_arg then
                    break
                end
                local r_val = cmd_values[a]
                if r_val and r_val:sub(1, 3) == "..." then
                    -- Dict spread
                    local operand = r_val:sub(4)
                    local dict_val = eval_expr(operand, globals, functions, depth - 1)
                    if dict_val.type == "Dict" then
                        for _, key in ipairs(dict_val.keys) do
                            vartable_set(globals.vt, key, dict_val.dict[key], depth)
                        end
                    end
                else
                    vartable_set(globals.vt, fn.init[arg_idx], eval_expr(r_val, globals, functions, depth - 1), depth, true)
                end
                arg = a + 1
            end

            local arg_count = arg - 1
            for rest = arg, all do
                if is_variadic and rest > last_arg then
                    break
                end
                local r_val = fn.init[(rest - 1) * 2 + 2]
                if r_val ~= "undef" then
                    arg_count = arg_count + 1
                end
                if r_val and r_val:sub(1, 1) == '(' then
                    r_val = to_str_val(eval_expr(r_val, globals, functions, depth - 1))
                end
                vartable_set(globals.vt, fn.init[(rest - 1) * 2 + 1], eval_expr(r_val, globals, functions, depth - 1), depth, true)
            end

            if is_variadic then
                local variadic_arg = fn.init[(last_arg - 1) * 2 + 1]:sub(4)
                local variadic_values = {}
                for i = last_arg + 1, args_size do
                    table.insert(variadic_values, eval_expr(cmd_values[i], globals, functions, depth - 1))
                end
                vartable_set(globals.vt, variadic_arg, make_list(variadic_values), depth, true)
            end

            if not is_variadic and arg_count < all then
                error("not enough arguments to function " .. fn_name)
            end

            table.insert(globals.call_stack, {fn_name, depth})
            globals.depth = depth
            local return_value = M.execute(fn.body, functions, globals, false, true, false)
            globals.depth = depth - 1

            if not auto_return then
                if return_value == nil then
                    return_value = make_null()
                end
                if cmd.target and cmd.target ~= "" then
                    local allow_shadowing = vartable_get(globals.vt, cmd.target, false, true) ~= nil
                    globals.depth = depth - 1
                    vartable_set(globals.vt, cmd.target, return_value, depth - 1)
                    globals.depth = depth
                end
            end

            vartable_gc(globals.vt, depth)
            depth = depth - 1
            table.remove(globals.call_stack)
            if auto_return then
                return return_value
            end
            line = line + 1
            goto continue
        end

        -- Re-assignment (group_0)
        if ins == "" and #cmd.init > 0 then
            for i = 1, #cmd.init, 2 do
                local var_name = cmd.init[i]
                local new_val = eval_expr(cmd.init[i + 1], globals, functions, depth)
                local bracket_pos = var_name:find("%[")
                if bracket_pos then
                    local base_name = var_name:sub(1, bracket_pos - 1)
                    local idx_expr = var_name:sub(bracket_pos + 1, -2)
                    local base_val = vartable_get(globals.vt, base_name, false, true, depth)
                    if base_val then
                        local idx = eval_expr(idx_expr, globals, functions, depth)
                        if base_val.type == "List" then
                            local n = math.floor(to_number(idx))
                            base_val.items[n + 1] = new_val
                        elseif base_val.type == "Dict" then
                            local key = to_str_val(idx)
                            if key:sub(1,1) == '"' then key = key:sub(2,-2) end
                            base_val.dict[key] = new_val
                        end
                    end
                else
                    vartable_set(globals.vt, var_name, new_val, depth)
                end
            end
            line = line + 1
            goto continue
        end

        -- Block close
        if ins == "}" then
            vartable_gc(globals.vt, depth)
            depth = depth - 1
            if depth < 0 then depth = 0 end

            -- Loop continuation
            if #loop_stack > 0 and loop_stack[#loop_stack][3] == depth + 1 then
                local top = loop_stack[#loop_stack]
                if top[1] then
                    line = top[2]
                    if tokens[line].values[1] ~= "in" and #tokens[line].values - 1 == 3 then
                        -- C-style for increment
                        eval_expr(tokens[line].values[3], globals, functions, depth + 1)
                    end
                end
                table.remove(loop_stack)
                goto continue
            end
            line = line + 1
            goto continue
        end

        -- continue
        if ins == "continue" then
            if #loop_stack > 0 then
                vartable_gc(globals.vt, depth)
                local top = loop_stack[#loop_stack]
                line = top[2]
                depth = top[3] - 1
                if #tokens[line].values - 1 == 3 then
                    eval_expr(tokens[line].values[3], globals, functions, depth + 1)
                end
                table.remove(loop_stack)
                goto continue
            else
                error("continue outside loop at line " .. cmd.line)
            end
        end

        -- break
        if ins == "break" then
            if #loop_stack > 0 then
                local loop_depth = loop_stack[#loop_stack][3]
                while #loop_stack > 0 and depth ~= loop_depth - 1 do
                    line = line + 1
                    if tokens[line] and tokens[line].head == "}" then
                        vartable_gc(globals.vt, depth)
                        depth = depth - 1
                    end
                end
                table.remove(loop_stack)
                if #init_loop > 0 then
                    vartable_gc_by_names(globals.vt, init_loop[#init_loop][2], depth + 1)
                    table.remove(init_loop)
                end
                goto continue
            else
                error("break outside loop at line " .. cmd.line)
            end
        end

        -- Conditionals and loops with {
        if cmd_size > 0 and cmd_values[cmd_size] == "{" then
            depth = depth + 1
            local current_depth = depth

            if ins == "if" then
                local val = to_str_val(eval_expr(cmd_values[1], globals, functions, depth - 1))
                local condition = val == "1" or val == "true"
                table.insert(conditional_stack, {condition, depth})
                if condition then
                    line = line + 1
                    goto continue
                else
                    -- Skip block
                    while depth ~= current_depth - 1 do
                        line = line + 1
                        if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                            depth = depth + 1
                        end
                        if tokens[line] and tokens[line].head == "}" then
                            depth = depth - 1
                        end
                    end
                    line = line + 1
                    goto continue
                end
            elseif ins == "elif" then
                if #conditional_stack == 0 then
                    error("elif without if at line " .. cmd.line)
                end
                local check = conditional_stack[#conditional_stack]
                if check[2] == current_depth then
                    if not check[1] then
                        local condition = to_str_val(eval_expr(cmd_values[1], globals, functions, depth - 1)) == "1"
                        if condition then
                            table.remove(conditional_stack)
                            table.insert(conditional_stack, {condition, depth})
                            line = line + 1
                            goto continue
                        else
                            while depth ~= current_depth - 1 do
                                line = line + 1
                                if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                                    depth = depth + 1
                                end
                                if tokens[line] and tokens[line].head == "}" then
                                    depth = depth - 1
                                end
                            end
                            line = line + 1
                            goto continue
                        end
                    else
                        while depth ~= current_depth - 1 do
                            line = line + 1
                            if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                                depth = depth + 1
                            end
                            if tokens[line] and tokens[line].head == "}" then
                                depth = depth - 1
                            end
                        end
                        line = line + 1
                        goto continue
                    end
                end
            elseif ins == "else" then
                if #conditional_stack == 0 then
                    error("else without if at line " .. cmd.line)
                end
                local check = conditional_stack[#conditional_stack]
                if check[2] == current_depth then
                    table.remove(conditional_stack)
                    if not check[1] then
                        line = line + 1
                        goto continue
                    else
                        while depth ~= current_depth - 1 do
                            line = line + 1
                            if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                                depth = depth + 1
                            end
                            if tokens[line] and tokens[line].head == "}" then
                                depth = depth - 1
                            end
                        end
                        line = line + 1
                        goto continue
                    end
                end
            elseif ins == "loop" then
                if cmd_values[1] == "in" then
                    -- for-in loop
                    if #range_stack == 0 or range_stack[#range_stack][3] ~= depth then
                        local var = cmd_values[2]
                        local is_ref = var:sub(1, 1) == '&'
                        if is_ref then var = var:sub(2) end
                        local r_val = to_str_val(eval_expr(cmd_values[3], globals, functions, depth - 1))
                        local collection = vartable_get(globals.vt, r_val, false, true)
                        if not collection then
                            collection = eval_expr(r_val, globals, functions, depth - 1)
                        end
                        if collection and collection.type == "Ref" then
                            collection = collection.ref
                        end
                        local index = 0
                        local condition = false
                        if collection and collection.type == "List" then
                            condition = index < #collection.items
                        end
                        if condition then
                            if is_ref then
                                vartable_set(globals.vt, var, make_ref(collection.items[index + 1]), depth)
                            else
                                vartable_set(globals.vt, var, collection.items[index + 1], depth)
                            end
                        end
                        table.insert(range_stack, {collection, var, depth, index, is_ref})
                        table.insert(loop_stack, {condition, line, depth})
                    else
                        local top_range = range_stack[#range_stack]
                        range_stack[#range_stack] = nil
                        local index = top_range[4] + 1
                        local list = top_range[1]
                        local condition = false
                        if list and list.type == "List" then
                            condition = index < #list.items
                        end
                        if not condition then
                            local local_depth = 1
                            while local_depth ~= 0 do
                                line = line + 1
                                if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                                    local_depth = local_depth + 1
                                end
                                if tokens[line] and tokens[line].head == "}" then
                                    local_depth = local_depth - 1
                                end
                            end
                            line = line + 1
                            depth = depth - 1
                            goto continue
                        else
                            if top_range[5] then
                                vartable_set(globals.vt, top_range[2], make_ref(list.items[index + 1]), depth)
                            else
                                vartable_set(globals.vt, top_range[2], list.items[index + 1], depth)
                            end
                            range_stack[#range_stack + 1] = {top_range[1], top_range[2], top_range[3], index, top_range[5]}
                            table.insert(loop_stack, {condition, line, depth})
                        end
                    end
                    if not loop_stack[#loop_stack][1] then
                        range_stack[#range_stack] = nil
                    end
                    line = line + 1
                    goto continue
                else
                    -- while / C-style for
                    local condition = true
                    local segments = cmd_size - 1
                    if segments == 1 then
                        condition = to_str_val(eval_expr(cmd_values[1], globals, functions, depth - 1)) == "1"
                    elseif segments > 1 then
                        if cmd_values[1] and cmd_values[1] ~= "" then
                            if #init_loop == 0 or init_loop[#init_loop][1] ~= depth then
                                globals.vt.depth = depth - 1
                                local var_names = {}
                                -- Parse init expression
                                local init_expr = cmd_values[1]
                                -- Simple var assignment in init
                                local eq_pos = init_expr:find("=")
                                if eq_pos then
                                    local var_name = init_expr:sub(1, eq_pos - 1):gsub("^%s*(.-)%s*$", "%1")
                                    local var_val = init_expr:sub(eq_pos + 1):gsub("^%s*(.-)%s*$", "%1")
                                    vartable_set(globals.vt, var_name, eval_expr(var_val, globals, functions, depth - 1), depth - 1)
                                    table.insert(var_names, var_name)
                                end
                                globals.vt.depth = depth
                                table.insert(init_loop, {depth, var_names})
                            end
                        end
                        if segments >= 2 and cmd_values[2] and cmd_values[2] ~= "" then
                            condition = to_str_val(eval_expr(cmd_values[2], globals, functions, depth - 1)) == "1"
                        end
                    end
                    table.insert(loop_stack, {condition, line, depth})
                    if condition then
                        line = line + 1
                        goto continue
                    else
                        local local_depth = 1
                        while local_depth ~= 0 do
                            line = line + 1
                            if tokens[line] and #tokens[line].values > 0 and tokens[line].values[#tokens[line].values] == "{" then
                                local_depth = local_depth + 1
                            end
                            if tokens[line] and tokens[line].head == "}" then
                                local_depth = local_depth - 1
                            end
                        end
                        line = line + 1
                        depth = depth - 1
                        table.remove(loop_stack)
                        if #init_loop > 0 then
                            vartable_gc_by_names(globals.vt, init_loop[#init_loop][2], depth + 1)
                            table.remove(init_loop)
                        end
                        goto continue
                    end
                end
            end
        end

        -- Built-in instructions
        if builtins[ins] then
            local _result = builtins[ins](cmd_values, cmd.target, globals, functions, depth)
            -- Auto-capture: if the builtin returned a value and a -> target was given,
            -- store it. Builtins that already called vartable_set get an idempotent
            -- re-assign; host-registered functions that only return get it for free.
            if _result ~= nil and cmd.target and cmd.target ~= "" then
                vartable_set(globals.vt, cmd.target, _result, depth)
            end
            line = line + 1
            goto continue
        end

        -- Variable declarations
        if ins == "var" or ins == "const" or ins == "static" then
            for i = 1, #cmd.init, 2 do
                local var_name = cmd.init[i]
                local var_val = cmd.init[i + 1]
                if ins == "static" and vartable_get(globals.vt, var_name, true, false) ~= nil then
                    -- Already exists, skip
                else
                    local val = make_null()
                    if var_val and var_val ~= "undef" then
                        val = eval_expr(var_val, globals, functions, depth)
                    end
                    vartable_set(globals.vt, var_name, val, depth, true)
                end
            end
            line = line + 1
            goto continue
        end

        if ins == "inert" and #cmd.init > 0 then
            for i = 1, #cmd.init, 2 do
                local var_name = cmd.init[i]
                local var_val = cmd.init[i + 1]
                local val = make_null()
                if var_val and var_val ~= "undef" then
                    val = eval_expr(var_val, globals, functions, depth)
                end
                vartable_set(globals.vt, var_name, val, depth, true)
            end
            line = line + 1
            goto continue
        end

        line = line + 1

        ::continue::
    end

    -- Function defer execution
    if fn_defer then
        while #globals.defer_stack > 0 and globals.defer_stack[#globals.defer_stack][2] >= depth do
            local defer_expr = table.remove(globals.defer_stack)[1]
            eval_expr(defer_expr, globals, functions, depth)
        end
    end

    globals.depth = depth
    return nil
end

-- ============================================================
-- Embedding API
-- ============================================================

function M.register(name, fn)
    builtins[name] = fn
    lexer.register_command(name)
end

-- Value constructors for host code used inside M.register callbacks.
-- Each mirrors the internal make_* helpers so host functions can build
-- PicoKal values without reaching into vm internals.
M.value = {
    number = make_number,
    string = make_string,
    list   = make_list,
    dict   = make_dict,
    null   = make_null,
}

function M.new_context(args)
    local ctx = {
        globals = {
            vt         = new_vartable(),
            depth      = 0,
            defer_stack = {},
            call_stack  = {},
        },
        functions = {},
    }
    local args_list = make_list({})
    if args then
        for _, arg in ipairs(args) do
            table.insert(args_list.items, make_string(tostring(arg)))
        end
    end
    vartable_set(ctx.globals.vt, "ARGS", args_list, 0)
    return ctx
end

function M.eval(ctx, source)
    local processed = lexer.preprocess(source)
    local tokens, fns = lexer.tokenize_lines(processed)
    for name, fn in pairs(fns) do
        ctx.functions[name] = fn
    end
    ctx.globals.depth = 0
    M.execute(tokens, ctx.functions, ctx.globals, false, true, false)
end

-- Protected evaluation: returns ok, err instead of raising.
-- On success ok=true, err=nil. On failure ok=false, err=error string.
-- The context is reset to a clean execution state on failure so it remains usable.
function M.pcall(ctx, source)
    local ok, err = pcall(M.eval, ctx, source)
    if not ok then
        ctx.globals.depth      = 0
        ctx.globals.call_stack  = {}
        ctx.globals.defer_stack = {}
        -- Drop any open scopes above depth 0 left by the aborted execution.
        -- Depth 0 (scopes[1]) is the global scope and must be preserved.
        for i = 2, #ctx.globals.vt.scopes do
            ctx.globals.vt.scopes[i] = nil
        end
        return false, tostring(err)
    end
    return true, nil
end

-- ============================================================
-- Public API
-- ============================================================

function M.run(source, args)
    local processed = lexer.preprocess(source)
    local tokens, functions = lexer.tokenize_lines(processed)

    local globals = {
        vt = new_vartable(),
        depth = 0,
        defer_stack = {},
        call_stack = {}
    }

    -- Set ARGS
    local args_list = make_list({})
    if args then
        for _, arg in ipairs(args) do
            table.insert(args_list.items, make_string(arg))
        end
    end
    vartable_set(globals.vt, "ARGS", args_list, 0)

    M.execute(tokens, functions, globals, false, true, false)

    -- Cleanup
    globals.vt = nil
    globals.defer_stack = nil
    globals.call_stack = nil
end

function M.run_file(file_path, args)
    local f = io.open(file_path, "r")
    if not f then
        error("Cannot open file: " .. file_path)
    end
    local source = f:read("*a")
    f:close()
    M.run(source, args)
end

return M
