# TeddiGatherer

A very lite gathering addon for World of Warcraft: Forever.

## TL;DR:
I got annoyed with how many bloated gathering addons that seemed to have been made, with a distinct lack of actual ux consideration and instead add in mindless bloat and weird menus. 
This is a straight up gatherer tracker that aims to be as efficient as possible.

## Features:

- Minimal icons on minimap for node locations.
- Node recording & tracking on map and minimap. 
- Checkmark on the map to highlight a recently gathered node.
- Breadcrumb trail on the map for tracking where you've been.
- Tracked icons on the minimap will fade as you run past them.
- Layer support: Swap layer, reset the fading of passed nodes & breadcrumbing.
- Node cluster grouping: On the map, nodes that are clustered together will be visually grouped for easier identification including a number.
- When dead or tracking is disabled, breadcrumbing / node fading will pause.
- Reduced frequency updating when in instances.

### Commands:

| Command | What it does |
|---|---|
| `/tg` or `/tg help` | Show the command list in chat. |
| `/tg all` | Show all gathering pins. |
| `/tg mining` | Show mining pins only. |
| `/tg herbalism` | Show herb pins only. |
| `/tg minimap` | Toggle minimap pins. |
| `/tg world` | Toggle world map pins. |
| `/tg clusters` | Toggle world map pin clustering. |
| `/tg trail` | Toggle breadcrumbs. |
| `/tg trail <1–30>` | Set how many minutes of breadcrumbs to show. Default is 7. |
| `/tg opacity <10–100>` | Set pin opacity as a percentage. |
| `/tg recent <0–60>` | Set how many minutes recently passed pins stay gray. Use `0` to turn fading off. |
| `/tg mined <0–60>` | Set how many minutes amber mining checkmarks stay visible. Use `0` to hide them. |
| `/tg import` | Import saved node locations from Gatherer. Gatherer must be loaded for that login. |
| `/tg status` | Show saved node, visible pin, and breadcrumb counts. |