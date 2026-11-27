# Ides of March

A roguelite where **you** are Caesar: roll dice, play Techniques, manage your
Fatigue, and stab back the conspiracy. Combat prototype stage — the story,
map, and event layers come after the loop feels good.

Think Balatro (dice hands) x Slay the Spire (run structure, intents, card
rewards), set in a slightly-too-confident version of ancient Rome.

**Engine: Godot 4** (built and validated on 4.7.2, syntax is 4.3-compatible).

## Why Godot (and not the alternatives)

| Engine | Verdict |
| --- | --- |
| **Godot 4** | Best fit. Free, tiny, instant boot, 2D + Control nodes are first-class (cards/dice/shop UI is 90% of this game), GDScript iteration speed is unmatched for solo dev. Proven in the genre (Brotato, Backpack Hero, Dome Keeper). |
| Unity | The main alternative — only worth it for your existing familiarity. Heavier for UI-glue 2D work, licensing account hassle. |
| GameMaker | Great 2D, but UI-heavy card layouts mean lots of hand-rolled glue. Deltarune proves it's possible, not that it's pleasant for this. |
| Ren'Py | Dating sims only. Out. |

Fun calibration point: Balatro is built on LÖVE, a tiny Lua framework. The
combat loop matters far more than the engine; Godot just makes the loop
cheapest to build.

## Running it

1. Download Godot 4.3+ (validated on 4.7.2) from https://godotengine.org —
   the portable `.exe` works with no install.
2. Open this folder (`project.godot`) in Godot.
3. Press **F5**.

A portable copy used to validate this project lives at
`C:\Users\Hecheng\AppData\Local\Temp\opencode\godot\Godot_v4.7.2-stable_win64.exe`
(temp dir — grab a permanent copy from godotengine.org).

### CLI checks (no editor needed)

```powershell
godot --headless --path . --quit-after 5          # boots the game, catches script errors
godot --headless --path . -s res://tests/sim.gd  # balance sim, see below
```

## The prototype loop

The game now runs in the **intended portrait UI** (designed natively at
540×960 so text renders 1:1; the window is resizable and F11 toggles
fullscreen — the whole interface scales with the window):

- **Top bar** — player HP + settings.
- **Fatigue meter** — level, cards played, progress bar (thresholds 5/8/12).
- **Battlefield** — enemy panel (intent, procedural pixel-art sprite, HP bar,
  statuses) above a **3D dice field**: real tumbling dice you tap to lock.
- **Technique rail** (right) — your hand; each card shows its dice requirement
  as mini die faces (gold `A`/`B` = any matching pair, numbered = exact faces).
  Tap to play, right-tap for details.
- **Wooden strip** — locked dice chips (tap to unlock) + backpack.
- **Action row** — deck counter (tap = pile view) / big REROLL button (becomes
  END TURN when rerolls run out) / red reroll counter (tap = forfeit rerolls).
- **Rapid Arts** (bottom) — support cards with no dice requirement; **drag one
  up** out of the hand to play it.

Each turn: dice roll themselves → lock/reroll (×2) → play techniques and/or
rapid arts in any order → END TURN → enemy acts on its telegraphed intent.
Between fights: pick 1 of 3 Technique rewards. HP persists (+10 heal between).
Three fights, ending with Cassius.

### Rapid Arts (new)

Separate 3-card hand, refilled each turn from a 6-card pool (`data/rapid_arts.json`):
no dice requirement, but each adds its **cost** in fatigue, and some are
**Exhaust**ed for the rest of the battle — the first real use of that keyword.
Effects reuse the technique vocabulary plus `free_reroll` (Divine Hand).

## Fatigue (the anti-pair-spam lever)

Every card played adds Fatigue for the rest of the battle:

| Level | After N cards | Effect |
| --- | --- | --- |
| 1 | 5 | damage dealt halved |
| 2 | 8 | + damage taken increased by 50% |
| 3 | 12 | cannot play cards |

**Rest rule:** end a turn having played *no* cards and Fatigue resets to 0.

This gives the game its tempo: pair builds alternate big turns with breather
turns (skill = managing the rhythm), while heavy builds cruise under the
thresholds and only rest occasionally — matching the design goal that heavy
builds "ought to have more room for error."

