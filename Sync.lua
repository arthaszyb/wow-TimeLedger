-- Sync between computers. Each computer keeps its own copy of a character's records
-- (SavedVariables are local files), so a character played on two computers has two halves.
--
-- Model: every copy of TimeLedgerDB has a device ID (db.dev). Its own records are "live".
-- Records imported from other computers are kept apart, one snapshot per device:
--   db.ext[deviceID] = { at = export time (server epoch), d = that device's records }
-- (d has the same layout as TimeLedgerDB; its day / week / run records are packed like ours).
-- Importing a device again replaces its snapshot when the new one is newer, so importing the same
-- text twice, or an older one, never counts anything twice, and our own records are never touched.
-- An export carries our live records plus every snapshot we hold, so data also travels A -> B -> C.
--
-- What the pages show is a merged view (S.View): records of different devices are disjoint (each
-- one only recorded what was played on it), so times, XP, gains and counts are added; current
-- values (standing, skill, gold, honor) come from the live copy, else from the newest snapshot.
-- The one overlap is time played before install: each copy learns it from /played when it is
-- installed, and that total includes what the other copy had recorded by then (see MergeLevels).
local _, ns = ...
local U = ns.U
local S = {}
ns.S = S

local floor, max, min = math.floor, math.max, math.min
local byte, char, format = string.byte, string.char, string.format
local sort = table.sort

S.PREFIX = "TL1"
S.FORMAT = 1
-- fields of TimeLedgerDB that are settings or bookkeeping, not records of this device
local NOT_RECORDS = { dev = true, ext = true, interval = true }

local function Num(v) return type(v) == "number" and v or 0 end

function S.Now()
    return U.SafeNum(GetServerTime) or U.SafeNum(time) or 0
end

function S.DeviceID(db)
    if type(db.dev) ~= "string" then
        db.dev = format("%x%04x", floor(S.Now()), math.random(0, 65535))
    end
    return db.dev
end

---------------------------------------------------------------------------
-- Codec: LZW with variable code width (9..16 bits) packed into a base64 alphabet, so the export is
-- plain ASCII (no "|", which the game's text boxes treat as an escape), about 60% of the text size.
-- Text format: TL1:<length>:<adler32>:<body>; length and checksum catch a partial copy.
---------------------------------------------------------------------------
local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local ENC, DEC, POW = {}, {}, {}
for i = 1, 64 do ENC[i - 1] = B64:sub(i, i); DEC[B64:byte(i)] = i - 1 end
for k = 0, 40 do POW[k] = 2 ^ k end
local MAXCODE = 65536

function S.Compress(s)
    local n = #s
    if n == 0 then return "" end
    local dict, nextCode, emitted = {}, 256, 0
    local out, on, acc, nbits = {}, 0, 0, 0
    local w, limit = 9, 512        -- code i is written with the bits that 256 + i needs
    local code = byte(s, 1)
    for j = 2, n + 1 do
        local b = byte(s, j)
        local nxt = b and dict[code * 256 + b]
        if nxt then
            code = nxt
        else
            acc = acc + code * POW[nbits]
            nbits = nbits + w
            while nbits >= 6 do
                local v = acc % 64
                on = on + 1
                out[on] = ENC[v]
                acc = (acc - v) / 64
                nbits = nbits - 6
            end
            if not b then break end
            if nextCode < MAXCODE then
                dict[code * 256 + b] = nextCode
                nextCode = nextCode + 1
            end
            emitted = emitted + 1
            if 256 + emitted >= limit and w < 16 then w, limit = w + 1, limit * 2 end
            code = b
        end
    end
    if nbits > 0 then on = on + 1; out[on] = ENC[acc] end
    return table.concat(out)
end

function S.Decompress(body)
    local dict = {}
    for k = 0, 255 do dict[k] = char(k) end
    local nextCode, count = 256, 0
    local acc, nbits, w, limit = 0, 0, 9, 512
    local out, on, prev = {}, 0, nil
    for j = 1, #body do
        local v = DEC[byte(body, j)]
        if not v then error("bad character") end
        acc = acc + v * POW[nbits]
        nbits = nbits + 6
        if nbits >= w then
            local p = POW[w]
            local code = acc % p
            acc = (acc - code) / p
            nbits = nbits - w
            local entry = dict[code]
            if not entry then
                if code == nextCode and prev then entry = prev .. prev:sub(1, 1) else error("bad code") end
            end
            on = on + 1
            out[on] = entry
            if prev and nextCode < MAXCODE then
                dict[nextCode] = prev .. entry:sub(1, 1)
                nextCode = nextCode + 1
            end
            prev = entry
            count = count + 1
            if 256 + count >= limit and w < 16 then w, limit = w + 1, limit * 2 end
        end
    end
    return table.concat(out)
end

function S.Adler(s)
    local a, b = 1, 0
    for i = 1, #s do
        a = (a + byte(s, i)) % 65521
        b = (b + a) % 65521
    end
    return b * 65536 + a
end

function S.Encode(text)
    return format("%s:%d:%d:%s", S.PREFIX, #text, S.Adler(text), S.Compress(text))
end

-- the packed payload table, or nil and an error key: "notours", "broken"
function S.Decode(text)
    if type(text) ~= "string" then return nil, "notours" end
    text = text:gsub("%s+", "")
    local pre, len, sum, body = text:match("^(TL%d+):(%d+):(%d+):(.*)$")
    if not pre then return nil, "notours" end
    if pre ~= S.PREFIX then return nil, "newer" end
    local ok, raw = pcall(S.Decompress, body)
    if not ok or #raw ~= tonumber(len) or S.Adler(raw) ~= tonumber(sum) then return nil, "broken" end
    local t = U.Unpack(raw)
    if not t then return nil, "broken" end
    return t
end

---------------------------------------------------------------------------
-- Export and import
---------------------------------------------------------------------------
local function Plain(v) return type(v) == "string" and (U.Unpack(v) or {}) or v end

-- A device's records as plain tables (packed day / week / run records unpacked); shares the
-- unchanged tables with db, so it is only for writing out
function S.Snapshot(db)
    local d = {}
    for k, v in pairs(db) do if not NOT_RECORDS[k] then d[k] = v end end
    for _, k in ipairs({ "day", "wk" }) do
        if type(db[k]) == "table" then
            local t = {}
            for key, v in pairs(db[k]) do t[key] = Plain(v) end
            d[k] = t
        end
    end
    if type(db.runs) == "table" then
        local t = {}
        for i, v in ipairs(db.runs) do t[i] = Plain(v) end
        d.runs = t
    end
    return d
end

-- pack the finished records of an imported snapshot, the way our own are stored
local function PackRecords(d)
    for _, k in ipairs({ "day", "wk" }) do
        for key, v in pairs(d[k] or {}) do if type(v) == "table" then d[k][key] = U.Pack(v) end end
    end
    for i, v in ipairs(d.runs or {}) do if type(v) == "table" then d.runs[i] = U.Pack(v) end end
end

-- The export text and the size of the uncompressed payload
function S.Export(db, key)
    local now = S.Now()
    local dev = S.DeviceID(db)
    local parts = { [dev] = { at = now, d = S.Snapshot(db) } }
    for id, e in pairs(db.ext or {}) do
        if id ~= dev and type(e) == "table" and type(e.d) == "table" then
            parts[id] = { at = e.at, d = S.Snapshot(e.d) }
        end
    end
    local text = U.Pack({ f = S.FORMAT, k = key, v = ns.T.DB_VERSION, at = now, dev = dev, parts = parts })
    return S.Encode(text), #text
end

-- Merge an export into db.ext. Returns { added, updated, same } or nil, error key, detail.
-- Errors: notours, broken, newer (made by a newer TimeLedger), char (another character), self
-- (this computer's own records, or a copy of its saved file).
function S.Import(db, text, key)
    local p, err = S.Decode(text)
    if not p then return nil, err end
    if p.f ~= S.FORMAT or type(p.parts) ~= "table" then return nil, "newer" end
    if p.k ~= key then return nil, "char", tostring(p.k) end
    if Num(p.v) > ns.T.DB_VERSION then return nil, "newer" end
    local dev = S.DeviceID(db)
    if p.dev == dev then return nil, "self" end
    local res = { added = 0, updated = 0, same = 0 }
    for id, part in pairs(p.parts) do
        -- our own records come back in exports of the other side: ours are newer, skip them
        if id ~= dev and type(id) == "string" and type(part) == "table" and type(part.d) == "table" then
            db.ext = db.ext or {}
            local have = db.ext[id]
            if not have or Num(have.at) < Num(part.at) then
                ns.T.MigrateData(part.d)
                PackRecords(part.d)
                db.ext[id] = { at = part.at, d = part.d }
                if have then res.updated = res.updated + 1 else res.added = res.added + 1 end
            else
                res.same = res.same + 1
            end
        end
    end
    S.Invalidate()
    return res
end

function S.ClearImported(db)
    local n = 0
    for _ in pairs(db.ext or {}) do n = n + 1 end
    db.ext = nil
    S.Invalidate()
    return n
end

-- What each copy holds: { { live = true / id, at, lo, hi = levels with recorded time, t = recorded ms }, ... }
-- live first, then the other computers, newest export first
function S.Describe(db)
    local function Info(d, e)
        local lo, hi, t = nil, nil, 0
        for lv, r in pairs(d.lv or {}) do
            if lv > 0 and Num(r.t) > 0 then
                lo, hi, t = min(lo or lv, lv), max(hi or lv, lv), t + r.t
            end
        end
        e.lo, e.hi, e.t = lo, hi, t
        return e
    end
    local out = { Info(db, { live = true }) }
    local ext = {}
    for id, e in pairs(db.ext or {}) do
        if type(e) == "table" and type(e.d) == "table" then ext[#ext + 1] = Info(e.d, { id = id, at = e.at }) end
    end
    sort(ext, function(a, b) return Num(a.at) > Num(b.at) end)
    for _, e in ipairs(ext) do out[#out + 1] = e end
    return out
end

---------------------------------------------------------------------------
-- Merged view
---------------------------------------------------------------------------
-- add every number of src into dst, nested tables too; other values only fill gaps
local function AddInto(dst, src)
    for k, v in pairs(src) do
        local tv = type(v)
        if tv == "number" then
            local d = dst[k]
            dst[k] = (type(d) == "number" and d or 0) + v
        elseif tv == "table" then
            local d = dst[k]
            if type(d) ~= "table" then d = {}; dst[k] = d end
            AddInto(d, v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end
S.AddInto = AddInto

-- Levels: recorded time and everything with it is added. Time before install ("p", only at the level
-- a copy was installed at) overlaps with what other copies recorded before that moment: a level's
-- total is at least what each copy knows of it (its recorded time plus its pre-install part) and at
-- least the sum of the recorded times, so p is what the largest of those leaves over. The merged
-- "levels before install" row comes from the copy installed at the lowest level: every level above
-- that is recorded somewhere.
local function MergeLevels(parts)
    local out, keys = {}, {}
    local prePart
    for _, p in ipairs(parts) do
        for lv in pairs(p.d.lv or {}) do if lv > 0 then keys[lv] = true end end
        local pl = p.d.preLv
        if pl and (not prePart or pl < prePart.d.preLv) then prePart = p end
    end
    for lv in pairs(keys) do
        local rec = { t = 0, p = 0, s = {}, m = {} }
        local top, anyP, xmax = 0, false, nil
        for _, p in ipairs(parts) do
            local r = (p.d.lv or {})[lv]
            if r then
                AddInto(rec, r)
                local pp = Num(r.p)
                if pp > 0 then anyP = true end
                top = max(top, Num(r.t) + pp)
                if r.xmax then xmax = max(xmax or 0, r.xmax) end
            end
        end
        rec.xmax = xmax
        rec.p = anyP and max(0, top - rec.t) or 0
        out[lv] = rec
    end
    local pre = (prePart or parts[1]).d.lv
    if pre and pre[-1] then out[-1] = pre[-1] end
    return out, prePart and prePart.d.preLv or parts[1].d.preLv
end

local function Union(parts, field)
    local out = {}
    for _, p in ipairs(parts) do
        for k, v in pairs(p.d[field] or {}) do
            if out[k] == nil or (out[k] == false and v) then out[k] = v end
        end
    end
    return out
end

local function AddAll(parts, field)
    local out = {}
    for _, p in ipairs(parts) do
        if type(p.d[field]) == "table" then AddInto(out, p.d[field]) end
    end
    return out
end

local function SumField(parts, field)
    local s, any = 0, false
    for _, p in ipairs(parts) do
        if type(p.d[field]) == "number" then s, any = s + p.d[field], true end
    end
    return any and s or nil
end

local function MinField(parts, field)
    local m
    for _, p in ipairs(parts) do
        local v = p.d[field]
        if type(v) == "number" and (not m or v < m) then m = v end
    end
    return m
end

-- lists of records from all copies, in time order (key gives a record's time)
local function Concat(parts, field, key)
    local tmp = {}
    for _, p in ipairs(parts) do
        for _, x in ipairs(p.d[field] or {}) do tmp[#tmp + 1] = { k = Num(key(x)), i = #tmp + 1, x = x } end
    end
    sort(tmp, function(a, b) if a.k ~= b.k then return a.k < b.k end return a.i < b.i end)
    local out = {}
    for i, e in ipairs(tmp) do out[i] = e.x end
    return out
end

-- day / week buckets: a bucket that only one copy has is shared as it is (packed or not)
local function MergeBuckets(parts, field)
    local out, first = {}, {}
    for _, p in ipairs(parts) do
        for k, x in pairs(p.d[field] or {}) do
            if out[k] == nil then
                out[k], first[k] = x, x
            else
                if out[k] == first[k] then out[k] = AddInto({}, U.Unpacked(first[k])) end
                AddInto(out[k], U.Unpacked(x))
            end
        end
    end
    -- the money balance of a day is a value, not an amount: the newest copy's
    for k, x in pairs(out) do
        if x ~= first[k] and type(x) == "table" and x.m then x.m = U.Unpacked(first[k]).m end
    end
    return out
end

local REP_STATE = { "n", "v", "r", "lo", "hi" }
local function MergeRep(parts)
    local out = {}
    for _, p in ipairs(parts) do
        for id, r in pairs(p.d.rep or {}) do
            local o = out[id]
            if not o then o = { g = 0, m = {}, a = {} }; out[id] = o end
            if o.v == nil and r.v ~= nil then
                for _, f in ipairs(REP_STATE) do o[f] = r[f] end
            end
            o.n = o.n or r.n
            o.g = o.g + Num(r.g)
            AddInto(o.m, r.m or {})
            AddInto(o.a, r.a or {})
            if r.at and (not o.at or r.at > o.at) then o.at = r.at end
        end
    end
    return out
end

-- Played time (ms) by an epoch, from the merged sessions: the profession history stamps each
-- step with its own copy's played-time counter, which means nothing to the other copies
local function Clock(sess)
    local n = #sess
    if n == 0 then return nil end
    local starts, cum, c = {}, {}, 0
    for i, x in ipairs(sess) do
        starts[i], cum[i] = Num(x.s), c
        c = c + Num(x.t)
    end
    return function(at)
        local lo, hi, k = 1, n, 0
        while lo <= hi do
            local mid = floor((lo + hi) / 2)
            if starts[mid] <= at then k, lo = mid, mid + 1 else hi = mid - 1 end
        end
        if k == 0 then return 0 end
        local x = sess[k]
        local len = Num(x.e) - starts[k]
        local part = len > 0 and min(1, (at - starts[k]) / len) or 1
        return cum[k] + Num(x.t) * part
    end
end

local function MergeProf(parts, sess)
    local clock = Clock(sess)
    local out = {}
    for _, p in ipairs(parts) do
        for id, x in pairs(p.d.prof or {}) do
            local o = out[id]
            if not o then o = { h = {} }; out[id] = o end
            if o.r == nil and x.r ~= nil then o.n, o.r, o.mx = x.n, x.r, x.mx end
            o.n = o.n or x.n
            for _, e in ipairs(x.h or {}) do
                o.h[#o.h + 1] = { e[1], (clock and e[3]) and clock(e[3]) or e[2], e[3] }
            end
            if type(x.c) == "table" then
                local c = o.c
                if not c then c = {}; o.c = c end
                if x.c.r and (not c.r or x.c.r < c.r) then c.r = x.c.r end
                if x.c.at and (not c.at or x.c.at < c.at) then c.at = x.c.at end
                for _, f in ipairs({ "tr", "rc", "sp" }) do
                    if x.c[f] then c[f] = Num(c[f]) + x.c[f] end
                end
            end
        end
    end
    for _, o in pairs(out) do
        sort(o.h, function(a, b)
            if Num(a[3]) ~= Num(b[3]) then return Num(a[3]) < Num(b[3]) end
            return Num(a[1]) < Num(b[1])
        end)
    end
    return out
end

local function MergePvP(parts)
    local out = {}
    for _, p in ipairs(parts) do
        local x = p.d.pvp
        if type(x) == "table" then
            for _, f in ipairs({ "hon", "rp", "hk", "rank" }) do
                if out[f] == nil then out[f] = x[f] end
            end
            for _, f in ipairs({ "gh", "grp", "ghk" }) do
                if x[f] then out[f] = Num(out[f]) + x[f] end
            end
            for _, f in ipairs({ "ah", "ahk" }) do
                if type(x[f]) == "table" then out[f] = AddInto(out[f] or {}, x[f]) end
            end
        end
    end
    return out
end

local function MergeGold(parts)
    local out = {}
    for _, p in ipairs(parts) do
        local g = p.d.gold
        if type(g) == "table" then
            if out.m == nil then out.m = g.m end
            for _, f in ipairs({ "i", "o", "lm", "la" }) do
                if type(g[f]) == "table" then out[f] = AddInto(out[f] or {}, g[f]) end
            end
        end
    end
    return out
end

-- parts[1] is the live copy, then the snapshots, newest first
function S.Merge(parts)
    local live = parts[1].d
    local v = {}
    for k, x in pairs(live) do v[k] = x end
    v.lv, v.preLv = MergeLevels(parts)
    v.mountLv = MinField(parts, "mountLv")
    for _, p in ipairs(parts) do if p.d.hc then v.hc = true end end
    v.maps, v.enc = Union(parts, "maps"), Union(parts, "enc")
    v.heat, v.act = AddAll(parts, "heat"), AddAll(parts, "act")
    v.tp, v.craft, v.profShared = SumField(parts, "tp"), SumField(parts, "craft"), SumField(parts, "profShared")
    v.sess = Concat(parts, "sess", function(x) return x.s end)
    v.runs = Concat(parts, "runs", function(x) return U.Unpacked(x).s end)
    v.day, v.wk = MergeBuckets(parts, "day"), MergeBuckets(parts, "wk")
    v.rep = MergeRep(parts)
    v.prof = MergeProf(parts, v.sess)
    v.pvp = MergePvP(parts)
    v.gold = MergeGold(parts)
    v.merged = #parts
    return v
end

-- Merging takes from a few to a few dozen ms on a long history, and the window refreshes on every
-- click, tab and wheel step, so a merged view is reused for up to VIEW_TTL seconds. S.Invalidate()
-- forces a new one: imports, and game events that change what the window shows.
S.VIEW_TTL = 10
local cache = {}

function S.Invalidate() cache.v = nil end

-- The records to show: db itself when nothing was imported, else the merged view (read-only)
function S.View(db)
    local ext = db and db.ext
    if type(ext) ~= "table" or next(ext) == nil then return db end
    local now = U.SafeNum(GetTime) or 0
    if cache.v and cache.db == db and cache.ext == ext and now >= cache.at and now - cache.at < S.VIEW_TTL then
        return cache.v
    end
    local list = {}
    for id, e in pairs(ext) do
        if type(e) == "table" and type(e.d) == "table" then list[#list + 1] = { d = e.d, at = Num(e.at), id = tostring(id) } end
    end
    if #list == 0 then return db end
    sort(list, function(a, b) if a.at ~= b.at then return a.at > b.at end return a.id < b.id end)
    local parts = { { d = db, live = true } }
    for _, p in ipairs(list) do parts[#parts + 1] = p end
    local v = S.Merge(parts)
    cache.db, cache.ext, cache.at, cache.v = db, ext, now, v
    return v
end
