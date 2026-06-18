# micro_cluster

An interactive automotive micro-HMI for a **240×240 ST7789 SPI LCD**, rendered
by Flutter through the [ivi-homescreen](https://github.com/meta-flutter/ivi-homescreen)
software backend on a **Radxa Zero 3**.

It presents a single circular gauge with three pages — **Climate**, **Fan**, and
**Drive Mode** — driven entirely by the joystick and buttons on a Waveshare
1.3" LCD HAT. Every state change animates as a short eased tween so the display
stays smooth at the panel's ~51 fps ceiling.

## Hardware

| Component | Detail |
|-----------|--------|
| SBC       | Radxa Zero 3 |
| Display   | Waveshare 1.3" LCD HAT — 240×240 ST7789 over SPI |
| Input     | HAT joystick + KEY1/KEY2/KEY3, exposed as `gpio-keys` |
| Renderer  | ivi-homescreen software backend (no GPU compositor required) |

Joystick and button events arrive as `gpio-keys` and reach Flutter as
`HardwareKeyboard` events through the software backend's libinput seat. Because
an embedded view has no window-manager focus, input is handled on the global
`HardwareKeyboard` handler rather than a focus-routed one.

### Prerequisite: board & panel setup (on-device only)

The app runs on a desktop host with no special setup — see
[Building & running](#building--running) — where the joystick and buttons map to
the arrow keys and A/B/C on your keyboard.

For the **Radxa Zero 3 + Waveshare HAT** target, bringing up the ST7789 SPI LCD
and the HAT's `gpio-keys` input is a prerequisite. Follow the device-tree, SPI,
and DRM/framebuffer setup documented here before deploying:

- [Radxa Zero 3 — ST7789 SPI LCD setup](https://github.com/jwinarske/drm-cxx/wiki/Radxa-Zero-3-ST7789-SPI-LCD)

## Controls

| Input | Key event | Action |
|-------|-----------|--------|
| Joystick Left / Right | `arrowLeft` / `arrowRight` | Switch page: Climate · Fan · Drive |
| Joystick Up / Down    | `arrowUp` / `arrowDown`    | Adjust the active value (auto-repeats when held) |
| Joystick Press        | `enter`                    | Power / standby |
| KEY1                  | `A`                        | Toggle RECIRC |
| KEY2                  | `B`                        | Toggle AUTO |
| KEY3                  | `C`                        | Toggle A/C |

### Pages

- **Climate** — temperature, 16.0–28.0 °C in 0.5° steps; accent lerps cool-blue → warm-amber with the value.
- **Fan** — speed level OFF, 1–7; teal accent.
- **Drive Mode** — ECO / COMFORT / SPORT, each with its own accent color.

## Building & running

This is a standard Flutter (Linux desktop / embedded) project.

```bash
flutter pub get
flutter run -d linux          # run on a desktop host for development
flutter build linux --release # build for deployment to the Radxa Zero 3
```

On-device, the release bundle is launched by ivi-homescreen against the ST7789
framebuffer rather than a desktop window manager.

## Project layout

- `lib/main.dart` — the entire app: input handling, page/value state, eased
  transitions, and the `GaugePainter` `CustomPainter` that draws the gauge.
- `linux/` — the Linux runner (GTK host used for desktop development builds).

## License

Copyright 2026 Joel Winarske

Licensed under the Apache License, Version 2.0. See the [LICENSE](LICENSE) file
for details.
