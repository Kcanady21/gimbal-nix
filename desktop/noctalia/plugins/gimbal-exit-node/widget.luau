--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's exit-node tile (M35 EN7): a globe while an exit node is in use, a
-- crossed-out globe while it isn't, the place in the tooltip. Hidden while
-- Tailscale isn't installed or connected. Left click opens the panel; right
-- click opens Gimbal Manager's full list (cities, the local network).

barWidget.setGlyph("globe-off")
barWidget.setTooltip(noctalia.tr("widget.tooltip"))
barWidget.setVisible(false)

local function hide()
  barWidget.setVisible(false)
end

function update()
  noctalia.setUpdateInterval(5000)
  noctalia.runAsync("gimbal-manager --exit-node status", function(result)
    if result == nil or result.exitCode ~= 0 then
      return hide()
    end
    local ok, s = pcall(noctalia.json.decode, result.stdout)
    if not ok or type(s) ~= "table" or s.running ~= true then
      return hide()
    end
    barWidget.setVisible(true)
    if type(s.current) == "table" then
      barWidget.setGlyph("globe")
    else
      barWidget.setGlyph("globe-off")
    end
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
