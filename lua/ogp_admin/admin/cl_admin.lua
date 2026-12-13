-- The administration window (F2), on the player's computer. A list of sections on the left, the section on the right. The window keeps nothing
-- of the server: a section asks what it shows (a page at a time), is told when it changed, and asks the server for every change.
--
-- Another addon adds to it:
--   OGP.Admin.Section("my_addon", { title = "My addon", order = 60, can = "my_addon",
--       build = function(ui, view) return ui.VBox{ ui.Label{ "..." } } end })
--     `can`: a word of OGP.Admin.state.can (see OGP.Admin.AddCapability on the server): the section is listed only when it is true.
--     `view` is what the section may use, and it is cleaned up when the player goes elsewhere:
--       view.Query(name, args, function(data) end)    ask the server (OGP.Admin.AddQuery)
--       view.Act(name, args, function(result) end)    do something (OGP.Admin.AddAction); result = { ok, message, lines }
--       view.Run("ban 7656119... 7d rude", function(result) end)   run a command of OGP as the player; it asks for a code when it needs one
--       view.Watch({ "players" }, function() end)     called when the server says one of these topics changed
--       view.Every(5, function() end)                 called every 5 seconds while the section is shown
--   OGP.Admin.PlayerPage("my_addon", { title = "Mine", query = "my_addon.player", columns = { { id = "name", title = "Name" } } })
--     (the server gives the page to the sheet of a player: OGP.Admin.AddPlayerPage) shows the rows `query` answers for { id = SteamID64 }.
--   OGP.Admin.PlayerPage("my_addon", { title = "Mine", build = function(ui, view, p) return ui.Label{ "..." } end })   the same, drawn by the addon
--     (p is the sheet; view is the same as for a section). The server gives the page to the sheet: OGP.Admin.AddPlayerPage("my_addon", { title = "Mine" }).
--   OGP.Admin.PlayerField("job", { title = "Job", order = 30, column = 2 })   what the addon says of each player (OGP.Admin.AddPlayerField on the server)
--     is a line of the summary and, with `column` (a width), a column of the list.
--   OGP.Admin.Card("my_addon", { title = "Mine", build = function(ui, data) return ui.Label{ data } end })   a card of the dashboard that the
--     server fills (OGP.Admin.AddCard) with the answer under data.cards.my_addon.

local Admin = OGP.Admin

Admin.state = Admin.state or { open = false, can = {} }
Admin._sections = Admin._sections or {}
Admin._pages = Admin._pages or {}
Admin._cards = Admin._cards or {}

local window, nav, content, current, view
local nextId = 0
local waiting = {}      -- id -> function(answer)
local listeners = {}    -- topic -> list of { view, fn }

-- Talking to the server ------------------------------------------------------------------------------------------------------------

local function send(name, payload)
    net.Start(name)
    net.WriteString(util.TableToJSON(payload))
    net.SendToServer()
end

local function toast(ok, message)
    if message and message ~= "" then notification.AddLegacy(tostring(message), ok and 0 or 1, 4) end
    surface.PlaySound(ok and "buttons/button14.wav" or "buttons/button10.wav")
end
Admin.Toast = toast

function Admin.Query(name, args, callback)
    nextId = nextId + 1
    waiting[nextId] = callback
    send("ogp_admin_query", { id = nextId, name = name, args = args or {} })
end

function Admin.Act(action, args, callback)
    nextId = nextId + 1
    waiting[nextId] = callback
    send("ogp_admin_action", { id = nextId, action = action, args = args or {} })
end

net.Receive("ogp_admin_answer", function()
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    local callback = waiting[data.id]
    waiting[data.id] = nil
    if callback then callback(data) end
end)

net.Receive("ogp_admin_result", function()
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    local callback = waiting[data.id]
    waiting[data.id] = nil
    if callback then callback(data) else toast(data.ok, data.message) end
end)

net.Receive("ogp_admin_changed", function()
    local topics = util.JSONToTable(net.ReadString() or "")
    if type(topics) ~= "table" then return end
    for _, topic in ipairs(topics) do
        for _, l in ipairs(listeners[topic] or {}) do
            if l.view.alive then l.fn(topic) end
        end
    end
    hook.Run("OGP.Admin.Changed", topics)
end)

-- A command of OGP, run for the player. What it says is shown; when it asks for a code, a dialog shows what will happen and sends the
-- code back if the player agrees.
function Admin.Run(line, callback)
    Admin.Act("command.run", { line = line }, function(r)
        if r.confirm then
            OGP.UI.Dialog.Confirm{ title = "Are you sure?", text = table.concat(r.lines or {}, "\n"), yes = "Yes, do it",
                on_yes = function() Admin.Run("ogp_confirm " .. r.confirm, callback) end }
            return
        end
        toast(r.ok, table.concat(r.lines or {}, "  ") ~= "" and table.concat(r.lines, "  ") or r.message)
        if callback then callback(r) end
    end)
end

-- Sections ---------------------------------------------------------------------------------------------------------------------------

function Admin.Section(id, def)
    Admin._sections[id] = def
    def.id = id
