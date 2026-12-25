--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's exit-node panel (M35 EN7). What's in use and Turn off; your own
-- devices; Mullvad's countries under their regions (folded, but the one in
-- use). A country runs `gimbal-manager --exit-node fastest <code>`, which
-- times a few of its servers and uses the fastest; the panel says what it
-- picked and stays open. The USA opens its states instead (each "US-FL" and
-- so on), with "Fastest anywhere in the USA" first; it never connects by
-- itself. "More choices…" opens Gimbal Manager's list.

local data = nil
local finding = nil
local message = nil
local failed = false
local open = {}
local openStates = {}
local COLUMNS = 3

local function tr(key, country)
  local text = noctalia.tr(key)
  if country ~= nil then
    text = text:gsub("{country}", function() return country end)
  end
  return text
end

local function decode(text)
  local ok, v = pcall(noctalia.json.decode, text or "")
  if ok and type(v) == "table" then
    return v
  end
  return nil
end

-- What reaches the shell is checked first: a two-letter code ("US"), a
-- state's ("US-FL"), an address.
local function safeCode(code)
  if type(code) == "string" and (code:match("^%a%a$") or code:match("^%a%a%-%a%a$")) then
    return code
  end
  return nil
end

local function safeIp(ip)
  if type(ip) == "string" and ip:match("^[%x%.:]+$") then
    return ip
  end
  return nil
end

local render

local function refresh()
  noctalia.runAsync("gimbal-manager --exit-node list", function(result)
    if result ~= nil and result.exitCode == 0 then
      data = decode(result.stdout)
    end
    if data ~= nil and type(data.regions) == "table" then
      for _, region in ipairs(data.regions) do
        for _, c in ipairs(region.countries or {}) do
          if c.current then
            open[region.name] = true
            if type(c.states) == "table" and #c.states > 0 then
              openStates[c.code] = true
            end
          end
        end
      end
    end
    render()
  end)
end

-- Runs `gimbal-manager --exit-node ARGS`, then says what it did.
local function act(args, busyText)
  if finding ~= nil then
    return
  end
  finding = busyText
  message = busyText
  failed = false
  render()
  noctalia.runAsync("gimbal-manager --exit-node " .. args, function(result)
    finding = nil
    if result ~= nil and result.exitCode == 0 then
      local s = decode(result.stdout)
      message = s and s.words or nil
      failed = false
    else
      local err = result and result.stderr or ""
      err = err:gsub("%s+$", "")
      message = if err ~= "" then err else tr("panel.failed")
      failed = true
    end
    refresh()
  end)
end

local function pickCountry(c)
  local code = safeCode(c.code)
  if code then
    act("fastest " .. code, tr("panel.finding", c.name))
  end
end

local function pickDevice(d)
  local ip = safeIp(d.ip)
  if ip then
    act("set " .. ip, tr("panel.switching"))
  end
end

local function grid(children)
  local rows = {}
  local row = {}
  for i, child in ipairs(children) do
    table.insert(row, child)
    if #row >= COLUMNS or i == #children then
      while #row < COLUMNS do
        table.insert(row, ui.spacer({ flexGrow = 1 }))
      end
      table.insert(rows, ui.row({ gap = 6, align = "stretch" }, row))
      row = {}
    end
  end
  return ui.column({ gap = 6 }, rows)
end

local function hasStates(c)
  return type(c.states) == "table" and #c.states > 0
end

-- A country: its fastest server. A country with states (the USA): shows
-- or hides them.
local function countryButton(c)
  if hasStates(c) then
    return ui.button({
      key = "c-" .. tostring(c.code),
      glyph = if openStates[c.code] then "chevron-down" else "chevron-right",
      text = c.name,
      variant = if c.current then "primary" else "ghost",
      flexGrow = 1,
      onClick = function()
        openStates[c.code] = not openStates[c.code]
        render()
      end,
    })
  end
  return ui.button({
    key = "c-" .. tostring(c.code),
    text = c.name,
    variant = if c.current then "primary" else "ghost",
    enabled = finding == nil,
    flexGrow = 1,
    onClick = function() pickCountry(c) end,
  })
