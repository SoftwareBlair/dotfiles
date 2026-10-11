# Styling

- Use `.zsh/colors.zsh` variables wherever shell code applies color or text
  styling. Add new RGB colors there using hex values and `color_rgb`; do not
  embed color escape sequences in callers.
- Setup prompts must use `.scripts/ui.sh` and its `UI_*` variables so `NO_COLOR`,
  dumb terminals and redirected output stay free of styling escape codes.
- Starship styles must reference named entries in `[palettes.dotfiles]`.
  Keep shared colors consistent with `.zsh/colors.zsh`. Custom shell commands
  must use the exported shell color variables.
- Theme JSON/YAML files are native palette definitions. Keep literal hex values
  in those definitions when the application's format requires them; do not add
  shell-variable syntax to formats that cannot expand it.
- Cursor movement and line-clearing escapes are terminal controls, not colors.
  Keep them confined to interactive output. Tests may contain literal escape
  sequences to verify rendering.
