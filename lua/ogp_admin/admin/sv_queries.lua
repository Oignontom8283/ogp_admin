-- What the window may ask. Each answer is one page of what the core knows (the window never gets a copy of everything), and holds only
-- what is displayed: names, numbers, times (seconds since 1970), no entities.

local Admin = OGP.Admin
local Permissions, Ranks, DB = OGP.Permissions, OGP.Ranks, OGP.DB

local function page(a, default, max)
    return math.Clamp(math.floor(tonumber(a.limit) or default or 25), 1, max or 100), math.max(0, math.floor(tonumber(a.offset) or 0))
end

local function str(v) return type(v) == "string" and v or nil end
local function lower(text) return string.lower(text or "") end

-- The name of a player, here or not.
local function nameOf(id)
    if id == nil or id == "console" then return "the console" end
    local ply = player.GetBySteamID64(id)
    if IsValid(ply) then return ply:Nick() end
    local seen = OGP.Players.Seen and OGP.Players.Seen.Get(id)
    return seen and seen.name or id
end

-- An event of the logs as the window shows it.
local function eventOf(e)
    return { id = e.id, time = e.time and math.floor(e.time / 1000), category = e.category, actor = e.actor, actor_name = e.actor and nameOf(e.actor) or nil,
        target = e.target, target_name = e.target and nameOf(e.target) or nil, data = e.data, map = e.map, server = e.server }
end

-- What another addon knows of a player, shown in the list and in the summary (the window draws it: OGP.Admin.PlayerField on the client):
-- OGP.Admin.AddPlayerField("job", function(player) return "medic" end)   -- a text or a number, or nil for nothing
Admin._playerFields = Admin._playerFields or {}
function Admin.AddPlayerField(id, fn)
    if type(id) ~= "string" or type(fn) ~= "function" then error("OGP.Admin.AddPlayerField: give a name and a function(player)", 2) end
    Admin._playerFields[id] = fn
end

local function fieldsOf(p)
    local out = {}
    for id, fn in pairs(Admin._playerFields) do
        local ok, value = pcall(fn, p)
        if ok and (type(value) == "string" or type(value) == "number") then out[id] = value end
    end
    return out
end

local function playerRow(p)
    local ent = p:GetEntity()
    return { id = p.id, name = p:GetName(), rank = Permissions.GetRank(ent), fields = fieldsOf(p),
        ping = ent:Ping(), online = true, health = ent:Health() }
end

-- The dashboard ---------------------------------------------------------------------------------------------------------------------

