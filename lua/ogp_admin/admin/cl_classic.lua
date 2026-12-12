-- Ranks and rights, jobs and economy, and the settings of the addons (a page of the Server section).

local Admin = OGP.Admin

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

-- Ranks and rights ---------------------------------------------------------------------------------------------------------------------

local function ranksPage(ui, view)
    local s = ui.State({ rows = {}, n = 0 })
    local function load() view.Query("ranks.list", {}, function(d) s.rows:Set(d.rows or {}) end) end
    view.Watch({ "ranks" }, load)
    load()
    local act = view.Act
    local create = ui.State({ id = "", name = "" })
    return ui.Scroll{ ui.List{ gap = 6, padding = 6, watch = { s.rows }, items = function()
        local ranks = s.rows:Get()
        local out = {}
        out[#out + 1] = ui.HBox{ gap = 6,
            ui.Label{ "New rank", size = { 130, 24 } },
            ui.Input{ bind = create.id, grow = 1 }, ui.Input{ bind = create.name, grow = 1 },
            ui.Button{ "Create", style = "accent", on_click = function() act("rank.create", { id = create.id:Get(), name = create.name:Get() }) end },
        }
        out[#out + 1] = Admin.Note(ui, "Id (lowercase), then the name shown.")
        for _, rank in ipairs(ranks) do
            local id = rank.id
            local body = {}
            if id == "everyone" then
                body[#body + 1] = ui.Label{ "Everybody has this rank under their own. It cannot be deleted; only its permissions change." }
            else
                body[#body + 1] = Admin.Field(ui, "Name", rank.name, function(v) act("rank.edit", { id = id, name = v }) end)
                body[#body + 1] = Admin.Field(ui, "Immunity", rank.immunity, function(v) act("rank.edit", { id = id, immunity = v }) end)
                local parents = { { id = "everyone", label = "Nothing but everyone" } }
                for _, r in ipairs(ranks) do if r.id ~= id and r.id ~= "everyone" then parents[#parents + 1] = { id = r.id, label = r.name .. " (" .. r.id .. ")" } end end
                body[#body + 1] = Admin.Choice(ui, "Inherits from", parents, rank.inherits or "everyone", function(v) act("rank.edit", { id = id, inherits = v }) end)
            end
            for _, row in ipairs(permissionList(ui, rank.permissions or {},
                function(p) act("rank.allow", { id = id, permission = p }) end,
                function(p) act("rank.refuse", { id = id, permission = p }) end,
                function(p) act("rank.unset", { id = id, permission = p }) end)) do
                body[#body + 1] = row
            end
            if id ~= "everyone" then
                body[#body + 1] = ui.Button{ "Delete this rank", style = "danger", on_click = function()
                    OGP.UI.Dialog.Confirm{ title = "Delete the rank?", text = "Players of '" .. rank.name .. "' go back to everyone.", yes = "Delete", danger = true,
                        on_yes = function() act("rank.delete", { id = id }) end }
                end }
            end
            out[#out + 1] = ui.Collapsible{ rank.name .. "  (" .. id .. ", immunity " .. rank.immunity .. ")", ui.VBox{ gap = 4, padding = 4, body } }
        end
        return out
    end } }
end

local function permissionsPage(ui, view)
    local s = ui.State({ rows = {} })
    view.Query("permissions.list", {}, function(d) s.rows:Set(d.rows or {}) end)
    return ui.Scroll{ ui.List{ gap = 2, padding = 6, watch = { s.rows }, items = function()
        local out = { Admin.Note(ui, "The permissions addons declared. In a rank, \"a.*\" gives every permission under a, \"*\" gives all, \"-a.b\" refuses one.") }
        for _, def in ipairs(s.rows:Get()) do
            out[#out + 1] = ui.HBox{ gap = 8, ui.Label{ def.id, size = { 240, 20 } }, ui.Label{ def.description, grow = 1 } }
        end
        return out
    end } }
end

Admin.Section("ranks", { title = "Ranks and rights", order = 60, can = "ranks", build = function(ui, view)
    return ui.Tabs{ ui.Tab{ "Ranks", ranksPage(ui, view) }, ui.Tab{ "Permissions", permissionsPage(ui, view) } }
end })

-- Jobs and economy ------------------------------------------------------------------------------------------------------------------------

local function joinList(list) return table.concat(list or {}, ", ") end
local function splitList(text)
    local out = {}
    for item in string.gmatch(text or "", "[^,%s]+") do out[#out + 1] = item end
    return out
end

local function jobsPage(ui, view)
    local s = ui.State({ rows = {} })
    local function load() view.Query("jobs.list", {}, function(d) s.rows:Set(d.rows or {}) end) end
    view.Watch({ "jobs" }, load)
    load()
    local act = view.Act
    local create = ui.State({ id = "", name = "" })
    return ui.Scroll{ ui.List{ gap = 6, padding = 6, watch = { s.rows }, items = function()
        local out = { ui.HBox{ gap = 6,
            ui.Label{ "New job", size = { 130, 24 } }, ui.Input{ bind = create.id, grow = 1 }, ui.Input{ bind = create.name, grow = 1 },
            ui.Button{ "Create", style = "accent", on_click = function() act("job.create", { id = create.id:Get(), def = { name = create.name:Get() } }) end } } }
        for _, job in ipairs(s.rows:Get()) do
            local id = job.id
            local function set(key, value) act("job.set", { id = id, changes = { [key] = value } }) end
            local num = function(key) return function(v) set(key, tonumber(v) or v) end end
            local body = {
                Admin.Field(ui, "Name", job.name, function(v) set("name", v) end),
                Admin.Field(ui, "Description", job.description, function(v) set("description", v) end),
                Admin.Field(ui, "Salary", job.salary, num("salary")),
                Admin.Field(ui, "Max players", job.max, num("max")),
                Admin.Field(ui, "Category", job.category, function(v) set("category", v) end),
                Admin.Field(ui, "Order", job.order, num("order")),
                Admin.Field(ui, "Models", joinList(job.models), function(v) set("models", splitList(v)) end),
                Admin.Field(ui, "Weapons", joinList(job.weapons), function(v) set("weapons", splitList(v)) end),
                Admin.Field(ui, "Requires", job.requires or "", function(v) set("requires", v ~= "" and v or nil) end),
            }
            local c = job.color or {}
            body[#body + 1] = Admin.Field(ui, "Color (r g b)", (c.r or 255) .. " " .. (c.g or 255) .. " " .. (c.b or 255), function(v)
                local r, g, b = string.match(v, "(%d+)%D+(%d+)%D+(%d+)")
                if r then set("color", { r = tonumber(r), g = tonumber(g), b = tonumber(b) }) end
            end)
            local def = ui.State({ v = job.default == true })
            body[#body + 1] = ui.Checkbox{ "New players get this job", bind = def.v, on_change = function(v) set("default", v) end }
            if job.fromData then
                body[#body + 1] = ui.Button{ "Delete this job", style = "danger", on_click = function()
                    OGP.UI.Dialog.Confirm{ title = "Delete the job?", text = (job.count or 0) .. " player(s) have it now.", yes = "Delete", danger = true,
                        on_yes = function() act("job.delete", { id = id }) end }
                end }
            else
                body[#body + 1] = ui.Button{ "Back to the addon's values", on_click = function() act("job.reset", { id = id }) end }
            end
            out[#out + 1] = ui.Collapsible{ job.name .. "  (" .. id .. (job.fromData and "" or ", from an addon") .. ", " .. (job.count or 0) .. " here)", ui.VBox{ gap = 4, padding = 4, body } }
        end
        return out
    end } }
end

Admin.Section("jobs", { title = "Jobs and economy", order = 65, can = "jobs", build = function(ui, view)
    return ui.Tabs{ ui.Tab{ "Jobs and salaries", jobsPage(ui, view) } }
end })

-- Settings -------------------------------------------------------------------------------------------------------------------------------

local function settingRow(ui, view, file, e)
    local submit = function(v) view.Act("config.set", { file = file, key = e.key, value = tostring(v) }) end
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
        ui.HBox{ gap = 6, ui.Label{ e.key, size = { 200, 24 } }, control },
        ui.Label{ (e.description or "") .. "  (default " .. tostring(e.default) .. ")", color = "textMuted" },
    }
end

-- The files on the left, the settings of the one chosen on the right.
function Admin.SettingsPage(ui, view)
    local s = ui.State({ files = {}, selected = "", file = {} })
    local function loadFile()
        local name = s.selected:Get()
        if name == "" then return end
        view.Query("config.file", { name = name }, function(d) s.file:Set(d) end)
    end
    view.Query("config.files", {}, function(d)
        local rows = {}
        for _, f in ipairs(d.rows or {}) do rows[#rows + 1] = { id = f.name, name = f.name, count = tostring(f.count) } end
        s.files:Set(rows)
    end)
    view.Watch({ "config" }, loadFile)
    s.selected:Subscribe(nil, loadFile)
    return ui.HBox{ gap = 8, padding = 4,
        ui.VBox{ size = { 260, 100 }, Admin.Table(ui, { source = s.files, selected = s.selected, columns = { { id = "name", title = "File", width = 4 }, { id = "count", title = "Settings", width = 1 } } }) },
        ui.Scroll{ ui.List{ gap = 6, padding = 4, grow = 1, watch = { s.file }, items = function()
            local d = s.file:Get()
            if not d.name then return { ui.Label{ "Choose a file.", color = "textMuted" } } end
            local out, section = {}, nil
            for _, e in ipairs(d.entries or {}) do
                if e.section ~= section and e.section then section = e.section out[#out + 1] = Admin.Heading(ui, e.section) end
                out[#out + 1] = settingRow(ui, view, d.name, e)
            end
            return out
        end } },
    }
end
