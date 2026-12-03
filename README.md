# FlightNotify

A **World of Warcraft: Forever** addon (interface 16001; also loads on Classic Era / Anniversary) that pops up
custom notifications when you take a flight path. It's built for things like posture checks,
hydration reminders and eye breaks, the stuff you should be doing while your gryphon flies.

## Install

Copy the `FlightNotify` folder into the `Interface/AddOns/` folder of your WoW Forever install
(the same place your other Forever addons live), then restart the game.
If the addon shows as "out of date", tick **Load out of date AddOns** on the character-select AddOns screen.

## Using it

Type **`/fn`** to open the settings window. You can also open it from
*Options → AddOns → FlightNotify*.

### Notifications

Each notification has:

| Setting | Meaning |
|---|---|
| Name / Title / Message | What's displayed. The message supports placeholders: `{player}` `{dest}` `{origin}` `{zone}` `{time}` `{flights}` |
| Delay (s) | Seconds after takeoff before it appears |
| Repeat every (s) / Max repeats | Show it again every N seconds until you land (e.g. a posture check every 60s on long flights) |
| Chance % | Used by the *Set probability* mode |
| Weight | Used by the *Random* mode |
| Duration (s) | How long the popup stays. `0` = stays until you click it |
| Show as | Popup box, raid-warning text, and/or a chat line, plus a sound and color |

The addon ships with four examples: **Posture Check**, **Hydrate**, **Eye Break** (20-20-20), and
**Wrist Stretch** (raid only).

### Selection mode (which notifications appear on a flight)

| Mode | Behaviour |
|---|---|
| All eligible | Every notification whose conditions pass is shown |
| Random (weighted) | One eligible notification, picked at random by weight |
| Set probability | Each eligible notification rolls its own Chance % independently (zero, one or several can show) |
| Cycle | One per flight, going through the list in order |
| Custom sequence | Follows your list of IDs, e.g. `1, 2, 1, 3`, one step per flight. Options: **Loop**, **Skip ineligible steps** |

**Flight chance %** is checked before any mode: it's the chance that a flight shows anything at all.

### Conditions (per notification)

A notification is only eligible when all of its conditions pass:

- **Group**: any, solo only, in party or raid, in party (not raid), in raid, not in raid
- **Time window**: e.g. `22:00` to `06:00` (windows that cross midnight work), using local or realm time
- **Days of week**
- **Level range**
- **Destination / origin contains**: comma-separated words matched against the flight-master names

The list shows a green / red / grey dot for eligible right now / blocked / disabled, and the
editor tells you which condition is blocking.

### Slash commands

```
/fn                      open settings
/fn on | off             enable / disable
/fn mode <all|random|probability|cycle|sequence>
/fn seq 1,2,1,3          set the custom sequence
/fn chance 75            chance a flight shows anything
/fn list                 list notifications + eligibility right now
/fn test [id]            preview a notification
/fn sim                  simulate a takeoff with your current settings
/fn unlock | lock        move the popup position
/fn reset                restore defaults
```

Settings are saved account-wide (`FlightNotifyDB`). The cycle/sequence position and the flight
counter are saved per character (`FlightNotifyCharDB`).