Admin.AddQuery("dashboard", { run = function(ply, a, reply)
    local stats = OGP.Perf and OGP.Perf.GetStats() or {}
    local out = {
        players = #player.GetAll(), maxPlayers = game.MaxPlayers(), map = game.GetMap(), uptime = math.floor(CurTime()), version = OGP.Version,
        database = DB.Driver(), entities = stats.entities, tick = stats.tickRate and { rate = stats.tickRate, measured = stats.measuredRate,
            avg = stats.frameAvgMs, worst = stats.frameWorstMs } or nil, memory = stats.luaMemoryKB and math.floor(stats.luaMemoryKB / 1024 * 10) / 10 or nil,
        addons = #OGP.Addon.List(), cards = {},
    }
    if OGP.Tickets then out.tickets = OGP.Tickets.CountActive() end
    if OGP.Mod then out.bans = #OGP.Mod.ActiveBans() end
    if OGP.Spam then
        local strikes = 0
        for _, r in ipairs(OGP.Spam.Report()) do strikes = strikes + r.strikes end
        out.spam = strikes
    end
    for name, card in pairs(Admin._cards or {}) do
        if not card.permission or Permissions.Has(ply, card.permission) then
            local ok, value = pcall(card.run, ply)
            if ok then out.cards[name] = value end
        end
    end
    if not Permissions.Has(ply, "ogp_core.logs") then return out end
    OGP.Log.Find({ category = { "admin.*", "mod.*", "ticket.*", "spam.*" }, limit = 8 }, function(events)
        out.recent = {}
        for _, e in ipairs(events or {}) do out.recent[#out.recent + 1] = eventOf(e) end
        reply(out)
    end)
end })

-- A card of the dashboard from another addon: OGP.Admin.AddCard("my_addon", { title, permission, run = function(ply) return { value = "12", detail = "..." } end })
Admin._cards = Admin._cards or {}
function Admin.AddCard(name, def) Admin._cards[name] = def end

-- Players -------------------------------------------------------------------------------------------------------------------------

-- { search, offline (true: the players who came and are away too), limit, offset } -> { rows, total }
Admin.AddQuery("players.list", { run = function(ply, a, reply)
    local limit, offset = page(a, 40, 100)
    local text = lower(str(a.search))
    if a.offline then
        return OGP.Players.Seen.Search(text, limit, offset, function(rows, total)
            local out = {}
            for _, r in ipairs(rows) do
                local online = player.GetBySteamID64(r.id)
                out[#out + 1] = { id = r.id, name = r.name, online = IsValid(online), last = r.last, seconds = r.seconds, connects = r.connects }
            end
            reply({ rows = out, total = total })
        end)
    end
    local all = {}
    for _, p in ipairs(OGP.Players.GetAll()) do
        if p:IsOnline() and (text == "" or string.find(lower(p:GetName()), text, 1, true) or string.find(p.id, text, 1, true)) then all[#all + 1] = playerRow(p) end
    end
    table.sort(all, function(x, y) return lower(x.name) < lower(y.name) end)
    local rows = {}
    for i = offset + 1, math.min(#all, offset + limit) do rows[#rows + 1] = all[i] end
    return { rows = rows, total = #all }
end })

-- Everything about one player (here or away): { id } -> the sheet.
Admin.AddQuery("players.sheet", { run = function(ply, a)
    local id = str(a.id)
    if not id or not string.match(id, "^%d+$") then return false, "give a SteamID64" end
    local out = { id = id, name = nameOf(id), online = false }
    local p = OGP.Players.Get(id)
    if p and p:IsOnline() then
        local ent = p:GetEntity()
        out.online, out.health, out.armor, out.alive, out.ping = true, ent:Health(), ent:Armor(), ent:Alive(), ent:Ping()
        out.fields = fieldsOf(p)
        local pos = ent:GetPos()
        out.position = { math.floor(pos.x), math.floor(pos.y), math.floor(pos.z) }
        out.rank = Permissions.GetRank(ent)
        out.own = Permissions.GetOwn(p)
        out.immunity = Permissions.GetImmunity(ent)
        out.frozen = ent:IsFrozen()
        out.god = ent:HasGodMode()
    else
        local rows = DB.QueryNow("SELECT value FROM ogp_player_data WHERE player = ? AND name = 'ogp_core.rank'", { id })
        local rank = rows and rows[1] and util.JSONToTable(rows[1].value)
        out.rank = type(rank) == "table" and rank[1] or "everyone"
        out.immunity = Ranks.Get(out.rank) and Ranks.Get(out.rank).immunity or 0
    end
    local seen = OGP.Players.Seen and OGP.Players.Seen.Get(id)
    if seen then out.first, out.last, out.seconds, out.connects = seen.first, seen.last, seen.seconds, seen.connects end
    if OGP.Mod then
        local ban, mute, gag = OGP.Mod.GetBan(id), OGP.Mod.IsMuted(id), OGP.Mod.IsGagged(id)
        out.ban = ban and { reason = ban.reason, expires = ban.expires, by = ban.actor_name } or nil
        out.mute = mute and { reason = mute.reason, expires = mute.expires, by = mute.actor_name } or nil
        out.gag = gag and { reason = gag.reason, expires = gag.expires, by = gag.actor_name } or nil
        out.warnings = OGP.Mod.CountWarnings(id)
    end
    if OGP.Tickets then out.tickets = OGP.Tickets.CountOpen(id) end
    out.pages = {}
    for _, page in ipairs(Admin._playerPages or {}) do out.pages[#out.pages + 1] = page end
    return out
end })

-- Pages that another addon adds to the sheet of a player (the window asks `query` for { id } and shows the rows).
Admin._playerPages = Admin._playerPages or {}
function Admin.AddPlayerPage(id, def)
    for i, p in ipairs(Admin._playerPages) do if p.id == id then table.remove(Admin._playerPages, i) break end end
    Admin._playerPages[#Admin._playerPages + 1] = { id = id, title = def.title or id, query = def.query, columns = def.columns }
end

Admin.AddQuery("players.logs", { permission = "ogp_core.logs", run = function(ply, a, reply)
    local id = str(a.id)
    if not id then return false, "give a player" end
    local limit = select(1, page(a, 25, 100))
    OGP.Log.Find({ player = id, limit = limit, before = tonumber(a.before) }, function(events, err)
        if not events then return reply(false, err) end
        local out = {}
        for _, e in ipairs(events) do out[#out + 1] = eventOf(e) end
        reply({ rows = out })
    end)
end })

-- Moderation ------------------------------------------------------------------------------------------------------------------------

-- { kind (ban, warn, mute, gag, kick), active (only those that still count), player, limit, offset } -> { rows, total }
Admin.AddQuery("moderation.list", { permission = "ogp_core.mod.view", run = function(ply, a, reply)
    local limit, offset = page(a, 30, 100)
    OGP.Mod.Find({ kind = str(a.kind), active = a.active == true, player = str(a.player), limit = limit, offset = offset }, function(rows, total)
        if not rows then return reply(false, total) end
        reply({ rows = rows, total = total })
    end)
end })

-- Tickets ----------------------------------------------------------------------------------------------------------------------------

-- { status (open, claimed, closed, active), mine, player, limit, offset } -> { rows, total }
Admin.AddQuery("tickets.list", { permission = "ogp_core.tickets", run = function(ply, a, reply)
    local limit, offset = page(a, 30, 100)
    OGP.Tickets.Find({ status = str(a.status), claimed_by = a.mine and ply or nil, player = str(a.player), limit = limit, offset = offset }, function(rows, total)
        if not rows then return reply(false, total) end
        reply({ rows = rows, total = total })
    end)
end })

Admin.AddQuery("tickets.show", { permission = "ogp_core.tickets", run = function(ply, a, reply)
    local ticket = OGP.Tickets.Get(tonumber(a.id) or -1)
    if not ticket then return false, "no such ticket" end
    OGP.Tickets.Messages(ticket.id, function(messages, err)
        if not messages then return reply(false, err) end
        reply({ ticket = ticket, messages = messages })
    end)
end })

-- The logs ---------------------------------------------------------------------------------------------------------------------------

-- { category ("mod.*", or a list), text, player, minutes, before (id of the last line seen), limit } -> { rows }
Admin.AddQuery("logs.find", { permission = "ogp_core.logs", run = function(ply, a, reply)
    local limit = select(1, page(a, 40, 200))
    local filter = { category = a.category, text = str(a.text), player = str(a.player) ~= "" and str(a.player) or nil, limit = limit, before = tonumber(a.before) }
    if type(filter.category) == "string" and filter.category == "" then filter.category = nil end
    if tonumber(a.minutes) then filter.from = OGP.Log.Now() - tonumber(a.minutes) * 60000 end
    OGP.Log.Flush()
    OGP.Log.Find(filter, function(events, err)
        if not events then return reply(false, err) end
        local out = {}
        for _, e in ipairs(events) do out[#out + 1] = eventOf(e) end
        reply({ rows = out })
    end)
end })

Admin.AddQuery("logs.categories", { permission = "ogp_core.logs", run = function()
    local out = {}
    for _, c in ipairs(OGP.Log.Categories()) do out[#out + 1] = { id = c.id, description = c.description, enabled = c.enabled } end
    return { rows = out }
end })

-- { minutes } -> how many events, by category and by hour
Admin.AddQuery("logs.stats", { permission = "ogp_core.logs", run = function(ply, a, reply)
    local minutes = math.Clamp(tonumber(a.minutes) or 1440, 1, 60 * 24 * 30)
    local filter = { from = OGP.Log.Now() - minutes * 60000 }
    OGP.Log.Flush()
    OGP.Log.Count(filter, function(total)
        OGP.Log.Group(filter, "category", function(byCategory)
            OGP.Log.Group(filter, "hour", function(byHour)
                local out = { total = total or 0, categories = {}, hours = {} }
                for _, r in ipairs(byCategory or {}) do out.categories[#out.categories + 1] = { category = r.key, count = r.count } end
                table.sort(out.categories, function(x, y) return x.count > y.count end)
                for _, r in ipairs(byHour or {}) do out.hours[#out.hours + 1] = { time = math.floor(r.key / 1000), count = r.count } end
                reply(out)
            end)
        end)
    end)
end })

-- Ranks, settings ---------------------------------------------------------------------------------------------------------------

Admin.AddQuery("ranks.list", { permission = "ogp_core.ranks", run = function()
    local out = {}
    for _, rank in ipairs(Ranks.GetAll()) do
        out[#out + 1] = { id = rank.id, name = rank.name, immunity = rank.immunity, inherits = rank.inherits, permissions = rank.permissions }
    end
    return { rows = out }
end })

Admin.AddQuery("permissions.list", { permission = "ogp_core.ranks", run = function()
    local out = {}
    for _, def in ipairs(Permissions.List()) do out[#out + 1] = { id = def.id, description = def.description } end
    return { rows = out }
end })

Admin.AddQuery("config.files", { permission = "ogp_core.config", run = function()
    local out = {}
    for _, name in ipairs(OGP.Config.List()) do out[#out + 1] = { name = name, count = #OGP.Config.Get(name).List() } end
    return { rows = out }
end })

Admin.AddQuery("config.file", { permission = "ogp_core.config", run = function(ply, a)
    local cfg = OGP.Config.Get(str(a.name) or "")
    if not cfg then return false, "no configuration file '" .. tostring(a.name) .. "'" end
    local entries = {}
    for _, e in ipairs(cfg.List()) do
        entries[#entries + 1] = { key = e.key, value = e.value, shown = e.shown, default = e.defaultShown, description = e.description,
            section = e.section, type = e.type, min = e.min, max = e.max, enum = e.enum, integer = e.integer, secret = e.secret }
    end
    return { name = a.name, entries = entries }
end })

-- The world and the server -----------------------------------------------------------------------------------------------------------------

Admin.AddQuery("world.rules", { permission = "ogp_core.rules", run = function()
    local out = {}
    for _, r in ipairs(OGP.Rules.List()) do
        out[#out + 1] = { id = r.id, description = r.description, category = r.category, type = r.type, value = r.value, default = r.default, min = r.min, max = r.max }
    end
    return { rows = out }
end })

Admin.AddQuery("world.info", { permission = "ogp_core.world", run = function()
    local info = OGP.World:GetInfo()
    local classes = {}
    for _, ent in ipairs(ents.GetAll()) do
        if not ent:IsPlayer() then
            local class = ent:GetClass()
            classes[class] = (classes[class] or 0) + 1
        end
    end
    local list = {}
    for class, count in pairs(classes) do list[#list + 1] = { class = class, count = count } end
    table.sort(list, function(x, y) if x.count ~= y.count then return x.count > y.count end return x.class < y.class end)
    while #list > 25 do list[#list] = nil end
    info.classes = list
    return info
end })

Admin.AddQuery("server.addons", { permission = "ogp_core.server", run = function()
    local out = {}
    for _, a in ipairs(OGP.Addon.List()) do out[#out + 1] = { id = a.id, name = a.name, version = a.version, description = a.description } end
    local problems = {}
    for _, p in ipairs(OGP.Addon.Problems or {}) do problems[#problems + 1] = tostring(p.message or p) end
    return { rows = out, problems = problems }
end })

Admin.AddQuery("server.performance", { permission = "ogp_core.server", run = function()
    local s = OGP.Perf and OGP.Perf.GetStats() or {}
    s.uptime = math.floor(CurTime())
    return s
end })

Admin.AddQuery("server.database", { permission = "ogp_core.database", run = function()
    return { driver = DB.Driver() }
end })

Admin.AddQuery("server.spam", { permission = "ogp_core.spam", run = function()
    local out = {}
    for _, r in ipairs(OGP.Spam.Report()) do out[#out + 1] = { name = r.player:Nick(), id = r.player:SteamID64(), strikes = r.strikes, total = r.total, kinds = r.kinds } end
    return { rows = out }
end })
