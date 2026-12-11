-- The server side of the administration. The window only shows and asks; every change goes through the functions of OGP, here, after
-- the permission it needs is checked:
--   ranks and the players' ranks and permissions   ogp_core.ranks (and the immunity of the player acted on)
--   configuration files                            ogp_core.config
--   jobs                                           ogp_core.jobs
-- Seeing the window at all needs ogp_admin.open.
--
-- Other addons add actions of their own (their window part is theirs, see cl_admin.lua):
--   OGP.Admin.AddAction("my_addon.reset", { permission = "my_addon.manage", run = function(ply, args) return true end })
--       (optional: log = function(args) return "what the log says" end, when an argument must not be written in it)
--   OGP.Admin.AddState("my_addon", function(ply) return { ... } end)   -- sent with the state, to who may open the window

local Admin = OGP.Admin
local Permissions, Ranks, Jobs = OGP.Permissions, OGP.Ranks, OGP.Jobs

util.AddNetworkString("ogp_admin_state")   -- client asks / server sends the state (JSON)
util.AddNetworkString("ogp_admin_action")  -- client: an action (JSON { action, args })
util.AddNetworkString("ogp_admin_result")  -- server: the outcome of an action (JSON { ok, message })
util.AddNetworkString("ogp_admin_toggle")  -- server: F2 was pressed, open or close the window

Permissions.Register("ogp_admin.open", { description = "Open the administration window" })

Admin._actions = Admin._actions or {}
Admin._states = Admin._states or {}

function Admin.AddAction(name, def)
    if type(name) ~= "string" or type(def) ~= "table" or type(def.run) ~= "function" then error("OGP.Admin.AddAction: give a name and { permission, run }", 2) end
    Admin._actions[name] = def
end

function Admin.AddState(name, fn) Admin._states[name] = fn end

function Admin.MayOpen(ply) return Permissions.Has(ply, "ogp_admin.open") end

-- State ------------------------------------------------------------------------------------------------------------------------

local function configState()
    local files = {}
    for _, name in ipairs(OGP.Config.List()) do
        local cfg = OGP.Config.Get(name)
        local entries = {}
        for _, e in ipairs(cfg.List()) do
            entries[#entries + 1] = { key = e.key, value = e.value, shown = e.shown, default = e.defaultShown, description = e.description,
                section = e.section, type = e.type, min = e.min, max = e.max, enum = e.enum, integer = e.integer, secret = e.secret }
        end
        files[#files + 1] = { name = name, entries = entries }
    end
    return files
end

local function jobsState()
    local list = {}
    for _, def in ipairs(Jobs.GetAll()) do
        local copy = table.Copy and table.Copy(def) or util.JSONToTable(util.TableToJSON(def))
        copy.fromData = Jobs.IsFromData(def.id)
        list[#list + 1] = copy
    end
    return list
end

local function playersState()
    local list = {}
    for _, player in ipairs(OGP.Players.GetAll()) do
        list[#list + 1] = { id = player.id, name = player:GetName(), rank = Permissions.GetRank(player), own = Permissions.GetOwn(player) }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function Admin.State(ply)
    local can = {
        ranks = Permissions.Has(ply, "ogp_core.ranks"),
        config = Permissions.Has(ply, "ogp_core.config"),
        jobs = Permissions.Has(ply, "ogp_core.jobs"),
        database = OGP.DB ~= nil and Permissions.Has(ply, "ogp_core.database"),
    }
    local state = { open = Admin.MayOpen(ply), can = can }
    if not state.open then return state end
    state.ranks = Ranks.GetAll()
    state.permissions = Permissions.List()
    state.players = playersState()
    state.configs = can.config and configState() or {}
    state.jobs = jobsState()
    state.database = can.database and { driver = OGP.DB.Driver() } or nil
    state.extra = {}
    for name, fn in pairs(Admin._states) do
        local ok, value = pcall(fn, ply)
        if ok then state.extra[name] = value else OGP.Log.Error("admin state '%s' failed: %s", name, tostring(value)) end
    end
    return state
end

function Admin.SendState(ply)
    net.Start("ogp_admin_state")
    net.WriteString(util.TableToJSON(Admin.State(ply)))
    net.Send(ply)
end

-- Sends the state again to everyone who may open the window (after a change, so that every open window follows).
function Admin.Broadcast()
    for _, ply in ipairs(player.GetAll()) do
        if Admin.MayOpen(ply) then Admin.SendState(ply) end
    end
end

net.Receive("ogp_admin_state", function(_, ply) Admin.SendState(ply) end)

-- F2 (the game's gm_showteam, which calls the hook ShowTeam on the server) opens or closes the window, for a player who may open
-- it: the state first, so the window is there and up to date. For the others, F2 does what it did.
hook.Add("ShowTeam", "OGP.Admin", function(ply)
    if not IsValid(ply) or not Admin.MayOpen(ply) then return end
    Admin.SendState(ply)
    net.Start("ogp_admin_toggle")
    net.Send(ply)
    return true
end)

-- What changes the state, from anywhere, reaches the open windows (once per tick).
local pending = false
local function soon()
    if pending then return end
    pending = true
    timer.Simple(0, function()
        pending = false
        Admin.Broadcast()
    end)
end
for _, name in ipairs({ "OGP.RanksChanged", "OGP.RankChanged", "OGP.JobEdited", "OGP.ConfigChanged" }) do
    hook.Add(name, "OGP.Admin", soon)
end

-- Actions -------------------------------------------------------------------------------------------------------------------

local function target(ply, id)
    local player = type(id) == "string" and OGP.Players.Get(id)
    if not player then return nil, "that player is not connected" end
    if not Permissions.CanTarget(ply, player:GetEntity()) then return nil, "their immunity is above yours" end
    return player
end

local function onPlayer(fn)
    return function(ply, args)
        local player, why = target(ply, args.player)
        if not player then return false, why end
        return fn(player, args)
    end
end

local RANKS, CONFIG, JOBS, DATABASE = "ogp_core.ranks", "ogp_core.config", "ogp_core.jobs", "ogp_core.database"
local function str(v) return type(v) == "string" and v or nil end

Admin.AddAction("rank.create", { permission = RANKS, run = function(_, a) return Ranks.Create(str(a.id), { name = str(a.name) ~= "" and a.name or nil }) end })
Admin.AddAction("rank.delete", { permission = RANKS, run = function(_, a) return Ranks.Delete(str(a.id)) end })
Admin.AddAction("rank.edit", { permission = RANKS, run = function(_, a)
    local changes = {}
    if a.name ~= nil then changes.name = a.name end
    if a.immunity ~= nil then changes.immunity = tonumber(a.immunity) end
    if a.inherits ~= nil then changes.inherits = (a.inherits == "" or a.inherits == "everyone") and false or a.inherits end
    return Ranks.Edit(str(a.id), changes)
end })
Admin.AddAction("rank.allow", { permission = RANKS, run = function(_, a) return Ranks.Allow(str(a.id), str(a.permission)) end })
Admin.AddAction("rank.refuse", { permission = RANKS, run = function(_, a) return Ranks.Refuse(str(a.id), str(a.permission)) end })
Admin.AddAction("rank.unset", { permission = RANKS, run = function(_, a) return Ranks.Unset(str(a.id), str(a.permission)) end })

Admin.AddAction("player.rank", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.SetRank(player, str(a.rank)) end) })
Admin.AddAction("player.grant", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Grant(player, str(a.permission)) end) })
Admin.AddAction("player.refuse", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Refuse(player, str(a.permission)) end) })
Admin.AddAction("player.unset", { permission = RANKS, run = onPlayer(function(player, a) return Permissions.Unset(player, str(a.permission)) end) })

