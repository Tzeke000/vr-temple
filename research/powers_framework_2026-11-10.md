# Powers framework — how other games structure it, and what LUMEN took (powersfw-1110, list: VR-241)

The brief from Zeke (11-10): *"add the elemental powers framework … we don't have to create the full fire thing yet, just
pieces of it, but for now we can do the framework for all of the elements that will eventually be there, and then if we
want other powers besides elements, the framework for that as well."*

## 1. Unreal Gameplay Ability System (GAS)
Sources: Epic, *Understanding the Unreal Engine Gameplay Ability System*
(https://dev.epicgames.com/documentation/en-us/unreal-engine/understanding-the-unreal-engine-gameplay-ability-system),
*Using Gameplay Abilities* (https://dev.epicgames.com/documentation/unreal-engine/using-gameplay-abilities-in-unreal-engine?lang=en-US),
and the community guide tranek/GASDocumentation (https://github.com/tranek/GASDocumentation — not official, UE 5.3).

GAS splits a power into separate parts:
- **Ability**: something an actor owns and can trigger again and again (cooldown, cost, activation rules).
- **Effect**: the change the ability makes to actors (damage, buffs, immunities), kept as data apart from the ability.
- **Tags**: hierarchical labels (`Ability.Element.Fire`). Tags decide which abilities block or cancel each other,
  and which effects a target is immune to.
- **Attributes**: numeric resources such as health and mana.
- **Cues**: cosmetic feedback (particles, sound) kept separate from gameplay logic, and replicated.
- The **Ability System Component** on each actor holds all of the above, and the server is the authority.

**What we took:**
- A definition is **data plus tags**: `data/powers/*.json` has `tags: ["power.element.fire", "element.fire"]`.
- **Conflicts and immunities are declarative fields.** `conflicts` works like GAS's block-abilities tags.
  `immunities` works like an immunity tag. It is DECLARED only; nothing reads it until a damage system exists.
- **The cosmetic is separate from the cast.** The placeholder puff plays the part of a GAS Cue: every client draws it
  after the server accepts a cast.
- **The server is authoritative.** A client predicts its own charge-up, and the server re-checks the cast for reach,
  rate, ownership, tier and hand.

**What we left out for now:** attributes, costs and cooldowns. The fire spec says no damage and no stamina yet, so the
framework has no attribute layer. The definition shape leaves room to add one later.

## 2. Blade & Sorcery (VR spell casting)
Sources:
- BasSDK JSON modding docs (https://kospy.github.io/BasSDK/Components/Guides/SDK-HowTo/JSONModding.html)
- *JSONs: An Overview* (https://kaidevvy.github.io/BasSDK/Modding/SDK/JSON/JSONs-An-Overview.html)
- Community 1.0 spell guide (https://hackmd.io/@Guy17/SyrfvcLfkx)
- lyneca's script-modding notes (https://hackmd.io/@lyneca/bas-script-modding)

How B&S does it:
- Each spell is **one JSON file** with a `$type`. Charge spells use the `SpellCastCharge` base type, and the file
  holds the charge rate (`chargeSpeed`), the minimum charge needed to throw or spray, and effect IDs.
- **Merge spells (two hands brought together) are their own data entries.** Each merge has its own spell JSON.
- Modders override only the fields they change. A file needs at least `$type`, `id` and `version`.

**What we took:**
- **One JSON per power**, plus `index.json` for menu order. A file that isn't listed in the index is flagged.
- **A charge that has to reach readiness before release**: B&S's min-charge-to-throw corresponds to our `charge_s` and
  the fire spec's 1.5 s readiness gate. Releasing early **fizzles**.
- **Hand-count tiers inside the same definition** (`tiers: {1, 2, 4}`, merge distance `merge_dist_m`). We did not
  copy B&S's separate merge-spell entries, because the fire spec makes the 2-hand and 4-hand megas scaled versions of
  one ball rather than different spells. **Open question for Zeke** if later elements need truly different merges
  (for example fire + ice making steam).

## 3. Bonelab
I found **no citable source** for a native Bonelab spell or power system. Bonelab is a physics sandbox, and powers there
come from community mods. My one search returned nothing relevant, so nothing here is credited to Bonelab. What its
*physics-first* feel informs (no camera motion without the player, real hands) is already in the
vrgame-interaction-physics skill and applies to palm-jet flight later.

## 4. Godot ability-system plugins
Not surveyed in this pass: the first helper was OOM-killed before writing this note, and this follow-up was scoped to
finishing gates. The design above does not depend on a plugin. The registry is about 110 lines of GDScript reading JSON.

## The shape that shipped on `powersfw-1110` (framework only — see the commits)
| field | meaning |
|---|---|
| `id`, `name`, `desc` | identity + the menu text (desc says PREVIEW for stubs) |
| `category` | `element` · `mobility` · `utility` (open set) |
| `element` | element tag for elements |
| `status` | `live` (web, flight — unchanged behaviour) · `stub` (placeholder puff only) |
| `proposal` | `true` = the element itself is a proposal for Zeke (ice/light/shadow/nature, shield) |
| `slot` | `main` = ONE main power at a time (wrist menu) |
| `tags` | GAS-style hierarchical tags |
| `charge_s`, `tiers{1,2,4}` | readiness gate per hand-count tier (fire: 1.5 / 3 / 5.5 s; 3 hands = tier 2) |
| `coop_merge`, `merge_dist_m` | can hands, including other players' hands, merge into a higher tier |
| `casts[{gesture, effect}]` | gesture → effect; only `trigger_hold_release` → `placeholder_puff` exists |
| `immunities`, `conflicts` | declared; immunities are NOT enforced (there is no damage system) |
| `range_m` | server reach check for a cast |
| `planned_casts` | text only — the fire spec's list, so the real build has a checklist |
