-- Tiny test helper shared by the test files.
local T = { passed = 0, failed = 0, current = "" }

function T.test(name, fn)
    T.current = name
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        T.passed = T.passed + 1
    else
        T.failed = T.failed + 1
        io.stderr:write("FAIL  " .. name .. "\n" .. tostring(err) .. "\n")
    end
end

function T.eq(a, b, msg)
    if a ~= b then error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

function T.near(a, b, tol, msg)
    if type(a) ~= "number" or math.abs(a - b) > tol then
        error((msg or "") .. " expected " .. tostring(b) .. " +-" .. tol .. ", got " .. tostring(a), 2)
    end
end

function T.ok(v, msg)
    if not v then error(msg or "expected a true value", 2) end
end

function T.done(label)
    io.stdout:write(string.format("%-28s %d passed, %d failed\n", label, T.passed, T.failed))
    os.exit(T.failed == 0 and 0 or 1)
end

-- Load addon files that need no game API into a namespace table
function T.loadModules(root, files, ns, addonName)
    ns = ns or {}
    for _, f in ipairs(files) do
        local chunk = assert(loadfile(root .. "/" .. f))
        chunk(addonName or "TimeLedger", ns)
    end
    return ns
end

-- Read an addon file as text
function T.read(path)
    local fh = assert(io.open(path, "r"))
    local s = fh:read("*a")
    fh:close()
    return s
end

return T
