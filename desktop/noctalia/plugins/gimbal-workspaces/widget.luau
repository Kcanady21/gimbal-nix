--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal Workspaces (O4b): this bar's monitor's workspaces as pills, drawn
-- like Noctalia's built-in Workspaces widget (Regular style: numbers, the
-- active pill wider), plus:
--   * while a window is being moved, hovering a number names it as the
--     drop target (`mmsg dispatch dragtarget,<n>`); letting go over the bar
--     sends the window there and you stay where you are (Gimbal Mango does
--     the drop);
--   * resting the pointer on a number shows that workspace's picture
--     (`mmsg dispatch tagpreview,<n>`, drawn by Gimbal Mango).
-- Data: `mmsg watch all-monitors` and `mmsg watch drag`, streamed.

local output = barWidget.outputName()

local tags = {} -- { index, active, urgent, occupied }
local dragActive = false
local dropTag = nil -- number highlighted as the drop target
local hoverTag = nil -- number under the pointer (no drag)
local pendingPreview = nil -- { tag, since } waiting for the delay
local shownPreview = nil -- number whose picture Mango shows

-- At most one mmsg call in flight per kind; the newest request waits and
-- wins, so a fast pointer never queues a pile of commands.
local inflight, queued = {}, {}
local function send(kind, arg)
  if inflight[kind] then
    queued[kind] = arg
    return
  end
  inflight[kind] = true
  local ok = noctalia.runAsync({ "mmsg", "dispatch", arg }, function(_)
    inflight[kind] = false
    local nextArg = queued[kind]
    queued[kind] = nil
    if nextArg then
      send(kind, nextArg)
    end
  end)
  if not ok then
    inflight[kind] = false
  end
end

local function setDropTarget(n)
  send("target", "dragtarget," .. tostring(n or 0))
end

local function setPreview(n)
  send("preview", "tagpreview," .. tostring(n or 0))
end

local function previewEnabled()
  return noctalia.getConfig("preview") ~= false
end

local function previewDelay()
  local ms = tonumber(noctalia.getConfig("preview_delay_ms")) or 400
  return math.max(0, ms)
end

local function cancelPreview()
  pendingPreview = nil
  if shownPreview then
    shownPreview = nil
    setPreview(0)
  end
end

-- ---------------------------------------------------------------- render

local PILL_H = 16 -- Noctalia's baseGlyphSize: the built-in pill height
local ACTIVE_W = 35 -- built-in active pill: 2.2 x the height
local INACTIVE_W = 17 -- built-in inactive pill: one digit + padding
local GAP = 4 -- Style::spaceXs

local function pillColors(t)
  if dropTag == t.index then
    return "tertiary", "on_tertiary"
  elseif hoverTag == t.index and not dragActive then
    return "hover", "on_hover"
  elseif t.urgent then
    return "error", "on_error"
  elseif t.active then
    return "primary", "on_primary"
  elseif t.occupied then
    return "secondary", "on_secondary"
  end
  return "secondary/0.55", "on_secondary"
end

local function render()
  local vertical = barWidget.isVertical()
  local container = vertical and ui.column or ui.row
  local pills = {}
  for _, t in ipairs(tags) do
    local fill, text = pillColors(t)
    local long = t.active and ACTIVE_W or INACTIVE_W
    local index = t.index
    table.insert(pills, container({
      key = tostring(index),
      width = vertical and PILL_H or long,
      height = vertical and long or PILL_H,
      radius = PILL_H / 2,
      fill = fill,
      align = "center",
      justify = "center",
      onHover = "onPillHover",
      onClick = function()
        if output then
          noctalia.runAsync({ "mmsg", "dispatch", "viewcrossmon," .. index .. "," .. output })
        else
          noctalia.runAsync({ "mmsg", "dispatch", "view," .. index })
        end
      end,
      tooltip = dropTag == index and noctalia.tr("widget.drop", { n = index })
        or noctalia.tr("widget.tooltip", { n = index }),
    }, {
      ui.label({ text = tostring(index), fontSize = 11, color = text }),
    }))
  end
  barWidget.render(container({ gap = GAP, align = "center" }, pills))
end

-- ---------------------------------------------------------------- hover

function onPillHover(state, key)
  local n = tonumber(key)
  if not n then
    return
  end
  if state == "true" then
    if dragActive then
      dropTag = n
      setDropTarget(n)
    else
      hoverTag = n
      if previewEnabled() then
        pendingPreview = { tag = n, since = noctalia.nowMs() }
      end
    end
  else
    if dropTag == n then
      dropTag = nil
      if dragActive then
        setDropTarget(0)
      end
    end
    if hoverTag == n then
      hoverTag = nil
      cancelPreview()
    end
  end
  render()
end

-- Runs every 100 ms (set at the bottom): the only work is this check.
function update()
  if pendingPreview and noctalia.nowMs() - pendingPreview.since >= previewDelay() then
    local n = pendingPreview.tag
    pendingPreview = nil
    shownPreview = n
    setPreview(n)
  end
end

-- ---------------------------------------------------------------- data

local function onMonitors(line)
  local data = noctalia.json.decode(line)
  if type(data) ~= "table" or type(data.monitors) ~= "table" then
    return
  end
  local mon = nil
  for _, m in ipairs(data.monitors) do
    if m.name == output then
      mon = m
      break
    end
  end
  -- No connector name (or a bar on a monitor Mango doesn't list): the
  -- focused monitor's workspaces.
  if not mon then
    for _, m in ipairs(data.monitors) do
      if m.active then
        mon = m
        break
      end
    end
  end
  if not mon or type(mon.tags) ~= "table" then
    return
  end
  local list = {}
  for _, t in ipairs(mon.tags) do
    table.insert(list, {
      index = t.index,
      active = t.is_active == true,
      urgent = t.is_urgent == true,
      occupied = (tonumber(t.client_count) or 0) > 0,
    })
  end
  tags = list
  render()
end

local function onDrag(line)
  local data = noctalia.json.decode(line)
  if type(data) ~= "table" then
    return
  end
  local active = data.active == true
  if active ~= dragActive then
    dragActive = active
    if active then
      -- A move started: the hovered number becomes a drop target the
      -- moment the pointer enters one; no pictures during a move.
      hoverTag = nil
      cancelPreview()
    else
      dropTag = nil
    end
    render()
  end
end

-- Mango restarts (or a logout race) end the stream; start it again.
noctalia.runStream("while :; do mmsg watch all-monitors; sleep 1; done", onMonitors)
noctalia.runStream("while :; do mmsg watch drag; sleep 1; done", onDrag)

function onExit()
  if shownPreview then
    noctalia.runAsync({ "mmsg", "dispatch", "tagpreview,0" })
  end
  if dropTag and dragActive then
    noctalia.runAsync({ "mmsg", "dispatch", "dragtarget,0" })
  end
end

render()
noctalia.setUpdateInterval(100)
