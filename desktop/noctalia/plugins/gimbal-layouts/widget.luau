--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's Layouts tile (Handoff 14): the focused workspace's layout as a
-- glyph, its name as the tooltip. Left click opens the panel (switch this
-- workspace); right click opens Gimbal Manager's Windows settings (the
-- default for every workspace).

-- Mango's layouts with Gimbal's names, in the order of Gimbal Manager's
-- Settings → Appearance → Windows (gm-core appearance::LAYOUTS, M22). sym is
-- what `mmsg get all-monitors` reports as layout_symbol. Keep in step with
-- panel.luau.
local LAYOUTS = {
  { sym = "DW", name = "dwindle",           title = "Dwindle",           glyph = "layout-dashboard",           more = false },
  { sym = "TR", name = "traditional",       title = "Traditional",       glyph = "app-window",                 more = false },
  { sym = "T",  name = "tile",              title = "Tile",              glyph = "layout-sidebar",             more = false },
  { sym = "RT", name = "right_tile",        title = "Right tile",        glyph = "layout-sidebar-right",       more = false },
  { sym = "CT", name = "center_tile",       title = "Center tile",       glyph = "layout-distribute-vertical", more = false },
  { sym = "S",  name = "scroller",          title = "Scroller",          glyph = "carousel-horizontal",        more = false },
  { sym = "G",  name = "grid",              title = "Grid",              glyph = "layout-grid",                more = false },
  { sym = "F",  name = "fair",              title = "Fair",              glyph = "layout-board-split",         more = false },
  { sym = "M",  name = "monocle",           title = "Monocle",           glyph = "square",                     more = false },
  { sym = "K",  name = "deck",              title = "Deck",              glyph = "layers-difference",          more = false },
  { sym = "VT", name = "vertical_tile",     title = "Vertical tile",     glyph = "layout-rows",                more = true },
  { sym = "VS", name = "vertical_scroller", title = "Vertical scroller", glyph = "carousel-vertical",          more = true },
  { sym = "VG", name = "vertical_grid",     title = "Vertical grid",     glyph = "grid-dots",                  more = true },
  { sym = "VF", name = "vertical_fair",     title = "Vertical fair",     glyph = "layout-board",               more = true },
  { sym = "VK", name = "vertical_deck",     title = "Vertical deck",     glyph = "chart-funnel",               more = true },
}

local bySym = {}
for _, l in ipairs(LAYOUTS) do
  bySym[l.sym] = l
end

barWidget.setGlyph("layout-grid")
barWidget.setTooltip(noctalia.tr("widget.tooltip"))

function update()
  noctalia.setUpdateInterval(1000)
  noctalia.runAsync(
    "mmsg get all-monitors | jq -r '.monitors[] | select(.active == true) | .layout_symbol'",
    function(result)
      if result == nil or result.exitCode ~= 0 then return end
      local current = bySym[(result.stdout:gsub("%s+", ""))]
      if current then
        barWidget.setGlyph(current.glyph)
        barWidget.setTooltip(noctalia.tr("widget.tooltip") .. ": " .. current.title)
      else
        barWidget.setGlyph("layout-grid")
        barWidget.setTooltip(noctalia.tr("widget.tooltip"))
      end
    end
  )
end

function onClick()
  noctalia.togglePanel("kyle/gimbal-layouts:panel")
end

function onRightClick()
  noctalia.runAsync("gimbal-manager --windows")
end
