--[[ Created by Xapieras, Produced by Xapieras.
    Website: https://xapieras.xyz.ci
    Credit by #xapier
]]--

local dump = (function()
local function transform(src)
    local toks, i, n = {}, 1, #src
    local function longEnd(at)
        local eq = src:match("^%[(=*)%[", at)
        if not eq then return nil end
        local _, stop = src:find("]" .. eq .. "]", at, true)
        return stop or n
    end
    while i <= n do
        local c = src:sub(i, i)
        local j
        if c:match("%s") then
            i += 1
            continue
        elseif src:sub(i, i + 1) == string.rep("-", 2) then
            i = (longEnd(i + 2) or src:find("\n", i, true) or n) + 1
            continue
        elseif c:match("[%a_]") then
            j = i + #src:match("^[%w_]+", i) - 1
        elseif c:match("%d") or src:match("^%.%d", i) then
            j = i + #(src:match("^0[xXbB][%w_]+", i) or src:match("^[%d_%.]+[eE][%+%-]?%d+", i) or src:match("^[%d_%.]+", i)) - 1
        elseif c == '"' or c == "'" or c == "`" then
            j = i + 1
            while j <= n and src:sub(j, j) ~= c do j += src:sub(j, j) == "\\" and 2 or 1 end
        elseif c == "[" and longEnd(i) then
            j = longEnd(i)
        else
            local sym
            for _, s in ipairs({ "...", "..=", "//=", "==", "~=", "<=", ">=", "..", "::", "->", "//", "+=", "-=", "*=", "/=", "%=", "^=" }) do
                if src:sub(i, i + #s - 1) == s then sym = s break end
            end
            j = i + #(sym or c) - 1
        end
        table.insert(toks, src:sub(i, j))
        i = j + 1
    end

    local pos, ids = 1, 0
    local function peek(k) return toks[pos + (k or 0)] end
    local function take(expect)
        local t = toks[pos]
        if expect and t ~= expect then error("parser: butuh " .. expect .. " dapat " .. tostring(t)) end
        pos += 1
        return t
    end
    local function accept(t)
        if toks[pos] == t then pos += 1 return true end
        return false
    end
    local function fresh()
        ids += 1
        return "__c" .. ids
    end

    local expr, block, suffixed, explist

    local function skipType()
        local function one()
            if peek() == "(" or peek() == "{" or peek() == "<" then
                local depth = 0
                repeat
                    local t = take()
                    if t == "(" or t == "{" or t == "<" then depth += 1 end
                    if t == ")" or t == "}" or t == ">" then depth -= 1 end
                until depth == 0
                if accept("->") then one() end
            else
                local t = take()
                if t == "typeof" then one() return end
                while accept(".") do take() end
                if peek() == "<" then one() end
            end
            accept("?")
        end
        accept("|")
        one()
        while accept("|") or accept("&") do one() end
        accept("...")
    end

    local function funcbody()
        if peek() == "<" then skipType() end
        take("(")
        local params = {}
        while not accept(")") do
            table.insert(params, take())
            if accept(":") then skipType() end
            accept(",")
        end
        if accept(":") then skipType() end
        local body = block()
        take("end")
        return "(" .. table.concat(params, ", ") .. ") " .. body .. " end"
    end

    local function tableExpr()
        take("{")
        local out = {}
        while not accept("}") do
            local item
            if accept("[") then
                local k = expr()
                take("]")
                take("=")
                item = "[" .. k .. "] = " .. expr()
            elseif peek(1) == "=" then
                local k = take()
                take("=")
                item = k .. " = " .. expr()
            else
                item = expr()
            end
            table.insert(out, item)
            if not accept(",") then accept(";") end
        end
        return "{" .. table.concat(out, ", ") .. "}"
    end

    function explist()
        local out = { expr() }
        while accept(",") do table.insert(out, expr()) end
        return table.concat(out, ", ")
    end

    function suffixed()
        local s
        if accept("(") then
            s = "(" .. expr() .. ")"
            take(")")
        else
            s = take()
        end
        local isCall = false
        while true do
            local t = peek()
            if t == "." then
                take()
                s = s .. "." .. take()
                isCall = false
            elseif t == "[" and not peek():match("^%[=*%[") then
                take()
                s = s .. "[" .. expr() .. "]"
                take("]")
                isCall = false
            elseif t == ":" and peek(1) ~= ":" then
                take()
                s = s .. ":" .. take()
            elseif t == "(" then
                take()
                local args = peek() == ")" and "" or explist()
                take(")")
                s = s .. "(" .. args .. ")"
                isCall = true
            elseif t == "{" then
                s = s .. "(" .. tableExpr() .. ")"
                isCall = true
            elseif t and (t:match("^[\"'`]") or t:match("^%[=*%[")) then
                s = s .. "(" .. take() .. ")"
                isCall = true
            else
                break
            end
        end
        return s, isCall
    end

    local PREC = { ["or"] = 1, ["and"] = 2, ["<"] = 3, [">"] = 3, ["<="] = 3, [">="] = 3, ["=="] = 3, ["~="] = 3,
        [".."] = 4, ["+"] = 5, ["-"] = 5, ["*"] = 6, ["/"] = 6, ["//"] = 6, ["%"] = 6, ["^"] = 8 }

    local function simple()
        local t = peek()
        if t == "not" then
            take()
            return "__not(" .. expr(7) .. ")"
        elseif t == "-" or t == "#" then
            take()
            return t .. " " .. expr(7)
        elseif t == "{" then
            return tableExpr()
        elseif t == "function" then
            take()
            return "function" .. funcbody()
        elseif t == "if" then
            take()
            local function rest()
                local c = expr()
                take("then")
                local a = expr()
                local b
                if accept("elseif") then
                    b = rest()
                else
                    take("else")
                    b = expr()
                end
                return "(if " .. c .. " then " .. a .. " else " .. b .. ")"
            end
            return rest()
        elseif t == "nil" or t == "true" or t == "false" or t == "..." or t:match("^%.?%d") or t:match("^[\"'`]") or t:match("^%[=*%[") then
            return take()
        end
        return (suffixed())
    end

    function expr(min)
        min = min or 0
        local left = simple()
        while accept("::") do skipType() end
        while true do
            local op = peek()
            local p = op and PREC[op]
            if not p or p <= min then break end
            take()
            local right = expr((op == "^" or op == "..") and p - 1 or p)
            if p == 3 then
                left = "__cmp(\"" .. op .. "\", " .. left .. ", " .. right .. ")"
            else
                left = left .. " " .. op .. " " .. right
            end
        end
        return left
    end

    local function closing(body, last, call)
        if last then
            return body:sub(1, last - 1) .. call .. " " .. body:sub(last)
        end
        return body .. " " .. call
    end

    local function ifStatement()
        local cond = expr()
        take("then")
        local name = fresh()
        local yes, yesLast = block()
        local no, noLast
        if accept("elseif") then
            no = ifStatement()
        else
            if accept("else") then no, noLast = block() end
            take("end")
        end
        local out = "do local " .. name .. " = " .. cond .. " if __then(" .. name .. ") then "
            .. closing(yes, yesLast, "__endthen(" .. name .. ")") .. " end "
        if no then
            out = out .. "if __else(" .. name .. ") then " .. closing(no, noLast, "__endelse(" .. name .. ")") .. " end "
        end
        return out .. "__endif(" .. name .. ") end"
    end

    local function statement()
        local t = peek()
        if t == ";" then
            take()
            return ""
        elseif t == "if" then
            take()
            return ifStatement()
        elseif t == "while" then
            take()
            local cond = expr()
            take("do")
            local id = fresh()
            local body = block()
            take("end")
            return "while __while(\"" .. id .. "\", " .. cond .. ") do __guard() " .. body .. " end"
        elseif t == "do" then
            take()
            local body = block()
            take("end")
            return "do " .. body .. " end"
        elseif t == "for" then
            take()
            local head = { "for" }
            while peek() ~= "do" do
                local w = take()
                table.insert(head, w)
                if w == ":" then
                    table.remove(head)
                    skipType()
                elseif w == "=" or w == "in" then
                    table.insert(head, explist())
                end
            end
            take("do")
            local body = block()
            take("end")
            return table.concat(head, " ") .. " do __guard() " .. body .. " end"
        elseif t == "repeat" then
            take()
            local body = block()
            take("until")
            return "repeat __guard() " .. body .. " until __until(" .. expr() .. ")"
        elseif t == "function" then
            take()
            local name = take()
            while peek() == "." or peek() == ":" do name = name .. take() .. take() end
            return "function " .. name .. funcbody()
        elseif t == "local" then
            take()
            if accept("function") then
                local name = take()
                return "local function " .. name .. funcbody()
            end
            local names = {}
            repeat
                table.insert(names, take())
                if accept(":") then skipType() end
            until not accept(",")
            local out = "local " .. table.concat(names, ", ")
            if accept("=") then out = out .. " = " .. explist() end
            return out
        elseif t == "return" then
            take()
            local nxt = peek()
            if not nxt or nxt == "end" or nxt == "else" or nxt == "elseif" or nxt == "until" or nxt == ";" then
                return "return", true
            end
            return "return " .. explist(), true
        elseif t == "break" then
            take()
            return "break", true
        elseif t == "continue" and (peek(1) == nil or peek(1) == "end" or peek(1) == "else" or peek(1) == "elseif" or peek(1) == ";") then
            take()
            return "continue", true
        elseif (t == "type" or t == "export") and peek(1) and peek(1):match("^[%a_]") then
            accept("export")
            take("type")
            take()
            if peek() == "<" then skipType() end
            take("=")
            skipType()
            return ""
        end
        local first, isCall = suffixed()
        local targets = { first }
        while accept(",") do table.insert(targets, (suffixed())) end
        local op = peek()
        if op == "=" or (op and op:match("^[%+%-%*/%%%^%.]+=$")) then
            take()
            return table.concat(targets, ", ") .. " " .. op .. " " .. explist()
        end
        assert(isCall, "parser: statement tidak dikenal")
        return first
    end

    function block()
        local out, length, last = {}, 0, nil
        while true do
            local t = peek()
            if not t or t == "end" or t == "else" or t == "elseif" or t == "until" then break end
            local s, final = statement()
            if s ~= "" then
                if s:sub(1, 1) == "(" then s = ";" .. s end
                if final then last = length + (#out > 0 and 2 or 1) end
                length += #s + (#out > 0 and 1 or 0)
                table.insert(out, s)
            end
        end
        return table.concat(out, " "), last
    end

    local result = block()
    assert(pos > #toks, "parser: sisa token")
    return result
end

local LIMIT_LINES, LIMIT_WAIT, LIMIT_LOOP = 3000, 30, 200

local INLINE = {
    UDim2 = true, UDim = true, Vector2 = true, Vector3 = true, Color3 = true,
    CFrame = true, TweenInfo = true, BrickColor = true, Rect = true,
    NumberRange = true, NumberSequence = true, ColorSequence = true,
}
local PARAMS = {
    PlayerAdded = { "player" }, PlayerRemoving = { "player" },
    CharacterAdded = { "character" }, Chatted = { "message", "recipient" },
    InputBegan = { "input", "gameProcessed" }, InputEnded = { "input", "gameProcessed" },
    Touched = { "hit" }, Heartbeat = { "deltaTime" }, RenderStepped = { "deltaTime" },
    ChildAdded = { "child" }, DescendantAdded = { "descendant" },
    ChildRemoved = { "child" }, DescendantRemoving = { "descendant" },
    AncestryChanged = { "child", "parent" }, TouchEnded = { "hit" },
    Stepped = { "time", "deltaTime" }, Died = {}, Destroying = {},
    HealthChanged = { "health" }, StateChanged = { "oldState", "newState" },
    FocusLost = { "enterPressed", "input" }, AttributeChanged = { "name" },
    OnClientEvent = { "payload" }, Changed = { "property" },
    MouseButton1Click = {}, Activated = { "input", "clickCount" },
    CharacterRemoving = { "character" }, JumpRequest = {},
}
local RESERVED = {}
for w in ("and break do else elseif end false for function if in local nil not or repeat return then true until while continue game workspace script string table math print warn task wait"):gmatch("%a+") do
    RESERVED[w] = true
end

local function guardLoops(code)
    local out, i, last, n = {}, 1, 1, #code
    local function skipLong(at)
        local eq = code:match("^%[(=*)%[", at)
        if not eq then return nil end
        local _, stop = code:find("]" .. eq .. "]", at, true)
        return (stop or n) + 1
    end
    while i <= n do
        local c = code:sub(i, i)
        if code:sub(i, i + 1) == string.rep("-", 2) then
            i = skipLong(i + 2) or (code:find("\n", i, true) or n) + 1
        elseif c == '"' or c == "'" or c == "`" then
            i += 1
            while i <= n and code:sub(i, i) ~= c do
                i += code:sub(i, i) == "\\" and 2 or 1
            end
            i += 1
        elseif c == "[" and skipLong(i) then
            i = skipLong(i)
        elseif c:match("[%a_]") then
            local word = code:match("^[%w_]+", i)
            i += #word
            if word == "do" or word == "repeat" then
                table.insert(out, code:sub(last, i - 1) .. " __guard() ")
                last = i
            end
        else
            i += 1
        end
    end
    table.insert(out, code:sub(last))
    return table.concat(out)
end

local function prepare(code)
    local ok, out = pcall(transform, code)
    if ok then return out end
    return guardLoops(code)
end

local function collapse(items)
    local out, i = {}, 1
    while i <= #items do
        local size, times = 0, 0
        for len = 1, 8 do
            local count = 1
            while i + (count + 1) * len - 1 <= #items do
                local same = true
                for j = 0, len - 1 do
                    if items[i + j] ~= items[i + count * len + j] then same = false break end
                end
                if not same then break end
                count += 1
            end
            if count >= 3 and count * len > size * times then size, times = len, count end
        end
        if size > 0 then
            table.insert(out, "for _ = 1, " .. times .. " do")
            for j = 0, size - 1 do table.insert(out, "    " .. items[i + j]:gsub("\n", "\n    ")) end
            table.insert(out, "end")
            i += size * times
        else
            table.insert(out, items[i])
            i += 1
        end
    end
    return out
end

local function dump(source, options)
    options = options or {}
    local spins = 0
    local lines, vars, classes, waits = {}, {}, {}, 0
    local captured = { chunks = {}, strings = {} }
    local info = setmetatable({}, { __mode = "k" })
    local env, proxy, ser, run

    local function ident(s)
        return type(s) == "string" and s:match("^[%a_][%w_]*$") ~= nil
    end

    local function emit(line)
        if #lines >= LIMIT_LINES then error("batas baris tercapai", 0) end
        table.insert(lines, line)
    end

    local function newVar(hint)
        local var = { hint = hint, refs = 0 }
        table.insert(vars, var)
        var.mark = "\1" .. #vars .. "\1"
        return var
    end

    local function quote(s)
        return (string.format("%q", s):gsub("\\\n", "\\n"))
    end

    local function path(base, k)
        return ident(k) and base .. "." .. k or base .. "[" .. ser(k) .. "]"
    end

    function ser(v)
        local p = info[v]
        if p then
            if p.var then
                p.var.refs += 1
                return p.var.mark
            end
            return p.expr
        end
        local t = type(v)
        if t == "string" then return quote(v) end
        if t == "table" then
            local out, n = {}, #v
            for i = 1, n do out[#out + 1] = ser(v[i]) end
            for k, x in pairs(v) do
                if not (type(k) == "number" and k >= 1 and k <= n) then
                    out[#out + 1] = (ident(k) and k or "[" .. ser(k) .. "]") .. " = " .. ser(x)
                end
            end
            return "{" .. table.concat(out, ", ") .. "}"
        end
        return tostring(v)
    end

    local function format(body)
        local out, depth = {}, 0
        for _, l in ipairs(body) do
            local text = type(l) == "function" and l() or l
            if text == "end" or text == "else" then depth = math.max(depth - 1, 0) end
            local pad = string.rep("    ", depth)
            out[#out + 1] = pad .. text:gsub("\n", "\n" .. pad)
            if text == "else" or text:match("^for .* do$") or text:match("^while .* do$") or text:match("^if .* then$") then
                depth += 1
            end
        end
        for d = depth - 1, 0, -1 do out[#out + 1] = string.rep("    ", d) .. "end" end
        return collapse(out)
    end

    local function callback(fn, event)
        local hints, args, params = PARAMS[event] or {}, {}, {}
        for i = 1, debug.info(fn, "a") do
            params[i] = hints[i] or "arg" .. i
            args[i] = proxy(params[i])
        end
        local outer = lines
        lines = {}
        local ok, err = pcall(fn, table.unpack(args))
        if not ok then table.insert(lines, "error(" .. quote(tostring(err)) .. ")") end
        local body = lines
        lines = outer
        local out = {}
        for _, text in ipairs(format(body)) do
            out[#out + 1] = "    " .. text:gsub("\n", "\n    ")
        end
        return "function(" .. table.concat(params, ", ") .. ")\n" .. table.concat(out, "\n") .. "\nend"
    end

    local function list(args, from, event)
        local out = {}
        for i = from, args.n do
            local a = args[i]
            out[#out + 1] = type(a) == "function" and callback(a, event) or ser(a)
        end
        return table.concat(out, ", ")
    end

    local function hintFor(p, args)
        local key, first = p.key, args[2]
        if p.expr == "Instance.new" and ident(args[1]) then return args[1] end
        if key == "GetService" and ident(first) then return first end
        if (key == "FindFirstChild" or key == "WaitForChild" or key == "FindFirstChildOfClass") and ident(first) then
            return first
        end
        if key == "Connect" or key == "Once" then return "connection" end
        if key == "HttpGet" then return "response" end
        if key == "Create" then return "tween" end
        if key == "LoadAnimation" then return "track" end
        return nil
    end

    local SUPER = {
        Part = "BasePart", MeshPart = "BasePart", WedgePart = "BasePart", SpawnLocation = "Part",
        UnionOperation = "BasePart", Seat = "Part", BasePart = "PVInstance", Model = "PVInstance",
        Frame = "GuiObject", TextLabel = "GuiObject", TextButton = "GuiButton", TextBox = "GuiObject",
        ImageLabel = "GuiObject", ImageButton = "GuiButton", ScrollingFrame = "GuiObject",
        GuiButton = "GuiObject", GuiObject = "GuiBase2d", ScreenGui = "LayerCollector",
        BillboardGui = "LayerCollector", SurfaceGui = "LayerCollector", LayerCollector = "GuiBase2d",
        LocalScript = "Script", Script = "BaseScript", BaseScript = "LuaSourceContainer",
        ModuleScript = "LuaSourceContainer",
    }
    local children = {}

    local function keyOf(obj)
        local p = info[obj]
        return p.var or p.expr
    end

    local function kids(obj)
        local k = keyOf(obj)
        children[k] = children[k] or {}
        return children[k]
    end

    local function isA(obj, class)
        local cur = info[obj].class
        while cur do
            if cur == class then return true end
            cur = SUPER[cur]
        end
        return class == "Instance"
    end

    local function descendants(obj, out)
        for _, c in ipairs(kids(obj)) do
            table.insert(out, c)
            descendants(c, out)
        end
        return out
    end

    local function setParent(obj, parent)
        local d = info[obj]
        local old = d.cache and d.cache.Parent
        if info[old] then
            local list = kids(old)
            local at = table.find(list, obj)
            if at then table.remove(list, at) end
        end
        if info[parent] then table.insert(kids(parent), obj) end
    end

    local function destroy(obj)
        for _, c in ipairs(table.clone(kids(obj))) do destroy(c) end
        setParent(obj, nil)
        info[obj].cache.Parent = nil
    end

    local function own(obj, class, name)
        local d = info[obj]
        d.owned, d.class = true, class
        d.cache = { Name = name or class, ClassName = class }
    end

    local function copy(source, target)
        for k, v in pairs(info[source].cache) do
            if k ~= "Parent" then info[target].cache[k] = v end
        end
        for _, c in ipairs(kids(source)) do
            local d = info[c]
            if d.owned then
                local child = proxy(path(ser(target), d.cache.Name))
                own(child, d.class, d.cache.Name)
                copy(c, child)
                setParent(child, target)
                info[child].cache.Parent = target
            end
        end
    end

    local function query(obj, method, a, b)
        local d = info[obj]
        local function search(list, test)
            for _, c in ipairs(list) do
                if test(c) then return true, c end
            end
            return d.owned == true, nil
        end
        local scope = function() return b and descendants(obj, {}) or kids(obj) end
        if method == "FindFirstChild" or method == "WaitForChild" then
            local deep = method == "FindFirstChild" and b
            local found, c = search(deep and descendants(obj, {}) or kids(obj), function(c)
                return info[c].cache ~= nil and info[c].cache.Name == a
            end)
            if method == "WaitForChild" and not c then return false end
            return found, c
        elseif method == "FindFirstChildOfClass" then
            return search(kids(obj), function(c) return info[c].class == a end)
        elseif method == "FindFirstChildWhichIsA" then
            return search(scope(), function(c) return isA(c, a) end)
        end
        if not d.owned then return false end
        if method == "GetChildren" then return true, table.clone(kids(obj)) end
        if method == "GetDescendants" then return true, descendants(obj, {}) end
        if method == "IsA" then return true, isA(obj, a) end
        if method == "IsDescendantOf" or method == "IsAncestorOf" then
            local low, high = obj, a
            if method == "IsAncestorOf" then low, high = a, obj end
            local cur = info[low] and info[low].cache and info[low].cache.Parent
            while cur do
                if rawequal(cur, high) then return true, true end
                cur = info[cur].cache and info[cur].cache.Parent
            end
            return true, false
        end
        if method == "FindFirstAncestor" then
            local cur = d.cache.Parent
            while cur do
                if info[cur].cache and info[cur].cache.Name == a then return true, cur end
                cur = info[cur].cache and info[cur].cache.Parent
            end
            return true, nil
        end
        if method == "GetFullName" then
            local names, cur = {}, obj
            while info[cur] do
                local c = info[cur].cache
                table.insert(names, 1, c and c.Name or info[cur].key or info[cur].expr)
                cur = c and c.Parent
            end
            return true, table.concat(names, ".")
        end
        return false
    end

    local function call(self, ...)
        local p, args = info[self], table.pack(...)
        if p.expr == "wait" or p.expr == "task.wait" then
            waits += 1
            if waits > LIMIT_WAIT then error("loop dihentikan", 0) end
        end
        local parent = p.parent
        local isMethod = parent ~= nil and args.n > 0 and rawequal(args[1], parent)
        local event = parent and info[parent] and info[parent].key
        if isMethod then
            local known, value = query(parent, p.key, args[2], args[3])
            if known then return value end
            if p.key == "Destroy" or p.key == "ClearAllChildren" then
                emit(ser(parent) .. ":" .. p.key .. "()")
                if p.key == "ClearAllChildren" then
                    for _, c in ipairs(table.clone(kids(parent))) do destroy(c) end
                elseif info[parent].owned then
                    destroy(parent)
                end
                return nil
            end
            if p.key == "Wait" and event and PARAMS[event] and #PARAMS[event] > 0 then
                local results, marks = {}, {}
                for i, name in ipairs(PARAMS[event]) do
                    local var = newVar(name)
                    var.refs = 1
                    results[i] = proxy(name)
                    info[results[i]].var = var
                    marks[i] = var.mark
                end
                emit("local " .. table.concat(marks, ", ") .. " = " .. ser(parent) .. ":Wait()")
                return table.unpack(results)
            end
        end
        local text
        if isMethod then
            text = ser(parent) .. ":" .. p.key .. "(" .. list(args, 2, event) .. ")"
        else
            text = ser(self) .. "(" .. list(args, 1) .. ")"
        end
        local root = (p.expr or ""):match("^(%a[%w]*)%.")
        if INLINE[root] then return proxy(text) end
        local result = proxy(text)
        if p.key == "HttpGet" and type(args[2]) == "string" then info[result].url = args[2] end
        local var = newVar(hintFor(p, args))
        info[result].var = var
        if p.expr == "Instance.new" and type(args[1]) == "string" then
            own(result, args[1])
            if info[args[2]] then
                setParent(result, args[2])
                info[result].cache.Parent = args[2]
            end
            var.class = args[1]
            classes[args[1]] = (classes[args[1]] or 0) + 1
        end
        local keep = p.key == "GetService" or p.expr == "Instance.new"
        if isMethod and p.key == "Clone" and info[parent].owned then
            own(result, info[parent].class)
            copy(parent, result)
            keep = true
        end
        emit(function()
            if var.refs == 0 and not keep then return text end
            return "local " .. var.mark .. " = " .. text
        end)
        return result
    end

    local function binary(op)
        return function(a, b) return proxy("(" .. ser(a) .. " " .. op .. " " .. ser(b) .. ")") end
    end

    local function loop(target, maker)
        local done = false
        return function()
            if done then
                emit("end")
                return nil
            end
            done = true
            local header = maker == "" and ser(target) or maker .. "(" .. ser(target) .. ")"
            emit("for index, item in " .. header .. " do")
            return proxy("index"), proxy("item")
        end
    end

    local mt_shared = {
        __index = function(self, k)
            local p = info[self]
            p.cache = p.cache or {}
            if p.cache[k] ~= nil then return p.cache[k] end
            if p.owned and k == "Parent" then return nil end
            return proxy(path(ser(self), k), self, k)
        end,
        __newindex = function(self, k, v)
            local p = info[self]
            if k == "Name" and p.var and type(v) == "string" then p.var.name = v end
            p.cache = p.cache or {}
            if k == "Parent" then setParent(self, v) end
            p.cache[k] = v
            local value = type(v) == "function" and callback(v, k) or ser(v)
            emit(path(ser(self), k) .. " = " .. value)
        end,
        __call = call,
        __add = binary("+"), __sub = binary("-"), __mul = binary("*"),
        __div = binary("/"), __mod = binary("%"), __pow = binary("^"),
        __concat = binary(".."),
        __unm = function(a) return proxy("-" .. ser(a)) end,
        __len = function() return 1 end,
        __iter = function(self) return loop(self, "") end,
        __tostring = function(self)
            local p = info[self]
            return p.key or p.expr
        end,
    }

    function proxy(expr, parent, key)
        local obj = newproxy(true)
        local mt = getmetatable(obj)
        for k, v in pairs(mt_shared) do mt[k] = v end
        info[obj] = { expr = expr, parent = parent, key = key }
        return obj
    end

    local function remember(s)
        if type(s) == "string" and #s >= 4 and not table.find(captured.strings, s) then
            table.insert(captured.strings, s)
        end
        return s
    end

    local str = table.clone(string)
    for _, name in ipairs({ "char", "reverse", "sub", "gsub" }) do
        str[name] = function(...)
            local r = table.pack(string[name](...))
            remember(r[1])
            return table.unpack(r, 1, r.n)
        end
    end
    local tbl = table.clone(table)
    tbl.concat = function(...) return remember(table.concat(...)) end

    env = {
        string = str, table = tbl, math = math, bit32 = bit32, buffer = buffer,
        next = next, select = select, unpack = unpack,
        pcall = pcall, error = error,
        assert = assert, type = type, setmetatable = setmetatable, getmetatable = getmetatable,
        coroutine = coroutine, os = { clock = os.clock, time = os.time },
    }
    env.tostring = function(v)
        if info[v] then return proxy("tostring(" .. ser(v) .. ")") end
        return tostring(v)
    end
    env.tonumber = function(v, base)
        if info[v] then return proxy("tonumber(" .. ser(v) .. ")") end
        return tonumber(v, base)
    end
    local mathlib = table.clone(math)
    for name, fn in pairs(math) do
        if type(fn) == "function" then
            mathlib[name] = function(...)
                local args = table.pack(...)
                for i = 1, args.n do
                    if info[args[i]] then return proxy("math." .. name .. "(" .. list(args, 1) .. ")") end
                end
                return fn(...)
            end
        end
    end
    env.math = mathlib
    env.typeof = function(v) return info[v] and "Instance" or type(v) end
    env._G = {}
    for _, name in ipairs({ "pairs", "ipairs" }) do
        local real = name == "pairs" and pairs or ipairs
        env[name] = function(t)
            if info[t] then return loop(t, name) end
            return real(t)
        end
    end
    local function symbolic(v) return info[v] ~= nil end
    local open = {}
    env.__cmp = function(op, a, b)
        if (op == "==" or op == "~=") and info[a] and info[b] and info[a].owned and info[b].owned then
            return rawequal(a, b) == (op == "==")
        end
        if symbolic(a) or symbolic(b) then return proxy(ser(a) .. " " .. op .. " " .. ser(b)) end
        if op == "==" then return a == b end
        if op == "~=" then return a ~= b end
        if op == "<" then return a < b end
        if op == ">" then return a > b end
        if op == "<=" then return a <= b end
        return a >= b
    end
    env.__not = function(v)
        if symbolic(v) then return proxy("not " .. ser(v)) end
        return not v
    end
    env.__then = function(c)
        if symbolic(c) then emit("if " .. ser(c) .. " then") return true end
        return not not c
    end
    env.__else = function(c)
        if symbolic(c) then emit("else") return true end
        return not c
    end
    env.__endthen = function() end
    env.__endelse = function() end
    env.__endif = function(c)
        if symbolic(c) then emit("end") end
    end
    env.__while = function(id, c)
        if not symbolic(c) then return c end
        if open[id] then
            open[id] = nil
            emit("end")
            return false
        end
        open[id] = true
        emit("while " .. ser(c) .. " do")
        return true
    end
    env.__until = function(c)
        if symbolic(c) then return true end
        return c
    end
    env.__guard = function()
        spins += 1
        if spins > LIMIT_LOOP then error("loop dihentikan", 0) end
    end
    for _, name in ipairs({ "print", "warn" }) do
        env[name] = function(...)
            emit(name .. "(" .. list(table.pack(...), 1) .. ")")
        end
    end

    function run(code, chunkname)
        local probe = loadstring("return probeValue")
        setfenv(probe, { probeValue = true })
        if not probe() then
            local seen, head = table.clone(RESERVED), {}
            for w in ("and break do else elseif end false for function if in local nil not or repeat return then true until while continue"):gmatch("%a+") do
                seen[w] = true
            end
            for _, w in ipairs({ "game", "workspace", "script", "string", "table", "math", "print", "warn", "task", "wait" }) do
                seen[w] = nil
            end
            for w in code:gmatch("[%a_][%w_]*") do
                if not seen[w] then
                    seen[w] = true
                    head[#head + 1] = "local " .. w .. " = _env." .. w .. ";"
                end
            end
            code = "local _env = ...; " .. table.concat(head, " ") .. " " .. code
        end
        local fn, err = loadstring(code, chunkname)
        if fn then setfenv(fn, env) end
        return fn, err
    end

    env.loadstring = function(code, chunkname)
        local remote = info[code] and info[code].url
        if remote and options.fetch then
            local ok, body = pcall(options.fetch, remote)
            if ok and type(body) == "string" then code = body end
        end
        if info[code] then return proxy("loadstring(" .. ser(code) .. ")") end
        table.insert(captured.chunks, code)
        local fn, err = run(prepare(code), chunkname or "=loadstring")
        if not fn then return nil, err end
        return function(...) return fn(env, ...) end
    end

    setmetatable(env, { __index = function(self, name)
        local value = proxy(name)
        rawset(self, name, value)
        return value
    end })

    local fn, err = run(prepare(source), "=target")
    if not fn then return "error(" .. quote(tostring(err)) .. ")", captured end
    local ok, runErr = pcall(fn, env)

    local out = format(lines)
    if not ok then out[#out + 1] = "error(" .. quote(tostring(runErr)) .. ")" end

    local used, count = table.clone(RESERVED), 0
    for _, var in ipairs(vars) do
        local base = var.hint
        if var.class and classes[var.class] > 1 and var.name then base = var.name end
        if base then base = base:gsub("[^%w_]", "_"):gsub("^%d", "_%0") end
        if var.refs > 0 or var.class or base then
            if not base then
                count += 1
                base = "v" .. count
            end
            local name, i = base, 1
            while used[name] do
                i += 1
                name = base .. i
            end
            used[name] = true
            var.final = name
        end
    end
    local code = table.concat(out, "\n"):gsub("\1(%d+)\1", function(i) return vars[tonumber(i)].final end)
    return code, captured
end

return dump
end)()

local session

local function start(options)
    if session then return session end
    if not (hookfunction and hookmetamethod and newcclosure and checkcaller and getnamecallmethod) then
        return nil, "executor tidak mendukung hook"
    end
    options = options or {}
local _hookfunction      = hookfunction
local _hookmetamethod    = hookmetamethod
local _newcclosure       = newcclosure
local _checkcaller       = checkcaller
local _getnamecallmethod = getnamecallmethod
local _players, _workspace = game:GetService("Players"), workspace
local _typeof, _pairs, _ipairs = typeof, pairs, ipairs
local _tostring, _pcall, _clock = tostring, pcall, os.clock

local CONFIG = { stackHooks = options.stackHooks == true, shadowEnv = options.shadowEnv == true }

local MAX_STRINGS, MAX_ENTRIES, MAX_CHUNKS = 10000, 2000, 200
local MAX_BUFFER_SZ = 8 * 1024 * 1024
local MAX_CHUNK_SZ  = 8 * 1024 * 1024

local Capture = {
    chunks = {}, bytecode = {}, strings = {}, closures = {}, envs = {},
    http = {}, remotes = {}, instances = {}, services = {}, actions = {}, decoded = {},
    truncated = false,
}
_G.__CAPTURE = Capture

local _busy = false
local _seenStrings = {}
local _seenBuffers = setmetatable({}, { __mode = "k" })

local function record(fn, ...)
    if _busy then return end
    _busy = true
    _pcall(fn, ...)
    _busy = false
end

local function push(list, entry, max)
    if #list >= (max or MAX_ENTRIES) then
        Capture.truncated = true
        return
    end
    entry.t = _clock()
    list[#list + 1] = entry
end

local function addString(op, value)
    local key = value:sub(1, 300)
    if _seenStrings[key] then return end
    _seenStrings[key] = true
    push(Capture.strings, { op = op, value = value }, MAX_STRINGS)
end

local function ser(v, depth)
    depth = depth or 0
    if depth > 4 then return "<deep>" end
    local t = _typeof(v)
    if t == "string" then
        return string.format("%q", #v > 200 and v:sub(1, 200) .. "..." or v)
    elseif t == "number" or t == "boolean" or t == "nil" then
        return _tostring(v)
    elseif t == "table" then
        local parts, n = {}, 0
        for k, x in _pairs(v) do
            n += 1
            if n > 50 then parts[#parts + 1] = "..." break end
            parts[#parts + 1] = "[" .. ser(k, depth + 1) .. "]=" .. ser(x, depth + 1)
        end
        return "{" .. table.concat(parts, ",") .. "}"
    end
    return "<" .. t .. ">"
end

local function hook(target, before)
    if not target then return end
    local old
    old = _hookfunction(target, _newcclosure(function(...)
        if not _checkcaller() then record(before, ...) end
        return old(...)
    end))
    return old
end

local function hookResult(target, after)
    if not target then return end
    local old
    old = _hookfunction(target, _newcclosure(function(...)
        local r = table.pack(old(...))
        if not _checkcaller() then record(after, r[1], ...) end
        return table.unpack(r, 1, r.n)
    end))
    return old
end

local function logChunk(chunk, name)
    if _typeof(chunk) ~= "string" or #chunk == 0 then return end
    if #chunk > MAX_CHUNK_SZ then Capture.truncated = true return end
    push(Capture.chunks, {
        name = _tostring(name or "=(loadstring)"), code = chunk, size = #chunk,
    }, MAX_CHUNKS)
end
hook(loadstring, logChunk)
if load then hook(load, logChunk) end

local function snapshot(buf)
    if _seenBuffers[buf] then return end
    _seenBuffers[buf] = true
    local size = buffer.len(buf)
    if size <= 0 or size > MAX_BUFFER_SZ then return end
    push(Capture.bytecode, { op = "snapshot", size = size, data = buffer.tostring(buf) })
end

for _, name in _ipairs({ "readu8", "readu16", "readu32", "readf32", "readf64", "readstring" }) do
    hookResult(buffer[name], function(v, buf, offset, count)
        snapshot(buf)
        if _typeof(v) == "string" then v = v:sub(1, 400) end
        push(Capture.bytecode, { op = name, offset = offset, count = count, value = v })
    end)
end

hookResult(string.char, function(r)
    if #r >= 2 then addString("char", r) end
end)
hookResult(string.sub, function(r, s)
    if _typeof(s) == "string" and #s >= 4 and #r >= 4 then addString("sub", r) end
end)
hookResult(table.concat, function(r)
    if #r >= 4 then addString("concat", r) end
end)

if CONFIG.stackHooks then
    local oldInfo
    oldInfo = _hookfunction(debug.info, _newcclosure(function(level, ...)
        if not _checkcaller() and not _busy and _typeof(level) == "number" then
            _busy = true
            local ok, source = _pcall(oldInfo, level, "s")
            if ok and _typeof(source) == "string" then
                local ok2, line = _pcall(oldInfo, level, "l")
                push(Capture.closures, { level = level, source = source, line = ok2 and line or 0 })
            end
            _busy = false
        end
        return oldInfo(level, ...)
    end))
    if setfenv then
        hook(setfenv, function(fn, env)
            local keys = {}
            if _typeof(env) == "table" then
                for k in _pairs(env) do
                    if #keys >= 100 then break end
                    keys[#keys + 1] = _tostring(k)
                end
            end
            push(Capture.envs, { op = "setfenv", fn = _tostring(fn), env_keys = table.concat(keys, ",") })
        end)
    end
    if getfenv then
        hook(getfenv, function(fn)
            push(Capture.envs, { op = "getfenv", fn = _tostring(fn) })
        end)
    end
end

local HttpService = game:GetService("HttpService")

local function logHttp(op, url, body)
    push(Capture.http, {
        op = op, url = _tostring(url),
        body_preview = _typeof(body) == "string" and body:sub(1, 200) or nil,
    })
end
hook(HttpService.GetAsync, function(_, url) logHttp("GetAsync", url) end)
hook(HttpService.PostAsync, function(_, url, body) logHttp("PostAsync", url, body) end)
if request then
    hook(request, function(o)
        if _typeof(o) ~= "table" then return end
        logHttp(_tostring(o.Method or "GET"), o.Url or o.url, o.Body)
    end)
end

local function logRemote(method, self, ...)
    local args, out = table.pack(...), {}
    for i = 1, args.n do out[i] = ser(args[i]) end
    push(Capture.remotes, {
        op = method, remote = _tostring(self),
        args_ser = table.concat(out, ","), nargs = args.n,
    })
end
for class, method in _pairs({
    RemoteEvent = "FireServer",
    UnreliableRemoteEvent = "FireServer",
    RemoteFunction = "InvokeServer",
}) do
    local ok, sample = _pcall(Instance.new, class)
    if ok then
        hook(sample[method], function(self, ...) logRemote(method, self, ...) end)
    end
end

local Signal = {}
Signal.__index = Signal
function Signal.new() return setmetatable({ _h = {} }, Signal) end
function Signal:Connect(fn)
    local handlers, conn = self._h, { Connected = true }
    handlers[conn] = fn
    function conn.Disconnect()
        conn.Connected = false
        handlers[conn] = nil
    end
    return conn
end
function Signal:Fire(...)
    for _, fn in _pairs(self._h) do task.spawn(fn, ...) end
end

local data = setmetatable({}, { __mode = "k" })
local realToShadow = setmetatable({}, { __mode = "k" })
local methods = {}
local createShadow, wrapReal

local function quiet(fn, ...)
    local was = _busy
    _busy = true
    local r = table.pack(_pcall(fn, ...))
    _busy = was
    if r[1] then return r[2] end
    return nil
end

local function unwrap(v)
    local d = data[v]
    return d and d.real or v
end

local function wrap(v)
    if _typeof(v) == "Instance" and not data[v] then return wrapReal(v) end
    if type(v) == "table" then
        local out = {}
        for k, x in _pairs(v) do out[k] = wrap(x) end
        return out
    end
    return v
end

local shadowMT = {
    __index = function(self, key)
        local d = data[self]
        if key == "Name" then return d.name end
        if key == "ClassName" then return d.class end
        if key == "Parent" then
            if d.detached then return d.parent end
            return d.real and wrap(quiet(function() return d.real.Parent end))
        end
        if key == "Children" then return methods.GetChildren(self) end
        if d.signals[key] then return d.signals[key] end
        if d.props[key] ~= nil then return d.props[key] end
        if methods[key] then return methods[key] end
        if not d.real then return nil end
        local v = quiet(function() return d.real[key] end)
        if type(v) == "function" then
            return function(_, ...)
                local args = table.pack(...)
                for i = 1, args.n do args[i] = unwrap(args[i]) end
                return wrap(v(d.real, table.unpack(args, 1, args.n)))
            end
        end
        return wrap(v)
    end,
    __newindex = function(self, key, value)
        local d = data[self]
        if key == "Name" then
            d.name = value
        elseif key == "Parent" then
            local old = d.parent and data[d.parent]
            if old then
                local i = table.find(old.children, self)
                if i then table.remove(old.children, i) end
                old.signals.ChildRemoved:Fire(self)
            end
            d.parent, d.detached = value and wrap(value), true
            local new = d.parent and data[d.parent]
            if new then
                table.insert(new.children, self)
                new.signals.ChildAdded:Fire(self)
            end
            d.signals.AncestryChanged:Fire(self, d.parent)
        else
            d.props[key] = value
            if d.propSignals[key] then d.propSignals[key]:Fire() end
        end
    end,
    __tostring = function(self) return data[self].name end,
}

function createShadow(class, real)
    local proxy = newproxy(true)
    local mt = getmetatable(proxy)
    for k, v in _pairs(shadowMT) do mt[k] = v end
    mt.__metatable = "The metatable is locked"
    data[proxy] = {
        class = class, real = real, detached = real == nil,
        name = real and quiet(function() return real.Name end) or class,
        props = {}, attributes = {}, children = {}, propSignals = {},
        signals = {
            ChildAdded = Signal.new(), ChildRemoved = Signal.new(),
            AncestryChanged = Signal.new(), Destroying = Signal.new(),
        },
    }
    if real then realToShadow[real] = proxy end
    return proxy
end

function wrapReal(real)
    if not real or data[real] then return real end
    return realToShadow[real] or createShadow(quiet(function() return real.ClassName end), real)
end

function methods.GetChildren(self)
    local d, out = data[self], {}
    if d.real then
        for _, r in _ipairs(quiet(function() return d.real:GetChildren() end) or {}) do
            local w = wrapReal(r)
            if not data[w].detached then out[#out + 1] = w end
        end
    end
    for _, c in _ipairs(d.children) do out[#out + 1] = c end
    return out
end
function methods.GetDescendants(self)
    local out = {}
    local function walk(node)
        for _, c in _ipairs(methods.GetChildren(node)) do
            out[#out + 1] = c
            walk(c)
        end
    end
    walk(self)
    return out
end
function methods.FindFirstChild(self, name, recursive)
    for _, c in _ipairs(recursive and methods.GetDescendants(self) or methods.GetChildren(self)) do
        if data[c].name == name then return c end
    end
    return nil
end
function methods.WaitForChild(self, name, timeout)
    local start = _clock()
    repeat
        local found = methods.FindFirstChild(self, name)
        if found then return found end
        task.wait(0.1)
    until timeout and _clock() - start >= timeout
    return nil
end
local PARENTS = {
    Part = "BasePart", MeshPart = "BasePart", UnionOperation = "BasePart",
    Script = "BaseScript", LocalScript = "BaseScript",
    BaseScript = "LuaSourceContainer", ModuleScript = "LuaSourceContainer",
}
function methods.IsA(self, class)
    local d = data[self]
    if d.real then return quiet(function() return d.real:IsA(class) end) == true end
    local cur = d.class
    while cur do
        if cur == class then return true end
        cur = PARENTS[cur]
    end
    return class == "Instance"
end
function methods.FindFirstChildOfClass(self, class)
    for _, c in _ipairs(methods.GetChildren(self)) do
        if data[c].class == class then return c end
    end
    return nil
end
function methods.FindFirstChildWhichIsA(self, class, recursive)
    for _, c in _ipairs(recursive and methods.GetDescendants(self) or methods.GetChildren(self)) do
        if methods.IsA(c, class) then return c end
    end
    return nil
end
function methods.IsDescendantOf(self, ancestor)
    local cur = self.Parent
    while cur do
        if cur == ancestor then return true end
        cur = cur.Parent
    end
    return false
end
function methods.IsAncestorOf(self, other) return methods.IsDescendantOf(other, self) end
function methods.FindFirstAncestor(self, name)
    local cur = self.Parent
    while cur and data[cur].name ~= name do cur = cur.Parent end
    return cur
end
function methods.GetFullName(self)
    local names, cur = {}, self
    while cur and data[cur].class ~= "DataModel" do
        table.insert(names, 1, data[cur].name)
        cur = cur.Parent
    end
    return table.concat(names, ".")
end
function methods.Destroy(self)
    local d = data[self]
    if d.destroyed then return end
    d.destroyed = true
    d.signals.Destroying:Fire()
    self.Parent = nil
end
function methods.ClearAllChildren(self)
    for _, c in _ipairs(methods.GetChildren(self)) do methods.Destroy(c) end
end
function methods.Clone(self)
    local d = data[self]
    local copy = createShadow(d.class, nil)
    local cd = data[copy]
    cd.name = d.name
    cd.props, cd.attributes = table.clone(d.props), table.clone(d.attributes)
    for _, c in _ipairs(methods.GetChildren(self)) do methods.Clone(c).Parent = copy end
    return copy
end
function methods.GetAttribute(self, name)
    local d = data[self]
    if d.attributes[name] ~= nil then return d.attributes[name] end
    return d.real and quiet(function() return d.real:GetAttribute(name) end)
end
function methods.SetAttribute(self, name, value) data[self].attributes[name] = value end
function methods.GetAttributes(self)
    local d = data[self]
    local out = d.real and quiet(function() return d.real:GetAttributes() end) or {}
    for k, v in _pairs(d.attributes) do out[k] = v end
    return out
end
function methods.GetPropertyChangedSignal(self, prop)
    local d = data[self]
    d.propSignals[prop] = d.propSignals[prop] or Signal.new()
    return d.propSignals[prop]
end

local shadowGame = wrapReal(game)
local shadowWorkspace = wrapReal(_workspace)

local function routeService(name)
    local svc = quiet(function() return game:GetService(name) end)
    if not svc or svc == _players then return svc end
    return wrapReal(svc)
end

local routes = {
    GetService = routeService,
    FindFirstChild = function(...) return wrap(quiet(game.FindFirstChild, game, ...)) end,
    WaitForChild = function(...) return wrap(quiet(game.WaitForChild, game, ...)) end,
    GetChildren = function() return wrap(quiet(game.GetChildren, game)) end,
    GetDescendants = function() return wrap(quiet(game.GetDescendants, game)) end,
}

if CONFIG.shadowEnv then
    local oldIndex
    oldIndex = _hookmetamethod(game, "__index", _newcclosure(function(self, key)
        if self == game and not _checkcaller() and not _busy then
            if key == "Workspace" or key == "workspace" then return shadowWorkspace end
            if key == "GetService" then
                return function(_, name) return routeService(name) end
            end
        end
        return oldIndex(self, key)
    end))
    local oldTypeof
    oldTypeof = _hookfunction(typeof, _newcclosure(function(v)
        if data[v] then return "Instance" end
        return oldTypeof(v)
    end))
    _typeof = oldTypeof
end

local function logAction(op, ...)
    local args, out = table.pack(...), {}
    for i = 1, args.n do out[i] = ser(args[i]) end
    push(Capture.actions, { op = op, detail = table.concat(out, ",") })
end

local function watch(op, fn)
    if type(fn) ~= "function" then return end
    _pcall(hook, fn, function(...) logAction(op, ...) end)
end

watch("writefile", writefile)
watch("appendfile", appendfile)
watch("readfile", readfile)
watch("delfile", delfile)
watch("makefolder", makefolder)
watch("setclipboard", setclipboard)
watch("queue_on_teleport", queue_on_teleport)
watch("getgenv", getgenv)
watch("getgc", getgc)
watch("require", require)
if WebSocket then watch("WebSocket.connect", WebSocket.connect) end

local seenRequest = {}
if request then seenRequest[request] = true end
for _, fn in _pairs({ http_request, syn and syn.request, http and http.request }) do
    if type(fn) == "function" and not seenRequest[fn] then
        seenRequest[fn] = true
        _pcall(hook, fn, function(o)
            if _typeof(o) == "table" then
                logHttp(_tostring(o.Method or "GET"), o.Url or o.url, o.Body)
            end
        end)
    end
end

_pcall(hook, game.HttpGet, function(_, url) logHttp("HttpGet", url) end)

for _, name in _ipairs({ "gsub", "reverse", "format", "rep" }) do
    _pcall(hookResult, string[name], function(r)
        if _typeof(r) == "string" and #r >= 8 and #r <= MAX_CHUNK_SZ then
            addString(name, r)
        end
    end)
end

local namecallLoggers = {
    FireServer = function(self, ...) logRemote("FireServer", self, ...) end,
    InvokeServer = function(self, ...) logRemote("InvokeServer", self, ...) end,
    HttpGet = function(_, url) logHttp("HttpGet", url) end,
    HttpPost = function(_, url, body) logHttp("HttpPost", url, body) end,
    GetAsync = function(self, url)
        if self == HttpService then logHttp("GetAsync", url) end
    end,
    PostAsync = function(self, url, body)
        if self == HttpService then logHttp("PostAsync", url, body) end
    end,
    Kick = function(self, ...) logAction("Kick", self, ...) end,
    Teleport = function(_, ...) logAction("Teleport", ...) end,
    TeleportToPlaceInstance = function(_, ...) logAction("TeleportToPlaceInstance", ...) end,
    SetAsync = function(self, ...) logAction("SetAsync", self, ...) end,
    PromptPurchase = function(_, ...) logAction("PromptPurchase", ...) end,
    PromptGamePassPurchase = function(_, ...) logAction("PromptGamePassPurchase", ...) end,
    PromptProductPurchase = function(_, ...) logAction("PromptProductPurchase", ...) end,
    GetService = function(_, name)
        push(Capture.services, { name = _tostring(name) })
    end,
}

local oldNamecall
oldNamecall = _hookmetamethod(game, "__namecall", _newcclosure(function(self, ...)
    if not _checkcaller() then
        local method = _getnamecallmethod()
        local logger = namecallLoggers[method]
        if logger then record(logger, self, ...) end
        if CONFIG.shadowEnv and not _busy and self == game and routes[method] then
            return routes[method](...)
        end
    end
    return oldNamecall(self, ...)
end))

local oldNew
oldNew = _hookfunction(Instance.new, _newcclosure(function(class, parent)
    if _checkcaller() or _busy then return oldNew(class, parent) end
    record(function()
        push(Capture.instances, { class = _tostring(class), parent = _tostring(parent) })
    end)
    if not CONFIG.shadowEnv then return oldNew(class, parent) end
    local shadow = createShadow(class, nil)
    if parent then shadow.Parent = parent end
    return shadow
end))

local function score(s)
    if #s == 0 then return 0 end
    local _, good = s:gsub("[\9\10\13\32-\126]", "")
    return good / #s
end

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64(s)
    local out, acc, bits = {}, 0, 0
    for ch in s:gmatch("[%w+/]") do
        acc = acc * 64 + (B64:find(ch, 1, true) - 1)
        bits += 6
        if bits >= 8 then
            bits -= 8
            out[#out + 1] = string.char(acc // 2 ^ bits)
            acc %= 2 ^ bits
        end
    end
    return table.concat(out)
end

local function decode(s)
    if #s % 2 == 0 and #s >= 16 and s:match("^%x+$") then
        local d = s:gsub("%x%x", function(h) return string.char(tonumber(h, 16)) end)
        if score(d) > 0.9 then return "hex", d end
    end
    if #s >= 16 and #s % 4 == 0 and s:match("^[%w+/]+=*$") then
        local d = b64(s)
        if score(d) > 0.9 then return "base64", d end
    end
    if score(s) < 0.7 then
        for k = 1, 255 do
            local d = s:gsub(".", function(c) return string.char(bit32.bxor(c:byte(), k)) end)
            if score(d) > 0.95 then return "xor" .. k, d end
        end
    end
end

local function autoDecode()
    Capture.decoded = {}
    for _, e in _ipairs(Capture.strings) do
        if #e.value >= 8 and #e.value <= 4096 then
            local method, d = decode(e.value)
            if method then
                push(Capture.decoded, { op = e.op, method = method, original = e.value:sub(1, 100), decoded = d })
            end
        end
    end
end

local function esc(s)
    local out = _tostring(s):gsub('[%c"\\\128-\255]', function(c)
        return string.format("\\u%04x", c:byte())
    end)
    return '"' .. out .. '"'
end

local function list(items, fields)
    local rows = {}
    for _, item in _ipairs(items) do
        local cols = {}
        for _, f in _ipairs(fields) do
            cols[#cols + 1] = '"' .. f .. '":' .. esc(item[f] or "")
        end
        rows[#rows + 1] = "{" .. table.concat(cols, ",") .. "}"
    end
    return "[" .. table.concat(rows, ",") .. "]"
end

local function exportJson()
    autoDecode()
    return "{" ..
        '"chunks":' .. list(Capture.chunks, { "name", "size", "code" }) ..
        ',"strings":' .. list(Capture.strings, { "op", "value" }) ..
        ',"decoded":' .. list(Capture.decoded, { "op", "method", "original", "decoded" }) ..
        ',"http":' .. list(Capture.http, { "op", "url", "body_preview" }) ..
        ',"remotes":' .. list(Capture.remotes, { "op", "remote", "args_ser" }) ..
        ',"instances":' .. list(Capture.instances, { "class", "parent" }) ..
        ',"services":' .. list(Capture.services, { "name" }) ..
        ',"actions":' .. list(Capture.actions, { "op", "detail" }) ..
        ',"counts":{"chunks":' .. #Capture.chunks ..
        ',"strings":' .. #Capture.strings ..
        ',"decoded":' .. #Capture.decoded ..
        ',"bytecode":' .. #Capture.bytecode ..
        ',"remotes":' .. #Capture.remotes .. "}}"
end

local function readableSource()
    autoDecode()
    local lines = { "=== CAPTURED SOURCE ===" }
    for i, c in _ipairs(Capture.chunks) do
        lines[#lines + 1] = ("\n=== CHUNK %d: %s (%d bytes) ==="):format(i, c.name, c.size)
        lines[#lines + 1] = c.code
    end
    for i, d in _ipairs(Capture.decoded) do
        lines[#lines + 1] = ("decoded[%d] %s: %q"):format(i, d.method, d.decoded)
    end
    return table.concat(lines, "\n")
end

_G.__FUSED = {
    capture = Capture,
    save = function(name)
        if not writefile then return false end
        name = name or "capture"
        local ok1 = _pcall(writefile, name .. ".json", exportJson())
        local ok2 = _pcall(writefile, name .. ".txt", readableSource())
        return ok1 and ok2
    end,
    search = function(word)
        local found = 0
        for _, group in _ipairs({ "chunks", "strings", "http", "remotes", "actions" }) do
            for i, item in _ipairs(Capture[group]) do
                local text = item.code or item.value or item.url or item.args_ser or item.detail or ""
                if text:find(word, 1, true) then
                    found += 1
                    print(group .. "[" .. i .. "] " .. text:sub(1, 120))
                end
            end
        end
        return found
    end,
    shadowGame = shadowGame,
    shadowWorkspace = shadowWorkspace,
    realPlayers = _players,
    realLocalPlayer = _players.LocalPlayer,
    createShadow = createShadow,
    wrapReal = wrapReal,
    stats = function()
        local n = 0
        for _ in _pairs(data) do n += 1 end
        return { shadows = n }
    end,
    dump_shadows = function(root)
        local function walk(node, depth)
            local d = data[node]
            print(string.rep("  ", depth) .. "├─ " .. d.name .. " [" .. _tostring(d.class) .. "]")
            for _, c in _ipairs(d.children) do walk(c, depth + 1) end
        end
        walk(root or shadowGame, 0)
    end,
    export_json = exportJson,
    readable_source = readableSource,
    dump = function()
        local out = {}
        for k, v in _pairs(Capture) do
            if _typeof(v) == "table" then out[#out + 1] = k .. "=" .. #v end
        end
        print("[FUSED] " .. table.concat(out, " ") .. (Capture.truncated and " [TRUNCATED]" or ""))
    end,
    clear_capture = function()
        for _, v in _pairs(Capture) do
            if _typeof(v) == "table" then table.clear(v) end
        end
        Capture.truncated = false
        table.clear(_seenStrings)
        table.clear(_seenBuffers)
    end,
    send = function(endpoint, authKey)
        if not request then return false end
        local ok, res = _pcall(request, {
            Url = endpoint .. "/api/capture/ingest",
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json", ["X-Auth-Key"] = authKey },
            Body = exportJson(),
        })
        return ok and res.Success == true
    end,
}

print("[FUSED] Aktif. Pakai _G.__FUSED.dump() / .readable_source() / .export_json() / .save() / .search()")

    session = _G.__FUSED
    return session
end

local EnvLogger = { dump = dump, start = start }

function EnvLogger.report()
    local out = { "=== DUMP ===", table.concat(EnvLogger.logs or {}, "\n\n"),
        "=== LIVE ===", table.concat(EnvLogger.live or {}, "\n") }
    if session then
        table.insert(out, "=== CAPTURE ===")
        table.insert(out, session.export_json())
    end
    local text = table.concat(out, "\n")
    if writefile then pcall(writefile, "envlog/report.txt", text) end
    return text
end
_G.EnvLogger = EnvLogger
_G.dump = dump
EnvLogger.logs = {}

local capture = start()
if not capture then
    warn("[EnvLogger] executor tidak mendukung hook, auto dump mati")
    return EnvLogger
end

if makefolder then pcall(makefolder, "envlog") end
local dumping, count = false, 0

local oldLoad
oldLoad = hookfunction(loadstring, newcclosure(function(source, chunkname)
    if not dumping and type(source) == "string" and #source > 0 then
        dumping = true
        local ok, code = pcall(dump, source)
        if ok then
            count = count + 1
            EnvLogger.logs[count] = code
            local file = "envlog/" .. os.time() .. "_" .. count .. ".luau"
            if writefile then pcall(writefile, file, code) end
            print("[EnvLogger] script #" .. count .. " didump" .. (writefile and " -> " .. file or ""))
            if not writefile then print(code) end
        end
        dumping = false
    end
    return oldLoad(source, chunkname)
end))

EnvLogger.dump = function(...)
    local was = dumping
    dumping = true
    local result = table.pack(pcall(dump, ...))
    dumping = was
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
end
_G.dump = EnvLogger.dump

if task and task.spawn then
    task.spawn(function()
        for _ = 1, math.huge do
            task.wait(15)
            pcall(capture.save, "envlog/capture")
            pcall(EnvLogger.report)
        end
    end)
end

print("[EnvLogger] aktif")

do
    local busy, total = false, 0
    local names = setmetatable({}, { __mode = "k" })
    local used = {}
    EnvLogger.live = {}

    local ser

    local function path(obj)
        if names[obj] then return names[obj] end
        if obj == game then return "game" end
        if obj == workspace then return "workspace" end
        local parent, name = obj.Parent, tostring(obj.Name)
        if parent == game then return string.format('game:GetService(%q)', obj.ClassName) end
        local base = parent and path(parent) or "nil"
        if name:match("^[%a_][%w_]*$") then return base .. "." .. name end
        return base .. string.format("[%q]", name)
    end

    function ser(v, depth)
        local kind = typeof(v)
        if names[v] then return names[v] end
        if kind == "string" then return (string.format("%q", v):gsub("\\\n", "\\n")) end
        if kind == "Instance" then return path(v) end
        if kind == "Vector3" or kind == "Vector2" or kind == "CFrame" then return kind .. ".new(" .. tostring(v) .. ")" end
        if kind == "Color3" then return "Color3.new(" .. tostring(v) .. ")" end
        if kind == "UDim" then return "UDim.new(" .. v.Scale .. ", " .. v.Offset .. ")" end
        if kind == "UDim2" then
            return "UDim2.new(" .. v.X.Scale .. ", " .. v.X.Offset .. ", " .. v.Y.Scale .. ", " .. v.Y.Offset .. ")"
        end
        if kind == "table" then
            depth = depth or 0
            if depth > 3 then return "{}" end
            local out = {}
            for k, x in pairs(v) do
                if #out >= 30 then break end
                out[#out + 1] = "[" .. ser(k, depth + 1) .. "] = " .. ser(x, depth + 1)
            end
            return "{" .. table.concat(out, ", ") .. "}"
        end
        return tostring(v)
    end

    local function list(...)
        local args, out = table.pack(...), {}
        for i = 1, args.n do out[i] = ser(args[i]) end
        return table.concat(out, ", ")
    end

    local function record(make, ...)
        if busy or dumping or total >= 5000 or not checkcaller() then return end
        busy = true
        local ok, line = pcall(make, ...)
        if ok and line then
            total = total + 1
            EnvLogger.live[total] = line
            if appendfile then pcall(appendfile, "envlog/live.luau", line .. "\n") end
        end
        busy = false
    end

    if writefile then pcall(writefile, "envlog/live.luau", "") end

    for name, fn in pairs({ print = print, warn = warn }) do
        local old
        old = hookfunction(fn, newcclosure(function(...)
            record(function(...) return name .. "(" .. list(...) .. ")" end, ...)
            return old(...)
        end))
    end

    local oldNew
    oldNew = hookfunction(Instance.new, newcclosure(function(class, parent)
        local obj = oldNew(class, parent)
        record(function()
            used[class] = (used[class] or 0) + 1
            local name = used[class] == 1 and class or class .. used[class]
            local args = parent and ser(class) .. ", " .. ser(parent) or ser(class)
            names[obj] = name
            return "local " .. name .. " = Instance.new(" .. args .. ")"
        end)
        return obj
    end))

    local oldCall
    oldCall = hookmetamethod(game, "__namecall", newcclosure(function(self, ...)
        local method = getnamecallmethod()
        record(function(...) return ser(self) .. ":" .. method .. "(" .. list(...) .. ")" end, ...)
        if setnamecallmethod then setnamecallmethod(method) end
        return oldCall(self, ...)
    end))

    local oldSet
    oldSet = hookmetamethod(game, "__newindex", newcclosure(function(self, key, value)
        record(function() return ser(self) .. "." .. tostring(key) .. " = " .. ser(value) end)
        return oldSet(self, key, value)
    end))
end

return EnvLogger
