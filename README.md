# Elden Ring Death Counter

A small Windows PowerShell script that reads your death count from a running Elden Ring game and writes it to a text file, `deaths.txt`. OBS shows that file on stream and updates it automatically whenever you die.

The script finds the value by searching the game's code for a byte pattern, so it should keep working after most game patches. It works on game version 1.17.2.

## Requirement: Easy Anti-Cheat must be off

The script reads the game's memory. Windows blocks this while Easy Anti-Cheat is running, and reading game memory while it runs could put your account at risk. Start the game without EAC, for example:

- through a ME3 (Mod Engine 3) profile, or
- by running `eldenring.exe` from the game folder directly. This needs a `steam_appid.txt` file containing `1245620` in the same folder.

If you start the game from Steam with EAC, the script prints an error and reads nothing.

## Usage

1. Put `DeathCounter.ps1` and `Start Death Counter.cmd` in the same folder.
2. Double-click `Start Death Counter.cmd`. A console window opens and waits for the game.
3. Start Elden Ring without EAC and load your character. The script writes the count to `deaths.txt` next to the script, for example `☠ 15`.

Keep the console window open while you play. When the game closes, the script waits for it to start again.

### Options

You can pass options to the launcher from a terminal, or run the script directly:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\DeathCounter.ps1 -Prefix "Deaths: " -Interval 1000
```

| Option      | Default                         | Description                                                            |
| ----------- | ------------------------------- | ---------------------------------------------------------------------- |
| `-Prefix`   | `☠ ` (skull and a space)        | Text written before the number. Use `-Prefix ""` for the number alone. |
| `-Interval` | `500`                           | How often the game is checked, in milliseconds.                        |
| `-OutFile`  | `deaths.txt` next to the script | Path of the output file.                                               |

## Showing the counter in OBS

1. In the **Sources** panel, click **+** and choose **Text (GDI+)**.
2. In the source properties, tick **Read from file** and pick the `deaths.txt` file next to the script.
3. Choose a font, size and color. The skull symbol needs a font that contains it, such as **Segoe UI Symbol**. Otherwise Windows uses a fallback font, and the skull ends up the wrong size or position.
4. Click **OK** and place the source on your scene.

OBS reloads the file whenever it changes, so the counter updates on its own.

### Tips

- **Keep the counter anchored in a corner.** Right-click the source, choose **Transform > Edit Transform**, and set **Positional Alignment** to match the corner, for example _Top Right_. As the number gains digits, the text then grows away from the edge instead of off the screen.
