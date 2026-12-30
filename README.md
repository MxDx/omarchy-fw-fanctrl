# Fan Control for Omarchy

Pick, compare and edit [fw-fanctrl](https://github.com/TamtamHero/fw-fanctrl)
fan curves on Framework laptops, with the temperature that drives them in the bar.

![The panel, and its expanded view](preview.png)

It works through fw-fanctrl and `framework_tool`, so it does not need the
kernel's `cros_ec` fan driver, which fails to load on some Framework laptops.

## Features

The bar shows the hottest sensor's temperature, in the theme's urgent color from
95 °C. That is the one fw-fanctrl follows; the panel shows the CPU beside it.

The panel opens as one short list of what the fans can do now:

- **Automatic** follows your defaults, plugged in or on battery.
- Any curve, which then holds until you choose another mode or restart.
- **Built-in control** hands the fans back to the laptop.
- **Full speed** for ten minutes, before a long build for example, then back.

**Expand** opens three pages:

- **Curves**: the same list beside a large graph. Hover the graph to read the fan
  speed at any temperature, or a curve to compare it. Edit a curve by dragging
  points, double-clicking to add one and right-clicking to remove one.
  **Reaction** sets how long a rise in temperature takes to speed the fans up.
  Name your curves, **Copy** one as text to share it, and **Paste a curve**
  someone sent you: it opens in the editor first.
- **Defaults**: the curve Automatic uses, and another for battery if you like.
  Also turns off the notifications sent when the CPU stays at 95 °C or more for
  a minute, or when fw-fanctrl stops responding.
- **History**: temperature and fan speed over the last ten minutes, to see
  whether a curve keeps the laptop cool or has the fans going up and down.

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

| Key | Panel | Editor |
| --- | --- | --- |
| Up / Down | Move through the list | Change the fan speed |
| Left / Right | Plugged in / On battery, in Defaults | Choose a point |
| Enter | Choose | Save |
| Esc | Close | Cancel |
| `e` | Expand / Compact | |
| `1` `2` `3` | Curves / Defaults / History | |
| `p` | Paste a curve | |
| `[` / `]` | | Lower or raise the temperature |
| `-` / `+` | | React more calmly or faster |

## What it changes

The plugin runs as your user and uses no network. It reads fw-fanctrl's status
from its socket in `/run/fw-fanctrl`, every ten seconds, or every two while the
panel is open. If that fails it runs the `fw-fanctrl` command instead, which it
also uses for every change. It reads the CPU temperature from `/sys/class/hwmon`,
and uses the clipboard when you press **Copy** or **Paste a curve**.

Saving or deleting a curve, and changing a default, ask the fw-fanctrl service to
update its own config, `/etc/fw-fanctrl/config.json`, after reloading it so that
edits made by hand are kept.

The first time you use **Full speed** it adds a curve called `full-speed-boost` to
that config, which the panel does not list. The end time is kept in
`~/.local/state/omarchy/fw-fanctrl-boost.json`. The panel ends the boost, so if
the shell is not running the fans stay at full speed until it is.

A default for battery uses fw-fanctrl's own `strategyOnDischarging` setting, so it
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