### Balance snapshot (headless sim, 300 runs/strategy)

| Strategy | Win rate | Died to boss | Avg turns/battle |
| --- | --- | --- | --- |
| `pair_spam` (blind rerolls, plays everything) | **20.7%** | 68% | 6.40 |
| `fatigue_managed` (locks pairs, rests past threshold) | **50.0%** | 50% | 5.37 |

Read: pair spamming is *possible but punished* — exactly the target from the
design notes. The boss is intentionally crunchy; tune `data/enemies.json`
freely. Rerun the sim after every balance change.

## Design decisions currently baked in (veto any)

1. **Dice are shared, not consumed by cards.** The notes flagged "one face
   set can proc multiple attacks" as the core OP risk — instead of the
   band-aid of consuming dice or limiting plays, Fatigue is the counterweight.
   (A dice-consumption *variant* is worth testing later as a sticker/meta
   mechanic, not as the base rule.)
2. **Fatigue thresholds 5/8/12, cumulative per battle, reset on a rest
   turn.** The notes left the reset condition open; "end a turn with 0 cards"
   is the placeholder. Alternatives to try: per-turn decay, partial level drops.
3. **Hand discarded each turn, draw 5 fresh.** StS-style deck flow.
4. **Block resets at the start of the owner's turn** (both sides).
5. **Burn** ticks at the start of the enemy's turn, decays by 1.
6. **Riders are deterministic** except Stun chance (the "50% burn chance"
   examples became fixed Burn stacks for readability; add a `chance` field to
   burn later if variance is wanted).
7. **Player HP persists between battles**, small heal after each win —
   per the "HP stays the same + rest areas" note.
8. **Rapid Arts cost fatigue, ignore dice, and can Exhaust.** The sketch/zip
   reference inspired the hand; the cost model (flat fatigue per card, some
   costing 2) is a placeholder — the original notes don't specify one.
9. **UI layout follows the diceGameBattle sketch**: portrait, settings
   top-right, backpack bottom-left, technique rail on the right, Rapid Arts
   fanned at the bottom. The 3D dice field, procedural Roman sprites and the
   palette come from the reference zip (its logic was all placeholder — its
   own README admits dice-pattern matching was never implemented — so
   everything is rewired to the real CombatState).

## Tuning knobs

- `scripts/combat_state.gd` — dice count, rerolls, hand size, all Fatigue numbers.
- `data/techniques.json` — the Technique pool (starting deck + rewards).
- `data/rapid_arts.json` — the Rapid Arts pool (costs, exhaust, effects).
- `data/enemies.json` — HP and intent weights per enemy.
- `data/run.json` — starting deck, rapid deck, player HP, heal-between-fights, fight order.

## File map

```
project.godot            Godot 4 project config (portrait 1080x1920, GL renderer)
scenes/main.tscn         Root scene; all UI is built from scripts/main.gd
scripts/main.gd          Portrait battle UI + run flow (3D dice, drag-to-play hand)
scripts/combat_state.gd  Pure battle logic: dice, techniques, rapid arts, fatigue, enemy AI
scripts/dice_eval.gd     Pure dice-pattern matching (pair, straight, ...)
scripts/data_loader.gd   JSON loading helpers
data/*.json              Techniques, rapid arts, enemies, run config
tests/sim.gd             Headless balance sim (two strategies, 300 runs each)
```

## Roadmap (in rough order)

1. **Node map generation** — StS-style layered graph. This is *not* the hard
   part it might seem: ~7 rows, each row a handful of nodes typed
   fight/elite/shop/rest/event, connect each node to 1-2 nodes in the next
   row, guarantee every node has an onward path. ~150 lines + a scene.
2. **Stickers** (dice face mods — the transparent vs pipped split) +
   **shops/rest areas** as node types.
3. **Characters** — select screen, passives, once-per-battle ability, ult
   meter charged by card requirement weight.
4. **Techniques expansion** — Consume/Exhaust/Token keywords, more statuses
   (only Strength/Burn/Stun exist today).
5. **Events + reputation** — the story layer: event nodes with equally
   weighted gameplay options carrying hidden reputation values, Brutus
   secret-boss gating, world-by-world event pools.
