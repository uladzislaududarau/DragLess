# DragLess

**Type `SC` and your agent opens the screenshot you just took.** A skill for Claude Code and Codex on macOS.

[Читать на русском](README.ru.md)

```text
SC the button is cut off on mobile
```

That's the whole message. The agent opens your latest screenshot and gets to work on the button.

When you build an interface with an agent, every round goes the same way: take a screenshot, wait for the file, find it on the Desktop, drag it into the chat. This skill replaces everything after the first step with two letters.

## How much time it saves

Attaching one screenshot by hand takes about 10 seconds. That sounds like nothing until you count a year of 250 working days:

| Screenshots a day | Saved in a year |
|---|---|
| 10 | about 7 hours |
| 30 | about 21 hours, or two and a half working days |
| 50 | about 35 hours, more than four working days |

To get your own number, multiply your screenshots a day by 0.7. That's the hours per year.

## What to type

| Message | What opens |
|---|---|
| `SC` | the latest screenshot |
| `SC3` or `sc 3` | the last three |
| `SC25` | the last 25. Any number works |
| `/sc 3` in Claude Code, `$sc 3` in Codex | the last three, with the skill called by name |

Put `SC` anywhere in the message, in any letter case. If you forgot to switch from the Russian keyboard layout, `ыс3` works too.

Screenshots are counted in the order you took them, so you can write `SC2 the first is before, the second is after`. With no text next to `SC`, the agent works out what you want from the conversation.

There is no upper limit, but every picture takes up room in the model's context, so ask for as many as the task needs.

## Install

With Node.js 22.20 or later:

```sh
npx skills add uladzislaududarau/DragLess --skill sc -g -a claude-code -a codex
```

Without Node.js:

```sh
git clone https://github.com/uladzislaududarau/DragLess.git
mkdir -p ~/.claude/skills ~/.agents/skills
cp -R DragLess/skills/sc ~/.claude/skills/   # Claude Code
cp -R DragLess/skills/sc ~/.agents/skills/   # Codex
```

You also need `python3`. If your Mac doesn't have it, run `xcode-select --install`.

Start a new chat, take a screenshot and type `SC`. Claude Code may ask once whether it can use the skill.

## How it works

When you send the message, a short Python script with no dependencies runs on your Mac.

1. It checks whether the screenshot thumbnail is still in the corner of the screen. macOS writes the file about six seconds after the shot, and an agent that doesn't wait would open the previous one.
2. It takes the screenshot folder from your macOS settings.
3. It picks the files that macOS itself has marked as screenshots. Renamed files are found, the system language doesn't matter, and ordinary pictures and screen recordings are left out.
4. It gives the agent a list, newest first, and the agent opens as many as you asked for. HEIC and TIFF are converted to JPEG on the way.

## If your screenshots aren't on the Desktop

The skill finds the folder by itself, but Claude Code will ask for permission to read it. To allow it for good, add the folder to `~/.claude/settings.json`:

```json
{
  "permissions": {
    "allow": ["Read(~/Pictures/Screenshots/**)"]
  }
}
```

## If Codex ignores a plain `SC`

Type `$sc 3`. Since version 0.176 Codex shows the model only the names of skills, without their descriptions, so it can miss `SC` inside a sentence. To bring the descriptions back, add this to `~/.codex/config.toml` and restart Codex:

```toml
[features]
omit_skill_descriptions = false
```

## What it can't do

- It works on macOS only.
- It doesn't see screenshots copied to the clipboard (the shortcuts with Control), because there is no file to open.
- Screenshots from other apps are found only if the app saves them to the same folder with the same macOS mark.
- Over SSH it looks at the remote machine, not at the Mac in front of you.

## Privacy

The script never goes online. The screenshots your agent opens do go to the model, exactly as if you had attached them by hand, so before typing `SC5` remember what was in the last five.

In Claude Code the skill lets itself do three things without asking: run its own script, read `~/.cache/dragless` and read your Desktop. The cache folder holds links to the screenshots from the last list (ten, or more if you asked for more), plus JPEG copies of the ones in HEIC or TIFF.

## Uninstall

```sh
npx skills remove sc -g
rm -rf ~/.cache/dragless
```

If you installed it by hand, delete `~/.claude/skills/sc` and `~/.agents/skills/sc`.

## License

[MIT](LICENSE)
