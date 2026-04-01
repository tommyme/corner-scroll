# corner-scroll

macOS background daemon that turns screen corners into scroll triggers for brightness and volume.

- **Bottom-left corner** + scroll → display brightness
- **Bottom-right corner** + scroll → system volume
- **Hold Option** while scrolling → fine-grained adjustment (1/4 step, same as Shift+Option+key)

Shows the native macOS HUD overlay on each adjustment.

## Install

```bash
brew install tommyme/tap/corner-scroll
brew services start corner-scroll
```

On first run, macOS will prompt for **Accessibility permission** — grant it in System Settings > Privacy & Security > Accessibility.

## Usage

Just move your mouse to a bottom corner and scroll. The daemon runs silently in the background.

| Action | Result |
|---|---|
| Bottom-left + scroll up | Brightness up |
| Bottom-left + scroll down | Brightness down |
| Bottom-right + scroll up | Volume up |
| Bottom-right + scroll down | Volume down |
| Option + any of the above | Fine-grained (1/4 step) |

## Manage

```bash
brew services stop corner-scroll    # stop
brew services restart corner-scroll # restart
brew services list                  # check status
```

Logs: `$(brew --prefix)/var/log/corner-scroll.log`

## Uninstall

```bash
brew services stop corner-scroll
brew uninstall corner-scroll
```

## License

MIT
