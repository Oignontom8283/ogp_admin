-- The server side of the administration: what the window may ask and do, and how it is told that something changed.
--
-- The window never gets a copy of the server's state. It asks, a page at a time:
--   OGP.Admin.AddQuery("my_addon.things", { permission = "my_addon.view", run = function(ply, args, reply) return { rows = {...}, total = n } end })
--       `run` answers by returning the value, or later by calling reply(value) (a database query); reply(false, "why") refuses.
--   OGP.Admin.AddAction("my_addon.reset", { permission = "my_addon.manage", run = function(ply, args) return true end })
--       (optional: log = function(args) return "what the log says" end, when an argument must not be written in it;
--        async = true: run(ply, args, done) and done(ok, why, extra) says the outcome when it is known)
--   OGP.Admin.Changed("my_addon.things")      tell the open windows that this changed: each shows it again if it displays it
--   OGP.Admin.AddCapability("my_addon", "my_addon.view")   a word the window can ask (OGP.Admin.state.can.my_addon)
--
-- Every action is logged (category admin.action, with who and what), and so is every command run from the window (admin.command).
-- Seeing the window at all needs ogp_admin.open; each query and action has its own permission on top.

local Admin = OGP.Admin
local Permissions, Log = OGP.Permissions, OGP.Log

util.AddNetworkString("ogp_admin_state")   -- server: what this player may do { open, can }
util.AddNetworkString("ogp_admin_query")   -- client: a question (JSON { id, name, args })
util.AddNetworkString("ogp_admin_answer")  -- server: the answer (JSON { id, ok, data | message })
util.AddNetworkString("ogp_admin_changed") -- server: what changed (JSON list of topics)
util.AddNetworkString("ogp_admin_action")  -- client: an action (JSON { id, action, args })
util.AddNetworkString("ogp_admin_result")  -- server: the outcome of an action (JSON { id, ok, message, lines })
util.AddNetworkString("ogp_admin_toggle")  -- server: F2 was pressed, open or close the window

Permissions.Register("ogp_admin.open", { description = "Open the administration window" })
Log.Category("admin.action", { description = "Something was done from the administration window (who, what)", enabled = true })

Admin._actions = Admin._actions or {}
Admin._queries = Admin._queries or {}
Admin._capabilities = Admin._capabilities or {}

function Admin.AddAction(name, def)
    if type(name) ~= "string" or type(def) ~= "table" or type(def.run) ~= "function" then error("OGP.Admin.AddAction: give a name and { permission, run }", 2) end
    Admin._actions[name] = def
end

function Admin.AddQuery(name, def)
    if type(name) ~= "string" or type(def) ~= "table" or type(def.run) ~= "function" then error("OGP.Admin.AddQuery: give a name and { permission, run }", 2) end
    Admin._queries[name] = def
end

function Admin.AddCapability(name, permission) Admin._capabilities[name] = permission end

function Admin.MayOpen(ply) return Permissions.Has(ply, "ogp_admin.open") end

-- What the window may offer this player --------------------------------------------------------------------------------------------

for name, permission in pairs({
    ranks = "ogp_core.ranks", config = "ogp_core.config", jobs = "ogp_core.jobs", database = "ogp_core.database",
    logs = "ogp_core.logs", world = "ogp_core.world", rules = "ogp_core.rules", server = "ogp_core.server", economy = "ogp_core.economy",
    players = "ogp_core.players", assign = "ogp_core.jobs.assign", tickets = "ogp_core.tickets", spam = "ogp_core.spam",
    moderation = "ogp_core.mod.view", kick = "ogp_core.mod.kick", ban = "ogp_core.mod.ban", unban = "ogp_core.mod.unban",
    warn = "ogp_core.mod.warn", mute = "ogp_core.mod.mute", announce = "ogp_core.announce",
}) do Admin.AddCapability(name, permission) end

function Admin.Access(ply)
    local state = { open = Admin.MayOpen(ply), can = {} }
    if state.open then
        for name, permission in pairs(Admin._capabilities) do state.can[name] = Permissions.Has(ply, permission) end
    end
    return state
