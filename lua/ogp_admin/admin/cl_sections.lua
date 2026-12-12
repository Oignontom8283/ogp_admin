-- The sections of the window that look at the server: the dashboard, moderation, tickets, logs, the world and the server.
-- (The players are in cl_players.lua, the ranks, jobs and settings in cl_classic.lua.)

local Admin = OGP.Admin

-- Dashboard -------------------------------------------------------------------------------------------------------------------------

Admin.Section("dashboard", { title = "Dashboard", order = 10, build = function(ui, view)
    local s = ui.State({ data = {} })

    local function load() view.Query("dashboard", {}, function(d) s.data:Set(d) end) end
    view.Every(5, load)
    view.Watch({ "players", "tickets", "moderation" }, load)
    load()

    local function card(title, lines, style)
        return ui.VBox{ gap = 4, padding = 8, background = "surface", border = "border", grow = 1, ui.Paragraph{ title, type = "heading", max_width = 260 }, lines, style }
    end

    return ui.Scroll{ ui.List{ gap = 8, padding = 6, watch = { s.data }, items = function()
        local d = s.data:Get()
        if not d.map then return { ui.Label{ "Reading the server..." } } end
        local server = Admin.Stats(ui, {
            { "Players", d.players .. " / " .. d.maxPlayers }, { "Map", d.map }, { "Up for", Admin.Length(d.uptime) },
            { "OGP", d.version .. ", " .. d.addons .. " addons" }, { "Database", d.database },
        })
        local perf = d.tick and Admin.Stats(ui, {
            { "Tick", string.format("%.0f / %.0f per second", d.tick.measured, d.tick.rate), d.tick.measured < d.tick.rate * 0.9 and "warning" or "success" },
            { "Frame", string.format("%.1f ms (worst %.1f)", d.tick.avg, d.tick.worst) },
            { "Lua memory", string.format("%.1f MB", d.memory or 0) }, { "Entities", d.entities },
        }) or ui.Label{ "No performance figures." }
        local work = Admin.Stats(ui, {
            { "Tickets waiting", d.tickets and d.tickets.open or "-", d.tickets and d.tickets.open > 0 and "warning" or nil },
            { "Tickets taken", d.tickets and d.tickets.claimed or "-" },
            { "Bans in force", d.bans or "-" }, { "Anti-spam strikes", d.spam or "-", (d.spam or 0) > 0 and "warning" or nil },
        })
        local cards = { card("The server", server), card("Performance", perf), card("To do", work) }
        for id, def in pairs(Admin._cards) do
            local data = (d.cards or {})[id]
            if data ~= nil then
                local ok, node = pcall(def.build, ui, data)
                if ok then cards[#cards + 1] = card(def.title or id, node) end
            end
        end
        local rows = {}
        for _, e in ipairs(d.recent or {}) do
            rows[#rows + 1] = ui.HBox{ gap = 8,
                ui.Label{ Admin.Ago(e.time), size = { 80, 20 }, color = "textMuted" },
                ui.Label{ e.category, size = { 130, 20 } },
                ui.Label{ (e.actor_name or "") .. (e.target_name and (" > " .. e.target_name) or "") .. "  " .. Admin.Describe(e), grow = 1 } }
        end
        if #rows == 0 then rows[1] = ui.Label{ view.can.logs and "Nothing happened yet." or "The recent events need the permission ogp_core.logs.", color = "textMuted" } end
        return { ui.HBox{ gap = 8, cards }, card("Recently", ui.VBox{ gap = 2, rows }) }
    end } }
end })

-- Moderation -------------------------------------------------------------------------------------------------------------------------

local KINDS = { { id = "", label = "Every kind" }, { id = "ban", label = "Bans" }, { id = "warn", label = "Warnings" }, { id = "mute", label = "Mutes" },
    { id = "gag", label = "Gags" }, { id = "kick", label = "Kicks" } }

local function sanctionRow(r)
    return { id = r.id, kind = r.kind, name = r.name or r.player, player = r.player, by = r.actor_name or "-", when = Admin.Ago(r.created),
        ["until"] = r.kind == "ban" or r.kind == "mute" or r.kind == "gag" or r.kind == "warn" and (r.active and Admin.Until(r.expires) or "over") or "",
        reason = r.reason or "", active = r.active, row = r }
end
Admin.SanctionRow = sanctionRow

Admin.Section("moderation", { title = "Moderation", order = 30, can = "moderation", build = function(ui, view)
    local pager = Admin.Pager(ui, view, "moderation.list", { kind = "ban", active = true }, { per = 18, map = sanctionRow })
    local s = ui.State({ kind = "ban", active = true, selected = "" })
    local function reload() pager.Set({ kind = s.kind:Get() ~= "" and s.kind:Get() or false, active = s.active:Get() }) end
    local function pick()
        for _, r in ipairs(pager.state.rows:Get()) do if r.id == s.selected:Get() then return r end end
    end
    view.Watch({ "moderation" }, function() pager.Reload() end)
    pager.Load()

    local function lift()
        local r = pick()
        if not r then return Admin.Toast(false, "Choose a line first.") end
        local verb = ({ ban = "unban", mute = "unmute", gag = "ungag" })[r.kind]
        if not verb or not r.active then return Admin.Toast(false, "That one is over.") end
        view.Run(verb .. " " .. r.player)
    end

    return ui.VBox{ gap = 6, padding = 4,
        ui.HBox{ gap = 6,
            ui.Select{ bind = s.kind, options = KINDS, size = { 160, 24 }, on_change = function() reload() end },
            ui.Checkbox{ "Only those in force", bind = s.active, on_change = function() reload() end },
            ui.Label{ "", grow = 1 },
            Admin.Buttons(ui, {
                { text = "Lift the chosen", run = lift, visible = view.can.unban },
                { text = "Ban a player...", visible = view.can.ban, run = function()
                    OGP.UI.Dialog.Form{ title = "Ban a player", submit = "Ban", fields = {
                        { id = "who", label = "SteamID or name", required = true }, { id = "length", label = "Length", value = "7d" }, { id = "reason", label = "Reason" } },
                        on_submit = function(v) view.Run("ban " .. Admin.Quote(v.who) .. " " .. v.length .. " " .. Admin.Quote(v.reason)) end }
                end },
            }),
        },
        Admin.Table(ui, { source = pager.state.rows, selected = s.selected, columns = {
            { id = "kind", title = "Kind", width = 1 }, { id = "name", title = "Player", width = 3 }, { id = "by", title = "By", width = 2 },
            { id = "when", title = "When", width = 2 }, { id = "until", title = "Until", width = 3 }, { id = "reason", title = "Reason", width = 4 } } }),
        pager.controls,
    }
end })

-- Tickets -----------------------------------------------------------------------------------------------------------------------------

local STATUS = { { id = "active", label = "Waiting and taken" }, { id = "open", label = "Waiting" }, { id = "claimed", label = "Taken" },
    { id = "closed", label = "Closed" }, { id = "mine", label = "Taken by me" } }

Admin.Section("tickets", { title = "Tickets", order = 40, can = "tickets", build = function(ui, view)
    local s = ui.State({ status = "active", selected = 0, reply = "", ticket = {} })
    local pager = Admin.Pager(ui, view, "tickets.list", { status = "active" }, { per = 16, map = function(t)
        return { id = t.id, who = t.name or t.player, subject = t.subject or "", status = t.status .. (t.unread and " *" or ""), taker = t.claimed_name or "", age = Admin.Ago(t.updated) }
    end })

    local function open(id)
        if type(id) ~= "number" or id < 1 then return end
        view.Query("tickets.show", { id = id }, function(d) s.ticket:Set(d) end)
    end
    local function filter()
        local v = s.status:Get()
        pager.Set({ status = v == "mine" and "active" or v, mine = v == "mine" or nil })
    end
    view.Watch({ "tickets" }, function() pager.Reload() open(s.selected:Get()) end)
    pager.Load()
    s.selected:Subscribe(nil, open)

    local function act(line) view.Run(line) end
    local function ticketId() return s.selected:Get() end
    local function reply()
        local text = s.reply:Get()
        if ticketId() < 1 or text == "" then return end
        act("ticketreply " .. ticketId() .. " " .. Admin.Quote(text))
        s.reply:Set("")
    end

    local conversation = ui.Scroll{ ui.List{ gap = 4, padding = 4, watch = { s.ticket }, items = function()
        local d = s.ticket:Get()
        if not d.ticket then return { ui.Label{ "Choose a ticket.", color = "textMuted" } } end
        local t = d.ticket
        local out = { Admin.Heading(ui, string.format("#%d  %s  (%s%s)", t.id, t.name or t.player, t.status, t.claimed_name and (", taken by " .. t.claimed_name) or "")) }
        for _, m in ipairs(d.messages or {}) do
            out[#out + 1] = ui.Paragraph{ string.format("[%s] %s%s: %s", Admin.Ago(m.created), m.author_name or "?", m.staff and " (staff)" or "", m.text),
                type = m.staff and "accent" or "body", max_width = 400 }
        end
        if t.close_reason then out[#out + 1] = Admin.Note(ui, "Closed: " .. t.close_reason) end
        return out
    end } }

    return ui.HBox{ gap = 8, padding = 4,
        ui.VBox{ gap = 6, grow = 1,
            ui.Select{ bind = s.status, options = STATUS, on_change = function() filter() end },
            Admin.Table(ui, { source = pager.state.rows, selected = s.selected, columns = {
                { id = "id", title = "#", width = 1 }, { id = "who", title = "Player", width = 3 }, { id = "subject", title = "About", width = 5 },
                { id = "status", title = "State", width = 2 }, { id = "age", title = "Last", width = 2 } } }),
            pager.controls },
        ui.VBox{ gap = 6, grow = 1,
            conversation,
            ui.HBox{ gap = 6, ui.Input{ bind = s.reply, grow = 1, on_submit = reply }, ui.Button{ "Answer", style = "accent", on_click = reply } },
            Admin.Buttons(ui, {
                { text = "Take it", run = function() act("ticketclaim " .. ticketId()) end },
                { text = "Let go", run = function() act("ticketrelease " .. ticketId()) end },
                { text = "Close", style = "danger", run = function()
                    OGP.UI.Dialog.Prompt{ title = "Close the ticket", label = "What to tell the player (optional)", on_submit = function(text)
                        act("ticketclose " .. ticketId() .. " " .. Admin.Quote(text)) end }
                end },
                { text = "Open again", run = function() act("ticketreopen " .. ticketId()) end },
            }),
        },
    }
end })

-- Logs --------------------------------------------------------------------------------------------------------------------------------

local PERIODS = { { id = "60", label = "Last hour" }, { id = "1440", label = "Last day" }, { id = "10080", label = "Last week" }, { id = "", label = "Ever" } }

local function eventRow(e)
    return { id = e.id, when = Admin.Ago(e.time), category = e.category, actor = e.actor_name or "", target = e.target_name or "", what = Admin.Describe(e), event = e }
end

local function logsSearch(ui, view)
    local s = ui.State({ category = "", text = "", player = "", minutes = "1440", rows = {}, last = 0, more = false })
    local function search(older)
        local a = { category = s.category:Get() ~= "" and s.category:Get() or nil, text = s.text:Get(), player = s.player:Get(), minutes = tonumber(s.minutes:Get()), limit = 40 }
        if older then a.before = s.last:Get() end
        view.Query("logs.find", a, function(d)
            local rows = older and s.rows:Get() or {}
            local merged = {}
            for _, r in ipairs(rows) do merged[#merged + 1] = r end
            for _, e in ipairs(d.rows or {}) do merged[#merged + 1] = eventRow(e) end
            s.rows:Set(merged)
            s.more:Set(#(d.rows or {}) >= 40)
            if #(d.rows or {}) > 0 then s.last:Set(d.rows[#d.rows].id) end
        end)
    end
    search()
    return ui.VBox{ gap = 6, padding = 4,
        ui.HBox{ gap = 6,
            ui.Input{ bind = s.category, grow = 2, on_submit = function() search() end }, ui.Input{ bind = s.player, grow = 2, on_submit = function() search() end },
            ui.Input{ bind = s.text, grow = 2, on_submit = function() search() end },
            ui.Select{ bind = s.minutes, options = PERIODS, size = { 120, 24 } },
            ui.Button{ "Search", style = "accent", on_click = function() search() end } },
        Admin.Note(ui, "Category (mod.*, admin.command...), player (SteamID64), text inside the event."),
        Admin.Table(ui, { source = s.rows, selected = ui.State({ v = 0 }).v, columns = {
            { id = "when", title = "When", width = 2 }, { id = "category", title = "Category", width = 3 }, { id = "actor", title = "Who", width = 3 },
            { id = "target", title = "To", width = 3 }, { id = "what", title = "What", width = 8 } } }),
        ui.Button{ "Older events", on_click = function() search(true) end },
    }
end

local function logsStats(ui, view)
    local s = ui.State({ minutes = "1440", data = {} })
    local function load() view.Query("logs.stats", { minutes = tonumber(s.minutes:Get()) or 1440 }, function(d) s.data:Set(d) end) end
    load()
    return ui.Scroll{ ui.VBox{ gap = 6, padding = 6,
        ui.Select{ bind = s.minutes, options = PERIODS, size = { 160, 24 }, on_change = function() load() end },
        ui.List{ gap = 3, watch = { s.data }, items = function()
            local d = s.data:Get()
            if not d.total then return { ui.Label{ "Counting..." } } end
            local out = { Admin.Heading(ui, d.total .. " events") }
            local top = (d.categories[1] and d.categories[1].count) or 1
            for i, c in ipairs(d.categories) do
                if i > 20 then break end
                out[#out + 1] = ui.HBox{ gap = 6, ui.Label{ c.category, size = { 200, 20 } }, ui.Progress{ value = c.count / top, grow = 1, size = { 100, 14 } }, ui.Label{ tostring(c.count), size = { 70, 20 } } }
            end
            if #(d.hours or {}) > 0 then
                out[#out + 1] = Admin.Heading(ui, "By hour")
                local peak = 1
                for _, h in ipairs(d.hours) do peak = math.max(peak, h.count) end
                for i = math.max(1, #d.hours - 23), #d.hours do
                    local h = d.hours[i]
                    out[#out + 1] = ui.HBox{ gap = 6, ui.Label{ os.date("%d %H:00", h.time), size = { 90, 18 } }, ui.Progress{ value = h.count / peak, grow = 1, size = { 100, 12 } }, ui.Label{ tostring(h.count), size = { 70, 18 } } }
                end
            end
            return out
        end } } }
end

local function logsSettings(ui, view)
    local s = ui.State({ rows = {} })
    local function load() view.Query("logs.categories", {}, function(d) s.rows:Set(d.rows or {}) end) end
    load()
    return ui.Scroll{ ui.List{ gap = 3, padding = 6, watch = { s.rows }, items = function()
        local out = { Admin.Note(ui, "What is recorded. Each category can be switched off to keep the database small.") }
        for _, c in ipairs(s.rows:Get()) do
            local on = ui.State({ v = c.enabled == true })
            out[#out + 1] = ui.HBox{ gap = 6,
                ui.Checkbox{ "", bind = on.v, on_change = function(v) view.Run("logs " .. (v and "on " or "off ") .. c.id, load) end },
                ui.Label{ c.id, size = { 180, 20 } }, ui.Label{ c.description or "", grow = 1, color = "textMuted" } }
        end
        return out
    end } }
end

Admin.Section("logs", { title = "Logs", order = 50, can = "logs", build = function(ui, view)
    return ui.Tabs{
        ui.Tab{ "Search", logsSearch(ui, view) },
        ui.Tab{ "Statistics", logsStats(ui, view) },
        ui.Tab{ "Settings", logsSettings(ui, view) },
    }
end })

-- The world -----------------------------------------------------------------------------------------------------------------------------

local function worldRules(ui, view)
    local s = ui.State({ rows = {} })
    local function load() view.Query("world.rules", {}, function(d) s.rows:Set(d.rows or {}) end) end
    view.Watch({ "rules" }, load)
    load()
    return ui.Scroll{ ui.List{ gap = 4, padding = 6, watch = { s.rows }, items = function()
        local out = { Admin.Note(ui, "The rules of the game. A value in the file rules.txt of ogp_core stays after a restart; reset gives the game's own back.") }
        local category
        for _, r in ipairs(s.rows:Get()) do
            if r.category ~= category then category = r.category out[#out + 1] = Admin.Heading(ui, string.upper(string.sub(category, 1, 1)) .. string.sub(category, 2)) end
            local control
            if r.type == "bool" then
                local v = ui.State({ v = string.match(r.value, "^(%a+)") })
                control = ui.Select{ bind = v.v, options = { { id = "default", label = "Default (" .. (string.match(r.value, "%((%a+)%)") or "?") .. ")" }, { id = "on", label = "On" }, { id = "off", label = "Off" } },
                    grow = 1, on_change = function(x) view.Run("rule set " .. r.id .. " " .. x) end }
            else
                local v = ui.State({ v = tostring(r.value) })
                control = ui.HBox{ gap = 6, grow = 1, ui.Input{ bind = v.v, grow = 1, on_submit = function(t) view.Run("rule set " .. r.id .. " " .. t) end },
                    ui.Button{ "Set", on_click = function() view.Run("rule set " .. r.id .. " " .. v.v:Get()) end } }
            end
            out[#out + 1] = ui.VBox{ gap = 1, ui.HBox{ gap = 6, ui.Label{ r.id, size = { 150, 24 } }, control,
                ui.Button{ "Reset", on_click = function() view.Run("rule reset " .. r.id) end } }, ui.Label{ r.description, color = "textMuted" } }
        end
        return out
    end } }
end

local function worldMap(ui, view)
    local s = ui.State({ info = {} })
    local function load() view.Query("world.info", {}, function(d) s.info:Set(d) end) end
    view.Every(10, load)
    load()
    return ui.Scroll{ ui.VBox{ gap = 6, padding = 6,
        Admin.Buttons(ui, {
            { text = "Clean up the map", style = "danger", visible = view.can.world, run = function() view.Run("world cleanup") end },
            { text = "Change the map...", visible = view.can.server, run = function()
                OGP.UI.Dialog.Prompt{ title = "Change the map", label = "Name of the map (gm_construct...)", required = true, on_submit = function(m) view.Run("map " .. Admin.Quote(m)) end }
            end },
            { text = "Announce...", visible = view.can.announce, run = function()
                OGP.UI.Dialog.Prompt{ title = "Announce", label = "What everybody reads", required = true, on_submit = function(m) view.Run("announce " .. Admin.Quote(m)) end }
            end },
        }),
        ui.List{ gap = 3, watch = { s.info }, items = function()
            local d = s.info:Get()
            if not d.map then return { ui.Label{ "Reading the map..." } } end
            local out = { Admin.Stats(ui, { { "Map", d.map }, { "Game mode", d.gamemode }, { "Players", d.players .. " / " .. d.maxPlayers }, { "Things", d.entities }, { "Gravity", d.gravity } }),
                Admin.Heading(ui, "What there is the most") }
            for _, c in ipairs(d.classes or {}) do out[#out + 1] = ui.Stat{ label = c.class, value = tostring(c.count) } end
            return out
        end } } }
end

Admin.Section("world", { title = "World", order = 70, can = "world", build = function(ui, view)
    local tabs = { ui.Tab{ "Map", worldMap(ui, view) } }
    if view.can.rules then table.insert(tabs, 1, ui.Tab{ "Rules", worldRules(ui, view) }) end
    return ui.Tabs{ tabs }
end })

-- The server -----------------------------------------------------------------------------------------------------------------------------

local function serverAddons(ui, view)
    local s = ui.State({ data = {} })
    view.Query("server.addons", {}, function(d) s.data:Set(d) end)
    return ui.Scroll{ ui.List{ gap = 3, padding = 6, watch = { s.data }, items = function()
        local d = s.data:Get()
        local out = {}
        for _, a in ipairs(d.rows or {}) do out[#out + 1] = ui.Stat{ label = a.name .. "  (" .. a.id .. ")", value = a.version or "?" } end
        for _, p in ipairs(d.problems or {}) do out[#out + 1] = ui.Label{ p, color = "danger" } end
        if #out == 0 then out[1] = ui.Label{ "Reading..." } end
        return out
    end } }
end

local function serverPerformance(ui, view)
    local s = ui.State({ d = {} })
    local function load() view.Query("server.performance", {}, function(d) s.d:Set(d) end) end
    view.Every(2, load)
    load()
    return ui.Scroll{ ui.List{ gap = 3, padding = 6, watch = { s.d }, items = function()
        local d = s.d:Get()
        if not d.map then return { ui.Label{ "Measuring..." } } end
        local rate = (d.tickRate or 0) > 0 and math.min(1, (d.measuredRate or 0) / d.tickRate) or 0
        return { Admin.Stats(ui, {
            { "Map", d.map }, { "Up for", Admin.Length(d.uptime) }, { "Players", d.players .. " / " .. d.maxPlayers }, { "Entities", d.entities },
            { "Tick", string.format("%.1f / %.1f per second", d.measuredRate or 0, d.tickRate or 0), rate < 0.9 and "warning" or "success" },
            { "Frame", string.format("%.2f ms on average, %.2f ms at worst", d.frameAvgMs or 0, d.frameWorstMs or 0) },
            { "Lua memory", string.format("%.1f MB", (d.luaMemoryKB or 0) / 1024) } }),
            ui.Progress{ value = rate, size = { 200, 14 } } }
    end } }
end

local function serverDatabase(ui, view)
    local s = ui.State({ driver = "" })
    view.Query("server.database", {}, function(d) s.driver:Set(d.driver or "") end)
    local names = { sqlite = "SQLite (the game's sv.db)", mysql = "MySQL" }
    return ui.VBox{ gap = 8, padding = 8,
        ui.Label{ bind = s.driver:Map(function(d) return d == "" and "..." or ("In use: " .. (names[d] or d)) end) },
        Admin.Note(ui, "Moving copies every table to the other database, then uses it; the other side is never emptied. Fill in the MySQL settings in ogp_core/database first (Settings)."),
        ui.Button{ "Move everything to the other database...", style = "danger", on_click = function()
            local other = s.driver:Get() == "mysql" and "sqlite" or "mysql"
            OGP.UI.Dialog.Code{ title = "Move the data", text = "Everything is copied to " .. (names[other] or other) .. " and the server uses it from now on. The server waits until it is done.",
                yes = "Move", on_yes = function() view.Act("database.switch", { driver = other }, function() view.Query("server.database", {}, function(d) s.driver:Set(d.driver or "") end) end) end }
        end },
    }
end

local function serverSpam(ui, view)
    local s = ui.State({ rows = {} })
    local function load() view.Query("server.spam", {}, function(d) s.rows:Set(d.rows or {}) end) end
    view.Every(5, load)
    load()
    return ui.Scroll{ ui.List{ gap = 3, padding = 6, watch = { s.rows }, items = function()
        local out = { Admin.Note(ui, "Players the anti-spam stopped since they came. Its limits are in the settings of ogp_core/spam.") }
        for _, r in ipairs(s.rows:Get()) do
            local kinds = {}
            for k, n in pairs(r.kinds or {}) do kinds[#kinds + 1] = k .. " x" .. n end
            table.sort(kinds)
            out[#out + 1] = ui.HBox{ gap = 6, ui.Label{ r.name, size = { 160, 20 } }, ui.Label{ string.format("%d now, %d in all (%s)", r.strikes, r.total, table.concat(kinds, ", ")), grow = 1 },
                ui.Button{ "Forgive", on_click = function() view.Run("spamreset " .. r.id, load) end } }
        end
        if #s.rows:Get() == 0 then out[#out + 1] = ui.Label{ "Nobody was stopped.", color = "textMuted" } end
        return out
    end } }
end

Admin.Section("server", { title = "Server", order = 90, can = "server", build = function(ui, view)
    local tabs = {}
    if view.can.config then tabs[#tabs + 1] = ui.Tab{ "Settings", Admin.SettingsPage(ui, view) } end
    if view.can.database then tabs[#tabs + 1] = ui.Tab{ "Database", serverDatabase(ui, view) } end
    tabs[#tabs + 1] = ui.Tab{ "Addons", serverAddons(ui, view) }
    tabs[#tabs + 1] = ui.Tab{ "Performance", serverPerformance(ui, view) }
    if view.can.spam then tabs[#tabs + 1] = ui.Tab{ "Anti-spam", serverSpam(ui, view) } end
    return ui.Tabs{ tabs }
end })
