# claude-dance 💃

A small pixel-art Claude pops up on your macOS screen and dances every time Claude Code finishes a reply.

It's a single Swift file hooked into Claude Code's `Stop` hook. When a reply ends, a transparent window slides in, Claude dances for a few seconds, and the window slides away. It never takes focus and clicks pass straight through it, so you can keep working.

<p align="center"><img src="docs/demo.gif" alt="Claude dancing on the macOS screen" width="416"></p>

## Features

- **Species**: dances are grouped by character (`default` Claude, `dragon` Claude, `swimming` Claude, ...). Pick one at install time and switch any time with `/dance`
- **11 dance styles**: `bounce`, `wiggle`, `spin`, `jump`, `windmill`, `drive` (Claude rides a car across the screen), `snowman` (Claude builds a snowman in a Santa hat), `dragon` (Claude flies in a black dragon costume and breathes fire), `roar` (the dragon Claude roars a pillar of fire), `xmas` (the dragon Claude in a Santa hat breathes snow to build a snowman), `swim` (Claude swims in goggles, switching between freestyle, backstroke, butterfly, breaststroke and kickboard)
- **7 screen positions**: top, top corners, bottom, bottom corners, or center
- **Custom speech bubble** text, or a random default phrase
- **Adjustable duration** from 1 to 60 seconds
- **Settings window**: pick every option above with a preview button, via `/dance settings`
- **Stays out of the way**: no Dock icon, no focus stealing, clicks go through the window, and it shows on every Space and over full-screen apps
- **Lightweight**: no dependencies, one Swift file, built locally with `swiftc`

## Requirements

- macOS
- Xcode Command Line Tools (`xcode-select --install`)
- [Claude Code](https://claude.com/claude-code)

## Installation

```bash
git clone https://github.com/<your-username>/claude-dance.git
cd claude-dance
bash install.sh
```

The install script:

1. Compiles `ClaudeDance.swift` into `~/.claude/claude-dance/ClaudeDance`
2. Backs up your `~/.claude/settings.json` to `settings.json.bak-dance`
3. Asks which species to use (when run in a terminal without `--species` or `--style`). Move with ↑↓ (or a number) and the highlighted species dances live on your screen as a preview; Enter picks it, `q` keeps the current one:

   ```
   🎭 Which Claude species should dance?
      ↑↓ move · Enter select · q cancel (the highlighted species dances on screen as a preview)
     0. all (random from every species)
   ▶ 1. default claude fan art [default]: bounce, wiggle, spin, jump, windmill, drive, snowman
     2. dragon claude fan art [dragon]: dragon, roar, xmas
   ```

4. Adds a `Stop` hook to `settings.json` (or updates the existing one)
5. Installs the `/dance` slash command to `~/.claude/commands/dance.md`
6. Plays a preview dance

Restart Claude Code afterward. Claude will dance at the end of every reply.

If you set `CLAUDE_CONFIG_DIR`, the script installs there instead of `~/.claude`.

## Options

Any options you pass to `install.sh` are saved into the hook, so every dance uses them:

```bash
bash install.sh "Done!" --style drive --position bottom-right --duration 6
```

| Option | Values | Default |
| --- | --- | --- |
| `[message]` (first argument) | Any text for the speech bubble | A random built-in phrase |
| `--species` | `default` `dragon` `swimming` `all` | Chosen from the menu (`all` if skipped) |
| `--style` | `bounce` `wiggle` `spin` `jump` `windmill` `drive` `snowman` `dragon` `roar` `xmas` `swim` | Random every time |
| `--position` | `top` `top-left` `top-right` `bottom` `bottom-left` `bottom-right` `center` | `top` |
| `--duration` | Seconds, from `1` to `60` | `10` |

To change the options, run `install.sh` again with the new ones. It rebuilds the binary and replaces the hook. Run it with no options to go back to the defaults. Or use the [settings window](#settings-window), which needs no reinstall.

## Switching species

The species is saved in `~/.claude/claude-dance/species`, not in the hook, so a change applies from the next reply without restarting Claude Code.

- In Claude Code: `/dance` shows the list, `/dance preview dragon` plays it on screen for 6 seconds, `/dance dragon` or `/dance 2` switches, `/dance all` goes back to random
- In a terminal: `~/.claude/claude-dance/ClaudeDance species` opens the preview menu, `... species preview <name>` plays one, or pass the name/number directly to switch

`--style` in the hook pins a single dance and overrides the species.

## Settings window

Run `/dance settings` in Claude Code, or `~/.claude/claude-dance/ClaudeDance settings` in a terminal, to open a small window. It lets you pick the species, style, position, duration and speech bubble text. **Preview** plays the dance with the current picks, and **Save** applies them from the next reply without restarting Claude Code.

The picks are saved in `~/.claude/claude-dance/options` (and the species in `species`). Options passed to `install.sh` are saved in the hook and take priority over the window, so install with no options if you want to manage everything from the window.

You can also run the binary directly to try a style:

```bash
~/.claude/claude-dance/ClaudeDance "Hello" --style snowman --position center
```

## How it works

`install.sh` adds this entry to `~/.claude/settings.json`:

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "nohup ~/.claude/claude-dance/ClaudeDance >/dev/null 2>&1 &",
            "timeout": 5
          }
        ]
      }
    ]
  }
}
```

The binary starts in the background, so the hook returns right away and never slows Claude Code down. It draws everything with Core Graphics in a borderless, transparent, click-through window, then quits by itself when the dance ends.

## Uninstall

1. Remove the `ClaudeDance` entry from `hooks.Stop` in `~/.claude/settings.json`, or restore the backup at `~/.claude/settings.json.bak-dance`
2. Delete the install folder and the slash command:

   ```bash
   rm -rf ~/.claude/claude-dance ~/.claude/commands/dance.md
   ```

## Contributing

Issues and pull requests are welcome. New dance styles are especially welcome: add a case to `DanceStyle`, its movement in `DanceView.draw`, and its species in `DanceStyle.species`. For a new species, add a case and `label` to `Species`; it shows up in the install menu and `/dance` automatically. `install.sh` reads the style names from `DanceStyle`, so nothing else needs updating.

## License

<!-- TODO: choose a license (e.g. MIT) and add a LICENSE file -->

---

This is an unofficial fan project and is not affiliated with or endorsed by Anthropic.
