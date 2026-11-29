# Debuff Anchor

Blizzard sizes the Buff Frame for every buff it could show, so debuffs placed next to it sit a whole box away when you only have a few buffs up. Debuff Anchor keeps them right against the buffs you actually have, and they move as the rows grow.

Pick the side in Edit Mode: select the Debuff Frame and a panel under its settings lets you choose Above, Below, Left, Right or Off, with a spacing slider.

- `/dba above` (or `below`, `left`, `right`, `off`) sets the side
- `/dba diag` prints what it sees, for bug reports

It doesn't hook any Blizzard code, so it can't taint the buff frames or Edit Mode.

GPL-3.0.
