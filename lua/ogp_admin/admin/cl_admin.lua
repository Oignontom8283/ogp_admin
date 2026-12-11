-- The administration window (F2). It shows what the server sends (OGP.Admin.State) and asks the server for every change.
-- Other addons add a tab of their own:
--   OGP.Admin.AddTab("my_addon", { title = "My addon", build = function(ui, state, act) return { ui.Label{ "..." } } end })
-- `state` is the last state the server sent (state.extra.<name> holds what OGP.Admin.AddState gave), act(action, args) asks the server.

local Admin = OGP.Admin

Admin.state = Admin.state or { open = false, can = {} }
Admin._tabs = Admin._tabs or {}
Admin._tabOrder = Admin._tabOrder or {}

local window, rev

function Admin.Act(action, args)
    net.Start("ogp_admin_action")
    net.WriteString(util.TableToJSON({ action = action, args = args or {} }))
    net.SendToServer()
end
local act = Admin.Act

function Admin.AddTab(id, def)
    if not Admin._tabs[id] then Admin._tabOrder[#Admin._tabOrder + 1] = id end
    Admin._tabs[id] = def
end

-- Pieces ---------------------------------------------------------------------------------------------------------------------

local function field(ui, label, value, submit, opts)
    opts = opts or {}
    local s = ui.State({ v = tostring(value == nil and "" or value) })
    return ui.HBox{ gap = 6,
        ui.Label{ label, size = { opts.labelWidth or 130, 24 } },
        ui.Input{ bind = s.v, grow = 1, on_submit = function(text) submit(text) end },
        ui.Button{ opts.button or "Set", on_click = function() submit(s.v:Get()) end },
    }
end

local function choice(ui, label, options, value, submit)
    local s = ui.State({ v = value })
    return ui.HBox{ gap = 6,
        ui.Label{ label, size = { 130, 24 } },
        ui.Select{ bind = s.v, options = options, grow = 1 },
        ui.Button{ "Set", on_click = function() submit(s.v:Get()) end },
    }
end

-- A list of permissions with a button to forget each, and a line to add one (allow or refuse).
local function permissionList(ui, entries, onAllow, onRefuse, onUnset)
    local rows = {}
    for _, entry in ipairs(entries) do
        local refused = string.sub(entry, 1, 1) == "-"
        local name = refused and string.sub(entry, 2) or entry
        rows[#rows + 1] = ui.HBox{ gap = 6,
            ui.Label{ (refused and "refused  " or "allowed  ") .. name, grow = 1, color = refused and "danger" or nil },
            ui.Button{ "Forget", on_click = function() onUnset(name) end },
        }
    end
    if #rows == 0 then rows[1] = ui.Label{ "No permission." } end
    local s = ui.State({ v = "" })
    rows[#rows + 1] = ui.HBox{ gap = 6,
        ui.Input{ bind = s.v, grow = 1 },
        ui.Button{ "Allow", style = "accent", on_click = function() onAllow(s.v:Get()) end },
        ui.Button{ "Refuse", on_click = function() onRefuse(s.v:Get()) end },
    }
    return rows
end

local function rankOptions(state, withEveryone)
    local options = {}
    for _, rank in ipairs(state.ranks or {}) do
        if withEveryone or rank.id ~= "everyone" then options[#options + 1] = { id = rank.id, label = rank.name .. " (" .. rank.id .. ")" } end
    end
    return options
end

-- Tabs -----------------------------------------------------------------------------------------------------------------------

function Admin.RanksTab(ui, state)
    if not state.can.ranks then return { ui.Label{ "You need the permission ogp_core.ranks." } } end
    local out = {}
    local s = ui.State({ id = "", name = "" })
    out[#out + 1] = ui.HBox{ gap = 6,
        ui.Label{ "New rank", size = { 130, 24 } },
        ui.Input{ bind = s.id, grow = 1 },
        ui.Input{ bind = s.name, grow = 1 },
        ui.Button{ "Create", style = "accent", on_click = function() act("rank.create", { id = s.id:Get(), name = s.name:Get() }) end },
    }
    out[#out + 1] = ui.Label{ "Id (lowercase), then the name shown." }
    for _, rank in ipairs(state.ranks or {}) do
        local id = rank.id
        local body = {}
        if id == "everyone" then
            body[#body + 1] = ui.Label{ "Everybody has this rank under their own. It cannot be deleted; only its permissions change." }
        else
            body[#body + 1] = field(ui, "Name", rank.name, function(v) act("rank.edit", { id = id, name = v }) end)
            body[#body + 1] = field(ui, "Immunity", rank.immunity, function(v) act("rank.edit", { id = id, immunity = v }) end)
            local parents = { { id = "everyone", label = "Nothing but everyone" } }
            for _, o in ipairs(rankOptions(state, false)) do if o.id ~= id then parents[#parents + 1] = o end end
            body[#body + 1] = choice(ui, "Inherits from", parents, rank.inherits or "everyone", function(v) act("rank.edit", { id = id, inherits = v }) end)
        end
        for _, row in ipairs(permissionList(ui, rank.permissions or {},
            function(p) act("rank.allow", { id = id, permission = p }) end,
            function(p) act("rank.refuse", { id = id, permission = p }) end,
            function(p) act("rank.unset", { id = id, permission = p }) end)) do
            body[#body + 1] = row
        end
        if id ~= "everyone" then
            body[#body + 1] = ui.Button{ "Delete this rank", on_click = function() act("rank.delete", { id = id }) end }
        end
        out[#out + 1] = ui.Collapsible{ rank.name .. "  (" .. id .. ", immunity " .. rank.immunity .. ")", ui.VBox{ gap = 4, padding = 4, body } }
    end
    return out
end

function Admin.PlayersTab(ui, state)
    if not state.can.ranks then return { ui.Label{ "You need the permission ogp_core.ranks." } } end
    local out = {}
    for _, p in ipairs(state.players or {}) do
        local pid = p.id
        local body = { choice(ui, "Rank", rankOptions(state, true), p.rank, function(v) act("player.rank", { player = pid, rank = v }) end) }
        body[#body + 1] = ui.Label{ "Their own permissions (above their rank's):" }
        for _, row in ipairs(permissionList(ui, p.own or {},
            function(perm) act("player.grant", { player = pid, permission = perm }) end,
            function(perm) act("player.refuse", { player = pid, permission = perm }) end,
            function(perm) act("player.unset", { player = pid, permission = perm }) end)) do
            body[#body + 1] = row
        end
        out[#out + 1] = ui.Collapsible{ p.name .. "  (" .. p.rank .. ")", ui.VBox{ gap = 4, padding = 4, body } }
    end
    if #out == 0 then out[1] = ui.Label{ "Nobody is connected." } end
    return out
end

function Admin.PermissionsTab(ui, state)
    local out = { ui.Label{ "The permissions addons declared. In a rank, \"a.*\" gives every permission under a, \"*\" gives all, \"-a.b\" refuses one." } }
    for _, def in ipairs(state.permissions or {}) do
        out[#out + 1] = ui.HBox{ gap = 8, ui.Label{ def.id, size = { 240, 20 } }, ui.Label{ def.description, grow = 1 } }
    end
    return out
end

local function settingRow(ui, file, e)
    local label = e.key
    local submit = function(v) act("config.set", { file = file, key = e.key, value = tostring(v) }) end
    local control
    if e.type == "boolean" then
        local s = ui.State({ v = e.value == true })
        control = ui.Checkbox{ "", bind = s.v, on_change = function(v) submit(v and "true" or "false") end }
    elseif e.secret then -- a password: never shown; typing a new one replaces it
        local s = ui.State({ v = "" })
        control = ui.HBox{ gap = 6, grow = 1,
            ui.Label{ e.shown or "", color = "textMuted", size = { 80, 24 } },
            ui.Input{ bind = s.v, grow = 1, on_submit = function(t) if t ~= "" then submit(t) end end },
            ui.Button{ "Set", on_click = function() if s.v:Get() ~= "" then submit(s.v:Get()) end end },
        }
    elseif e.enum then
        local s = ui.State({ v = e.value })
        control = ui.Select{ bind = s.v, options = e.enum, grow = 1, on_change = function(v) submit(v) end }
    else
        local s = ui.State({ v = tostring(e.shown or e.value) })
        control = ui.HBox{ gap = 6, grow = 1,
            ui.Input{ bind = s.v, grow = 1, on_submit = function(t) submit(t) end },
            ui.Button{ "Set", on_click = function() submit(s.v:Get()) end },
        }
    end
    return ui.VBox{ gap = 2,
        ui.HBox{ gap = 6, ui.Label{ label, size = { 200, 24 } }, control },
        ui.Label{ (e.description or "") .. "  (default " .. tostring(e.default) .. ")", color = "textMuted" },
    }
end

-- The database: which one the server uses, and a button to move everything to the other (OGP.DB.Switch).
local function databaseSection(ui, db)
    local other = db.driver == "mysql" and "sqlite" or "mysql"
    local names = { sqlite = "SQLite (the game's sv.db)", mysql = "MySQL" }
    return ui.Collapsible{ "Database", ui.VBox{ gap = 6, padding = 4,
        ui.Label{ "In use: " .. (names[db.driver] or tostring(db.driver)) },
        ui.Label{ "Moving copies every table to the other database, then uses it; the other side is never emptied. The server waits"
            .. " until it is done. Set the MySQL settings in ogp_core/database first.", color = "textMuted" },
        ui.Button{ "Move everything to " .. names[other], on_click = function() act("database.switch", { driver = other }) end },
    } }
end

function Admin.SettingsTab(ui, state)
    if not state.can.config and not state.database then return { ui.Label{ "You need the permission ogp_core.config." } } end
    local out = {}
    if state.database then out[#out + 1] = databaseSection(ui, state.database) end
    for _, file in ipairs(state.configs or {}) do
        local rows = {}
        for _, e in ipairs(file.entries) do rows[#rows + 1] = settingRow(ui, file.name, e) end
        out[#out + 1] = ui.Collapsible{ file.name, ui.VBox{ gap = 6, padding = 4, rows } }
    end
    return out
end

local function joinList(list) return table.concat(list or {}, ", ") end
local function splitList(text)
    local out = {}
    for item in string.gmatch(text or "", "[^,%s]+") do out[#out + 1] = item end
    return out
end

function Admin.JobsTab(ui, state)
    if not state.can.jobs then return { ui.Label{ "You need the permission ogp_core.jobs." } } end
    local out = {}
    local s = ui.State({ id = "", name = "" })
    out[#out + 1] = ui.HBox{ gap = 6,
        ui.Label{ "New job", size = { 130, 24 } },
        ui.Input{ bind = s.id, grow = 1 },
        ui.Input{ bind = s.name, grow = 1 },
        ui.Button{ "Create", style = "accent", on_click = function() act("job.create", { id = s.id:Get(), def = { name = s.name:Get() } }) end },
    }
    for _, job in ipairs(state.jobs or {}) do
        local id = job.id
        local function set(key, value) act("job.set", { id = id, changes = { [key] = value } }) end
        local num = function(key) return function(v) set(key, tonumber(v) or v) end end
        local body = {
            field(ui, "Name", job.name, function(v) set("name", v) end),
            field(ui, "Description", job.description, function(v) set("description", v) end),
            field(ui, "Salary", job.salary, num("salary")),
            field(ui, "Max players", job.max, num("max")),
            field(ui, "Category", job.category, function(v) set("category", v) end),
            field(ui, "Order", job.order, num("order")),
            field(ui, "Models", joinList(job.models), function(v) set("models", splitList(v)) end),
            field(ui, "Weapons", joinList(job.weapons), function(v) set("weapons", splitList(v)) end),
            field(ui, "Requires", job.requires or "", function(v) set("requires", v ~= "" and v or nil) end),
        }
        local c = job.color or {}
        body[#body + 1] = field(ui, "Color (r g b)", (c.r or 255) .. " " .. (c.g or 255) .. " " .. (c.b or 255), function(v)
            local r, g, b = string.match(v, "(%d+)%D+(%d+)%D+(%d+)")
            if r then set("color", { r = tonumber(r), g = tonumber(g), b = tonumber(b) }) end
        end)
        local def = ui.State({ v = job.default == true })
        body[#body + 1] = ui.Checkbox{ "New players get this job", bind = def.v, on_change = function(v) set("default", v) end }
        if job.fromData then
            body[#body + 1] = ui.Button{ "Delete this job", on_click = function() act("job.delete", { id = id }) end }
        else
            body[#body + 1] = ui.Button{ "Back to the addon's values", on_click = function() act("job.reset", { id = id }) end }
        end
        out[#out + 1] = ui.Collapsible{ job.name .. "  (" .. id .. (job.fromData and "" or ", from an addon") .. ")", ui.VBox{ gap = 4, padding = 4, body } }
    end
    return out
end

-- The window ------------------------------------------------------------------------------------------------------------------

local function list(fn)
    local ui = OGP.UI
    return ui.Scroll{ ui.List{ gap = 6, padding = 6, watch = { rev.n }, items = function() return fn(ui, Admin.state, act) end } }
end

local BUILT_IN = {
    { "Ranks", "RanksTab" }, { "Players", "PlayersTab" }, { "Permissions", "PermissionsTab" },
    { "Settings", "SettingsTab" }, { "Jobs", "JobsTab" },
}

function Admin.Build()
    local ui = OGP.UI
    rev = rev or ui.State({ n = 0 })
    local tabs = {}
    for _, t in ipairs(BUILT_IN) do
        local name = t[2]
        tabs[#tabs + 1] = ui.Tab{ t[1], list(function(u, st, a) return Admin[name](u, st, a) end) }
    end
    for _, id in ipairs(Admin._tabOrder) do
        local def = Admin._tabs[id]
        tabs[#tabs + 1] = ui.Tab{ def.title or id, list(def.build) }
    end
    window = ui.Window{ id = "ogp_admin.main", title = "Administration", size = { 820, 600 },
        ui.Tabs{ tabs },
    }
    return window
end

function Admin.GetWindow() return window end

net.Receive("ogp_admin_state", function()
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    data.can = data.can or {}
    Admin.state = data
    if not OGP.UI or not OGP.UI.Window then return end
    if data.open and not window then
        Admin.Build()
    elseif not data.open and window then
        window:Remove()
        window = nil
    end
    if rev then rev.n:Set(rev.n:Get() + 1) end
    hook.Run("OGP.Admin.StateUpdated", data)
end)

-- F2: the server sent the state just before, so the window exists if the player may open it.
net.Receive("ogp_admin_toggle", function()
    if window then window:Toggle() end
end)

net.Receive("ogp_admin_result", function()
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    notification.AddLegacy(tostring(data.message), data.ok and 0 or 1, 4)
    surface.PlaySound(data.ok and "buttons/button14.wav" or "buttons/button10.wav")
end)
