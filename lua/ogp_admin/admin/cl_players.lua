-- The players: a list of who is here (or who ever came), and the sheet of the one chosen, with a page for each thing to know about them:
-- summary and quick actions, rank and rights, money and job, sanctions, logs, and the pages other addons add (OGP.Admin.PlayerPage).

local Admin = OGP.Admin

local function rankOptions(ranks)
    local options = {}
    for _, rank in ipairs(ranks or {}) do options[#options + 1] = { id = rank.id, label = rank.name .. " (" .. rank.id .. ")" } end
    return options
end

-- A sanction asked with a form, then run as a command.
local function ask(view, title, fields, line)
    OGP.UI.Dialog.Form{ title = title, submit = title, fields = fields, on_submit = function(v) view.Run(line(v)) end }
end

-- Summary ------------------------------------------------------------------------------------------------------------------------------

local function summaryPage(ui, view, p)
    local id = Admin.Quote(p.id)
    local lines = {
        { "Name", p.name }, { "SteamID64", p.id }, { "Rank", (p.rank or "everyone") .. " (immunity " .. (p.immunity or 0) .. ")" },
        { "State", p.online and (p.alive == false and "here, dead" or "here") or "away" },
    }
    if p.online then
        lines[#lines + 1] = { "Health", (p.health or 0) .. " / armor " .. (p.armor or 0) }
        lines[#lines + 1] = { "Ping", (p.ping or 0) .. " ms" }
        lines[#lines + 1] = { "Job", p.job or "-" }
        lines[#lines + 1] = { "Money", p.money or "-" }
        if p.position then lines[#lines + 1] = { "Position", table.concat(p.position, " ") } end
    end
    if p.first then
        lines[#lines + 1] = { "First seen", Admin.When(p.first) }
        lines[#lines + 1] = { "Last seen", Admin.Ago(p.last) }
        lines[#lines + 1] = { "Played", Admin.Length(p.seconds) .. " over " .. (p.connects or 0) .. " visits" }
    end
    lines[#lines + 1] = { "Warnings", p.warnings or 0, (p.warnings or 0) > 0 and "warning" or nil }
    if p.ban then lines[#lines + 1] = { "BANNED", Admin.Until(p.ban.expires) .. ": " .. (p.ban.reason or ""), "danger" } end
    if p.mute then lines[#lines + 1] = { "Muted", Admin.Until(p.mute.expires), "warning" } end
    if p.gag then lines[#lines + 1] = { "Gagged", Admin.Until(p.gag.expires), "warning" } end
    if (p.tickets or 0) > 0 then lines[#lines + 1] = { "Open tickets", p.tickets } end

    local can = view.can
    local reasonField = { id = "reason", label = "Reason" }
    local sanctions = Admin.Buttons(ui, {
        { text = "Warn", visible = can.warn, run = function() ask(view, "Warn", { { id = "reason", label = "Reason", required = true } }, function(v) return "warn " .. id .. " " .. Admin.Quote(v.reason) end) end },
        { text = "Kick", visible = can.kick and p.online, run = function() ask(view, "Kick", { reasonField }, function(v) return "kick " .. id .. " " .. Admin.Quote(v.reason) end) end },
        { text = "Ban", style = "danger", visible = can.ban, run = function()
            ask(view, "Ban", { { id = "length", label = "Length (7d, 2h, perm)", value = "7d" }, reasonField }, function(v) return "ban " .. id .. " " .. v.length .. " " .. Admin.Quote(v.reason) end) end },
        { text = p.mute and "Unmute" or "Mute", visible = can.mute, run = function()
            if p.mute then view.Run("unmute " .. id) else ask(view, "Mute", { { id = "length", label = "Length", value = "10m" }, reasonField }, function(v) return "mute " .. id .. " " .. v.length .. " " .. Admin.Quote(v.reason) end) end end },
        { text = p.gag and "Ungag" or "Gag", visible = can.mute, run = function()
            if p.gag then view.Run("ungag " .. id) else ask(view, "Gag", { { id = "length", label = "Length", value = "10m" }, reasonField }, function(v) return "gag " .. id .. " " .. v.length .. " " .. Admin.Quote(v.reason) end) end end },
        { text = "Lift the ban", visible = can.unban and p.ban ~= nil, run = function() view.Run("unban " .. id) end },
    })
    local actions = Admin.Buttons(ui, {
        { text = "Go to", visible = can.players and p.online, run = function() view.Run("goto " .. id) end },
        { text = "Bring", visible = can.players and p.online, run = function() view.Run("bring " .. id) end },
        { text = p.frozen and "Unfreeze" or "Freeze", visible = can.players and p.online, run = function() view.Run((p.frozen and "unfreeze " or "freeze ") .. id) end },
        { text = "Heal", visible = can.players and p.online, run = function() view.Run("heal " .. id) end },
        { text = "Respawn", visible = can.players and p.online, run = function() view.Run("respawn " .. id) end },
        { text = "Slay", style = "danger", visible = can.players and p.online, run = function() view.Run("slay " .. id) end },
    })
    return ui.Scroll{ ui.VBox{ gap = 8, padding = 6, Admin.Stats(ui, lines), Admin.Heading(ui, "Sanctions"), sanctions,
        can.players and p.online and Admin.Heading(ui, "Actions") or ui.Label{ "" }, actions } }
end

-- Rank and rights --------------------------------------------------------------------------------------------------------------------------

local function rightsPage(ui, view, p, ranks)
    local out = {}
    if not view.can.ranks then return ui.Label{ "You need the permission ogp_core.ranks.", color = "textMuted" } end
    out[#out + 1] = Admin.Choice(ui, "Rank", rankOptions(ranks), p.rank, function(v) view.Act("player.rank", { player = p.id, rank = v }) end)
    if not p.online then
        out[#out + 1] = Admin.Note(ui, "Away: the rank and the rights of a player who is not here are changed when they come back.")
        return ui.VBox{ gap = 6, padding = 6, out }
    end
    out[#out + 1] = Admin.Heading(ui, "Their own permissions (above their rank's)")
    for _, entry in ipairs(p.own or {}) do
        local refused = string.sub(entry, 1, 1) == "-"
        local name = refused and string.sub(entry, 2) or entry
        out[#out + 1] = ui.HBox{ gap = 6, ui.Label{ (refused and "refused  " or "allowed  ") .. name, grow = 1, color = refused and "danger" or nil },
            ui.Button{ "Forget", on_click = function() view.Act("player.unset", { player = p.id, permission = name }) end } }
    end
    if #(p.own or {}) == 0 then out[#out + 1] = ui.Label{ "None.", color = "textMuted" } end
    local s = ui.State({ v = "" })
    out[#out + 1] = ui.HBox{ gap = 6, ui.Input{ bind = s.v, grow = 1 },
        ui.Button{ "Allow", style = "accent", on_click = function() view.Act("player.grant", { player = p.id, permission = s.v:Get() }) end },
        ui.Button{ "Refuse", on_click = function() view.Act("player.refuse", { player = p.id, permission = s.v:Get() }) end } }
    return ui.Scroll{ ui.VBox{ gap = 6, padding = 6, out } }
end

-- Money and job -------------------------------------------------------------------------------------------------------------------------

local function economyPage(ui, view, p)
    if not p.online then return ui.Label{ "Away: money and job are for players who are here.", color = "textMuted" } end
    local id = Admin.Quote(p.id)
    local jobs = {}
    for _, def in ipairs(OGP.Jobs and OGP.Jobs.GetAll and OGP.Jobs.GetAll() or {}) do jobs[#jobs + 1] = { id = def.id, label = def.name .. " (" .. def.id .. ")" } end
    local function money(verb, title)
        OGP.UI.Dialog.Prompt{ title = title, label = "Amount (5000, 5k, 2m)", required = true, on_submit = function(a) view.Run("money " .. verb .. " " .. id .. " " .. Admin.Quote(a)) end }
    end
    local s = ui.State({ job = p.job or "" })
    return ui.VBox{ gap = 8, padding = 6,
        Admin.Stats(ui, { { "Money", p.money or "-" }, { "Job", p.job or "-" } }),
        view.can.economy and Admin.Buttons(ui, { { text = "Give money", run = function() money("give", "Give money") end },
            { text = "Take money", run = function() money("take", "Take money") end }, { text = "Set the money", run = function() money("set", "Set the money") end } }) or ui.Label{ "" },
        view.can.assign and ui.HBox{ gap = 6, ui.Label{ "Job", size = { 130, 24 } }, ui.Select{ bind = s.job, options = jobs, grow = 1 },
            ui.Button{ "Put in this job", on_click = function() view.Run("setjob " .. id .. " " .. s.job:Get()) end } } or ui.Label{ "" },
    }
end

-- Sanctions and logs ----------------------------------------------------------------------------------------------------------------------

local function sanctionsPage(ui, view, p)
    if not view.can.moderation then return ui.Label{ "You need the permission ogp_core.mod.view.", color = "textMuted" } end
    local pager = Admin.Pager(ui, view, "moderation.list", { player = p.id }, { per = 12, map = Admin.SanctionRow })
    local s = ui.State({ selected = "" })
    pager.Load()
    view.Watch({ "moderation" }, function() pager.Reload() end)
    return ui.VBox{ gap = 6, padding = 4,
        Admin.Table(ui, { source = pager.state.rows, selected = s.selected, columns = {
            { id = "kind", title = "Kind", width = 1 }, { id = "by", title = "By", width = 2 }, { id = "when", title = "When", width = 2 },
            { id = "until", title = "Until", width = 3 }, { id = "reason", title = "Reason", width = 4 } } }),
        pager.controls }
end

local function logsPage(ui, view, p)
    if not view.can.logs then return ui.Label{ "You need the permission ogp_core.logs.", color = "textMuted" } end
    local s = ui.State({ rows = {}, last = 0, selected = 0 })
    local function load(older)
        view.Query("players.logs", { id = p.id, limit = 30, before = older and s.last:Get() or nil }, function(d)
            local merged = {}
            if older then for _, r in ipairs(s.rows:Get()) do merged[#merged + 1] = r end end
            for _, e in ipairs(d.rows or {}) do
                merged[#merged + 1] = { id = e.id, when = Admin.Ago(e.time), category = e.category, actor = e.actor_name or "", target = e.target_name or "", what = Admin.Describe(e) }
            end
            s.rows:Set(merged)
            if #(d.rows or {}) > 0 then s.last:Set(d.rows[#d.rows].id) end
        end)
    end
    load()
    return ui.VBox{ gap = 6, padding = 4,
        Admin.Table(ui, { source = s.rows, selected = s.selected, columns = {
            { id = "when", title = "When", width = 2 }, { id = "category", title = "Category", width = 3 }, { id = "actor", title = "Who", width = 3 },
            { id = "target", title = "To", width = 3 }, { id = "what", title = "What", width = 6 } } }),
        ui.Button{ "Older events", on_click = function() load(true) end } }
end

-- A page another addon adds: a table of what its query answers.
local function extraPage(ui, view, p, def, page)
    local s = ui.State({ rows = {}, selected = "" })
    view.Query(page.query, { id = p.id }, function(d)
        local rows = {}
        for i, r in ipairs(d.rows or {}) do r.id = r.id or i rows[i] = r end
        s.rows:Set(rows)
    end)
    return ui.VBox{ gap = 6, padding = 4, Admin.Table(ui, { source = s.rows, selected = s.selected, columns = def.columns or page.columns or { { id = "name", title = "Name" } } }) }
end

-- The sheet ---------------------------------------------------------------------------------------------------------------------------------

local function sheet(ui, view, p, ranks, tab)
    local pages = {
        ui.Tab{ "Summary", summaryPage(ui, view, p) },
        ui.Tab{ "Rank and rights", rightsPage(ui, view, p, ranks) },
        ui.Tab{ "Money and job", economyPage(ui, view, p) },
        ui.Tab{ "Sanctions", sanctionsPage(ui, view, p) },
        ui.Tab{ "Logs", logsPage(ui, view, p) },
    }
    for _, page in ipairs(p.pages or {}) do
        local def = Admin._pages[page.id] or page -- a page of the server alone is drawn from what the server says of it
        pages[#pages + 1] = ui.Tab{ def.title or page.title or page.id, extraPage(ui, view, p, def, page) }
    end
    return ui.VBox{ gap = 4, ui.Paragraph{ p.name .. (p.online and "" or "  (away)"), type = "title", max_width = 400 }, ui.Tabs{ bind = tab, pages } }
end

Admin.Section("players", { title = "Players", order = 20, build = function(ui, view)
    local s = ui.State({ search = "", offline = false, selected = "", sheet = {}, ranks = {}, tab = 1 })
    local pager = Admin.Pager(ui, view, "players.list", { search = "", offline = false }, { per = 25, map = function(r)
        return { id = r.id, name = r.name, rank = r.rank or "", job = r.job or "", money = r.money and tostring(r.money) or "", ping = r.ping and tostring(r.ping) or "",
            last = r.online and "here" or Admin.Ago(r.last), player = r }
    end })

    local function loadSheet()
        local id = s.selected:Get()
        if id == "" then return end
        view.Query("players.sheet", { id = id }, function(d) s.sheet:Set(d) end)
    end
    local function search() pager.Set({ search = s.search:Get(), offline = s.offline:Get() }) end

    if view.can.ranks then view.Query("ranks.list", {}, function(d) s.ranks:Set(d.rows or {}) end) end
    view.Watch({ "players" }, function() pager.Reload() loadSheet() end)
    s.selected:Subscribe(nil, function() s.tab:Set(1) loadSheet() end)
    pager.Load()

    return ui.HBox{ gap = 8, padding = 4,
        ui.VBox{ gap = 6, size = { 380, 100 },
            ui.HBox{ gap = 6, ui.Input{ bind = s.search, grow = 1, on_submit = search }, ui.Button{ "Search", on_click = search } },
            ui.Checkbox{ "Include the players who left", bind = s.offline, on_change = function() search() end },
            Admin.Table(ui, { source = pager.state.rows, selected = s.selected, columns = {
                { id = "name", title = "Name", width = 4 }, { id = "rank", title = "Rank", width = 2 }, { id = "job", title = "Job", width = 2 }, { id = "last", title = "", width = 1 } } }),
            pager.controls },
        ui.List{ grow = 1, gap = 4, watch = { s.sheet }, items = function()
            local p = s.sheet:Get()
            if not p.id then return { ui.Label{ "Choose a player.", color = "textMuted" } } end
            return { sheet(ui, view, p, s.ranks:Get(), s.tab) }
        end },
    }
end })