end
function Admin.PlayerPage(id, def) Admin._pages[id] = def end
function Admin.Card(id, def) Admin._cards[id] = def end

Admin._fields = Admin._fields or {}
function Admin.PlayerField(id, def)
    def = def or {}
    Admin._fields[id] = { id = id, title = def.title or id, order = def.order or 50, column = def.column, summary = def.summary }
end

-- The fields addons declared, in order.
function Admin.PlayerFields()
    local list = {}
    for _, field in pairs(Admin._fields) do list[#list + 1] = field end
    table.sort(list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
    return list
end

local function listed()
    local out = {}
    for id, def in pairs(Admin._sections) do
        if Admin.state.open and (def.can == nil or Admin.state.can[def.can]) then out[#out + 1] = def end
    end
    table.sort(out, function(a, b)
        if (a.order or 50) ~= (b.order or 50) then return (a.order or 50) < (b.order or 50) end
        return a.id < b.id
    end)
    return out
end
Admin.ListedSections = listed

local function newView()
    local v = { alive = true, timers = {} }
    function v.Query(name, args, callback)
        Admin.Query(name, args, function(answer)
            if not v.alive then return end
            if answer.ok then callback(answer.data) else toast(false, answer.message) end
        end)
    end
    function v.Act(name, args, callback)
        Admin.Act(name, args, function(r)
            toast(r.ok, r.message)
            if v.alive and callback then callback(r) end
        end)
    end
    function v.Run(line, callback) Admin.Run(line, function(r) if v.alive and callback then callback(r) end end) end
    function v.Watch(topics, fn)
        for _, topic in ipairs(topics) do
            listeners[topic] = listeners[topic] or {}
            table.insert(listeners[topic], { view = v, fn = fn })
        end
    end
    function v.Every(seconds, fn)
        local name = "OGP.Admin.every." .. tostring(v) .. "." .. tostring(#v.timers + 1)
        v.timers[#v.timers + 1] = name
        timer.Create(name, seconds, 0, function()
            if v.alive and (not window or window:IsOpen()) then fn() end
        end)
    end
    function v.Dispose()
        v.alive = false
        for _, name in ipairs(v.timers) do timer.Remove(name) end
        for _, list in pairs(listeners) do
            for i = #list, 1, -1 do if list[i].view == v then table.remove(list, i) end end
        end
    end
    v.can = Admin.state.can
    return v
end

local function showSection(id)
    local def = Admin._sections[id]
    if not def or not IsValid(content) then return end
    if view then view.Dispose() end
    current = id
    view = newView()
    content:Clear()
    local ui = OGP.UI
    local ok, node = pcall(def.build, ui, view)
    if not ok then
        OGP.Log.Error("the section '%s' of the administration failed: %s", id, tostring(node))
        node = ui.Label{ "This section failed to open. See the console." }
    end
    ui.Mount(node, content)
    content:InvalidateLayout()
    if nav then nav:Refresh() end
end
Admin.Show = showSection
function Admin.Current() return current end

-- The window ---------------------------------------------------------------------------------------------------------------------------

function Admin.Build()
    local ui = OGP.UI
    window = ui.Window{ id = "ogp_admin.main", title = "Administration", size = { 1040, 680 }, min = { 760, 480 },
        on_open = function() if current then showSection(current) end end, -- what it shows is asked again each time it opens
        ui.HBox{ gap = 8, padding = 0,
            ui.VBox{ id = "nav", gap = 4, padding = 4, size = { 190, 100 }, items = function()
                local out = {}
                for _, def in ipairs(listed()) do
                    out[#out + 1] = ui.Button{ def.title or def.id, style = def.id == current and "accent" or nil, on_click = function() showSection(def.id) end }
                end
                return out
            end },
            ui.Fill{ id = "content", grow = 1 },
        },
    }
    nav, content = window:Find("nav"), window:Find("content")
    return window
end

function Admin.GetWindow() return window end

-- The sections that may be shown change with the permissions: the list is made again, and the one shown stays if it is still allowed.
local function refreshWindow()
    if not OGP.UI or not OGP.UI.Window then return end
    if Admin.state.open and not window then
        Admin.Build()
    elseif not Admin.state.open and window then
        if view then view.Dispose() view = nil end
        window:Remove()
        window, nav, content, current = nil, nil, nil, nil
        return
    end
    if not window then return end
    local sections = listed()
    local still = false
    for _, def in ipairs(sections) do if def.id == current then still = true end end
    if not still and #sections > 0 then showSection(sections[1].id) elseif nav then nav:Refresh() end
end

net.Receive("ogp_admin_state", function()
    local data = util.JSONToTable(net.ReadString() or "")
    if type(data) ~= "table" then return end
    data.can = data.can or {}
    Admin.state = data
    refreshWindow()
    hook.Run("OGP.Admin.StateUpdated", data)
end)

-- F2: the server sent the access just before, so the window exists if the player may open it.
net.Receive("ogp_admin_toggle", function()
    if window then window:Toggle() end
end)
