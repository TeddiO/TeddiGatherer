# TeddiGatherer

A very lite gathering addon for World of Warcraft: Forever.

## TL;DR:
I got annoyed with how many bloated gathering addons that seemed to have been made, with a distinct lack of actual ux consideration and instead add in mindless bloat and weird menus. 
This is a straight up gatherer tracker that aims to be as efficient as possible.

## Features:

- Minimal icons on minimap for node locations.
- Node recording & tracking on map and minimap. 
- Untapped pins are shown in purple if you've clicked them, but were unable to gather them (typically due to skill requirements).
- Checkmark on the map to highlight a recently gathered node.
- Breadcrumb trail on zone maps for tracking where you've been.
- Tracked icons on the minimap will fade as you run past them.
- Layer support: Swap layer, reset the fading of passed nodes & breadcrumbing.
- Node cluster grouping: On the map, nodes that are clustered together will be visually grouped for easier identification including a number.
- Continent and zone stats for herbs, ores & bonus drops.
- Versioned import/export strings for sharing all saved locations or selected continents and zones, with optional gathering statistics.
- When dead or tracking is disabled, breadcrumbing / node fading will pause.
- Reduced frequency updating when in instances.

#### Where fishing pools?
Couldn't seem to get their positions working reliably (I couldn't get their co-ords) and basing it off the player position seems error prone, so I've not included it for the time being. 

### Commands:

| Command | What it does |
|---|---|
| `/tg` or `/tg help` | Show the command list in chat. |
| `/tg all` | Show all gathering pins. |
| `/tg mining` | Show mining pins only. |
| `/tg herbalism` | Show herb pins only. |
| `/tg map auto` | Filter world map pins by learned professions. |
| `/tg map all` | Show all gathering pins on the world map. |
| `/tg map mining` | Show mining pins only on the world map. |
| `/tg map herbalism` | Show herb pins only on the world map. |
| `/tg map bonus` | Toggle continent bonus-drop icons. |
| `/tg map alpha <0–100>` | Set unhighlighted continent icon opacity. Default is 25%. |
| `/tg minimap` | Toggle minimap pins. |
| `/tg minimap auto` | Filter minimap pins by learned professions. |
| `/tg minimap all` | Show all gathering pins on the minimap. |
| `/tg minimap mining` | Show mining pins only on the minimap. |
| `/tg minimap herbalism` | Show herb pins only on the minimap. |
| `/tg minimap chests` | Toggle chest pins on the minimap. |
| `/tg world` | Toggle world map pins. |
| `/tg continent` | Toggle continent resource icons. |
| `/tg zone` | Toggle zone map pins. |
| `/tg zone stats` | Toggle primary resource stats on zone maps. |
| `/tg zone bonus` | Toggle bonus-drop stats on zone maps. |
| `/tg clusters` | Toggle world map pin clustering. |
| `/tg trail` | Toggle breadcrumbs. |
| `/tg trail <1–30>` | Set how many minutes of breadcrumbs to show. Default is 7. |
| `/tg opacity <10–100>` | Set pin opacity as a percentage. |
| `/tg recent <0–60>` | Set how many minutes recently passed pins stay gray. Use `0` to turn fading off. |
| `/tg mined <0–60>` | Set how many minutes amber mining checkmarks stay visible. Use `0` to hide them. |
| `/tg import` | Paste a TeddiGatherer export string and preview new, updated and duplicate locations before importing. |
| `/tg export` | Export all saved locations or select specific continents and zones. Optionally include gathering statistics. |
| `/tg status` | Show saved node, visible pin, and breadcrumb counts. |
| `/tg debug` | Toggle debug messages until reload or logout. |
