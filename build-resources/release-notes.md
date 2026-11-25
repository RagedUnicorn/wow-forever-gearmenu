# Bug Fixes
* Fix engineering trinkets such as the Gnomish Net-o-Matic Projector and the Mechanical Dragonlings never showing up in the trinket menu or the gear bar: items with a "Use:" effect are now always listed, even when their quality is below the "Filter Item Quality" setting
* Fix items missing from the trinket menu and the gear bar right after logging in: items whose data the game had not loaded yet were skipped silently, they now show up as soon as the data arrives
