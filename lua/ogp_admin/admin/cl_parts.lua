-- The pieces the sections are made of: times, a table that follows a value, a list that is read a page at a time, a field and its button.

local Admin = OGP.Admin

-- Words --------------------------------------------------------------------------------------------------------------------------------

-- "5 minutes ago", "3 days ago".
function Admin.Ago(t)
    if not t then return "-" end
    local s = math.max(0, os.time() - t)
    if s < 60 then return s .. " s ago" end
    if s < 3600 then return math.floor(s / 60) .. " min ago" end
    if s < 86400 then return math.floor(s / 3600) .. " h ago" end
    return math.floor(s / 86400) .. " d ago"
end

function Admin.When(t) return t and os.date("%Y-%m-%d %H:%M", t) or "-" end

-- "3 h 20 min", "45 s".
function Admin.Length(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local d, h, m = math.floor(seconds / 86400), math.floor(seconds / 3600) % 24, math.floor(seconds / 60) % 60
    if d > 0 then return d .. " d " .. h .. " h" end
    if h > 0 then return h .. " h " .. m .. " min" end
    if m > 0 then return m .. " min" end
    return seconds .. " s"
end

-- How long a sanction still lasts, or that it is for ever.
function Admin.Until(expires)
    if not expires then return "for ever" end
    if expires <= os.time() then return "over" end
    return "until " .. Admin.When(expires) .. " (" .. Admin.Length(expires - os.time()) .. ")"
end

-- A command line argument in quotes when it holds spaces.
function Admin.Quote(text)
    text = tostring(text or "")
    if string.find(text, "[%s\"]") then return '"' .. string.gsub(text, '"', "'") .. '"' end
    return text
end

-- What an event of the logs says, short.
function Admin.Describe(e)
    local parts = {}
    for k, v in pairs(e.data or {}) do
        if type(v) == "table" then v = util.TableToJSON(v) end
        parts[#parts + 1] = k .. "=" .. tostring(v)
    end
    table.sort(parts)
    return table.concat(parts, " ")
end

-- A table that shows the rows of a value of a State and follows it ------------------------------------------------------------------------

-- opts: columns, source (a value of a State holding the rows; each row has an id), selected (a value of a State that gets the id of the row chosen).
function Admin.Table(ui, opts)
    return ui.Table{ columns = opts.columns, rows = opts.source:Get(), bind = opts.selected, grow = 1, size = opts.size,
        on_mount = function(panel)
            opts.source:Subscribe(panel, function(rows) panel:SetRows(rows) end)
        end }
end

-- A list read a page at a time -------------------------------------------------------------------------------------------------------------

-- pager = Admin.Pager(ui, view, "moderation.list", { kind = "ban" }, { per = 20, map = function(row) return row end })
-- pager.state.rows (a value to give to Admin.Table), pager.Load(), pager.Set({ kind = "warn" }) (other filters, from the first page),
-- pager.controls (the node with the buttons and the count), pager.Reload() = the page being shown again.
function Admin.Pager(ui, view, query, args, opts)
    opts = opts or {}
    local per = opts.per or 20
    local s = ui.State({ rows = {}, total = 0, page = 1, label = "" })
    local pager = { state = s, args = args or {} }

    function pager.Load()
        local a = {}
        for k, v in pairs(pager.args) do a[k] = v end
        a.limit, a.offset = per, (s.page:Get() - 1) * per
        view.Query(query, a, function(data)
            local rows = data.rows or {}
            if opts.map then
                local mapped = {}
                for i, row in ipairs(rows) do mapped[i] = opts.map(row) end
                rows = mapped
            end
            local total = data.total or #rows
            s.total:Set(total)
            s.rows:Set(rows)
            local first = total == 0 and 0 or a.offset + 1
            s.label:Set(string.format("%d-%d of %d", first, a.offset + #rows, total))
        end)
    end
    pager.Reload = pager.Load

    function pager.Set(patch)
        for k, v in pairs(patch) do pager.args[k] = v end
        s.page:Set(1)
        pager.Load()
    end

    local function go(delta)
        local pages = math.max(1, math.ceil(s.total:Get() / per))
        local page = math.Clamp(s.page:Get() + delta, 1, pages)
        if page == s.page:Get() then return end
        s.page:Set(page)
        pager.Load()
    end

    pager.controls = ui.HBox{ gap = 6,
        ui.Button{ "<", on_click = function() go(-1) end },
        ui.Label{ bind = s.label, grow = 1 },
        ui.Button{ ">", on_click = function() go(1) end },
    }
    return pager
end

-- A line with a name, a field and a button ------------------------------------------------------------------------------------------------

function Admin.Field(ui, label, value, submit, opts)
    opts = opts or {}
    local s = ui.State({ v = tostring(value == nil and "" or value) })
    return ui.HBox{ gap = 6,
        ui.Label{ label, size = { opts.labelWidth or 130, 24 } },
        ui.Input{ bind = s.v, grow = 1, on_submit = function(text) submit(text) end },
        ui.Button{ opts.button or "Set", on_click = function() submit(s.v:Get()) end },
    }
end

function Admin.Choice(ui, label, options, value, submit)
    local s = ui.State({ v = value or "" })
    return ui.HBox{ gap = 6,
        ui.Label{ label, size = { 130, 24 } },
        ui.Select{ bind = s.v, options = options, grow = 1 },
        ui.Button{ "Set", on_click = function() submit(s.v:Get()) end },
    }
end

function Admin.Heading(ui, text) return ui.Paragraph{ text, type = "heading", max_width = 600 } end
function Admin.Note(ui, text) return ui.Paragraph{ text, type = "muted", max_width = 560 } end

-- A row of buttons, each { text, run = function() end, visible = true, style = "danger" }.
function Admin.Buttons(ui, list)
    local row = {}
    for _, b in ipairs(list) do
        if b.visible ~= false then row[#row + 1] = ui.Button{ b.text, style = b.style, on_click = b.run } end
    end
    return ui.HBox{ gap = 6, row }
end

-- A line of figures: { { "Players", "12 / 64" }, ... }
function Admin.Stats(ui, list)
    local out = {}
    for _, item in ipairs(list) do out[#out + 1] = ui.Stat{ label = item[1], value = tostring(item[2]), style = item[3] } end
    return ui.VBox{ gap = 2, out }
end
