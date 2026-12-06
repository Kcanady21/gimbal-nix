--!nonstrict
-- SPDX-License-Identifier: GPL-3.0-or-later
-- Gimbal's Displays tile: a click opens Gimbal Manager's Settings → Displays
-- (M2). A Gimbal Manager already open goes to the page.

barWidget.setGlyph("device-desktop")
barWidget.setTooltip(noctalia.tr("widget.tooltip"))

function onClick()
  noctalia.runAsync("gimbal-manager --displays")
end