end

-- An open country's states, "Fastest anywhere in the …" first.
local function statesBlock(c)
  local items = {
    ui.label({ text = tr("panel.by_state", c.name), fontWeight = "bold" }),
    ui.button({
      key = "any-" .. tostring(c.code),
      text = tr("panel.anywhere", c.name),
      variant = "ghost",
      enabled = finding == nil,
      onClick = function() pickCountry(c) end,
    }),
  }
  local states = {}
  for _, st in ipairs(c.states) do
    table.insert(states, countryButton(st))
  end
  table.insert(items, grid(states))
  return ui.column({ gap = 6 }, items)
end

render = function()
  local body = {}
  local running = data ~= nil and data.running == true
  table.insert(body, ui.label({
    text = if data ~= nil and type(data.words) == "string" then data.words else tr("panel.heading"),
    fontSize = 15,
    fontWeight = "bold",
  }))
  if message ~= nil then
    table.insert(body, ui.label({
      text = message,
      color = if failed then "error" else "on_surface_variant",
      maxLines = 3,
    }))
  end
  if data == nil then
    table.insert(body, ui.label({ text = tr("panel.loading"), color = "on_surface_variant" }))
  elseif not running then
    table.insert(body, ui.label({ text = tr("panel.not_connected"), color = "on_surface_variant" }))
  else
    if type(data.current) == "table" then
      table.insert(body, ui.button({
        key = "off",
        glyph = "globe-off",
        text = tr("panel.off"),
        variant = "ghost",
        enabled = finding == nil,
        onClick = function() act("off", tr("panel.switching")) end,
      }))
    end
    if type(data.own) == "table" and #data.own > 0 then
      table.insert(body, ui.label({ text = tr("panel.devices"), fontWeight = "bold" }))
      local devices = {}
      for _, d in ipairs(data.own) do
        table.insert(devices, ui.button({
          key = "d-" .. tostring(d.ip),
          text = d.name,
          variant = if d.current then "primary" else "ghost",
          enabled = finding == nil and d.online == true,
          flexGrow = 1,
          onClick = function() pickDevice(d) end,
        }))
      end
      table.insert(body, grid(devices))
    end
    if type(data.regions) == "table" and #data.regions > 0 then
      table.insert(body, ui.label({ text = tr("panel.mullvad"), fontWeight = "bold" }))
      table.insert(body, ui.label({ text = tr("panel.hint"), color = "on_surface_variant", maxLines = 2 }))
      for _, region in ipairs(data.regions) do
        local name = region.name
        table.insert(body, ui.button({
          key = "r-" .. name,
          glyph = if open[name] then "chevron-down" else "chevron-right",
          text = name,
          variant = "ghost",
          onClick = function()
            open[name] = not open[name]
            render()
          end,
        }))
        if open[name] then
          local countries = {}
          for _, c in ipairs(region.countries or {}) do
            table.insert(countries, countryButton(c))
          end
          table.insert(body, grid(countries))
          for _, c in ipairs(region.countries or {}) do
            if hasStates(c) and openStates[c.code] then
              table.insert(body, statesBlock(c))
            end
          end
        end
      end
    end
  end
  panel.render(ui.column({ flexGrow = 1 }, {
    ui.scroll({ flexGrow = 1 }, {
      ui.column({ padding = 16, gap = 8 }, body),
    }),
    ui.column({ padding = 12 }, {
      ui.button({
        key = "more",
        glyph = "settings",
        text = tr("panel.more"),
        variant = "ghost",
        onClick = "onMore",
      }),
    }),
  }))
end

function onOpen(context)
  message = nil
  failed = false
  render()
  refresh()
end

function onMore()
  panel.close()
  noctalia.runAsync("gimbal-manager --exit-nodes")
end
