# Gimbal Layouts

Gimbal's own bar tile for window layouts (Handoff 14, FC3). It replaces the
patched Mango Layouts plugin.

- **The tile** shows the focused workspace's layout (`mmsg get
  all-monitors`), with its name in the tooltip.
- **Left click** opens a panel: the layouts with Gimbal's names, in Gimbal
  Manager's order (ten shown, the five vertical ones under "More layouts").
  Picking one switches **this workspace only** (`mmsg dispatch
  setlayout,<name>`).
- **"Change the default layout…"** at the bottom of the panel, and a
  **right click** on the tile, run `gimbal-manager --windows`. That opens
  Settings → Appearance → Windows, where the default for every workspace
  is set (M22).
