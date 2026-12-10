--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's exit-node tile (M35 EN7): one icon in the theme's accent colour
-- while an exit node is in use, another in grey while none is (both picked
-- in Noctalia's settings for this tile; a globe and a crossed-out globe by
-- default), the place in the tooltip. Hidden while Tailscale isn't
-- installed or connected. Left click opens the panel; right click opens
-- Gimbal Manager's full list (cities, the local network).

local ON_COLOR = "primary"
local OFF_COLOR = "on_surface_variant"

local function glyph(key, fallback)
  local g = noctalia.getConfig(key)
  if type(g) == "string" and g ~= "" then
    return g
  end
  return fallback
end

local function show(on)
  if on then
    barWidget.setGlyph(glyph("glyph_on", "globe"))
    barWidget.setGlyphColor(ON_COLOR)
  else
    barWidget.setGlyph(glyph("glyph_off", "globe-off"))
    barWidget.setGlyphColor(OFF_COLOR)
  end
end

show(false)
barWidget.setTooltip(noctalia.tr("widget.tooltip"))
barWidget.setVisible(false)

function update()
  noctalia.setUpdateInterval(5000)
  noctalia.runAsync("gimbal-manager --exit-node status", function(result)
    if result == nil or result.exitCode ~= 0 then
      return barWidget.setVisible(false)
    end
    local ok, s = pcall(noctalia.json.decode, result.stdout)
    if not ok or type(s) ~= "table" or s.running ~= true then
      return barWidget.setVisible(false)
    end
    barWidget.setVisible(true)
    show(type(s.current) == "table")
    if type(s.words) == "string" then
      barWidget.setTooltip(s.words)
    end
  end)
end

function onClick()
  noctalia.togglePanel("kyle/gimbal-exit-node:panel")
end

function onRightClick()
  noctalia.runAsync("gimbal-manager --exit-nodes")
end
