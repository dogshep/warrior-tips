# Warrior Tips (in-game addon)

A small WoW Forever addon that gives quiet, opt-in tips while you play a warrior, and a short report card window after boss fights that says what to do better next time.

## Install

Copy the `WarriorTips` folder into the `Interface\AddOns` folder of your WoW Forever install (where your other Forever addons are) and restart the game or `/reload`. The toc uses interface `16001`; check yours with `/dump select(4, GetBuildInfo())`.

## First run: the probe

WoW Forever uses retail Midnight's addon restrictions. Addons cannot read the combat log at all, and in combat many values (rage, buffs, cooldowns, health) can be "secret": an addon can show them but its code cannot compare them. Which ones are secret is decided by the game per spell and per power type.

Type `/wtips probe`, then hit a target dummy or a mob for 5+ seconds. When combat ends a window opens with what was readable in combat, already selected so Ctrl+C copies it (debug lines from that fight are added to it). It is also saved to `WTF\Account\<account>\<realm>\<character>\SavedVariables\WarriorTips.lua`. Paste that back so the tips can be tuned to what Forever actually allows.

## Tips

What Forever lets addons read in combat (probe run on 2026-11-27): spell usability, target classification and the spell id of your own casts are readable; rage, health, cooldowns and buffs are secret. The tips are built around that:

| Tip | Setting | How it knows |
| --- | --- | --- |
| "Execute phase" when Execute becomes usable on a boss or elite, with Recklessness / Death Wish if they're ready on a boss | `execute` (on) | Spell usability |
| "Boss pull: Death Wish ready" (it lists whichever of Death Wish and Blood Fury are ready) when a boss encounter starts or you target a skull-level boss, and "Death Wish is ready again" mid boss fight | `cooldowns` (on) | A clean cooldown read just before combat restrictions switch on, plus your own casts and the cooldown length (learned from out-of-combat reads, so talents count) |
| "Rage capped: Heroic Strike" line under the tips while rage is at the cap | `rage` (on) | Rage is secret, so the game colors this line from your rage through a color curve: it is invisible below the cap and gold at or above it. Display only, so it is not counted in the report |
| "Battle Shout drops in 5s" / "Battle Shout is down" | `shout` (on) | The buff's time left before the pull, plus your own Battle Shout casts |
| "Overpower!" / "Revenge!" when they light up | `reactive` (off) | Spell usability |
| Overpower dot, in any stance: a bigger gold dot with a pulsing halo and the seconds left, for 5s after your target dodges (orange in the last 1.5s) | `overpower` (off) | The target's dodge events (the game's own usable check says no outside Battle Stance). In Battle Stance the usable check wins when readable |
| Red "Get in melee" above the tips while in combat out of melee range | `melee` (off) | Melee ability range check |
| Sunder Armor dot with the stack count: yellow under 5 stacks or in the last 5s, red when missing, hidden at 5 stacks | `sunder` (off) | Your own Sunder casts on the boss target: each adds a stack and restarts the 30s timer |
| Demoralizing Shout dot: yellow in the last 3s, red missing, hidden while up | `demo` (off) | Your own Demoralizing Shout casts with a boss targeted (30s) |
| Thunder Clap dot: yellow in the last 3s, red missing, hidden while up | `thunder` (off) | Your own Thunder Clap casts with a boss targeted (30s at level 58+, shorter at lower ranks) |

