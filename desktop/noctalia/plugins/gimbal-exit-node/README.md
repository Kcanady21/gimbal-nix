# Gimbal Exit Node

Gimbal's bar tile for Tailscale's exit node (M35,
`gimbal-manager-prompts/M35-exit-node-picker.md`).

- **Turning it on:** Gimbal Manager → Settings → Network → Tailscale →
  **Show on the top bar**. The switch runs Noctalia's own commands
  (`noctalia msg plugins enable kyle/gimbal-exit-node`, then `config-set
  bar.main.end` with `exit-node` after `network`); off takes it out again.
  `gimbal.toml`'s `[widget.exit-node]` names this tile for the lane.
- **The tile** shows a globe in the theme's accent colour while an exit node
  is in use and a grey crossed-out globe while none is; the tooltip says
  where. Both icons can be changed in Noctalia's settings for the tile
  (`[widget.exit-node] glyph_on` / `glyph_off`, e.g. `ghost` / `ghost-off`);
  the colours stay. It hides itself while
  Tailscale isn't installed or connected. It asks `gimbal-manager
  --exit-node status` every 5 s.
- **Left click** opens the panel: what's in use with **Turn off**, your own
  devices, then Mullvad's countries under their regions. **A country uses its
  fastest server**; the USA opens its states instead (each uses its own
  fastest server), with "Fastest anywhere in the USA" first (`gimbal-manager --exit-node fastest <code>` times a few
  servers there with `ping`; if none answers, the city nearest where
  Tailscale's suggestion puts you). The panel says what it picked.
- **Right click**, or **More choices…**, opens Gimbal Manager's Exit node
  list (`gimbal-manager --exit-nodes`) for a city or the local network
  setting.
