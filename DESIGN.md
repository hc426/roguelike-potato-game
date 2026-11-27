# Mechanics reference (v0 — as implemented)

Companion to the design notes: this documents what the prototype *actually
does*, the data schemas, and the open questions with their current placeholder
answers. Where the original notes left a choice open, the placeholder is
marked `[placeholder]` — change it by editing the file/constant cited.

## Combat flow

```
start battle
  └─ player turn: roll 5d6, draw to 5 cards, 2 rerolls
       ├─ lock/unlock dice freely
       ├─ play Techniques (dice shared, never consumed)
       │     every card played: fatigue_cards += 1
       │     L1 @ 5: damage dealt x0.5   L2 @ 8: damage taken x1.5
       │     L3 @ 12: cannot play cards
       └─ End Turn
            ├─ played 0 cards this turn? -> fatigue resets to 0  [placeholder]
            ├─ hand -> discard pile
            ├─ enemy turn: Burn ticks -> stun check -> intent executes
            └─ next player turn
```

## Fatigue rationale

The core problem from the notes: with shared dice, easy patterns (pairs) can
power many cards per turn, so why ever run heavies? Fatigue is the answer:

- **Light builds** pay fatigue fast, so they must weave in rest turns
  (tempo management = the skill expression of a light deck).
- **Heavy builds** stay under the thresholds and rarely rest — heavies buy
  both power *and* fatigue headroom.
- Sim evidence (see README): managed play wins 50% vs spam's 20.7%.

Alternative fatigue resets to prototype later: per-turn decay (-2/turn),
level-drop instead of full reset, rest only at rest sites, potion-based.

## Data schemas

### Techniques (`data/techniques.json`)

```json
{
  "id": "flame_column",
  "name": "Flame Column",
  "req": { "kind": "triple" },
  "effects": [
    { "effect": "damage", "amount": 14 },
    { "effect": "burn", "amount": 4 }
  ],
  "text": "Deal 14 damage. Apply 4 Burn."
}
```

Requirement `kind`s: `pair`, `two_pair`, `triple`, `quad`, `quint`,
`full_house`, `short_straight`, `long_straight`, `count` (with `face` + `n`).

Effect vocabulary (all implemented in `combat_state.gd::_apply_effect`):

| effect | fields | notes |
| --- | --- | --- |
| `damage` | `amount`, `times`, `pierce` | strength and fatigue apply per hit |
| `block` | `amount` | |
| `heal` | `amount` | capped at max HP |
| `draw` | `amount` | reshuffles discard when draw pile empties |
| `strength` | `amount` | player Strength, lasts the battle |
| `burn` | `amount` | on enemy; ticks at enemy turn start, decays 1 |
| `stun` | `chance` | enemy skips its next action |
| `damage_up_self` | `amount` | this card gains +amount for the rest of the battle |

Not yet implemented from the notes: `consume` (permanent removal), `token`
(removed at battle end) — these need a run-level deck model, which arrives
with the map/run layer. (`exhaust` IS implemented, via Rapid Arts.)

### Rapid Arts (`data/rapid_arts.json`)

```json
{
  "id": "second_wind",
  "name": "Second Wind",
  "cost": 1,
  "exhaust": true,
  "effects": [ { "effect": "heal", "amount": 6 } ],
  "text": "Heal 6 HP."
}
```

Rules: no dice requirement; playing one adds `cost` to Fatigue; `exhaust: true`
removes it for the rest of the battle (first real use of that keyword). The
rapid hand refills to 3 at the start of each player turn from a per-battle
shuffled pool; when the pool runs out the discard is reshuffled, so Exhaust is
the only way to thin it. `run.json`'s `rapid_deck` lists the pool per run.

Rapid Arts share the technique effect vocabulary, plus:

| effect | notes |
| --- | --- |
| `free_reroll` | rerolls all unlocked dice without consuming a reroll |

`CombatState.rapid_map` / `rapid_deck_ids` are assigned by the UI before
`start_battle()`; if left empty the whole system is inert — which is why the
headless sim is unaffected by the rapid-arts addition.

### Enemies (`data/enemies.json`)

```json
{
  "id": "cassius",
  "name": "Cassius, the Lean",
  "max_hp": 70,
  "intro": "flavour line for the log",
  "moves": [
    { "name": "Dagger Flurry", "damage": 3, "times": 3, "weight": 3 },
    { "name": "Cunning Plot", "strength": 2, "weight": 1 }
  ]
}
```

Intents are weight-picked, never the same move twice in a row, and shown one
turn ahead. Move fields: `damage` (+`times`), `block`, `strength`, `heal`.

### Run (`data/run.json`)

`player` (max_hp, heal_between), `starting_deck` (technique ids),
`fights` (ordered enemy ids). Stand-in for the future node map.

## Open questions from the notes → current placeholder

| Question | Placeholder |
| --- | --- |
| Fatigue reset condition (undecided in notes) | End a turn with 0 cards played -> full reset |
| Fatigue levels 3-4 (blank in notes) | L3 @ 12 cards = cannot play (no consumables exist yet, so the "can't use consumables" clause is moot for now) |
| "One face set procs multiple cards" OP risk | Allowed, governed by Fatigue (not by dice consumption or play limits) |
| Do HP/statuses reset after each battle? | HP persists (+10 heal between fights); Strength/Burn/Stun reset per battle |
| Consumables usable until attacks lock in | No consumables yet; play window is the whole player turn |
| Deckbuilding vs fixed 5 cards | Deckbuilding (the notes' "overall judgement") — starter deck of 8, rewards grow it |
| Rapid Arts cost model (unspecified in notes) | Flat fatigue cost per card (1-2), some Exhaust |
| Chance riders (50% burn etc.) | Deterministic except Stun, for log readability |

## UI layout (per the intended sketch)

Portrait 1080×1920 (window opens 540×960). Sketch element -> implementation:

| Sketch element | Implementation |
| --- | --- |
| settings/menu (top right) | settings button -> overlay (how-to / restart) |
| HP + fatigue point bar + fatigue level | top bar + fatigue row with progress bar |
| enemy sprite (center) | enemy panel: intent, procedural pixel-art sprite, HP bar, statuses |
| dice scattered in the field | 3D dice field: real dice (BoxMesh + pip spheres in a SubViewport), tap to lock, tumble + settle animation so the rolled face is readable |
| technique name/requirement column (right) | technique rail: one slot per hand card, requirement rendered as mini die faces (gold A/B chips = "any matching face") |
| backpack icon (bottom left) | backpack button in the locked-dice wooden strip |
| locked die wooden strip | locked chips, tap to unlock |
| green number / ROLL / red number | deck counter / REROLL->END TURN main button / rerolls counter (tap to forfeit) |
| fanned card hand (bottom) | Rapid Arts, drag a card up out of the hand to play |

Ported from the reference zip: palette, 3D dice construction, procedural
sprite, wooden strip, drag-to-play. NOT ported: its battle logic (all
placeholder, no dice matching), its phase model, and its input code (which
contained a GDScript parse error: typed `InputEvent` members accessed without
casting — fixed here with proper `as` casts).

## Story hooks already in place (for the world layer)

- Card/enemy names quote the play (Dissect, Cassius "lean and hungry" intro)
  so lore-through-mechanics has a seam to grow from, Deltarune-style.
- The intended flow: once combat is tuned, add the node map, then event
  nodes. Events offer equally-weighted gameplay options with hidden
  reputation values; reputation gates the World 2 secret Brutus fight and
  the ending. The prototype's "reward pick between fights" is exactly where
  event nodes will slot in later.
