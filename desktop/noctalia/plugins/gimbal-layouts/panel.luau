--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's Layouts panel (Handoff 14): pick the layout for the focused
-- workspace only (`mmsg dispatch setlayout,<name>`). The ten common ones
-- show; the five vertical ones are under "More layouts", as in Gimbal
-- Manager. "Change the default layout…" opens Settings → Appearance →
-- Windows, where the default for every workspace is set.

-- Keep in step with widget.luau.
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

local COLUMNS = 5
local GAP = 8
local current = ""
local showMore = false

local function pick(index)
  local entry = LAYOUTS[index]
  if entry == nil then return end
  current = entry.sym
  noctalia.runAsync("mmsg dispatch setlayout," .. entry.name)
  panel.close()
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
      table.insert(rows, ui.row({ gap = GAP, align = "stretch" }, row))
      row = {}
    end
  end
  return ui.column({ gap = GAP }, rows)
end

local function tile(index, entry)
  local selected = current == entry.sym
  return ui.column({ key = entry.sym, gap = 4, align = "center", flexGrow = 1 }, {
    ui.button({
      glyph = entry.glyph,
      glyphSize = 26,
      variant = if selected then "primary" else "ghost",
      onClick = `onPick{index}`,
    }),
    ui.label({
      text = entry.title,
      fontSize = 12,
      fontWeight = "bold",
      color = if selected then "primary" else "on_surface_variant",
      textAlign = "center",
      maxLines = 2,
    }),
  })
end

local function render()
  local common = {}
  local more = {}
  for index, entry in ipairs(LAYOUTS) do
    if entry.more then
      table.insert(more, tile(index, entry))
    else
      table.insert(common, tile(index, entry))
    end
  end
  local body = {
    ui.label({ text = noctalia.tr("panel.heading"), fontSize = 15, fontWeight = "bold" }),
    grid(common),
    ui.button({
      key = "more",
      glyph = if showMore then "chevron-up" else "chevron-down",
      text = noctalia.tr(if showMore then "panel.fewer" else "panel.more"),
      variant = "ghost",
      onClick = "onToggleMore",
    }),
  }
  if showMore then
    table.insert(body, grid(more))
  end
  panel.render(ui.column({ flexGrow = 1 }, {
    ui.scroll({ flexGrow = 1 }, {
      ui.column({ padding = 16, gap = 10 }, body),
    }),
    ui.column({ padding = 12 }, {
      ui.button({
        key = "default",
        glyph = "settings",
        text = noctalia.tr("panel.default"),
        variant = "ghost",
        onClick = "onDefault",
      }),
    }),
  }))
end

function onOpen(context)
  render()
  noctalia.runAsync(
    "mmsg get all-monitors | jq -r '.monitors[] | select(.active == true) | .layout_symbol'",
    function(result)
      if result == nil or result.exitCode ~= 0 then return end
      current = (result.stdout:gsub("%s+", ""))
      for _, entry in ipairs(LAYOUTS) do
        if entry.sym == current and entry.more then
          showMore = true
        end
      end
      render()
    end
  )
end

function onToggleMore()
  showMore = not showMore
  render()
end

function onDefault()
  panel.close()
  noctalia.runAsync("gimbal-manager --windows")
end

function onPick1() pick(1) end
function onPick2() pick(2) end
function onPick3() pick(3) end
function onPick4() pick(4) end
function onPick5() pick(5) end
function onPick6() pick(6) end
function onPick7() pick(7) end
function onPick8() pick(8) end
function onPick9() pick(9) end
function onPick10() pick(10) end
function onPick11() pick(11) end
function onPick12() pick(12) end
function onPick13() pick(13) end
function onPick14() pick(14) end
function onPick15() pick(15) end