local function isSecret(file, key)
    local cfg = OGP.Config.Get(str(file) or "")
    for _, s in ipairs(cfg and cfg.List() or {}) do
        if s.key == key then return s.secret == true end
    end
    return false
end

Admin.AddAction("config.set", { permission = CONFIG, run = function(_, a)
    local cfg = OGP.Config.Get(str(a.file) or "")
    if not cfg then return false, "no configuration file '" .. tostring(a.file) .. "'" end
    local ok, done, why = pcall(cfg.SetFromText, str(a.key), tostring(a.value))
    if not ok then return false, "no setting '" .. tostring(a.key) .. "'" end
    return done, why
end, log = function(a) -- a password never reaches the log
    if isSecret(a.file, a.key) then return tostring(a.file) .. " " .. tostring(a.key) .. " = (hidden)" end
end })

Admin.AddAction("database.switch", { permission = DATABASE, run = function(_, a) return OGP.DB.Switch(str(a.driver)) end })

Admin.AddAction("job.create", { permission = JOBS, run = function(_, a) return Jobs.Create(str(a.id), type(a.def) == "table" and a.def or {}) end })
Admin.AddAction("job.set", { permission = JOBS, run = function(_, a)
    if type(a.changes) ~= "table" then return false, "nothing to change" end
    return Jobs.Set(str(a.id), a.changes)
end })
Admin.AddAction("job.reset", { permission = JOBS, run = function(_, a) return Jobs.Reset(str(a.id)) end })
Admin.AddAction("job.delete", { permission = JOBS, run = function(_, a) return Jobs.Delete(str(a.id)) end })

-- A player sends at most 10 actions a second.
local budget = setmetatable({}, { __mode = "k" })

function Admin.Run(ply, name, args)
    if not Admin.MayOpen(ply) then return false, "you may not use the administration" end
    local now = CurTime()
    local b = budget[ply]
    if not b or now - b.since >= 1 then b = { since = now, count = 0 } budget[ply] = b end
    b.count = b.count + 1
    if b.count > 10 then return false, "too many actions, slow down" end
    local action = Admin._actions[name]
    if not action then return false, "unknown action '" .. tostring(name) .. "'" end
    if action.permission and not Permissions.Has(ply, action.permission) then return false, "you need the permission " .. action.permission end
    local ok, result, why = pcall(action.run, ply, type(args) == "table" and args or {})
    if not ok then
        OGP.Log.Error("admin action '%s' failed: %s", name, tostring(result))
        return false, "the action failed"
    end
    if result then
        -- an action can say what is logged of its arguments (action.log(args) -> text, nil for all of them)
        local text = action.log and action.log(type(args) == "table" and args or {}) or util.TableToJSON(args or {})
        OGP.Log.Info("%s: %s %s", IsValid(ply) and ply:Nick() or "console", name, text)
        return true
    end
    return false, why or "refused"
end

net.Receive("ogp_admin_action", function(_, ply)
    local data = util.JSONToTable(net.ReadString() or "")
    local ok, why
    if type(data) ~= "table" then ok, why = false, "bad request" else ok, why = Admin.Run(ply, data.action, data.args) end
    net.Start("ogp_admin_result")
    net.WriteString(util.TableToJSON({ ok = ok == true, message = ok and "Done." or tostring(why) }))
    net.Send(ply)
    soon()
end)

-- A player whose rank or permissions change learns at once whether the window is theirs.
hook.Add("OGP.RankChanged", "OGP.Admin.Access", function(player)
    if player:IsOnline() then Admin.SendState(player:GetEntity()) end
end)
OGP.Net.OnReady("ogp_admin.state", function(ply) Admin.SendState(ply) end)
