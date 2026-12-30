# Fan Control for Omarchy

Pick, compare and edit [fw-fanctrl](https://github.com/TamtamHero/fw-fanctrl)
fan curves on Framework laptops, with the temperature that drives them in the bar.

![The panel, and the curve editor](preview.png)

It works through fw-fanctrl and `framework_tool`, so it does not need the
kernel's `cros_ec` fan driver, which fails to load on some Framework laptops.

## Features

- The hottest sensor's temperature in the bar, in the theme's urgent color from
  95 °C. That is the one fw-fanctrl follows; the panel shows the CPU beside it.
- The current curve with a live marker. Hover the graph to read the fan speed at
  any temperature, or hover another curve to compare it.
- **History**: the temperature and fan speed over the last ten minutes, to see
  whether a curve keeps the laptop cool or has the fans going up and down.
- **Switch with power**: one curve when plugged in, another on battery.
- **Full speed** for ten minutes, before a long build for example, then back to
  what was running.
- Click a curve to use it, or **Make default** to keep it after a restart.
- **Edit curve**: drag points, double-click to add one, right-click to remove one.
  **Reaction** sets how long a rise in temperature takes to speed the fans up.
- Name your curves, **Copy** one as text to share it, and **Paste a curve** someone
  sent you. A pasted curve opens in the editor first.
- A notification when the CPU stays at 95 °C or more for a minute, or when
  fw-fanctrl stops responding.
- A switch between fw-fanctrl and the laptop's built-in fan control.

Editing one of fw-fanctrl's own curves saves a copy, such as `medium-custom`.
Curves drawn or pasted here never slow down as the laptop gets hotter, and always reach full
speed by 90 °C.

## Requirements

- Omarchy 4 or later
- A Framework laptop supported by fw-fanctrl
- [fw-fanctrl](https://github.com/TamtamHero/fw-fanctrl) 1.1 or later, running
  as a service, and `wl-clipboard`, which Omarchy includes. On Omarchy: `omarchy pkg aur add fw-fanctrl`, then enable the
  `fw-fanctrl` service.

Do not run another fan controller alongside it.

## Install

```bash
omarchy plugin add https://github.com/MxDx/omarchy-fw-fanctrl
omarchy plugin enable io.github.mxdx.fw-fanctrl
```

## Remove

```bash
omarchy plugin remove io.github.mxdx.fw-fanctrl
```

fw-fanctrl and the curves you saved stay as they are.

## Keys

| Key | List | Editor |
| --- | --- | --- |
| Up / Down | Move between curves | Change the fan speed |
| Left / Right | Plugged in / On battery | Choose a point |
| `t` | Curve / History | |
| `p` | Paste a curve | |
| `[` / `]` | | Lower or raise the temperature |
| `-` / `+` | | React more calmly or faster |
| Enter | Use the curve | Save |
| Esc | Close | Cancel |

## Settings

Turn the notifications off with:

```bash
omarchy bar set io.github.mxdx.fw-fanctrl alerts false --json
```

## What it changes

The plugin runs as your user and uses no network. It runs the `fw-fanctrl`
command, reads the CPU temperature from `/sys/class/hwmon`, and uses the
clipboard when you press **Copy** or **Paste a curve**. Saving or deleting a curve, making one the default, and switching with
power ask the fw-fanctrl service to update its own config,
`/etc/fw-fanctrl/config.json`, after reloading it so that edits made by hand
are kept.

The first time you use **Full speed** it adds a curve called `full-speed-boost` to
that config, which the panel does not list. The end time is kept in
`~/.local/state/omarchy/fw-fanctrl-boost.json`. The panel ends the boost, so if
the shell is not running the fans stay at full speed until it is.

Switching with power uses fw-fanctrl's own `strategyOnDischarging` setting, so it
keeps working when the shell is not running.

fw-fanctrl accepts at most 4 KB of config at a time, which leaves room for
about ten extra curves.

## Development

```bash
tests/run    # needs node and qmltestrunner; never touches the fans
omarchy plugin validate .
```

## License

MIT
