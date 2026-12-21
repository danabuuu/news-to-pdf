# Apple News → PDF

Save any Apple News article as a PDF with a single keyboard shortcut.

Press **Cmd+Shift+P** while reading an article in Apple News — the screen scrolls automatically from top to bottom, captures every frame, and stitches them into a PDF saved to your Mac.

---

## Install

```bash
curl -fsSL https://raw.githubusercontent.com/danabuuu/news-to-pdf/main/install.sh | bash
```

That's it. No Python packages, no Node, no Xcode.

**Requirements:** macOS 12+, an internet connection for the one-time install.

---

## How to use

1. Open **Apple News** and navigate to an article.
2. Press **Cmd + Shift + P**.
3. A notification says *"Capturing article — please wait…"* while the page scrolls.
4. When done, the PDF opens automatically in Preview.

PDFs are saved to:

```
~/Documents/News PDFs/news_article_YYYYMMDD_HHMMSS.pdf
```

---

## After installing

You must grant `skhd` two permissions — the installer opens System Settings for each automatically. If you missed either, follow the steps for your macOS version below.

> `skhd` lives at `/opt/homebrew/bin/skhd`, which is a Homebrew symlink. macOS records permissions against the **real binary path** (for example `/opt/homebrew/Cellar/skhd/0.3.9/bin/skhd`). If a picker asks for the binary, use:
>
> ```bash
> python3 -c 'import os; print(os.path.realpath("/opt/homebrew/bin/skhd"))'
> ```

### macOS 27.3 and later

macOS 27.3 split the old **Accessibility** permission. **Privacy & Security → Accessibility** is now only for Apple-designated assistive apps (screen readers, voice control, etc.) and has no `+` button. General apps and command-line tools like `skhd` go under **System & App Protection Override**.

1. Open **System Settings → Privacy & Security → System & App Protection Override**.
2. Click **+** and choose the real `skhd` binary (press **Cmd+Shift+G** in the picker and paste the path from above).
3. On the **Choose Apps for skhd to Control** screen, click **Override System Protections** (bottom left) — **not** the blue **Choose Apps** button. `skhd` needs whole-Mac control; a single-app grant lets `skhd` start but it will not receive global key presses.
4. Confirm the prompts, click **Allow System & App Protection Override**, and authenticate. A red warning badge next to the entry afterwards is expected.
5. If `skhd` was already added for single apps, remove it with **−** first and add it again. macOS will not switch an existing single-app grant to whole-Mac.
6. Grant screen capture in **System Settings → Privacy & Security → Screen & System Audio Recording** (called **Screen Recording** before macOS 15): click **+**, choose the same `skhd` binary, and enable it.
7. Restart `skhd` so it picks up the new grants:

   ```bash
   skhd --restart-service
   ```

Check `/tmp/skhd_$USER.err.log` if the hotkey still does nothing — you should not see `skhd: must be run with accessibility access!`.

### macOS 27.0 – 27.2

Add `skhd` under **System Settings → Privacy & Security → Device Control & Data Access** with **+**. Screen capture is under **Screen & System Audio Recording**.

### macOS up to 26

Add `skhd` under **System Settings → Privacy & Security → Accessibility** and **Screen & System Audio Recording** with **+**.

On macOS 26.1+, System Settings may hide path-based command-line entries after they're added. The permission can still be granted by dragging the real `skhd` binary from Finder into the list (or into the `+` file picker); the row simply won't show up. Restart `skhd` afterwards.

### Notes for all versions

- System Settings keys permissions to the resolved binary path. A `brew upgrade` or reinstall of `skhd` replaces the binary and its ad-hoc signature, so you must re-add it afterwards.
- `skhd` must be restarted after granting permissions: `skhd --restart-service`.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Nothing happens when pressing Cmd+Shift+P | Check `skhd` is running (`pgrep -x skhd`). On macOS 27.3+, make sure `skhd` is listed under **System & App Protection Override** with **Override System Protections** (whole-Mac control, not single apps), then run `skhd --restart-service` |
| Screenshots are black / PDF is blank | Check `skhd` is enabled under **Screen & System Audio Recording** (called Screen Recording before macOS 15) |
| "Could not read Apple News window bounds" | Make sure an article is open and the News window is in front |
| "PDF creation failed" | Check `/tmp/news_pdf.log` for details |
| Hotkey stopped working after reboot | Run `skhd --restart-service` in Terminal |
| Hotkey stopped working after `brew upgrade` | Re-grant permissions to `skhd` (the binary path/signature changed), then run `skhd --restart-service` |

---

## How it works

- **[skhd](https://github.com/koekeishiya/skhd)** listens for the hotkey, scoped only to Apple News so it never conflicts with other apps.
- **`news_to_pdf.sh`** reads the News window bounds, scrolls to the top, then repeatedly takes a screenshot and presses Page Down until two consecutive frames are identical (end of article).
- **`combine_pdf.py`** converts the PNG frames to JPEG via `sips` (built-in to macOS) and builds a multi-page PDF in pure Python — no pip installs needed.

---

## Uninstall

If you installed from a local clone:

```bash
./uninstall.sh
```

Or run the uninstaller directly without cloning:

```bash
curl -fsSL https://raw.githubusercontent.com/danabuuu/news-to-pdf/main/uninstall.sh | bash
```

This stops and removes the skhd service, uninstalls skhd via Homebrew, removes the capture scripts from `~/.local/bin/`, and strips the hotkey block from `~/.config/skhd/skhdrc`. Your saved PDFs in `~/Documents/News PDFs/` are not touched.