end

local sent = setmetatable({}, { __mode = "k" }) -- player -> the JSON last sent

function Admin.SendState(ply)
    local json = util.TableToJSON(Admin.Access(ply))
    sent[ply] = json
    net.Start("ogp_admin_state")
    net.WriteString(json)
    net.Send(ply)
end

-- After a change of ranks or permissions: those whose access changed are told, the others are not disturbed.
local function refreshAccess()
    for _, ply in ipairs(player.GetAll()) do
        if IsValid(ply) and OGP.Net.IsReady(ply) and util.TableToJSON(Admin.Access(ply)) ~= sent[ply] then Admin.SendState(ply) end
    end
end

OGP.Net.OnReady("ogp_admin.state", function(ply) Admin.SendState(ply) end)

-- F2 (the game's gm_showteam, which calls the hook ShowTeam on the server) opens or closes the window, for a player who may open
-- it. For the others, F2 does what it did.
hook.Add("ShowTeam", "OGP.Admin", function(ply)
    if not IsValid(ply) or not Admin.MayOpen(ply) then return end
    Admin.SendState(ply)
    net.Start("ogp_admin_toggle")
    net.Send(ply)
    return true
end)

-- Changes ---------------------------------------------------------------------------------------------------------------------------

local changed, soon = {}, false

function Admin.Changed(topic)
    changed[topic] = true
    if soon then return end
    soon = true
    timer.Simple(0.2, function()
        soon = false
        local topics = {}
        for t in pairs(changed) do topics[#topics + 1] = t end
        changed = {}
        table.sort(topics)
        local json = util.TableToJSON(topics)
        for _, ply in ipairs(player.GetAll()) do
            if IsValid(ply) and OGP.Net.IsReady(ply) and Admin.MayOpen(ply) then
                net.Start("ogp_admin_changed")
                net.WriteString(json)
                net.Send(ply)
            end
        end
    end)
end

-- Which event tells which topic: what the sections display is asked again when its topic is told.
for hookName, topics in pairs({
    ["OGP.RanksChanged"] = { "ranks", "players" }, ["OGP.RankChanged"] = { "ranks", "players" }, ["OGP.OwnPermissionsChanged"] = { "players" },
    ["OGP.JobEdited"] = { "jobs" }, ["OGP.ConfigChanged"] = { "config", "rules" }, ["OGP.RulesChanged"] = { "rules" },
    ["PlayerInitialSpawn"] = { "players" }, ["PlayerDisconnected"] = { "players" },
    ["OGP.Banned"] = { "moderation", "players" }, ["OGP.Unbanned"] = { "moderation", "players" }, ["OGP.Warned"] = { "moderation", "players" },
    ["OGP.Kicked"] = { "moderation" }, ["OGP.TicketOpened"] = { "tickets" }, ["OGP.TicketReplied"] = { "tickets" }, ["OGP.TicketClosed"] = { "tickets" },
}) do
    hook.Add(hookName, "OGP.Admin.Changed", function()
        for _, topic in ipairs(topics) do Admin.Changed(topic) end
        if hookName == "OGP.RanksChanged" or hookName == "OGP.RankChanged" or hookName == "OGP.OwnPermissionsChanged" then
            timer.Simple(0, refreshAccess)
        end
    end)
end

-- A player who joins, or whose rank changes, learns at once whether the window is theirs.
hook.Add("OGP.RankChanged", "OGP.Admin.Access", function(player)
    if player:IsOnline() then Admin.SendState(player:GetEntity()) end
end)

-- Limits ----------------------------------------------------------------------------------------------------------------------------

-- A player may send 40 questions and 10 actions a second.
local budgets = setmetatable({}, { __mode = "k" })
local function allowed(ply, kind, limit)
    local now = CurTime()
    local box = budgets[ply]
    if not box or now - box.since >= 1 then box = { since = now, query = 0, action = 0 } budgets[ply] = box end
    box[kind] = box[kind] + 1
    return box[kind] <= limit
end

local MAX_ANSWER = 60000 -- a net string holds 65535 bytes

-- Queries -----------------------------------------------------------------------------------------------------------------------------

function Admin.Query(ply, name, args, reply)
    if not Admin.MayOpen(ply) then return reply(false, "you may not use the administration") end
    if not allowed(ply, "query", 40) then return reply(false, "too many questions, slow down") end
    local query = Admin._queries[name]
    if not query then return reply(false, "unknown question '" .. tostring(name) .. "'") end
    if query.permission and not Permissions.Has(ply, query.permission) then return reply(false, "you need the permission " .. query.permission) end
    local answered = false
    local function once(value, why)
        if answered then return end
        answered = true
        if value == false then return reply(false, why or "refused") end
        reply(true, value)
    end
    local ok, result, why = pcall(query.run, ply, type(args) == "table" and args or {}, once)
    if not ok then
        Log.Error("admin question '%s' failed: %s", name, tostring(result))
        return once(false, "the question failed")
    end
    if result == false then once(false, why) elseif result ~= nil then once(result) end
end

net.Receive("ogp_admin_query", function(_, ply)
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    local id = tonumber(data.id)
    Admin.Query(ply, data.name, data.args, function(ok, value)
        local out = { id = id, ok = ok == true }
        if ok then out.data = value else out.message = tostring(value) end
        local json = util.TableToJSON(out)
        if #json > MAX_ANSWER then json = util.TableToJSON({ id = id, ok = false, message = "the answer is too large: ask for fewer lines" }) end
        net.Start("ogp_admin_answer")
        net.WriteString(json)
        net.Send(ply)
    end)
end)

-- Actions -----------------------------------------------------------------------------------------------------------------------------

local function nameOf(ply) return IsValid(ply) and ply:Nick() or "console" end

-- Runs an action for a player: ok, or false and why (and `extra`, a table that goes with the answer). callback(ok, why, extra) when it is
-- over: at once, unless the action is asynchronous.
function Admin.Run(ply, name, args, callback)
    callback = callback or function() end
    if not Admin.MayOpen(ply) then return callback(false, "you may not use the administration") end
    if not allowed(ply, "action", 10) then return callback(false, "too many actions, slow down") end
    local action = Admin._actions[name]
    if not action then return callback(false, "unknown action '" .. tostring(name) .. "'") end
    if action.permission and not Permissions.Has(ply, action.permission) then return callback(false, "you need the permission " .. action.permission) end
    args = type(args) == "table" and args or {}
    local function finish(result, why, extra)
        if result then
            -- an action can say what is logged of its arguments (action.log(args) -> text, nil for all of them)
            local text = action.log and action.log(args)
            Log.Write("admin.action", { actor = ply, data = { action = name, args = text or args } })
            Log.Info("%s: %s %s", nameOf(ply), name, text or util.TableToJSON(args))
            return callback(true, why, extra)
        end
        callback(false, why or "refused", extra)
    end
    if action.async then
        local ok, err = pcall(action.run, ply, args, finish)
        if not ok then
            Log.Error("admin action '%s' failed: %s", name, tostring(err))
            callback(false, "the action failed")
        end
        return
    end
    local ok, result, why, extra = pcall(action.run, ply, args)
    if not ok then
        Log.Error("admin action '%s' failed: %s", name, tostring(result))
        return callback(false, "the action failed")
    end
    finish(result, why, extra)
end

net.Receive("ogp_admin_action", function(_, ply)
    local data = util.JSONToTable(net.ReadString() or "")
    local function send(ok, why, extra)
        local out = { id = type(data) == "table" and tonumber(data.id) or nil, ok = ok == true, message = ok and (why or "Done.") or tostring(why) }
        for k, v in pairs(extra or {}) do out[k] = v end
        net.Start("ogp_admin_result")
        net.WriteString(util.TableToJSON(out))
        net.Send(ply)
    end
    if type(data) ~= "table" then return send(false, "bad request") end
    Admin.Run(ply, data.action, data.args, send)
end)