The debuff dots are round spell icons in a row under the tips (they move with them), one for each of the three you turn on. A dot shows only when its debuff needs attention (yellow or red) and hides while the debuff is fully up; the other dots close the gap. They show only in combat while you have a boss targeted (any attackable target in debug mode, for testing on trash or a dummy), and are off by default because in a raid the tank often keeps them up. Target debuffs are expected to be hidden in combat like your own buffs, so they count only your own casts: a dodged or parried Sunder still counts as a stack, and another warrior's Sunders are not seen. If the probe shows "Target debuff (Sunder Armor): readable", the live debuff is used instead, which does see other players' debuffs, and a rogue's Expose Armor counts as Sunder and a druid's Demoralizing Roar as Demo Shout (they don't stack and are as strong). The probe also says whether other group members' cast events are readable, which would let the addon track those from their casts instead.

The Overpower dot sits at the end of the same row and shows on any target, not just bosses. Overpower opens for 5 seconds when your target dodges, but outside Battle Stance the game says it isn't usable, so the dot watches the target's dodges instead. That event doesn't say whose attack was dodged, so in a group another player's dodged attack lights it too (attacks from behind can't be dodged, so this mostly happens with others in front of the target). Casting Overpower, changing target or the 5 seconds running out clears it, and in Battle Stance the game's usable check overrides it when readable. The probe lines "Target dodge events" and "Overpower usable outside Battle Stance" say whether this works on Forever.

A tip whose data is hidden stays quiet; nothing errors. There are at least 4 seconds between any two tips and each tip has its own repeat cooldown.

After a boss fight (or every fight over 15 s with `/wtips report all`) the report card window shows fight length, DPS and your top damage sources from Blizzard's damage meter, how many Executes you cast in the Execute phase, Bloodthirst / Mortal Strike / Whirlwind casts against how many were possible, whether Death Wish / Recklessness were ready and unused, Battle Shout downtime, and on bosses the uptime of Sunder Armor, Demoralizing Shout and Thunder Clap for each of those dots you turned on. Drag the card anywhere; it reopens there, also after a /reload. Cooldown use is only judged on bosses, because on dungeon trash the group's pace decides whether cooldowns are back.

## Options window

Type `/wtips` (or open Esc > Options > AddOns > Warrior Tips) for the options window. It has every setting: tips on or off one by one, sound, when to print the report card, debug mode, text size, the size of the "Get in melee" line and of the debuff dots, rage cap, tip and rage line colors (click a swatch for the color picker), plus buttons to move the tips, show a test tip and run the probe. The slash commands below do the same things, and the window updates when you use them.

## Commands

```
/wtips                     open the options window
/wtips help                list the commands
/wtips on | off            all live tips on or off
/wtips tip <name> on|off   execute, cooldowns, rage, shout, reactive, overpower,
                           melee, sunder, demo, thunder
/wtips report boss|all|off when to print the report card (all = every fight over 15 s)
/wtips ragecap <n>         rage that counts as capping (default 80)
/wtips size <10-40>        tip text size (default 18; the rage line is 80% of it)
/wtips meleesize <10-60>   "Get in melee" line size (default 18)
/wtips dotsize <16-80>     debuff dot size in pixels (default 27)
/wtips color [color]       tip color: gold, white, red, orange, yellow, green, cyan,
                           blue, purple, pink or a hex code like ff8800; no value opens
                           the color picker
/wtips ragecolor [color]   same, for the rage capped line
/wtips sound on|off        raid warning sound with each tip
/wtips unlock | lock       move the tip text
/wtips test                show a sample tip
/wtips probe               check what Forever lets addons read in combat
/wtips debug on|off        testing: full report card after every fight, even short
                           trash; every number the addon saw and any Lua errors go
                           to the debug log;
                           the Sunder / Demo Shout / Thunder Clap dots show on any mob
/wtips log                 the debug log, in a window ready to copy
/wtips status
```

The addon never writes to the chat window: on Forever, addon lines in chat taint the chat history, and clicking a hidden message there (a censored whisper) then errors. Replies to commands show in the addon's own message panel just above the chat window, styled like chat and fading out after 30 seconds. It is not a chat tab, so it can't taint chat.

Settings are per character. Spell names are matched in English, so a non-English client needs the names in `Core.lua` translated.

## Testing offline

`lua5.1 tests/run.lua` runs the addon against a mocked Forever API through a boss fight and prints the tips and the report card. `lua5.1 tests/run.lua secret` does the same with what the probe found on Forever: rage, health and cooldowns secret in combat, buffs coming back empty, own casts readable.

## Releasing

Pushing a version tag publishes to CurseForge (project 1835826) and GitHub releases. The Release workflow runs the tests, checks the tag against `## Version` in both toc files, builds the zip and uploads it. Tags must be pushed from your own clone.

- Beta: set `## Version: 0.7.0` in both tocs, commit, push, then `git tag v0.7.0-beta1 && git push origin v0.7.0-beta1` (then `-beta2`, ...). Use `-alpha1` for an alpha.
- Release: `git tag v0.7.0 && git push origin v0.7.0`, with no toc change.

Any other tag suffix is refused. Uploading needs the `CF_API_KEY` repo secret.
