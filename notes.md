# SecurityCraft → Horizon (slice 1: keypad + reinforced door)

> **Format (2026-11-18): the port is now a flat SDK `.hmod`.** Horizon retired `.hnmod` in the
> mod-API merge (#16941, launcher ≥ 0.2.70); the bundle this file described was migrated to
> `horizon-mod.toml` + `Cargo.toml` + `src/lib.rs` (`impl mod_api::Hooks`) + `src/support.rs` +
> `src/runtime.rs` + `assets/`/`data/` at Horizon **`0b14f8acfd97fa2c750e42795249dcc981178ca4`** /
> horizon-mixins **`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`**, mod API `0.2`, port version
> **0.2.0**. Read **`## Migration to the SDK format`** at the end of this file first: it is the
> current state. Everything above it is the history of the retired bundle (pin
> `1d63e0a5`/`5a64af93`, `.hnmod`, `mixins/`, the staging ladder) and is kept as the record, not
> as instructions — none of `tools/horizon.py`, `compatibility.json`, `mixins/<id>/`, `content/`
> or the `.hnmod` exists any more (they are under
> `../_shared/evidence/securitycraft/retired-hnmod-0.1.0/`).

Ported from **SecurityCraft 1.10.2.1** (`[1.21.1] SecurityCraft v1.10.2.1.jar`,
SHA-1 `8760079e80039f982f1a92d3ee9d60a2bcab3251`), **MIT** (the jar's
`neoforge.mods.toml`) → **licence rank 0**. Upstream
`Geforce132/SecurityCraft` branch `1.21.1`, commit
`c4d35b0c8bf85c2a94c37a1f8ce37ef5ce1a6aa8`. Provenance:
`ports/_shared/carry-work/securitycraft/SOURCE.md`; the behaviour read:
[`FINDINGS.md`](FINDINGS.md). The upstream source was read for behaviour only;
this is a clean-room Rust rewrite. Local-only until publishing is approved
(ARCHITECTURE.md §8).

**Why this mod now:** a **core** content mod (no required ATM10 content parent)
at licence rank 0, and the next small self-contained mechanics job: two blocks,
one block entity, one screen and one redstone signal. The full mod is a
campaign-scale set of systems (cameras, mines, lasers, scanners, disguises), so
it is delivered in slices and this is slice 1.

## Class + tier and the approach

- **Class:** `content`; **tier:** `deep` (`ports/_shared/source-map/
  atm10-sources.csv`, mirroring `ports/ledger.csv`).
- **Approach:** content + agent port. Per `horizon/docs/modpacks.md` ("Tiers",
  "Carry-over: data and assets", "Code: one agent per mod"):
  - the **data half** is carried from the jar — the keypad's blockstate,
    models and two textures, the reinforced door's blockstate, eight models and
    two textures, the two loot tables, the key panel recipe, the
    `mineable/pickaxe` tag and the lang entries (plus the 26.3 `items/` model
    files the 1.21.1 jar does not have);
  - the **code half** is the block entity (`code`/`salt`/`mode`/`entry`/
    `signal`), the keypad screen and menu buttons, the redstone answer and the
    countdown, because the tier's `deep` label in this pack is about the mod's
    cameras/lasers/disguises; this slice is the **logic + machines** shape the
    two blocks actually need (block entity, menu, redstone), and the deep half
    (cameras, mines) stays a gap.
- The reinforced door is the carried `minecraft:iron_door` template: vanilla's
  door behaviour (redstone-only, double block, sounds) with the mod's ids,
  textures, hardness and loot. No door code is needed for this slice.

## Slice boundary

**In:** the `securitycraft:keypad` block and its `securitycraft:keypad_item`
item; the code screen (digits 0–9, backspace, submit) and its menu buttons; the
salted code storage and the comparison; the `powered` signal for 60 ticks after
a correct code; the `securitycraft:iron_door_reinforced` block with its item,
models, textures and loot; the keypad→door redstone link; `/securitycraft
info|code` for the harness.

**Out (gaps):** owner and allowlist/denylist (see "Deviations"), the smart and
harming modules, the disguise module and its tint, the `disabled` option,
waterlogging, wall/floor/ceiling mounting, the passcode-protected
chest/barrel/furnace/smoker, the keypad door and trapdoor, the universal block
remover/reinforcer and the whole "reinforced block" family, cameras, mines,
lasers, scanners, alarms, display cases, the frame/disguise conversion, the
reinforced door's recipe (upstream reinforces an iron door in world), and the
owner-only breaking speed.

## Behaviour (from the files in FINDINGS.md)

| Area | Upstream | This port |
|---|---|---|
| code storage | random 16-byte salt + PBKDF2-HMAC-SHA1 (65,536 rounds); client SHA-512 first | random 16-byte salt + **SHA-256** of `salt ‖ digits`, hex in the block entity's NBT (`salt`, `code`) |
| code length | any digit string (the text box filters `\d*`) | 1–20 digits (`runtime::valid_code`) |
| set | only an owner, only when no code exists (set screen) | **anyone** when no code exists; no owner rule in this slice (gap) |
| check | everyone else; a match calls `activate` | the same; a match sets `powered` for 60 ticks |
| screen | 176×186 panel, drawn widgets, censoring text box | a 176×226 mod panel drawn with `native_fill`/`native_text`; keys are hit-tested regions sent as **menu buttons**; the code display shows one `*` per typed digit |
| wrong code | message + optional harming/smart module | the screen says "Wrong code"; no message module, no cooldown |
| powered keypad | a right click does nothing | the same (`right_click_block` cancels) |
| signal | `POWERED` → 15 on every face, `updateIndirectNeighbors`, off after `signalLength` (60) | `native_block_signal` answers 15 while `powered=true`; the block entity ticks the countdown and clears the state with `native_set_block_property` (a neighbour update, so the door closes) |
| placement facing | faces the placer, 6-way (`FACING` + `ROTATION`) | faces the placer, **4-way** (the barrel template's `facing`), see deviations |
| reinforced door | a vanilla door with owner data and an activator list; `open` from an active keypad or a 15 signal | `minecraft:iron_door` template: `open`/`powered` from `hasNeighborSignal`, which reads the keypad's mod signal; iron-door sounds, double block, drop from the lower half |
| door breaking | owner-only speed (`destroySpeed` -1 for strangers) | hardness 5.0 for everyone (gap) |

## Hooks

| Hook (API) | Helper | What it does |
|---|---|---|
| `block_entity` (15) | `block_entity.rs` | The keypad gets a block entity. |
| `block_entity_ticks` (15) | `block_entity_ticks.rs` | It ticks. |
| `block_entity_container` (16/17) | `block_entity_container.rs` | One hidden slot, no faces, menu `securitycraft:keypad`. |
| `block_entity_tick` (17) | `block_entity_tick.rs` | Signal countdown, `powered` off, menu data slots. |
| `right_click_block` (21) | `right_click_block.rs` | Sets the screen's mode; a powered keypad is cancelled. |
| `screen` / `screen_draw` (19) | `screen.rs`, `screen_draw.rs` | The panel, the code display and the twelve keys. |
| `screen_click` (20) | `screen_click.rs` | A key press becomes a menu button id. |
| `menu_button` (20) | `menu_button.rs` | The server applies the key (digit/backspace/submit), stores/sets, powers the keypad. |
| `block_signal` / `is_signal_source` (38) | `block_signal.rs`, `signal_source.rs` | 15 on every face while powered; every keypad state is a signal source. |
| `state_for_placement` (164) | `state_for_placement.rs` | The keypad faces its placer. |
| `register_commands` / `perform_command` (8) | `register_commands.rs`, `perform_command.rs` | `/securitycraft info|code` (harness). |

All injections resolve against the pin's `native-hooks.json` (`plan.json`: 14
injections, 2 modules).

## Content carried (from the jar, no invented assets)

- `data/securitycraft/horizon/block/keypad.json` — template
  `minecraft:barrel` (its class opens a menu on use), hardness 5.0, explosion
  resistance 3.6e6 (upstream `Float.MAX_VALUE`), metal sounds, `requires_tool`,
  declared `powered` boolean, default `facing=north, open=false,
  powered=false`, **no** block item (the key panel places it).
- `data/securitycraft/horizon/block/iron_door_reinforced.json` — template
  `minecraft:iron_door`, the same hardness/sounds/tool rule, block item on (the
  double-high placement).
- `data/securitycraft/horizon/item/keypad_item.json` — template
  `minecraft:iron_ingot`, `place_block` the keypad.
- `data/securitycraft/horizon/menu/keypad.json` — 1 slot, 6 data slots.
- `data/securitycraft/horizon/creative_tab/securitycraft.json` — the two items.
- Loot tables in the 26.3 shape (a pool-level `condition`, an entry-level
  `block_state_property` for the door's lower half).
- The key panel recipe (the jar's, with `minecraft:stone_button` standing in for
  the not-yet-carried `securitycraft:reinforced_stone_button`).
- `minecraft:mineable/pickaxe` for both blocks (the jar's tag lists them).
- Blockstates/models/textures: the jar's keypad blockstate trimmed to the
  states this block has (4 facing × 2 open × 2 powered = 16 variants) with the
  cube model built from the jar's `keypad_unactive`/`keypad_active` textures;
  the jar's eight reinforced-door models unchanged (their vanilla parents still
  exist in 26.3); the six jar textures; the 26.3 `items/` files and two item
  models; `en_us.json` entries.

## Deviations (deliberate)

1. **No owner, no allowlist/denylist.** Upstream sets an owner on placement and
   only the owner may set the code or break the block; a stranger gets "not set
   up" and cannot open the set screen. This slice lets **anyone** set the code
   of a keypad that has none (recorded as a gap, not as behaviour).
2. **SHA-256 over a 16-byte salt, not PBKDF2.** Same shape (one random salt per
   keypad, a one-way digest, no plaintext digits saved) without a 65,536-round
   key derivation on the server thread; the in-game digest comes from the
   level's random (`native_level_random`).
3. **4-way facing, not 6-way.** The barrel template supplies a horizontal
   `facing` plus `open`; the keypad therefore mounts on walls, not on ceilings
   or floors. The jar's up/down blockstate variants and `rotation` property are
   not carried.
4. **One entry per keypad, not per player.** `native_menu_button` names the
   block entity but not the player, so the typed entry and the screen mode live
   in the block entity. Two players on one keypad at the same time share the
   entry (a single keypad is normally one player's).
5. **The typed entry is saved in the block entity** (`entry`) until Enter or the
   next open, where upstream keeps it in the client text box only. It is the
   digits typed so far, never the stored code.
6. **Explosion resistance 3.6e6**, not `Float.MAX_VALUE` (backwards compatible
   with every vanilla explosion, and a finite f32 in the content JSON).
7. **The reinforced door's item id is the block id**
   (`securitycraft:iron_door_reinforced`); upstream's separate item id
   `securitycraft:door_indestructible_iron_item` is not reproduced because a
   content block's item takes the block's id and keeps the double-high
   placement. Its model and texture are the jar's.
8. **No cooldowns.** Upstream's 250 ms per-player check cooldown and the smart
   module's keypad cooldown are not carried (no modules in this slice).
9. **No owner-only breaking speed**: the door and keypad are ordinary hardness
   5.0 blocks for everyone; upstream's blocks are effectively unbreakable by
   strangers.
10. **No sounds** on the keypad (upstream plays the UI button click per digit);
    the door keeps the vanilla iron-door sounds from its template.

## Harness additions

`/securitycraft info <x> <y> <z>` prints one chat line:

```
securitycraft keypad 21 101 0 code=set entered= mode=check signal=58 powered=true status=3 door=20,101,0:open
```

(`code` set/none, the masked entry, the screen mode, the signal left, the
powered state, the last status and the adjacent reinforced door's position and
`open` state). `/securitycraft code <x> <y> <z> <digits>` (op level 2) sets a
code without the screen. Both exist because a headless harness cannot type into
a text field; they are recorded as harness additions, not gameplay (precedent:
`/enderstorage info`, `/ironfurnaces info`).

## Notes for the next slice

- The slot runner rebuilds in the same lease is **not optional**:
  `build-slot.sh run|e2e` shares `target/` between ports, and a probe that only
  ran `horizon.py ctl` ran another port's `horizon-client` (the content loaded,
  the native hooks did not, `/securitycraft` was unknown). Always
  `horizon.py build` + `horizon.py ctl` + the scenario in **one** lease.
- The mixin planner rejects `//!` inner doc comments in **every** module
  (`E_MODULE`: "support module source cannot have file attributes or a
  shebang"); module headers are `//` comments.
- `horizon_world::level::place::PlacementContext` is private; the public path is
  `horizon_world::level::PlacementContext`.
- A content manifest has no `ported-from` field (`id, name, version,
  description, authors, api, side, capabilities, namespaces, experimental`);
  the licence belongs in this file.
- `ctl ui`'s `gui_size` is float (`[427.0,240.0]`): `jq … | floor` before
  arithmetic. A mod screen's `ctl screen` label is `container`, not
  `inventory`; its panel origin is `((gui_w-176)/2, (gui_h-226)/2)`.
- `tools/test_template.py` is the template's raw-hook fixture: it needs a
  workspace-root `native-hooks.json`, which the scaffold does not ship, so it
  rejects a named-hook bundle with `E_HOOK_CATALOG`;
  `tools/test_stage.py` points at the non-existent `ports/horizon`. Both are
  the template's stale scripts; the named-hook ladder used here is
  `tools/horizon.py stage → check → test → build`, the campaign's command set.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Verification

Pin **`1d63e0a5a37a7a708eb0b32b49bf0dfeb28ed8a9`** (game.rs
`64813cf4db0b9c3983d42908609bb633b9fbbc705f0c890396f940a6c7cef80f`), mixins
`5a64af938ec86b00d53d16a408aabc0038fb3e57` (schema 6). Every build/test/e2e
step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; no
bare `cargo`, no `--target-dir`. Evidence:
`ports/_shared/evidence/securitycraft/{check,test,build,e2e,selftest,hmod-load}.log`.

### Ladder

| Step | Command (via the slot runner) | Result |
|---|---|---|
| runtime TDD (red 1) | `cargo test --offline` with `todo!()` stubs | **0 passed, 20 failed**, all "not yet implemented" |
| runtime TDD (red 2) | the eight mode/facing/submit tests added with stubs | **20 passed, 8 failed** (the new features missing) |
| runtime TDD (green) | `cargo test --locked --offline` | **28 passed**, 0 failed |
| fmt / clippy | `cargo fmt --check`, `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, 0 warnings |
| stage + check | `python3 tools/horizon.py check` | `cargo_exit: 0`, **0 warnings** (`check.log`) |
| embedded test | `python3 tools/horizon.py test` | `test result: ok. **28 passed**; 0 failed; 1240 filtered` (`test.log`) |
| fast build | `python3 tools/horizon.py build` | `cargo_exit: 0` (8m 22s, `build.log`) |
| e2e | `horizon.py build` + `horizon.py ctl` + `tools/e2e.sh` in one lease | **PASS**, `EXIT:0` (`e2e.log`) |
| fail-capability | `SELFTEST=1 tools/e2e.sh` | **EXIT:1**, "SELFTEST: expected the door OPEN after a wrong code" (`selftest.log`) |
| content check | `cargo horizon-mod check content/securitycraft.hmod` | `securitycraft 0.1.0 (mod, API 0.2, both)`, "no code: content only" |
| load-check | `tools/hmod-load.sh` on the shared `1d63e0a5` game | **PASS**, `EXIT:0`, with the negative control (`hmod-load.log`) |

### In-game scenario (quoted from `e2e.log`)

```
door: securitycraft:iron_door_reinforced[facing=north,half=lower,hinge=right,open=false,powered=false]
keypad: securitycraft:keypad[facing=south,open=false,powered=false]
after set: securitycraft keypad 21 101 0 code=set entered= mode=check signal=0 powered=false status=2 door=20,101,0:closed
after wrong code: securitycraft keypad 21 101 0 code=set entered= mode=check signal=0 powered=false status=1 door=20,101,0:closed
after right code: securitycraft keypad 21 101 0 code=set entered= mode=check signal=58 powered=true status=3 door=20,101,0:open
after the signal: securitycraft keypad 21 101 0 code=set entered= mode=check signal=0 powered=false status=3 door=20,101,0:closed
unlinked keypad: securitycraft keypad 24 101 0 code=set entered= mode=check signal=58 powered=true status=3 door=none
fresh keypad: securitycraft keypad 24 101 4 code=none entered= mode=set signal=0 powered=false status=0 door=none
after an empty submit: securitycraft keypad 24 101 4 code=none entered= mode=set signal=0 powered=false status=4 door=none
PASS: the key panel placed a keypad and the reinforced door item placed both halves; a fresh keypad set a code without opening anything; a wrong code left the reinforced door closed; the right code powered the keypad and opened the door beside it; the door closed when the signal ran out; a second keypad with the same code but no door powered on and opened nothing; an empty submit stored nothing; and a hand click cannot open the reinforced door
EXIT:0
```

The input path is the real one: `ctl interact` opens the panel, `ctl click-at`
on the drawn keys reaches `native_screen_click`, the button id reaches
`native_menu_button` on the server, and the code is typed as 1-2-3-4 + OK.

**Differentials / controls:** the same code on a keypad with **no door beside
it** powers the keypad (`powered=true`, `signal=58`) and opens nothing
(`door=none`); a **wrong** code leaves the linked door closed; a **fresh**
keypad opens in set mode and an empty submit stores nothing (`code=none`,
`status=4`); a hand click on the reinforced door opens no screen and leaves it
closed (an iron door cannot be opened by hand). The door's open/closed state is
read back with `ctl block`, not from the mod's own message.

**Fail-capability:** the SELFTEST run asserts the door is open after the wrong
code and fails exactly there, so the "door closed" assertions are not vacuous.

### Artifacts

| Artifact | Size | SHA-256 | Entries |
|---|---:|---|---:|
| `content/securitycraft.hmod` | 12,270 B | `6a6861d7e82d9a9a96567e11b32c480758da387a2a9d7559ed7681a9880eec8e` | 33 |
| `securitycraft.hnmod` (2026-11-10, content embedded) | 26,658 B | `7ee2aeaeeec98b01b72bbb40bf79b516b97cd1489dd042e175f3ced96e87a910` | 20 |
| `securitycraft.hnmod` (2026-11-09, before the embedding) | 18,317 B | `1fd6057f7774033241b012bb9d312b6d27c687e78108b78df4a20d2726b7eec6` | 18 |

`horizon-mod check`: `securitycraft 0.1.0 (mod, API 0.2, both)`, 12,270 B, the
same hash, "no code: content only". The load-check places and gives the ids on
the shared game with `--dev-mod content/securitycraft.hmod`, and the same ids
are unknown without the package (`Unknown block type 'securitycraft:keypad'`),
so the check is not vacuous. The `.hnmod`'s `horizon-native.json` pins
`horizon` = `1d63e0a5…` and `mixins` = `5a64af93…`.

### Unified `.hmod` (2026-11-09) — content and code in one file

The pin's `docs/api/mod-files.md` and `docs/native-mods.md` ("One `.hmod` for
content and code") say a `.hmod` may hold **both** halves: `horizon-mod.toml`,
`assets/` and `data/` are read as content (`horizon_mods::Content`), and
`horizon-native.json` + `mixins/<id>/` as native code (`Bundle`); the two
manifests must name the same mod id. `horizon_mods::index::native::holds`
already recognises "a `.hmod` holding native code".

`tools/package_unified.py` builds that file deterministically from this tree
(content entries first, then `horizon-native.json` + `mixins/securitycraft/`,
fixed zip timestamps, sorted). `--check` rebuilds in memory and fails when the
file on disk is not exactly that build, so the hash below is re-provable:

| Artifact | Size | SHA-256 | Entries |
|---|---:|---|---:|
| `securitycraft-unified.hmod` | 30,565 B | `3f1a91eb93ae042425b8e5aed4461364e46e55cb88860120881ab3690121fc33` | 51 (33 content + 18 native) |

- `cargo horizon-mod check securitycraft-unified.hmod` **refuses it by design**:
  `it has native code (horizon-native.json): it is a native-mod`.
- `cargo horizon-mod check … --kind native-mod` **passes**:
  `securitycraft 0.1.0 (native-mod, format native-1/1d63e0a5…/5a64af93…, for 26.3)`,
  same size/hash, and it reports the native-mod source warning instead of
  "no code: content only" (it is a native mod now).
- Evidence: `evidence/securitycraft/check-unified.log`.

**In game** (`evidence/securitycraft/e2e-unified*.log`): the whole slice runs
with `--dev-mod securitycraft-unified.hmod` — the keypad and reinforced door
come from the one file, and the scenario (set a code, wrong code keeps the door
closed, right code opens it, the signal ends and it closes, the unlinked-keypad
differential, the empty-submit case, the hand-click control) passes with
`EXIT:0`. The native sources inside the file are byte-identical to the
`mixins/securitycraft/` the same lease compiled (the driver checks every entry
and prints its SHA-256), so the binary under test contains exactly the code the
file carries. `SELFTEST=1` fails at its own assertion (`EXIT:1`), and
`CONTROL=1` (no package) shows `unknown item securitycraft:keypad_item`,
`Unknown block type 'securitycraft:keypad'` and no `/securitycraft` reply.

**Registry and launcher (not tested in a launcher; read from the pin's code).**
The file cannot be *listed or installed* today:

- `cargo horizon-mod registry build` accepts a `native-mod` entry only with a
  `.hnmod` file (`index.rs` `Kind::extension`; `is not a plain file name for a
  native-mod`), and a `kind = "mod"` entry refuses the unified file because
  `it has native code … it is a native-mod`. The same entry with
  `securitycraft.hnmod` builds the index, so the refusal is the extension, not
  the content (`evidence/securitycraft/registry-check-unified.log`).
- The launcher reads native mods only from `horizon-native-mods/*.hnmod`
  (`native_mods.rs:621`, `native_status.rs:247`); a registry install rewrites a
  native-mod download to `<id>.hnmod` before it gets there
  (`browser/horizon.rs:848`). "Add from GitHub" refuses a lone `.hmod`
  ("installing `.hmod` files from a link is not built",
  `docs/native-mods.md`; `github_mods.rs` keeps only the `.hnmod` asset).
- So the format works in the game, but **no registry/launcher path installs a
  native `.hmod` at this pin**. Until `Kind::extension`/the launcher accept it,
  a two-half port still needs API 145 `native_blocks`/`native_items` (declare
  the content in code) or waits for upstream to switch, as `AGENT_PLAYBOOK.md`
  §1.0 says.

### Embedded content (AE2 pattern, 2026-11-10) — the single listable artifact

The registry stores **one file per project** (playbook §1.0), so a port with
both halves could not be listed faithfully, and the unified `.hmod` route is
closed (`Kind::extension` refuses `native-mod` with `.hmod`; the launcher reads
`horizon-native-mods/*.hnmod` only — §"Unified `.hmod`" below). This bundle now
carries its content, exactly as the merged AE2 entry and `charginggadgets`
(PR #526) do:

- **`mixins/securitycraft/data/securitycraft-content.hmod`** is the built
  `content/securitycraft.hmod`, byte for byte (12,270 B,
  `6a6861d7…ec8e`). `tools/package.py` packs `data/**` as
  `mixins/<id>/data/…` (top-level `.rs`/`.toml` plus everything under `data/`)
  with the same fixed zip timestamps, so a rebuild reproduces the SHA-256 (two
  consecutive runs: identical), and it **refuses** a
  `data/<id>-content.hmod` that is not byte-identical to `content/<id>.hmod`,
  so a rebuilt content mod can never ship stale inside the bundle.
- **`mixins/securitycraft/embedded_content.rs`** with the `embedded-content`
  `[[injection]]` (`target = "horizon_client::game::mods::content_root"`,
  `kind = "HEAD"`, `cancellable = true`, bindings `root`/`enabled`/`dev`)
  compiles the file in with `native_data!` (API 41), writes it to
  `.horizon-cache/securitycraft-embedded-content.hmod` when the copy on disk
  differs, appends it to the dev-mod list and returns its `content_root`. The
  helper calls `content_root` once more and stops at its own
  `dev.contains(&file)` guard, so the second call runs the vanilla body — the
  same one-level recursion AE2 uses. An unwritable cache logs a warning and
  `Continue`s (no content) instead of failing the game.

Verified in game with **only the bundle** (`EMBEDDED=1`, no `--dev-mod`): the
keypad and reinforced-door scenario (phases 1–8) passes, and the file the
helper wrote is byte-identical to `content/securitycraft.hmod`. The control
(`EMBEDDED=1 CONTROL=1`) launches the same binary with `.horizon-cache`
replaced by a plain file, so the helper refuses its content: `ctl give
securitycraft:keypad_item` answers `unknown item`, `setblock …
securitycraft:keypad` is refused and leaves `minecraft:air`, and
`/securitycraft` answers nothing — the ids are unknown without the embedded
file, so the PASS is not vacuous.

Harness fact worth keeping: this port's e2e passes `--game-dir`, and the game
`set_current_dir`s into it (`game.rs`), so the helper's `.horizon-cache` is
`<game dir>/.horizon-cache/…`, not the launch directory — a control that blocks
`$SCRATCH/.horizon-cache` would pass vacuously (measured: the first attempt did
exactly that). `charginggadgets` has no `--game-dir`, which is why its control
blocks `$SCRATCH/.horizon-cache`.

`tools/e2e-embedded.sh` is the driver (one `build-slot.sh e2e` lease):
package/entry identity + `cargo horizon-mod check --kind native-mod` → ctl →
embedded run with its control → selftest. Evidence:
`ports/_shared/evidence/securitycraft/{e2e-embedded.log,e2e-embedded-selftest.log,embedded-driver.log}`.

| Step (this slice) | Result |
|---|---|
| `cargo fmt --all --check`, `rustfmt --check mixins/securitycraft/embedded_content.rs` | exit 0 |
| `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, 0 warnings (`clippy-embed.log`) |
| `cargo test --locked --offline` | **28 passed**, 0 failed (`unit-tests-embed.log`) |
| `horizon.py stage` / `check` / `test` | stage_ok; `cargo_exit: 0`; **28 passed / 1240 filtered** (`stage.log`, `check.json`, `check.log`, `test.log`, `htest.json`) |
| `horizon.py build` (fast) | `cargo_exit: 0` (`build.log`); the e2e lease rebuilds game + `ctl` (`ctl.log`) |
| `tools/package.py` → `securitycraft.hnmod` | 26,658 B, `7ee2aeae…a910`, 20 entries |
| `cargo horizon-mod check --kind native-mod` | `securitycraft 0.1.0 (native-mod, format native-1/1d63e0a5…/5a64af93…, for 26.3)`, 26,658 B, same hash |
| `tools/e2e-embedded.sh` (`EMBEDDED=1 CONTROL=1`, no `--dev-mod`) | **PASS + `EXIT:0`** (`e2e-embedded.log`), control leg shows the ids unknown |
| `EMBEDDED=1 SELFTEST=1` | **FAIL + `EXIT:1`** at the door assertion (`e2e-embedded-selftest.log`) |
| `check-e2e-logs.py securitycraft --strict` | `logs=5 ok=5`, exit 0 |
| `upstream_ready.py securitycraft` | **READY**, exit 0 (the split-port blocker is gone) |

Quoted from `e2e-embedded.log`:

```
== control: the same build with no embedded content file ==
  launch: no --dev-mod; the bundle carries its own content
give: {"error":"unknown item securitycraft:keypad_item"}
setblock: {"chat":["Unknown block type 'securitycraft:keypad'",…],"ok":true}
block at 16,100,3: minecraft:air
  without the embedded file: no keypad item, the keypad block is unknown
  embedded content: 12270 B at …/game/.horizon-cache/securitycraft-embedded-content.hmod, identical to content/securitycraft.hmod
after the right code: securitycraft keypad 23 101 4 code=set entered= mode=check signal=58 powered=true status=3 door=22,101,4:open
PASS: the key panel placed a keypad and the reinforced door item placed both halves; …
EXIT:0
```

This makes the `.hnmod` the single listable artifact of this port; it does not
by itself publish it (licence approval is still required, ARCHITECTURE.md §8).
`securitycraft-unified.hmod` stays in the port as the evidence of the
abandoned route only — it must not be submitted.

### Mode B rebuild (2026-11-09) — artifact made provably current

Pin unchanged (`1d63e0a5…` / `5a64af93…`); the tree was rebuilt, repackaged and
re-verified so the delivered files are the working version. All steps through
`ports/tools/build-slot.sh e2e --job MB-securitycraft --port ports/securitycraft
--horizon …/pins/horizon-1d63e0a` with `CARGO_INCREMENTAL=0`.

| Step | Result |
|---|---|
| `cargo fmt --all --check` | exit 0 |
| `cargo clippy --all-targets --locked --offline -- -D warnings` | exit 0, **0 warnings** |
| `cargo test --locked --offline` | **28 passed**, 0 failed |
| `horizon.py stage` / `check` / `test` | stage_ok, `cargo_exit: 0`, **28 passed / 1240 filtered** |
| `tools/package.py` → `securitycraft.hnmod` | 18,317 B, `1fd6057f…eec6`, 18 entries |
| `cargo-horizon-mod build` → `content/securitycraft.hmod` | 12,270 B, `6a6861d7…ec8e`, 33 entries, "no code: content only" |
| `tools/e2e.sh` | **PASS + `EXIT:0`** (`evidence/securitycraft/e2e.log`) |
| `SELFTEST=1 tools/e2e.sh` | **FAIL + `EXIT:1`** (`evidence/securitycraft/e2e-selftest.log`) |
| `check-e2e-logs.py securitycraft --strict` | `logs=2 ok=2`, exit 0 |

The e2e script now also prints `EXIT:<status>` from its cleanup trap, so a
failing leg can never look like a pass. At that point `upstream_ready.py
securitycraft` reported the **campaign-level split-port blocker**
(`content/<id>.hmod` + `<id>.hnmod` is one file per registry entry) — no
artifact, pin or evidence blocker remained. **Resolved 2026-11-10** by the
embedding above: `upstream_ready.py securitycraft` is now **READY** (exit 0).

## Gaps (unchanged by this slice)

Owner/allowlist/denylist; the smart and harming modules; the disguise module;
the `disabled` option; waterlogging; ceiling/floor mounting; the passcode
chest/barrel/furnace/smoker, keypad door and trapdoor; the universal block
remover/reinforcer and the reinforced-block family; cameras, mines, lasers,
inventory and retinal scanners, the alarm, display cases; the frame and its
`IPasscodeConvertible`; the reinforced door's in-world recipe; the owner-only
breaking speed; and the mod's config file (`sendAllowlistMessage`,
`signalLength`, `disabled` are not configurable — the signal length is the
upstream default 60).

## Review repairs (PR #572, 2026-11-11)

Review: `ports/_shared/horizon-mods/reviews/pr-572-securitycraft.md` (COMMENTED + CHANGES_REQUESTED, 1 P1).

| Reviewer's item | This job |
|---|---|
| the PR body names the old `1fd6057f…` artifact | **orchestrator** (the entry and the file are the new digest) |
| artifact not staged | **orchestrator** (no write access) |
| **[P1] "do not persist typed passcodes in the saved block entity"** — `store_entry` wrote `entry.text()` into `entity.nbt` after every digit | **fixed** (see below) |

### the typed code never reaches the save

The digits typed into an open keypad now live in a process-local `TYPED` table keyed by
position, not in the block entity's compound. `store_entry` takes a position and cannot
touch an entity at all (the signature is the guard), `entry_at` reads it back, and the
screen's data slot still shows the typed length. Opening the screen, pressing Enter and a
wrong or right submission all clear it; a save holds only `code` (salted digest), `salt`,
`mode`, `status` and `signal`. A key written by the previous build is scrubbed on the
keypad's first tick (`scrub_legacy_entry`) instead of being read.

Tests (in `support.rs`, run as `game::securitycraft_state::tests`):
`the_typed_digits_live_outside_the_saved_compound` (a save/reload regression: the compound
never contains the typed code), `a_legacy_saved_entry_is_scrubbed_not_read`, and
`two_keypads_keep_their_own_digits`. The entry no longer needs the "never in plain text"
claim qualified — it is now true.

Verified: `python3 tools/horizon.py test` in a build slot — staged compile `cargo_exit: 0`,
**31/31** tests pass with the widened `game::securitycraft` filter, including
`game::securitycraft_state::tests::the_typed_digits_live_outside_the_saved_compound`,
`a_legacy_saved_entry_is_scrubbed_not_read` and `two_keypads_keep_their_own_digits`
(`ports/_shared/evidence/securitycraft/review-repairs-test.log`).

Verified after the change: `tools/e2e.sh` — **PASS + `EXIT:0`**: a fresh keypad sets a code
without opening anything, a wrong code leaves the door closed, the right code powers the
keypad and opens the reinforced door, the door closes when the signal runs out, a keypad with
no door powers and opens nothing, an empty submit stores nothing, and a hand click cannot open
the door. The readout shows `entered=` for a keypad that has typed nothing, i.e. the typed
digits are no longer in the saved compound
(`ports/_shared/evidence/securitycraft/e2e.log`).

Artifact: `securitycraft.hnmod` **29,414 B** `2fe90376c455bb5e9715c89900740da43f41d19659040749d81f27f12ddc9d39`
(content `securitycraft.hmod`).

## Migration to the SDK format (2026-11-18, SDK `0b14f8a`)

Horizon's mod-API merge (#16941, launcher ≥ 0.2.70, PR #17992) retired the `.hnmod` container, and
the registry closed this port's submission (**PR #839**) with *"republish this as a native `.hmod`
with the SDK from the next Nightly"*. The port is now one flat package; only the glue, the manifest,
the packaging and one carried data field changed.

- **Pin:** Horizon **`0b14f8acfd97fa2c750e42795249dcc981178ca4`** (nightly 2026-11-18), horizon-mixins
  **`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`**, mod API **`0.2`** (SDK fetched into `.horizon/sdk/`
  by `cargo horizon-mod`, never packed).
- **Version:** the port's own **0.2.0** (the retired bundle was 0.1.0; a resubmission is always a
  new version).
- **Class + tier** unchanged: class **content**, tier **deep** in the pack's row, delivered as the
  **logic + machines** shape the two blocks need (block entity, menu, screen, redstone) — no new
  feature, no re-tiering.

### File map (created / deleted)

| Created | What it holds |
|---|---|
| `horizon-mod.toml` | the only manifest: `id = "securitycraft"`, `version = "0.2.0"`, `api = "0.2"`, `side = "both"`, `capabilities = ["registries"]`, `[native]` with the exact `game`/`horizon`/`mixins` |
| `Cargo.toml` | the crate: `horizon-mod-api` from `.horizon/sdk/` + `sha2 = "0.10"` (the carried rules module's one dependency) |
| `Cargo.lock` | the resolved pins for `sha2`/`cpufeatures`; **inside the package** (see trap 2) |
| `src/lib.rs` | the one `#[mod_api::horizon_mod] impl Hooks` (`register`, `register_commands`, `run_mod_command`) and the keypad's `BlockPart`/`BlockEntityPart` |
| `src/support.rs` | the game glue: saved-data helpers, the block entity's payload, the screen's rectangles/drawing, the menu buttons, redstone, placement, the two harness commands, and its 4 tests |
| `src/runtime.rs` | the retired `runtime.rs`, **byte-identical** (SHA-256 `1b2744a909c36c98d4c78dc09a28a060709c1fa17543ffed571f5c384fb1756a`, `cp` then `cmp`, and the same hash inside the package), 28 tests |
| `assets/`, `data/` | the retired `content/assets` + `content/data`, unchanged except one field (trap 1) |
| `LICENSE-NOTICE.md` | licence provenance, inside the package |
| `securitycraft.hmod` | the delivered package (port root) |
| `.gitignore` | `/target`, `/.horizon` |

| Deleted | Why | Where it went |
|---|---|---|
| `mixins/securitycraft/` (`horizon-mixin.toml`, `support.rs`, `runtime.rs`, one helper per hook, `data/securitycraft-content.hmod`) | the plan/injection schema and per-hook helpers are not part of any SDK package | `runtime.rs` → `src/runtime.rs` (byte-identical); the hook bodies → `src/lib.rs` Parts + `src/support.rs`; the glue's 3 tests → `src/support.rs` |
| `content/` (`horizon-mod.toml`, `assets/`, `data/`, `target/`, `securitycraft.hmod`) | a second package; the flat package carries content itself | `assets/` + `data/` at the package root; the built `.hmod` is evidence |
| `securitycraft.hnmod`, `securitycraft-unified.hmod` | the retired container (and the abandoned unified route) | evidence only — neither must be submitted |
| `compatibility.json` | the pin is `[native]` in `horizon-mod.toml` | evidence |
| `rust-toolchain.toml` | not part of any new package; the SDK's toolchain decides | evidence |
| `tools/horizon.py`, `package.py`, `package_unified.py`, `notice.py`, `test_stage.py`, `test_template.py`, `audit/`, `hmod-load.sh`, `e2e-embedded.sh`, `e2e-unified.sh` | the staged/mixin build and packaging machinery; there is no stage/plan/pack step any more | evidence |
| `.github/` (the template fixture workflow) | it clones horizon-mixins and runs `tools/test_template.py`, neither of which exists at this pin | evidence |

Kept on purpose: `tools/e2e.sh` (the in-game scenario is still the only behaviour oracle; a
`STATUS` header explains the launcher-built game it now needs), `FINDINGS.md`, `notes.md`,
`LICENSE`, `README.md` (rewritten for the flat layout), `VALIDATION.md`, `AGENTS.md` (rewritten).

### Helper → hook table

| Retired `[[injection]]` | SDK 0.2 (where) | Mapping |
|---|---|---|
| `block_entity` HEAD (`entity: &mut Option<(String, Compound)>`) | `BlockEntityPart::block_entity` → `Option<Compound>` (`src/lib.rs`) | the block entity type owns the id now (`r.block_entity_type("keypad").blocks(&[…])`), so the hook only supplies an empty compound |
| `block_entity_ticks` HEAD (`ticks: &mut bool`) | `BlockEntityPart::block_entity_ticks` → `event.ticks = true` | unchanged |
| `block_entity_container` HEAD (`container: &mut Option<ModContainer>`) | **no hook**: `r.block_container(&block, ModContainer { … })` in `Hooks::register` | one hidden slot, no faces, `menu = Some("securitycraft:keypad")` |
| `block_entity_tick` HEAD (game, pos, `entity: &mut ModBlockEntity`) | `BlockEntityPart::block_entity_tick` (`event.pos`, `event.entity: ModBlockEntityView`) | the same countdown; `powered=false` through `host.set_block_property`; `event.entity.data` carries the six data slots |
| `right_click_block` HEAD (`canceled`) | **`BlockPart::use_item_on` and `use_without_item`** returning `Option<InteractionResult>` | sets `mode`/`status` in the saved data when unpowered and answers `None` (the content block's own use opens the menu); a powered keypad answers `Some(Fail)`, which ends the click as the retired `canceled = true` did |
| `screen` HEAD (`screen: &mut Option<NativeScreen>`) | `BlockEntityPart::screen` → `Option<Screen>` | the same 176×226 panel, one hidden slot, inventory at y=140 |
| `screen_draw` HEAD (`game`, `batch: HudBatch`, `origin`) | `BlockEntityPart::screen_draw` with `event.draw: &mut dyn DrawContext` | `native_fill`/`native_text`/`native_text_width` → `DrawContext::fill`/`text`/`text_width` (ARGB, so the retired RGB colours gained `0xff`) |
| `screen_click` HEAD (`button: &mut Option<i32>`) | `BlockEntityPart::screen_click` → `Option<i32>` | the same 12-rectangle hit test, now through `support::key_rect` |
| `menu_button` HEAD (game, pos, `entity`, `id`) | `BlockEntityPart::menu_button` (`event.context.id`, `event.context.pos`, `event.entity`) | unchanged: digit/backspace/submit, then `powered=true` and 60 ticks' signal on `Open` |
| `block_signal` HEAD (`signal: &mut i32`) | `BlockPart::block_signal` (`BlockSignalEvent { state, signal, … }`) | 15 on every face while `powered=true` |
| `is_signal_source` HEAD (`source: &mut bool`) | `BlockPart::is_signal_source` (`IsSignalSourceEvent { state, source }`) | every keypad state is a signal source |
| `state_for_placement` HEAD (`answer`) | `BlockPart::state_for_placement` → `Option<Option<BlockState>>` | `level.state_with_property(state, "facing", facing_from_yaw(context.yaw))` |
| `register_commands` HEAD (`commands: &mut Vec<NativeCommand>`) | `Hooks::register_commands` (`event.commands: Vec<Command>`) | `/securitycraft info <pos:block_pos>` and the op-level-2 `/securitycraft code <pos:block_pos> <code:word>` |
| `perform_command` HEAD (raw line) | `Hooks::run_mod_command` (parsed `CommandInvocation`) | the same two usages, read through typed arguments; feedback through `host.commands().feedback` |
| `embedded-content` (`content_root` HEAD) | **gone** | the flat package carries `assets/`/`data/` inside its own `.hmod`; the cache write, the `native_data!` blob and the control leg have no purpose |

`runtime.rs` is untouched: `valid_code`, `hash_code`, `new_salt`, `submit`, `after_submit`,
`button`, `Mode`, `Action`, `Entry`, `tick_signal`, `facing_from_yaw`, `DEFAULT_SIGNAL_TICKS`,
`BUTTON_BACKSPACE`, `BUTTON_SUBMIT`, `MAX_CODE_LEN` are called exactly as before; the new glue only
converts between the SDK's types and theirs (`Compound` keys through `Tag::String`, the level's
`LegacyRandom` for the salt, `ModBlockEntityView` for the payload).

### Traps this migration cost

1. **The content schema changed one field name.** `cargo horizon-mod build` refused
   `data/securitycraft/horizon/item/keypad_item.json`:
   `unknown field 'place_block', expected one of 'template', 'max_stack_size', 'rarity', 'components', 'crafting_remainder', 'block', 'arm_pose'`.
   An item that places a block now says `"block": "securitycraft:keypad"`. Nothing else in `data/`
   or `assets/` needed a change (blockstates, models, textures, loot, recipe, tag, lang and the
   `horizon/menu/keypad.json` menu all validated as carried).
2. **A registry dependency is the first in an SDK port, and it ships its lock.** The carried
   `runtime.rs` imports `sha2`, so the crate needs `sha2 = "0.10"` (resolved to 0.10.9, cached on
   this box). `cargo horizon-mod build` then packs `Cargo.lock` — the opposite of `imfast`'s trap 5:
   there the lock changed a 7,570 B artifact into 23,133 B of *wrong* versions, while here the lock
   is this package's only record of its pins and belongs inside it. The launcher builds with
   `horizon-launcher native-build … `, and a registry dependency additionally needs
   `horizon-launcher native-lock .` on the machine that builds the game — recorded as a gap, because
   no launcher is installed here.
3. **A `&dyn LevelHost` has no block metadata.** `block_signal`/`is_signal_source` are given a
   `LevelHost`, not a `Host`, so `host.block_states()` (the `BlockMetadata` table a property read
   needs) is out of reach. `powered` is therefore read from the state's own canonical form
   (`level.state_string(state)` contains `powered=true`) — honest, and exact for this block, but a
   gap worth an upstream issue: *"a `LevelHost` block-property read, so a state-only hook does not
   parse a serialised state"*.
4. **Command argument kinds changed.** `<code:string>` is not a kind at API 0.2 (`word`, `text`,
   `integer`, `number`, `boolean`, `player(s)`, `entity/ies`, `item`, `block_pos`, `vec3`, …); the
   digit string is a `<code:word>`.
5. **`build-slot.sh` does not `cd` into the port** and its own staged steps do not apply to an SDK
   package: it is used as a **lease only** (`--step test|lint|build|check -- bash -c 'cd
   ports/securitycraft && …'`). Never a bare `cargo`, never `--target-dir`.
6. **`cargo horizon-mod build` packs root files.** `README.md`, `LICENSE`, `LICENSE-NOTICE.md` and
   `Cargo.toml` go in as they are, so a stale README describing `mixins/` would ship inside the
   package; rewriting it for the flat layout is part of the migration, not a nicety.
7. **`capabilities` is a manifest field, but the check report prints `"capabilities":[]`** for a
   native mod even though this package really registers blocks — do not "fix" the manifest from the
   report (the same trap `repeatable_trial_vaults` recorded).
8. **`.horizon/sdk` can be copied instead of fetched.** The pinned SDK is cached in the campaign at
   `ports/_shared/sdk/0b14f8a/` and unpacked in every migrated port; `cp -a ../imfast/.horizon/sdk
   .horizon/sdk` gave the tool its `SDK 0b14f8a … in ./.horizon/sdk` line with no network.
9. **The retired e2e cannot be re-run here.** It needs a launcher-built game carrying this package
   (`horizon-launcher native-build … --trust-native-code`) and there is no game build at `0b14f8a`
   (the shared binaries are at `1d63e0a5` and `41f822b6`), so `tools/e2e.sh` is kept with a
   `STATUS` header and the 0.1.0 in-game run stands as the behaviour's evidence.
10. **Two builds give the same bytes.** `cargo horizon-mod build` twice: 43,969 B, SHA-256
    `5c7423f9…e6dc` both times (deterministic zip timestamps).

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port

### Verification (SDK `0b14f8a`)

Every step ran in a `ports/tools/build-slot.sh` lease with `CARGO_INCREMENTAL=0`, locally
(`BUILD_LOCAL=1`), on the box's rustc 1.97.0; logs in
[`../_shared/evidence/securitycraft/sdk-0b14f8a/`](../../_shared/evidence/securitycraft/sdk-0b14f8a/).

| Check | Command | Result |
|---|---|---|
| Runtime carried | `sha256sum src/runtime.rs` + `cmp` with the retired file | `1b2744a9…56a`, **byte-identical** (`runtime-carry.log`), and the same hash for `unzip -p securitycraft.hmod src/runtime.rs` |
| Rules tests first | `cargo test --offline` before any glue existed | `28 passed; 0 failed` |
| Tests with the glue | `cargo test --offline` | **32 passed**, 0 failed (28 runtime + 4 glue) (`sdk-sc-test.log`) |
| Formatting | `cargo fmt --check` | clean (`sdk-sc-fmt.log`) |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, 0 warnings (`sdk-sc-clippy.log`) |
| Package | `cargo horizon-mod build` ×2 | `target/horizon-mod/securitycraft.hmod`, EXIT 0, identical bytes twice (`sdk-sc-build.log`, `sdk-sc-build2.log`) |
| Delivered | `cp target/horizon-mod/securitycraft.hmod ./securitycraft.hmod` | **43,969 B**, SHA-256 `5c7423f9702e3cc2e0dca45bd3947c489b646231f2a83aebbb338c422d34e6dc`, **42 entries** (`horizon-mod.toml`, `Cargo.toml`, `Cargo.lock`, `LICENSE`, `LICENSE-NOTICE.md`, `README.md`, `src/{lib,runtime,support}.rs`, `uses.json`, 6 `data/` files, 23 `assets/` files) |
| Registry check | `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.0 (native-mod, format native-1/0b14f8a…/e59da90…, for 26.3)`, 43,969 B, same hash, **EXIT 0** (`sdk-sc-check.log`, `sdk-sc-check-json.log`) |
| Fits the pinned build | `cargo horizon-mod fits securitycraft.hmod --build nightly` | `SecurityCraft:` / `0b14f8a  made for`, **EXIT 0** (`sdk-sc-fits.log`) |
| What it uses | `cargo horizon-mod check … --uses` (packed `uses.json`) | **375 entries**, 50 of them hook surfaces: `block_entity`, `block_entity_ticks`, `block_entity_tick`, `screen`, `screen_draw`, `screen_click`, `menu_button`, `block_signal`, `is_signal_source`, `state_for_placement`, `use_item_on`, `use_without_item`, `register_commands`, `run_mod_command` — the ten Part methods plus the two command hooks (`sdk-sc-uses.json`) |
| Skills line | `python3 ports/tools/check-skills.py --notes ports/securitycraft` | see below |

### Gaps after the migration

1. **No in-game run at `0b14f8a`** — no launcher and no game build at this pin (trap 9). Everything
   else here is carried logic, type-checked glue and the package's own check; the first slice at a
   launcher-capable box runs `tools/e2e.sh` and records the transcript.
2. **No `BlockMetadata` from a `&dyn LevelHost`** (trap 3): `powered` is read from the serialised
   state. Issue-shaped, not worked around.
3. **A registry dependency needs `horizon-launcher native-lock .`** on the building machine
   (trap 2); nothing here can prove that step.
4. **The slice's own gaps are unchanged** from the retired bundle: owner/allowlist/denylist, the
   smart and harming modules, the disguise module, the `disabled` option, waterlogging,
   ceiling/floor mounting, the passcode chest/barrel/furnace/smoker, the keypad door and trapdoor,
   the universal block remover/reinforcer and the reinforced-block family, cameras, mines, lasers,
   scanners, the alarm, display cases, the reinforced door's in-world recipe, the owner-only
   breaking speed, and the mod's config file.

### Changelog for the resubmission

> Supersedes #839, closed because Horizon retired `.hnmod` (#17992). Changes: one flat SDK package
> with `api = "0.2"` and `[native]` pinned to `0b14f8a` / `e59da90`; the retired plan/injections
> are now `impl mod_api::Hooks` methods — the keypad is a `BlockEntityPart` attached to its own
> block entity type (`block_entity`, `block_entity_ticks`, `block_entity_tick`, `screen`,
> `screen_draw`, `screen_click`, `menu_button`) and its redstone/placement/use are `BlockPart`
> moments (`block_signal`, `is_signal_source`, `state_for_placement`, `use_item_on`,
> `use_without_item`); its container and content menu are declared once in `register`; the content
> half now ships inside the package (`assets/`, `data/`), so the embedded-content cache write is
> gone, with one field renamed by the schema (`place_block` → `block`); `runtime.rs` and its tests
> are byte-identical. Version 0.2.0.

## Review fixes (2026-11-18, PR #1197)

Two findings on the keypad:

1. **Plaintext PIN input was shared by XYZ alone.** The button handler ignored the acting player
   and closing a menu left the buffer behind, so another session at the same keypad, or a keypad
   at the same coordinates in another dimension, could modify or submit someone else's digits.
   **Fix:** every buffer is keyed by `Session { dimension, pos, player }`; the digits are cleared
   when the screen is opened (`on_use`), when a menu closes (`menu_closed`), when the block menu
   closes for any reason (`player_container_close`), and when the code command re-sets the keypad
   (`clear_keypad`). `data_slots`/`keypad_info` read only the acting player's session.
2. **No retry limit, and PINs as short as one digit.** **Fix:** `MIN_CODE_LEN = 4` in
   `valid_code` (both the set screen and `/securitycraft code`; a too-short submit is
   `Action::TooShort`, status 5), and a server-side `Throttle` per session: five wrong codes start
   a 10-second lockout (status 6) checked before any digest comparison, with a correct code
   resetting it. The budget deliberately outlives a screen close.

**Tests.** `a_session_is_the_world_the_player_and_the_keypad`,
`a_too_short_code_is_refused_before_any_comparison`,
`five_wrong_codes_lock_the_session_out_for_ten_seconds`, `a_correct_code_clears_the_budget`, and the
updated `a_code_is_four_to_twenty_ascii_digits`.

**In-game.** Phase 2 refuses a three-digit set (status 5); phase 3b types `12`, closes, reopens and
reads `entered=` empty; five wrong codes then make the right one status 6 (door closed); after the
lockout the right code powers the keypad and opens the door. Evidence:
`../_shared/evidence/securitycraft-e2e/e2e-launcher.log` (`PASS` + `EXIT:0`) and
`e2e-launcher-control.log` (`EXIT:1`); checker green.

**Runtime file.** `src/runtime.rs` now carries these new rules (minimum, `Action::TooShort`,
`Throttle`) on top of the retired bundle's byte-identical copy; its new sha256 is
`8f78aba553247a123cac17888e593b81c52c84c230d0f95de010c0b97ecb03f3`. The retired file's sha
(`1b2744a9…`) records the pre-review provenance.

**Package.** `securitycraft.hmod`, **0.2.1**, 45,092 B, sha256
`9bb21d4c189066b6b1720f8df235b3056e0d0047586b59f260a04c0aed490830`; two builds byte-identical,
`check` and `fits --build 0b14f8a` exit 0.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port, rust-review

## Slice 3 — the harming module (2026-11-21, SDK `0a875da`)

**Slice.** The gap line this job comes from is the port's own list: *"Owner/allowlist/denylist;
the smart and harming modules; the disguise module; the `disabled` option; …"*. From it this slice
takes **the harming module**, and the owner it needs to install one. Class **content**, tier
**deep**; the delivered shape is the port's existing **logic + machines** half (block entity, menu,
screen, redstone) plus one carried item and one carried damage type — no re-tiering.

**Why it fits and why it is proven with one player.** Upstream's `ModuleItem.useOn` installs a
module only for the block's owner, and `IPasscodeProtected.onIncorrectPasscodeEntered` hurts the
player for a wrong code when the harming module is present (`incorrectPasscodeDamage` = 4, two
hearts). Both effects belong to the keypad the port already ships, so the slice needs no camera,
renderer or dimension, and its in-game assertion (health 20 → 16 on a wrong code, unchanged
without the module) is fail-capable with a single player and a differential keypad. The owner gate
is a pure rule with a unit test; a *second* player cannot be driven by the single-player
`horizon-ctl` harness, so the in-game leg proves the owner installs and the differential, not the
stranger's refusal.

### Upstream read (`Geforce132/SecurityCraft`, branch `1.21.1`, commit `c4d35b0c8bf85c2a94c37a1f8ce37ef5ce1a6aa8`)

Behaviour only; this remains a clean-room Rust rewrite. Files read: `items/ModuleItem.java`
(`useOn`: `IModuleInventory`, `IOwnable.isOwnedBy`, `acceptsModule`, `!hasModule`, `insertModule`,
creative keeps the stack), `api/IModuleInventory.java` (`insertModule`, `hasModule`,
`dropAllModules`), `api/IPasscodeProtected.java` (`onIncorrectPasscodeEntered`: smart -> cooldown,
harming -> hurt then `closeContainer`), `misc/CustomDamageSources.java`
(`securitycraft:incorrect_passcode`), `ConfigHandler.java` (`incorrectPasscodeDamage` default 4),
`SCContent.java` (`harming_module`, `ModuleItem(…, HARMING, false)`), `blockentities/KeypadBlockEntity.java`
(accepted modules: allowlist, denylist, disguise, smart, harming). Data read from the jar:
`data/securitycraft/recipe/harming_module.json` (III / IPI / ISI, 7 iron + paper + arrow),
`data/securitycraft/damage_type/incorrect_passcode.json` (`exhaustion` 0.1, `message_id`
`securitycraft.incorrectPasscode`, `scaling` `when_caused_by_living_non_player`), the death-message
lang lines, the item model and the 16×16 texture.

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained the two tests first, with `may_install` and `wrong_code_damage` stubs that
kept the old behaviour; `cargo test --offline` in a slot then failed with:

```
---- runtime::tests::a_harming_module_damages_a_wrong_code stdout ----

thread 'runtime::tests::a_harming_module_damages_a_wrong_code' (73342) panicked at src/runtime.rs:656:9:
assertion `left == right` failed: two hearts, as upstream's incorrectPasscodeDamage default
  left: None
 right: Some(4.0)

---- runtime::tests::only_the_keypad_owner_may_install_a_module stdout ----

thread 'runtime::tests::only_the_keypad_owner_may_install_a_module' (73361) panicked at src/runtime.rs:671:9:
assertion failed: may_install(owner, 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef)
```

Log: `ports/_shared/evidence/securitycraft/sdk-0a875da-red.log`. The rules then became
`owner == Some(player)` and `harming.then_some(INCORRECT_PASSCODE_DAMAGE)`; all 40 tests pass.

### What the slice implements

- **Owner on placement.** The key panel item gets an `ItemPart::on_block_placed_by`; the placer's
  UUID is saved as `owner` (32 hex digits) on the keypad's block entity. A dispenser place has no
  placer and leaves the keypad unowned, as upstream's `IOwnable` has no owner there either.
- **Install.** `BlockPart::use_item_on`/`use_without_item` check the held stack before the block's
  own use (upstream `ModuleItem.useOn` runs before the keypad's use): the owner's harming module is
  added to the saved `modules` list once, and one item leaves the hand through
  `ItemPlace::PlayerHand::extract` (a creative hand keeps it, as upstream's `!isCreative()` guard).
- **Damage.** On a wrong submission `IPasscodeProtected`'s rule runs: `entity_hurt` with
  `securitycraft:incorrect_passcode` and 4 health points against the player who submitted, only
  when the module is installed. A right code and an empty/too-short entry hurt nothing.
- **Drop.** `Hooks::block_drops` adds the module item back when a keypad breaks, reading the saved
  data from the removed block entity (`IModuleInventory.dropAllModules`). *(Superseded by the
  PR #1544 review fix: a level-side removal never reaches `block_drops`, so the drop now runs from
  `block_changed` + `level_tick_post`; see the last section.)*
- **Content.** `securitycraft:harming_module` (stack 1, the jar's model and texture), its shaped
  recipe, the `securitycraft:incorrect_passcode` damage type, the death-message lang lines, and the
  creative-tab entry.
- **Readout.** `/securitycraft info` gains `modules=none|harming` and `owner=set|none` so the
  harness (and a server operator) can read the state; both are harness additions, not gameplay.

### Verification (SDK `0a875da`, 2026-11-21)

Every step ran in a `ports/tools/build-slot.sh` lease with `CARGO_INCREMENTAL=0`; the SDK steps ran
locally (`BUILD_LOCAL=1`, the remote box has no `cargo-horizon-mod`), on rustc 1.97.0. Logs are in
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/).

| Check | Command | Result |
|---|---|---|
| Tests | `cargo test --offline` | **40 passed**, 0 failed (`sdk-0a875da-test.log`) |
| Formatting | `cargo fmt --check` | clean |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`sdk-0a875da-clippy.log`) |
| Package ×2 | `rm -f Cargo.lock; cargo horizon-mod build` twice + `cmp` | **identical** (`sdk-0a875da-build.log`) |
| Delivered | `securitycraft.hmod` | **52,759 B**, SHA-256 `3497bfcca16344bb6d6f4dd03b48ae6e125aabfcbb1d7d87023a0ab445681d11`, **47 entries**, **no `Cargo.lock`** |
| Registry check | `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.2 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, **EXIT 0** (`sdk-0a875da-check.log`) |
| Pinned build | `cargo horizon-mod fits securitycraft.hmod --build 0a875da` | `0a875da  made for`, EXIT 0, artefact SHA quoted in `sdk-fits.log` |
| Another build | `cargo horizon-mod fits securitycraft.hmod --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, same artefact SHA in `sdk-fits-other.log` |
| Gate | `python3 ports/tools/verify-sdk-package.py securitycraft` | **1/1** |
| In game PASS | launcher-built game carrying the package | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`) |
| Control | the same scenario on the unmodified Nightly (`GAME=$CONTROL_GAME`) | **`EXIT:1`** at phase 1, the mod's ids unknown (`e2e-control.log`) |
| SELFTEST (door) | `SELFTEST=1` | **`EXIT:1`** (`e2e-selftest.log`) |
| SELFTEST (module) | `SELFTEST=harming` | **`EXIT:1`** at phase 12, the differential expected the missing damage (`e2e-selftest-harming.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=5 ok=5`, exit 0 |

Transcript quoted from `e2e-launcher.log`:

```
recipe result: securitycraft:harming_module
grid slots still holding an item: 0
fresh module keypad: securitycraft keypad 16 101 9 code=none entered= mode=check signal=0 powered=false status=0 modules=none owner=set door=none
after installing the module: securitycraft keypad 16 101 9 code=set entered= mode=check signal=0 powered=false status=2 modules=harming owner=set door=none
module still carried after a creative install: 1
wrong code with the harming module: … status=1 modules=harming owner=set door=none health 20.0 -> 16.0
right code with the harming module: … status=3 modules=harming owner=set door=none health 16.83333396911621 -> 18.666667938232425
break: {"block":"minecraft:air","drops":{"securitycraft:harming_module":1,"securitycraft:keypad_item":1}}
wrong code without the module: … status=1 modules=none owner=set door=none health 19.333332061767575 -> 19.333332061767575
PASS: …; the harming module recipe crafted from seven iron, paper and an arrow and consumed them; the placer became the keypad's owner, the owner installed the module, a wrong code took two hearts and a right code none, and the module dropped when the keypad broke; a keypad without the module did not hurt a wrong code
EXIT:0
```

The two-hearts value is read on the tick after the submit; reading it after the next `/securitycraft
info` (six more ticks) shows 16.83 because full-food regeneration has already healed some of it —
the first run of this phase caught that and the read was moved before the extra wait.

### Coverage of this slice

| Family | Status |
|---|---|
| `securitycraft:harming_module` item (give, read back, install) | **tested** — phase 10 (`modules=harming`) |
| harming module recipe (III/IPI/ISI) | **tested** — phase 9: output id/count and an emptied grid (ingredients consumed) |
| wrong-code damage with the module | **tested** — phase 10: 20.0 → 16.0 (two hearts) |
| right code with the module | **tested** — phase 10: no loss |
| keypad without the module (differential) | **tested** — phase 12: no loss |
| module drop on break | **tested** — phase 11: `drops` names the module |
| owner recorded on placement | **tested** — phase 10: `owner=set` |
| non-owner install refused | **unit test** `only_the_keypad_owner_may_install_a_module`; not in-game (the harness has one player) |
| allowlist / denylist / smart / disguise modules | **not ported** — the next module slices |
| customize screen (remove/toggle a module) | **not ported** — no module inventory screen yet |
| container closes after a harming hit | **not ported** — upstream's `player.closeContainer()`; the screen stays open here |
| smart-module cooldown | **deviation kept** — the port's throttle is unconditional since review #1197, so a keypad without the smart module still rate-limits |

### Deviations and gaps recorded by this slice

1. **Modules are stored as ids, not item stacks.** Upstream saves an `ItemStack` list; the port
   saves `modules` as a list of item-id strings. Installing, the effect and the drop are faithful;
   a customize screen that round-trips components would need the stacks.
2. **Only the harming module's key is resolved for the drop**, at registration
   (`HARMING_MODULE_ITEM`): a `block_drops` listener has a `LevelHost`, not a `Host`, so it cannot
   resolve an id at break time. A later module adds its key the same way.
3. **The recipe's ingredients are vanilla ids.** Upstream keys the iron on `c:ingots/iron` and the
   arrow on `minecraft:arrows`; the pack's convention tags are not shipped here, so the carry uses
   `minecraft:iron_ingot` and `minecraft:arrow`, the same items the tags resolve to in ATM10.
4. **Who may set the first code is still open.** The owner is now saved, but the set screen and
   `/securitycraft code` do not yet check it (upstream's `verifyPasscodeSet` refuses a stranger).
   That belongs to the owner/allowlist slice.
5. **Creative is invulnerable**, so the damage phase switches to survival; the module install phase
   stays in creative to prove the `!isCreative()` keep-the-stack rule.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port, rust-review

## Review fixes (2026-11-21, PR #1544) — 0.2.3

Three findings on 0.2.2 (`levzzz5154`): ship the `Cargo.lock` the launcher's clean build needs,
preserve the installed module when the removal is not a loot roll, and keep the upstream MIT
copyright line verbatim. Each was reproduced red before the change; the reds and their logs are
quoted below.

### 1. The shipped package carries its `Cargo.lock`

**Red (the archive exactly as published, 0.2.2).** The package was extracted into a fresh
directory (no `target/`, no build tree) and given to the launcher's clean build:

```
$ ports/_shared/bin/launcher-0.2.92/horizon-launcher native-build \
      ~/.cache/horizon-e2e/red-lock/securitycraft-0.2.2 --instance e2e --trust-native-code --json
Checking 1 mod
Using the mod tools for the Nov 20 update kept from an earlier build
Prebuilt game: only the mods compile (optimized)
Compiling the mods against the prebuilt game
error: /home/adlf/.cache/horizon-e2e/root/data/horizon-launcher/native/mods.incoming/securitycraft/Cargo.lock: No such file or directory (os error 2)
NATIVE_BUILD_EXIT:1
```

Log: `../_shared/evidence/securitycraft/review-1544-red-lock.log`. The same pair was then run on
the **final** archive so the receipt belongs to the bytes that ship: with the lock removed from the
extracted 0.2.3, the identical error (`review-1544-red-lock-final.log`).

**Fix.** `Cargo.lock` (49 packages, sha256 `8d448753f648…b296315`) is packed in the archive and
the build step no longer runs `rm -f Cargo.lock` for this port. The archive now has **48 entries**
(the 47 content/code files + `Cargo.lock`).

**This is a deliberate, package-scoped exception** to the campaign's usual lock-free package rule
(ARCHITECTURE.md §5, HANDOVER §0al). The rule exists because `cargo test` writes a lock that rides
into a content-only package where nothing needs it. This package **declares a registry crate**
(`sha2 = "0.10"`, the salted digest in `src/runtime.rs`), so a package without the lock cannot be
built by the launcher at all — the reviewer's finding. The gate now agrees:
`verify-sdk-package.py` prints `ok  packed Cargo.lock (declares a dependency)  48 entries; the
launcher's clean build needs it`, and still refuses a lock in a package that declares no dependency.
The exception is written in `Cargo.toml` beside the dependency as well.

**Green (clean cache + receipt).** A fresh extraction of the final archive, no build tree:

```
$ ports/_shared/bin/launcher-0.2.92/horizon-launcher native-build \
      ~/.cache/horizon-e2e/red-lock/securitycraft-0.2.3-final --instance e2e --trust-native-code --json
Checking 1 mod
Prebuilt game: only the mods compile (optimized)
Compiling the mods against the prebuilt game
Native mod adds 9 registry crates
Registry dependencies are native code. Their build scripts and proc macros run during compilation, before the game starts.
Build scripts: generic-array 0.14.7
Installing the build
Your mods are built (took 6 s).
native-0a875da-6744658cf70e built and selected for its instance.
NATIVE_BUILD_EXIT:0
```

The receipt is [`../_shared/evidence/securitycraft/review-1544-lock-receipt.md`](../../_shared/evidence/securitycraft/review-1544-lock-receipt.md)
(archive sha, launcher version, both logs); the nine
registry crates (`sha2`, `digest`, `block-buffer`, `crypto-common`, `generic-array`, `typenum`,
`cpufeatures`, `cfg-if`, `libc`) are exactly the graph the lock pins. The launcher's own downloaded
crate cache is shared, as for every other port; what is fresh is the package directory and the
whole build of the mod against the prebuilt game — there is no incremental tree and no lock the
machine could have carried over.

### 2. The installed module survives a removal that is not a loot roll

**Red (unit, rule absent).** The rule was stubbed to return nothing and the test run first:

```
---- support::tests::the_modules_drop_from_the_saved_list_without_a_loot_roll stdout ----

thread 'support::tests::the_modules_drop_from_the_saved_list_without_a_loot_roll' (2602192) panicked at src/support.rs:1153:9:
assertion `left == right` failed: an installed module is dropped by the removal itself
  left: []
 right: ["securitycraft:harming_module"]
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace

test result: FAILED. 40 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out
```

Log: `../_shared/evidence/securitycraft/review-1544-red-unit.log`.

**Red (in game, 0.2.2).** The new phase 11b installed the module, removed the keypad with
`/setblock … minecraft:air` — no loot roll, no player break — and asked the world for item
entities:

```
== phase 11b: a level-side removal leaves the installed module in the world ==
keypad before the level-side removal: securitycraft keypad 18 101 -1 code=set entered= mode=check signal=0 powered=false status=2 modules=harming owner=set door=none
after setblock: minecraft:air
items near the removed keypad: []
FAIL: the installed module vanished with a level-side removal (no item entity)
EXIT:1
```

Log: `../_shared/evidence/securitycraft/review-1544-red-nonloot.log`.

**Root cause, measured.** `block_drops` is a *loot roll*: it runs for a player's or mob's break and
for an explosion's merged loot, but not for a level-side removal, so 0.2.2's module drop never ran
for `/setblock`. The obvious replacement, `pre_remove_side_effects`, was probed on both paths
(`review-1544-probe-nonloot.log`): it **does** run for a player's break (the module was dropped and
picked up — `break: … "picked_up":{"securitycraft:harming_module":1}`), and it **does not** run for
`/setblock` (`items: []`, the module gone). The entity is also already out of the world at
`block_changed` time, so the module list cannot be read there either.

**Fix: keep the list while the keypad stands, drop it when the block is gone.**

- `src/support.rs` keeps the installed-module list per `(dimension id, pos)` (`INSTALLED`),
  refreshed when the module is installed (`on_use`) and on every keypad tick, and forgotten when a
  new block is placed at the position.
- `Hooks::block_changed` (every state commit — player break, `/setblock`, `/fill`, a piston pushing
  a block in, an explosion) sees `old = keypad, new = not keypad`, takes that list and queues it in
  `PENDING_DROPS`.
- `Hooks::level_tick_post` (read-only `block_changed` cannot spawn) spawns each module with
  `LevelRef::spawn_item` at the block's centre with vanilla's default pickup delay of 10, then
  forgets the entry.
- The old `block_drops` module code is removed, so a player's break drops the module exactly once.
  This is upstream's `IModuleInventory.dropAllModules` reached from a hook every removal path
  reaches.

**Green.** Phase 11 (player break) still drops it, and phase 11b (level-side) now leaves it in the
world:

```
break: {"block":"minecraft:air","drops":{"securitycraft:harming_module":1,"securitycraft:keypad_item":1}}
keypad before the level-side removal: securitycraft keypad 22 101 -4 code=set entered= mode=check signal=0 powered=false status=2 modules=harming owner=set door=none
after setblock: minecraft:air
items near the removed keypad: [{"item":"securitycraft:harming_module","count":1,"pos":[22.98380249450912,101.74249315365324,-3.205940992901731]}]
```

Standalone probe on both paths after the fix (`review-1544-probe-nonloot.log`):
`/setblock` → `items: [{"item":"securitycraft:harming_module","count":1,…}]`; a survival break →
`drops: {"securitycraft:harming_module":1}`, `picked_up: {}`.

**Engine behaviour worth recording upstream (HANDOVER §9l candidate).** A level-side write
(`/setblock`, `/fill`) removes the block entity **without** calling
`BlockEntity.preRemoveSideEffects` at this pin, and `block_changed` is the only notice it gives —
with a read-only level and the entity already gone. A mod that must preserve block-entity content
on *every* removal therefore has to maintain the content itself (here: a tick-refreshed stash) and
spawn it at `level_tick_post`. `block_drops` is not a universal removal hook and
`pre_remove_side_effects` is not either; the two together still miss this path.

### 3. The upstream MIT copyright line is kept verbatim

**Red.**

```
$ grep -F "Copyright (c) 2025 The SecurityCraft development team" LICENSE
grep exit: 1
$ head -4 LICENSE
MIT License

Copyright (c) Geforce and contributors (SecurityCraft)
Copyright (c) 2026 AdLf0208 (Horizon port)
$ curl -sS https://raw.githubusercontent.com/Geforce132/SecurityCraft/c4d35b0c8bf85c2a94c37a1f8ce37ef5ce1a6aa8/LICENSE | head -4
MIT License

Copyright (c) 2025 The SecurityCraft development team
```

Log: `../_shared/evidence/securitycraft/review-1544-red-licence.log`. The packaged `LICENSE` had
the same paraphrase, so an artifact-only download did not carry the original line.

**Fix.** `LICENSE` now reads `Copyright (c) 2025 The SecurityCraft development team` verbatim, above
the port's own `Copyright (c) 2026 AdLf0208 (Horizon port)`, and `LICENSE-NOTICE.md` quotes the same
line and the licence URL.

**Upstream author and URL for the listing.** The jar's `META-INF/neoforge.mods.toml` says
`authors="Geforce, bl4ckscor3, Redstone_Dubstep, and ChainmailPickaxe"` and
`license="MIT https://github.com/Geforce132/SecurityCraft/blob/master/LICENSE"`;
`horizon-mod.toml` now carries that author line exactly (beside `AdLf0208` for the port), so the
registry listing names the real authors. Repository: <https://github.com/Geforce132/SecurityCraft>
(`1.21.1` branch, commit `c4d35b0c8bf85c2a94c37a1f8ce37ef5ce1a6aa8`).

### Verification (0.2.3, SDK `0a875da`, 2026-11-21)

Every step ran in a `build-slot.sh` lease with `CARGO_INCREMENTAL=0`; logs are in
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/). The unit-test loop
used `sha2` from the packed lock's pins.

| Check | Command | Result |
|---|---|---|
| Tests | `cargo test --offline` | **41 passed**, 0 failed (`review-1544-test.log`) |
| Formatting | `cargo fmt --check` | exit 0 (`review-1544-fmt.log`) |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`review-1544-clippy.log`) |
| Package ×2 | `cargo horizon-mod build` twice + `cmp` | **identical** (`review-1544-build-1.log`, `-2.log`) |
| Delivered | `securitycraft.hmod` | **57,881 B**, SHA-256 `978a23652d2580b7e0486ff0d7f819c20330593fff3ab140edde5ef1f19e7112`, **48 entries** (incl. `Cargo.lock`) |
| Registry check | `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.3 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, **EXIT 0** (`review-1544-check.log`) |
| Pinned build | `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0, sha `978a2365…` (`review-1544-fits.log`) |
| Another build | `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, sha `978a2365…` (`review-1544-fits-other.log`) |
| Clean launcher build | extracted archive, `native-build` | `native-0a875da-6744658cf70e built`, EXIT 0 (`review-1544-lock-clean-build.log`) |
| Clean build, lock removed | same extraction | `error: …Cargo.lock: No such file or directory (os error 2)`, EXIT 1 (`review-1544-red-lock-final.log`) |
| Gate | `verify-sdk-package.py securitycraft` | **1/1**, incl. `packed Cargo.lock (declares a dependency)` (`review-1544-verify-sdk-package.log`) |
| In game PASS | launcher-built game carrying 0.2.3 | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`) |
| Control | the same scenario on the unmodified Nightly | **`EXIT:1`** at phase 1 (the mod's ids are unknown) (`e2e-launcher-control.log`) |
| SELFTEST (door) | `SELFTEST=1` | **`EXIT:1`**, "expected the door OPEN after a wrong code" (`e2e-selftest.log`) |
| SELFTEST (module) | `SELFTEST=harming` | **`EXIT:1`**, "expected a keypad without the module to hurt the player" (`e2e-selftest-harming.log`) |
| SELFTEST (level removal) | `SELFTEST=nonloot` | **`EXIT:1`**, "expected the module to vanish with a level-side removal" — the phase 11b assertion fails when inverted, on the delivered build (`e2e-selftest-nonloot.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=6 ok=6`, exit 0 |

The control leg now says why it fails (`FAIL: the game refused securitycraft:iron_door_reinforced:
the package is not loaded`) instead of `set -e` aborting silently. Phase 11 also waits for `give`'s
next tick before selecting the pickaxe; a loaded machine made the old ordering race, and the leg
now reports that rather than exiting without a verdict.

`src/runtime.rs` is unchanged by this review (`faafca149260…`), and it is byte-identical inside the
package. `src/support.rs` (`c917494b…`) carries the stash and the two hooks; `src/lib.rs`
(`b536ea84…`) names them.

### Changelog for the resubmission (0.2.3)

> Supersedes #1544. Three review findings fixed: (1) the package now **ships its `Cargo.lock`** —
> it declares `sha2`, and the launcher's clean `native-build` refuses a package that declares a
> registry crate without a lock (`error: …/Cargo.lock: No such file or directory (os error 2)`); the
> same extraction with the lock builds (`native-0a875da-6744658cf70e built`, receipt in
> `../_shared/evidence/securitycraft/review-1544-lock-clean-build.log`). This is a package-scoped
> exception to the lock-free rule, recorded in `Cargo.toml` and here. (2) An installed module now
> survives a removal that is not a loot roll: the drop moved from the loot-only `block_drops` to a
> list kept while the keypad stands (`block_changed` + `level_tick_post`), proven in game with a
> level-side `/setblock` and inverted in `SELFTEST=nonloot`. (3) `LICENSE` keeps upstream's line
> verbatim — `Copyright (c) 2025 The SecurityCraft development team` — and `horizon-mod.toml` names
> the jar's authors; the port's own copyright follows. `src/runtime.rs` is unchanged.

### Coverage after this review

| Family | Status |
|---|---|
| module drop on a player's break | **tested** — phase 11 (`drops` names the module; `picked_up` accepted) |
| module drop on a level-side removal (`/setblock`) | **tested** — phase 11b: an item entity at the keypad's position |
| one removal drops one module (no double drop) | **unit test** `drop_from_the_saved_list…` takes the list once; phase 11's `drops` count is 1 |
| the archive builds on the launcher's clean path | **tested** — `review-1544-lock-clean-build.log`, and the counterfactual without the lock |
| the upstream copyright line travels in the package | **tested** — `unzip -p securitycraft.hmod LICENSE` (red log shows the old paraphrase) |

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port

## Slice 4 — the owner gate on setting a code (2026-11-22, SDK `0a875da`) — 0.2.4

**Slice.** The gap line is this port's own, slice-3 deviation 4:

> **Who may set the first code is still open.** The owner is now saved, but the set screen and
> `/securitycraft code` do not yet check it (upstream's `verifyPasscodeSet` refuses a stranger).

This slice closes exactly that: one pure rule, the set path and the harness control. Class
**content**, tier **deep**; the delivered shape is the port's existing **logic + machines** half
(block entity, menu, screen, redstone) and it adds **no content, no renderer, no new block** — the
rule and its two client/server call sites. Nothing else in the gap list changed.

### Upstream read (this job, `Geforce132/SecurityCraft`, branch `1.21.1`, commit `c4d35b0c`)

Behaviour only, from the pinned commit's files:

| File | What it says |
|---|---|
| `api/IPasscodeProtected.java` | `verifyPasscodeSet`: a passcode already set → `true`; no passcode and `ownable.isOwnedBy(player)` → open the **set** screen; otherwise the player gets `messages.securitycraft:passcodeProtected.notSetUp` and **no screen**, and the method returns `false`. |
| `blocks/KeypadBlock.java` (`useWithoutItem`) | powered → `PASS`; else `verifyPasscodeSet(...)` — only when it returns `true` does the deny/allow/check-screen branch run, so a stranger's click opens nothing. |
| `api/IOwnable.java` | `isOwnedBy(Player)` → `getOwner().isTreatedTheSameAs(new Owner(player))`, so an unowned block (no owner saved) matches nobody. |
| `network/server/SetPasscode.java` (`handle`) | the server refuses the hashed code unless `!player.isSpectator() && (!(pp instanceof IOwnable ownable) || ownable.isOwnedBy(player))` — ownership is checked **again** at the actual set, not only when the screen opens. |

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained `a_stranger_may_not_set_the_first_code` first, with `may_set_code`
stubbed to `true` (the current behaviour). In a slot:

```
---- runtime::tests::a_stranger_may_not_set_the_first_code stdout ----

thread 'runtime::tests::a_stranger_may_not_set_the_first_code' (1531478) panicked at src/runtime.rs:703:9:
a stranger sets nothing, as upstream's verifyPasscodeSet refuses it
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace

test result: FAILED. 41 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out
```

Log: [`../_shared/evidence/securitycraft/slice4-red.log`](../../_shared/evidence/securitycraft/slice4-red.log).
`may_set_code(owner, player)` then became `owner == Some(player)`; **42 passed**, 0 failed.

### What the slice implements

- **The rule.** `runtime::may_set_code(owner: Option<u128>, player: u128) -> bool` — upstream's
  `IOwnable.isOwnedBy`, documented with both places upstream applies it (the set-screen entry and
  the server-side set). It is the same predicate as `may_install` because upstream uses one
  ownable check for both privileges; the two names stay apart because the privileges are.
- **The set-screen entry** (`support::on_use`). A keypad with no code now opens `Mode::Set` only
  for its owner; anyone else gets the click cancelled (`InteractionResult::Fail`, the same answer a
  powered keypad gives — the content block opens the menu itself, so the refusal has to end the
  click) and `status=7` in the readout. That is upstream's "not set up" answer without the chat
  message the drawn panel cannot send.
- **The set submit** (`support::apply_key`). `Mode::Set` + a non-owner is refused before any salt
  or digest is written. Upstream never reaches this state (a stranger never gets the screen), but
  the port's screen can outlive an ownership change and a menu button is client-sent, so the server
  checks too — the same second check `SetPasscode.handle` makes. The refusal is `status=1`
  ("Wrong code": the panel has one failure line) and stores nothing.
- **The harness control** (`/securitycraft code`) got the same gate: only the asking player, when
  they own the keypad, may set a code — it is a set, so it obeys `SetPasscode.handle`'s rule. A
  refusal answers `Only the keypad's owner can set its code.`
- **The counterfactual command** (`/securitycraft owner <pos> <self|stranger|32-hex>`, op level 2).
  A single-player harness cannot drive a second player, so this changes the owner: `stranger`
  writes the fixed harness UUID `deadbeefdeadbeefdeadbeefdeadbeef`, `self` the acting player's.
  It changes the owner **only** — it does not reproduce the Universal Owner Changer's code reset,
  because that block is not ported and the "stranger at a keypad that has a code" state is what
  the harness needs (recorded as a deviation).

### Verification (0.2.4, SDK `0a875da`, 2026-11-22)

Every step ran in a `ports/tools/build-slot.sh` lease with `CARGO_INCREMENTAL=0`; logs in
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/). The launcher's
native build runs one at a time machine-wide, so the game builds waited for the launcher lock.

| Check | Command | Result |
|---|---|---|
| Red | `cargo test --offline` with the rule stubbed | **1 failed / 41 passed** (`slice4-red.log`) |
| Tests | `cargo test --offline` | **42 passed**, 0 failed (`slice4-test.log`) |
| Formatting | `cargo fmt --check` | exit 0 |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`slice4-clippy.log`) |
| Package ×2 | `cargo horizon-mod build` twice + `cmp` | **identical** (`slice4-build-1.log`, `-2.log`); the lock is **kept** (declared `sha2`) |
| Delivered | `securitycraft.hmod` | **59,524 B**, SHA-256 `eb42fd50fa0b81da38a083b2dd0c6b25847133d4aa8705469f15992b07679b91`, **48 entries** (incl. `Cargo.lock`) |
| Registry check | `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.4 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, **EXIT 0** (`slice4-check.log`) |
| Pinned build | `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0 (`slice4-fits.log`) |
| Another build | `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, same artifact SHA (`slice4-fits-other.log`) |
| Clean build of the archive | extracted 0.2.4 → `horizon-launcher native-build` | `Compiling securitycraft v0.2.4`, **`native-0a875da-e141cb80db51 built`**, EXIT 0 (`slice4-clean-build.log`) |
| Gate | `python3 ports/tools/verify-sdk-package.py securitycraft` | **1/1** (`slice4-verify-sdk-package.log`) |
| In game PASS | launcher-built game carrying 0.2.4 | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`) |
| Control | the same scenario on the unmodified Nightly (`GAME=$CONTROL_GAME`) | **`EXIT:1`** at phase 1 (`e2e-control.log`) |
| SELFTEST (door) | `SELFTEST=1` | **`EXIT:1`**, "expected the door OPEN after a wrong code" (`e2e-selftest.log`) |
| SELFTEST (owner) | `SELFTEST=owner` | **`EXIT:1`**, "expected a stranger's code to be stored" (`e2e-selftest-owner.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=7 ok=7`, exit 0 (`slice4-check-e2e-logs.log`) |

Phase 13 quoted from `e2e-launcher.log`:

```
owner keypad: securitycraft keypad 18 101 4 code=none entered= mode=check signal=0 powered=false status=0 modules=none owner=set door=none
a stranger's right click opened 'playing': securitycraft keypad 18 101 4 code=none entered= mode=check signal=0 powered=false status=7 modules=none owner=set door=none
the owner's set screen: securitycraft keypad 18 101 4 code=none entered= mode=set signal=0 powered=false status=0 modules=none owner=set door=none
after a stranger's set submit: securitycraft keypad 18 101 4 code=none entered= mode=set signal=0 powered=false status=1 modules=none owner=set door=none
after the owner's set submit: securitycraft keypad 18 101 4 code=set entered= mode=check signal=0 powered=false status=2 modules=none owner=set door=none
a stranger's code command answered: Only the keypad's owner can set its code.
after a stranger's code command: securitycraft keypad 18 101 4 code=set entered= mode=check signal=0 powered=false status=2 modules=none owner=set door=none
the owner's code after the refused set: securitycraft keypad 18 101 4 code=set entered= mode=check signal=58 powered=true status=3 modules=none owner=set door=none
PASS: …and only the owner may set a keypad's first code — a stranger's click opened no set screen, a set screen that outlived an owner change stored nothing, the owner set it, and a stranger's /securitycraft code was refused
EXIT:0
```

`src/runtime.rs` (`a0fca2d0…`), `src/support.rs` (`d0db7332…`) and `src/lib.rs` (`45f41e01…`)
are byte-identical inside the package (`slice4-packed-src.log`); the rule is the only change to
`runtime.rs`, the three call sites and the owner command are the glue.

The counterfactual is the only way a single-player harness can stand a stranger in front of the
keypad: `/securitycraft owner … stranger` moves the owner, and each leg's assertion would pass
vacuously if the command did nothing (`may_set_code` would then find the acting player the owner
and store the code), so the legs are not self-satisfying. `SELFTEST=owner` inverts the refused-set
assertion on the delivered build and fails exactly there.

### Coverage after this slice

| Family | Status |
|---|---|
| a stranger's right click on a code-less keypad | **tested** — phase 13a: `screen=playing`, `status=7`, `code=none` |
| a set submit from a screen that outlived an owner change | **tested** — phase 13b: `status=1`, `code=none` |
| the owner sets the first code | **tested** — phase 13c: `code=set`, `mode=check` |
| `/securitycraft code` by a stranger | **tested** — phase 13d: refused with `Only the keypad's owner…`, the owner's code still opens the keypad (`powered=true`) |
| the rule itself (owner / stranger / unowned) | **unit test** `a_stranger_may_not_set_the_first_code` |
| allowlist / denylist modules, and their "allowed → open without a code" branch | **not ported** — the next slice |
| the disguise / smart modules, the `disabled` option, waterlogging, ceiling/floor mounting, the passcode chest/barrel/furnace/smoker, keypad door and trapdoor, the reinforced-block family, cameras, mines, lasers, scanners, the alarm, display cases, the frame, the door's in-world recipe, the owner-only breaking speed, the config file | **not ported** — unchanged from slice 1/3 (see the gap list above) |

### Deviations recorded by this slice

1. **A refused set reads `status=1` ("Wrong code").** Upstream never shows a stranger the set
   screen, so it never needs a refusal status; the port's screen can outlive the entry check, and
   the drawn panel has one failure line. No code is written, and `/securitycraft info` reports the
   truth (`code=none`).
2. **`/securitycraft owner` is harness-only and changes the owner alone.** It stands in for a
   second player; upstream's Owner Changer also resets the passcode (`onOwnerChanged`), which the
   harness deliberately does not do so that "a stranger at a keypad that has a code" is reachable.
3. **An unowned keypad is nobody's to set.** A keypad placed by a dispenser, or saved by a build
   before slice 3, has no owner and can no longer have a code set — faithful to `isOwnedBy` on an
   ownerless block, and a behaviour change for such saves (break and replace it with a placer).
4. **No "not set up" chat line** for the stranger: the port's panel is drawn by the mod and the
   refusal is `status=7` in the readout rather than a `messages.securitycraft` line (the mod's
   message keys are not carried).

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port, rust-review

## R9 — the hash is the port's own code (2026-11-23, SDK `0a875da`) — 0.2.5

**Why this slice.** The registry refuses any package whose `Cargo.toml` declares a dependency other
than the SDK (`tools/native-subset/src/manifests.rs`, R9; `var/autopilot/PLAN.md` "R9", read
2026-11-23). This package declared `sha2 = "0.10"` for the keypad's salted digest and packed the
resolved `Cargo.lock`; #1800 (actuallyadditions) was refused at `495701cf` for `serde_json`, so the
rule is enforced, not advisory. The job is a **dependency removal, not a feature**: the keypad,
the reinforced door, the harming module and the owner gate behave exactly as in 0.2.4. Class
**content**, tier **deep** — the delivered shape does not change.

**The decision: implement SHA-256 in `src/runtime.rs`, not drop the digest.** The alternatives were
a weaker hash (a plaintext-equivalent secret in the save) or a new id/kind (impossible: this entry is
published). A hash is 60 lines of well-specified arithmetic, so the port carries its own: `const
SHA256_K` (the 64 round constants), `SHA256_INITIAL`, `sha256` (padding and block loop) and
`sha256_compress` (message schedule and 64 rounds), written from FIPS 180-4, private to the rules
module. No `unsafe` (R15), no `extern` (R16), no macros (R17) — plain functions over `[u8]`/`[u32]`.
`hash_code` now feeds `salt ‖ digits` to it, so the saved bytes (a hex digest plus the salt) and the
NBT shape are unchanged: an existing keypad's code still opens it, which the relaunch leg proves.

**The policy is dead.** "Declare a registry dependency and pack its lock" was right for the
launcher's clean build (0.2.3's review asked for exactly that) and is **dead for publishing**: R9
refuses the dependency, and R10 accepts a lock only as the previous release's. An SDK-only package
ships none. `Cargo.toml` now ends at the SDK path dependency — no `[workspace]` either (R9 refuses
it even empty).

### Red (TDD, before the primitive existed)

`sha2` was removed from `Cargo.toml`, `hash_code` was pointed at a `sha256` stub returning
`[0u8; 32]`, and the new padding vectors were added. In a build slot:

```
---- runtime::tests::the_digest_is_sha256_of_the_salt_then_the_code stdout ----

thread 'runtime::tests::the_digest_is_sha256_of_the_salt_then_the_code' (3262368) panicked at src/runtime.rs:475:9:
assertion `left == right` failed
  left: Some("0000000000000000000000000000000000000000000000000000000000000000")
 right: Some("bad0b4f7cae08eb7c1b5acc763a8ed25242e2c9173e81f3f624b1fa5303cf6ce")

---- runtime::tests::the_hash_matches_the_standard_vectors stdout ----

thread 'runtime::tests::the_hash_matches_the_standard_vectors' (3262370) panicked at src/runtime.rs:486:9:
assertion `left == right` failed: the empty message
  left: "0000000000000000000000000000000000000000000000000000000000000000"
 right: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"

test result: FAILED. 36 passed; 7 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.00s
```

Log: [`../_shared/evidence/securitycraft/r9-red.log`](../../_shared/evidence/securitycraft/r9-red.log).
After the primitive was written: **43 passed**, 0 failed (`r9-test.log`, `sdk-test.log`).

### Test vectors (the digest rule, in `runtime.rs`)

| Message | Expected SHA-256 |
|---|---|
| `bytes.fromhex("000102…0f") ‖ b"1234"` (the existing digest vector) | `bad0b4f7cae08eb7c1b5acc763a8ed25242e2c9173e81f3f624b1fa5303cf6ce` |
| the empty message | `e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855` |
| 55 × `a` (one padded block: the `0x80` and the 8-byte length still fit) | `9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318` |
| 56 × `a` (the length no longer fits; a second block is forced) | `b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a` |
| 1000 × `a` (many blocks) | `41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3` |

The same code under `OTHER_SALT` keeps its vector (`3c98a0ee…cf43`), so the salt is still part of
the message, not of the state.

### Verification (0.2.5, SDK `0a875da`, 2026-11-23)

Every step ran in a `ports/tools/build-slot.sh` lease with `CARGO_INCREMENTAL=0`; the SDK and
launcher steps ran locally (`BUILD_LOCAL=1`, the remote box has no `cargo-horizon-mod`). Logs are in
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/) and
[`../_shared/evidence/securitycraft-e2e/`](../../_shared/evidence/securitycraft-e2e/).

| Check | Command | Result |
|---|---|---|
| Red | `cargo test --offline` with the primitive stubbed | **36 passed / 7 failed** (`r9-red.log`) |
| Tests | `cargo test --offline` | **43 passed**, 0 failed (`r9-test.log`, `sdk-test.log`) |
| Formatting | `cargo fmt --check` | exit 0 |
| Lints | `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`r9-clippy.log`) |
| Package ×2 | `rm -f Cargo.lock && cargo horizon-mod build` twice + `cmp` | **identical** (`r9-build-1.log`, `-2.log`) |
| Delivered | `securitycraft.hmod` | **59,040 B**, SHA-256 `7c93b68dc46f2ab00d533830c222795527abdb456942f8fc8fae84e72c074dc8`, **47 entries**, **no `Cargo.lock`** |
| Registry check | `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.5 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, **EXIT 0** (`r9-check.log`) |
| Pinned build | `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0, `artifact checked: 59040 bytes, sha256 7c93b68d…` (`r9-fits.log`) |
| Another build | `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, same artifact SHA (`r9-fits-other.log`) |
| Launcher build | `launcher-game.sh build securitycraft` | `Compiling securitycraft (1 of 1)`; **no "Native mod adds N registry crates" line**; `native-0a875da-2be1c7ac3bc8 built` (`r9-launcher-build.log`) |
| Clean build of the archive | extracted 0.2.5 → `horizon-launcher native-build` | `Compiling securitycraft (1 of 1)`, `native-0a875da-7094b229ec0f built`, EXIT 0 (`r9-clean-build.log`) |
| Gate | `python3 ports/tools/verify-sdk-package.py securitycraft` | **1/1**, incl. `SDK-only dependencies (R9)`, `no packed Cargo.lock`, `package matches the tree` (`r9-verify-sdk-package.log`) |
| In game PASS | launcher-built game carrying 0.2.5 | **PASS + `EXIT:0`**, incl. phase 14 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (differential) | the same scenario on the unmodified Nightly (`GAME=$CONTROL_GAME`) | **`EXIT:1`**, "the game refused securitycraft:iron_door_reinforced" (`e2e-control.log`) |
| SELFTEST (door) | `SELFTEST=1` | **`EXIT:1`** (`e2e-selftest.log`) |
| SELFTEST (owner) | `SELFTEST=owner` | **`EXIT:1`** at 13b (`e2e-selftest-owner.log`) |
| SELFTEST (relaunch) | `SELFTEST=relaunch` | **`EXIT:1`** at 14, "expected the relaunch to lose the stored digest" (`e2e-selftest-relaunch.log`) |
| SELFTEST (harming) | `SELFTEST=harming` | **`EXIT:1`** at 12 (`e2e-selftest-harming.log`) |
| SELFTEST (level removal) | `SELFTEST=nonloot` | **`EXIT:1`** at 11b (`e2e-selftest-nonloot.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=7 ok=7`, exit 0 |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

### The digest survives a restart (new phase 14)

`tools/e2e.sh` now quits the game and relaunches the **same** world and game dir, then types the
code stored before the restart. Quoted from `e2e-launcher.log`:

```
== phase 14: a code set before a restart still opens the same keypad after it ==
keypad before the relaunch: securitycraft keypad 13 101 -6 code=set entered= mode=check signal=0 powered=false status=3 modules=none owner=set door=12,101,-6:closed
keypad after the relaunch: securitycraft keypad 13 101 -6 code=set entered= mode=check signal=0 powered=false status=3 modules=none owner=set door=12,101,-6:closed
a wrong code after the relaunch: securitycraft keypad 13 101 -6 code=set entered= mode=check signal=0 powered=false status=1 modules=none owner=set door=12,101,-6:closed
the right code after the relaunch: securitycraft keypad 13 101 -6 code=set entered= mode=check signal=58 powered=true status=3 modules=none owner=set door=12,101,-6:open
```

`SELFTEST=relaunch` inverts the "the digest survived" assertion and fails exactly there (log
above), so the leg is not self-satisfying.

### Coverage added by this slice

| Family | Status |
|---|---|
| the digest over one block (the salt + a 4-digit code) | **tested** — `the_digest_is_sha256_of_the_salt_then_the_code` |
| the empty message and the 55/56-byte padding boundary, and many blocks | **tested** — `the_hash_matches_the_standard_vectors` |
| a code set before a restart opens the same keypad after it | **tested** — phase 14 (PASS), inverted by `SELFTEST=relaunch`, `EXIT:1` |
| the package declares no dependency but the SDK and ships no lock | **tested** — `verify-sdk-package.py` (R9 rows), the launcher build prints no registry crates |

### One observed intermittent, recorded not hidden

On 2026-11-23 the `SELFTEST=owner` leg failed once at **phase 11b** (`items near the removed
keypad: []`, "the installed module vanished with a level-side removal"), before reaching its own
inverted assertion; the leg was green again on the re-run (`e2e-selftest-owner.log`), the PASS leg
was green twice, and a targeted probe of the same rig (10 installs, gaps of 0/1/2/4/8 ticks before
`/setblock`) kept the module **10 of 10** (`r9-probe-nonloot.log`). The failing run is kept as
[`../_shared/evidence/securitycraft/r9-owner-flake-11b.log`](../../_shared/evidence/securitycraft/r9-owner-flake-11b.log).
The digest change cannot reach that path (`hash_code` is called only from `submit`/`after_submit`),
so it is a **pre-existing** intermittent in the module stash (`block_changed` + `level_tick_post`,
0.2.3's design) and needs its own diagnosis slice; it is not silently called green. A candidate
explanation to test: a keypad tick that reads an empty module list races an install in the same
tick (`remember_modules` erases on an empty list), so the stash can be emptied just before the
removal.

### Changelog for the resubmission (0.2.5)

> Supersedes #1677 (0.2.4). The package now declares **no dependency but the SDK's
> `horizon-mod-api`** and ships **no `Cargo.lock`**: the registry refuses both (R9/R10, #1800 was
> closed for `serde_json`). The keypad's salted SHA-256 is the port's own implementation in
> `src/runtime.rs` (FIPS 180-4, no `unsafe`, no macros), with the empty-message and 55/56-byte
> padding vectors added beside the existing digest vector; behaviour, save format and the NBT keys
> are unchanged, and the e2e now includes a quit-and-relaunch leg proving a code stored before the
> restart still opens the keypad. `Cargo.toml` carries `[package]` and the SDK path dependency only.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port, rust-review

## Slice 5 — the allowlist module and "allowed → open without a code" (2026-11-24, SDK `0a875da`) — 0.2.6

**Slice.** The gap line is this port's slice-4 coverage table:

> allowlist / denylist modules, and their "allowed → open without a code" branch | not ported — the next slice

This slice takes the **allowlist module and that branch**. Class **content**, tier **deep** in the
ledger; the delivered shape is the port's existing **logic + machines** half (block entity `modules`
list, install via `use_item_on`, drawn panel, redstone) plus one carried module item with its recipe,
model, texture and lang — no new block, renderer or hook kind. The **denylist** is deliberately out
of scope: it is a second item (`blacklist_module`), recipe and list with its own `isDenied` branch;
with no denylist installed `isDenied` is always false, so the order in `useWithoutItem`
(`denied → allowed → code screen`) is exactly reproduced for a keypad carrying only an allowlist
module. Porting it would need a second carried item and list state and is left as the next gap.

### Upstream read (`Geforce132/SecurityCraft`, branch `1.21.1`, commit `c4d35b0c`)

Behaviour only (the clone was deleted after these findings were written); this remains a clean-room
Rust rewrite. Files read: `items/ModuleItem.java` (install by the owner, `acceptsModule`,
`!hasModule`, creative keeps the stack), `misc/ModuleType.java` (`ALLOWLIST`/`DENYLIST` map to the
jar's item ids `whitelist_module`/`blacklist_module`), `SCContent.java` (those registrations carry
`ListModuleData.EMPTY`), `components/ListModuleData.java` (`players`, `teams`, `affectEveryone`;
`MAX_PLAYERS = 50`; `isPlayerOnList` compares names case-insensitively), `api/IModuleInventory.java`
(`isAllowed`/`isDenied`), `blocks/KeypadBlock.java` (`useWithoutItem`, `activate`) and
`api/IPasscodeProtected.java` (`verifyPasscodeSet`, which returns false for an unset keypad).

**The exact rules, as read:**

- `isAllowed(entity)`: false without an ALLOWLIST module; with one, `affectEveryone` **or** the
  player's team on the team list **or** the player's name on the list (case-insensitive). An owner is
  looked up by `PlayerUtils.getNameFromPlayerOrMask`, everyone else by their display name.
- `isDenied(entity)`: false without a DENYLIST module; with one, `affectEveryone` denies everyone
  except the owner, otherwise the team/player lists deny. Deny is checked **before** allow.
- `useWithoutItem`: a powered keypad (`signalLength > 0`) does nothing; disabled → message; else
  `verifyPasscodeSet` (a set code passes; an unset one opens the owner's set screen and returns
  false); then denied → message only, allowed → message + **`activate`**, else the code screen.
  `activate` cycles `POWERED`, updates indirect neighbours and schedules the off tick.
- The jar's recipe `data/securitycraft/recipe/whitelist_module.json` is `III / IPI / ISI` with
  `I = c:ingots/iron`, `P = minecraft:paper`, `S = minecraft:paper`, one `securitycraft:whitelist_module`.
  The jar's lang names the item "Allowlist Module" and the keypad description says it "allow[s]
  listed players to use the block without knowing the code". The 16×16 texture was carried from the
  jar; the port's recipe uses `minecraft:iron_ingot` as in slice 3's harming recipe.

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained `an_allowed_player_activates_without_a_code` and
`the_allowlist_is_bounded_and_case_insensitive` first, with `ListData::with_player`/`contains` and
`is_allowed` stubbed to keep the old behaviour. A forwarded test step gave:

```
---- runtime::tests::an_allowed_player_activates_without_a_code stdout ----

thread 'runtime::tests::an_allowed_player_activates_without_a_code' (26422) panicked at src/runtime.rs:933:9:
a listed player is allowed without typing a code

---- runtime::tests::the_allowlist_is_bounded_and_case_insensitive stdout ----

thread 'runtime::tests::the_allowlist_is_bounded_and_case_insensitive' (26438) panicked at src/runtime.rs:958:9:
upstream compares player names case-insensitively

test result: FAILED. 43 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

Log: [`slice5-red.log`](../../_shared/evidence/securitycraft/slice5-red.log). The rules then became
`installed && (affects_everyone || contains(player))`, a 50-player, case-insensitive, duplicate-free
list; **47 passed**, 0 failed.

### What the slice implements

- **The rule** (`runtime::is_allowed`, `runtime::ListData`): the pure form of
  `IModuleInventory.isAllowed`, with the upstream maximum, case-insensitive names and the
  `affectEveryone` arm. No SDK types in `runtime.rs`, and the in-tree SHA-256 is untouched.
- **Install** (`support::on_use`): the held module may be `harming_module` **or** `allowlist_module`;
  the same owner gate, one-per-type and creative-keep-the-stack rules apply. The install list is
  saved and dropped by both removal paths (`block_changed` + `level_tick_post`) as before.
- **The branch** (`support::on_use`, after the `verifyPasscodeSet` equivalent): a coded keypad with
  the allowlist module and the acting player on its list powers itself for `DEFAULT_SIGNAL_TICKS`,
  sets `status=3` and ends the click — no key press, no code screen. A keypad with **no** code never
  reaches the branch, exactly as upstream's `verifyPasscodeSet` returns false; the owner still gets
  the set screen and a stranger is still refused.
- **Harness control** `/securitycraft allow <pos> <self|stranger|32-hex>` (op 2) **sets** the one
  entry of the installed allowlist; upstream's customize screen cannot be driven headlessly, and a
  single player must be able to stand for both sides. Only the owner may edit it.
- **Readout**: `/securitycraft info` gains `allow=<count>` and now prints both module ids
  (`modules=none|harming|allowlist|harming,allowlist`). These are harness additions, not gameplay.

### Verification (0.2.6, SDK `0a875da`, 2026-11-24)

Compile/test/format/check steps ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, hostname quoted in
[`slice5-remote-probe.log`](../../_shared/evidence/securitycraft/slice5-remote-probe.log)) with
`CARGO_INCREMENTAL=0`; **no `BUILD_LOCAL=1`** was used. The game legs stayed local by design: the
remote box has no launcher or prepared resources and the e2e runs `--offscreen`. The launcher's
machine-wide native-build lock was held once by another job; the same step was retried and passed
(`Compiling securitycraft (1 of 1)`). Logs are under
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/) and
[`../_shared/evidence/securitycraft-e2e/`](../../_shared/evidence/securitycraft-e2e/).

| Check | Command | Result |
|---|---|---|
| Red | forwarded `cargo test --offline` with the rule stubbed | **43 passed / 2 failed** (`slice5-red.log`) |
| Tests | forwarded `cargo test --offline` | **47 passed**, 0 failed (`slice5-test.log`, `sdk-test.log`) |
| Formatting | forwarded `cargo fmt --check` | exit 0 |
| Lints | forwarded `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`slice5-lint.log`) |
| Package ×2 | `rm -f Cargo.lock` before each; two builds in one lease + `cmp` | **byte-identical** (`slice5-build.log`) |
| Delivered | `securitycraft.hmod` | **64,114 B**, SHA-256 `8df73c3810f2ad10d1c473b5583eaf4752b6cff047081614b554fd3ca65d80a1`, **52 entries**, **no `Cargo.lock`** |
| Registry check | forwarded `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.6 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 (`slice5-check-fits.log`) |
| Pinned build | forwarded `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, `artifact checked: 64114 bytes, sha256 8df73c38…80a1` (`slice5-fits.log`) |
| Another build | forwarded `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, same SHA (`slice5-fits.log`) |
| Gate | `verify-sdk-package.py securitycraft` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock (`slice5-verify-sdk-package.log`) |
| Launcher build | `launcher-game.sh build securitycraft` | `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-59c49fbba148` (`slice5-launcher-build.log`) |
| In-game PASS | launcher-built game carrying 0.2.6 | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`) |
| Control | the scenario on the unmodified Nightly (`GAME=$CONTROL_GAME`) | **`EXIT:1`** at phase 1 (`e2e-control.log`) |
| Ids-unknown control | `CONTROL=1` | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (door/harm/nonloot/owner/relaunch) | `SELFTEST=1\|harming\|nonloot\|owner\|relaunch` | **`EXIT:1`** at each own assertion |
| SELFTEST (allowlist) | `SELFTEST=allow` | **`EXIT:1`** at phase 14, "expected an allowed click not to power the keypad" (`e2e-selftest-allow.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=9 ok=9`, exit 0 (`slice5-check-e2e-logs.log`) |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok` |

Phase 14 quoted from `e2e-launcher.log`:

```
allowlist recipe result: securitycraft:allowlist_module
allowlist grid slots still holding an item: 0
coded allowlist keypad: securitycraft keypad 12 101 4 code=set entered= mode=check signal=0 powered=false status=2 modules=none allow=0 owner=set door=13,101,4:closed
after installing the allowlist module: securitycraft keypad 12 101 4 code=set entered= mode=check signal=0 powered=false status=2 modules=allowlist allow=0 owner=set door=13,101,4:closed
after adding the acting player: securitycraft keypad 12 101 4 code=set entered= mode=check signal=0 powered=false status=2 modules=allowlist allow=1 owner=set door=13,101,4:closed
allowed click with nothing typed: screen=playing securitycraft keypad 12 101 4 code=set entered= mode=check signal=52 powered=true status=3 modules=allowlist allow=1 owner=set door=13,101,4:open
non-listed click: screen=container securitycraft keypad 12 101 4 code=set entered= mode=check signal=0 powered=false status=0 modules=allowlist allow=1 owner=set door=13,101,4:closed
```

Both value pairs are fail-capable: `SELFTEST=allow` inverts the powered/open pair on the delivered
build and fails exactly there; the stranger differential proves the same click would otherwise open
the code screen. `src/runtime.rs` (`c2350624…`) is byte-identical inside the package.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:allowlist_module` item (craft, give, install, drop) | **tested** — phase 14 recipe (id/count + emptied grid), install, `both_installed_modules_drop` |
| the allowlist recipe (III/IPI/ISI, iron + two paper) | **tested** — phase 14: output id and an emptied grid |
| allowed → activate without a code | **tested** — phase 14: `screen=playing`, `powered=true`, door `open=true`, no key press |
| not listed → the ordinary code screen | **tested** — phase 14: after swapping to `stranger`, `screen=container`, door closed |
| no code → allowlist cannot bypass the first set | **unit test** `an_allowed_player_activates_without_a_code` plus the `verifyPasscodeSet`-first order in `on_use`; not in-game (the harness sets a code first) |
| 50-player cap, case-insensitive duplicate-free list | **unit test** `the_allowlist_is_bounded_and_case_insensitive` |
| `affectEveryone` arm | **unit test** `an_allowed_player_activates_without_a_code`; no in-game editor (gap) |
| denylist module and its "denied → nothing" branch | **not ported** — the next slice (separate item/recipe/list; no denylist installed means `isDenied` is false, as here) |
| team lists, customize screen, module chat messages | **not ported** — no SDK team surface, no module screen; recorded as deviations |
| disguise / smart modules and the rest of the gap list | **not ported** — unchanged from slices 1/3/4 |

### Deviations recorded by this slice

1. **The item's id is `securitycraft:allowlist_module`, not the jar's `whitelist_module`.** The jar's
   source calls the module type `ALLOWLIST` while registering the item as `whitelist_module`; the
   brief requires the current name. The recipe shape, ingredients, texture and lang text are the
   jar's. Everything that already saved `whitelist_module` is unaffected (new id).
2. **Players are keyed by the 32-hex UUID used for `owner`, not by display name.** Upstream compares
   names case-insensitively; the pure rule keeps that comparison, and a single-player harness needs
   a deterministic stand-in for "the acting player" and "a stranger".
3. **`/securitycraft allow` sets the one list entry; upstream's customize screen adds/removes.**
   A harness addition, recorded as such, so one command can put the other side of the check in front
   of the keypad.
4. **No team list and no in-game `affectEveryone` editor.** The pure rule carries both arms, but
   the SDK exposes no team surface in this slice; only the player list is editable (harness command).
5. **Denylist is absent, so `isDenied` is always false.** That is upstream's behaviour for a keypad
   without that module, but the "denied → message and no activation" branch is a gap.
6. **No allowlist/denylist chat messages** (`sendAllowlistMessage` / `sendDenylistMessage` options
   are not configurable or carried); the port's panel has one status line.
7. **Module data is still ids + a separate player list, not an `ItemStack` component** (slice 3's
   deviation); installing and dropping are faithful, a component round-trip is not.

### Changelog for the resubmission (0.2.6)

> Supersedes #1805 (0.2.5). Adds the allowlist module carried from the jar (`whitelist_module`'s
> recipe, texture and lang, under the current `allowlist_module` id) and upstream's
> `isAllowed` branch: after `verifyPasscodeSet`, a listed player activates a coded keypad without
> typing a code, while everyone else still gets the code screen. A harness-only
> `/securitycraft allow` stands in for the customize screen, `/securitycraft info` reports
> `allow=` and both module ids, and the e2e proves the activation and its stranger differential with
> an inverted SELFTEST. The SHA-256 primitive, SDK-only dependency set and save format are unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-port, rust-review

## Next slice

**Family:** the **denylist module and its "denied → no interaction" branch** — the companion of this
slice, from the line just added above: *"denylist module and its 'denied → no interaction' branch |
not ported — the next slice (separate item/recipe/list; no denylist installed means `isDenied` is
false, as here)"*. It fits tier **deep** in the same logic+machines shape: a second carried list
module (`blacklist_module`'s recipe/texture/lang), one more id in `modules`, the same install/drop
machinery, a second harness list command and one new branch in `on_use` placed **before** the
allowlist branch, as upstream's `isDenied` check precedes `isAllowed`.

**Why it is the next one:** the list data, the 50-player cap, the case-insensitive comparison and the
install/drop paths already exist and are proved; only a second item id and the deny branch are new.
The disguise and smart modules need a customize screen / a code-cooldown change and remain behind it.

**In-game assertion that would prove it:** on a coded keypad with an adjacent door, install the
denylist module, set the acting player with `/securitycraft deny <pos> self`, then `ctl interact`:
`/securitycraft info` must read `powered=false` and `ctl block` on the door `open=false`, and the
click must leave `screen=playing` (upstream's denied click opens nothing). Counterfactual: swap the
list to `stranger` with the same command and the identical click must open the code screen
(`screen=container`), still with `powered=false` and the door closed. `SELFTEST=deny` must invert the
"denied click opened nothing" assertion and end `EXIT:1`. The existing allowlist phase must stay
green when neither module denies/allows an unlisted player.

## Slice 6 — the denylist module and "denied → no interaction" (2026-11-24, SDK `0a875da`) — 0.2.7

**Slice.** The companion gap from slice 5's coverage table, and this file's `## Next slice`:

> denylist module and its "denied → no interaction" branch | not ported — the next slice

This slice adds the second carried list module and the deny branch. Class **content**, tier
**deep** in the ledger; the delivered shape is the port's existing **logic + machines** half
(block entity `modules` list, install via `use_item_on`, drawn panel, redstone) plus one carried
module item with its recipe, model, texture and lang — no new block, renderer or hook kind.

### Upstream read (`Geforce132/SecurityCraft`, branch `1.21.1`, commit `c4d35b0c`)

The jar (`securitycraft-1.10.2.1.jar`) and the pinned commit's files, read for behaviour only:
`items/ModuleItem.java` + `api/IModuleInventory.java` (`isDenied` before `isAllowed`),
`components/ListModuleData.java` (`MAX_PLAYERS = 50`, case-insensitive player names),
`blocks/KeypadBlock.java` (`useWithoutItem` dispatch), the jar's
`assets/securitycraft/textures/item/blacklist_module.png` (506 B, extracted byte-for-byte) and
`data/securitycraft/recipe/blacklist_module.json` (`III / IPI / ISI`, `I = c:ingots/iron`,
`P = minecraft:paper`, **`S = minecraft:ink_sac`** — the allowlist uses paper), and the
`module.securitycraft.keypad.blacklist_module.description` lang line ("ban listed players from
interacting with the block").

### Red proof (TDD, before the rule existed)

`runtime::is_denied` was stubbed to `false`; `a_denied_player_is_refused` was added first. A
forwarded test step (`slice6-red.log`) failed:

```
---- runtime::tests::a_denied_player_is_refused stdout ----

thread 'runtime::tests::a_denied_player_is_refused' (147644) panicked at src/runtime.rs:1011:9:
a listed player is denied, upstream's ListModuleData.isPlayerOnList

test result: FAILED. 48 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out
```

The rule became `installed && (affects_everyone || contains(player))` over the same 50-player,
case-insensitive, duplicate-free `ListData` slice 5 proved; **51 passed**, 0 failed.

### What the slice implements

- **The rule** (`runtime::is_denied`), pure and unit-tested. Deny is checked **before** allow,
  as upstream's `useWithoutItem` does, so a player on both lists is refused.
- **Content.** `securitycraft:denylist_module` (the jar's `blacklist_module` model, 16×16
  texture, III/IPI/ISI recipe with `minecraft:ink_sac` standing in for `c:ingots/iron`'s
  resolved iron, lang and creative-tab entry), using the 0.2.6 rename convention.
- **Install and drop.** The owner may install one denylist module on a keypad that does not
  have it (creative keeps the stack); the module drops both on a player break and on a
  level-side `/setblock` removal through the kept-list + `level_tick_post` path.
- **The branch** (`support::on_use`, after the `verifyPasscodeSet` equivalent and **before**
  the allowlist branch): a coded keypad whose denylist contains the acting player ends the
  click with `InteractionResult::Fail` (so the content block's menu never opens — `screen=playing`),
  sets `status=8` and leaves the keypad unpowered. A non-denied player falls through to the
  allowlist branch and then the ordinary code screen. An unset keypad never reaches either
  branch, so a list module cannot bypass the first code.
- **Harness control** `/securitycraft deny <pos> <self|stranger|32-hex>` (op 2), the
  counterpart of `allow`: sets the one list entry; only the owner may edit it. `/securitycraft
  info` gains `deny=<count>` and lists `denylist` in `modules=`.

### Verification (0.2.7, SDK `0a875da`, 2026-11-24)

Compile/test/format/check/build steps ran through **forwarded** `build-slot.sh` leases on
`AdLf-PC` (`build-slot: forwarding … to the remote runner`; hostname and paths quoted in
`slice5-remote-probe.log`) with the relative `--port ports/securitycraft`, `CARGO_INCREMENTAL=0`
and **no `BUILD_LOCAL=1`**. The launcher build and the game legs stayed local: the remote box
has no launcher, no 26.3 resources and no renderer for this `--offscreen` e2e. The launcher's
machine-wide native-build lock was held by other jobs during the selftest wave; the queued legs
waited for a slot and ran unchanged (no false failure was reported). Logs are under
`../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

| Check | Command | Result |
|---|---|---|
| Red | forwarded `cargo test --offline` with `is_denied` stubbed | **48 passed / 1 failed** (`slice6-red.log`) |
| Tests | forwarded `cargo test --offline` | **51 passed**, 0 failed (`sdk-test.log`, regenerated for 0.2.7) |
| Formatting + lints | forwarded `cargo fmt --check && cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`slice6-lint.log`) |
| Package ×2 | `rm -f Cargo.lock` before each; two builds + `cmp` | **byte-identical** (`slice6-build.log`) |
| Delivered | `securitycraft.hmod` | **67,128 B**, SHA-256 `7f1f7243129083bee719a20c14b2c232d2ed1807c4d9b539b2c28bb6aee48f7c`, **57 entries**, **no `Cargo.lock`** |
| Registry check | forwarded `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.7 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 (`slice6-check-fits.log`) |
| Pinned build | forwarded `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0, delivered SHA quoted (`slice6-check-fits.log`) |
| Another build | forwarded `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, same SHA (`slice6-check-fits.log`) |
| Gate | `verify-sdk-package.py securitycraft` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock (`slice6-verify-sdk-package.log`) |
| Launcher build | `launcher-game.sh build securitycraft` | `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-91db09b0e4bc` (`slice6-launcher-build.log`) |
| In-game PASS | launcher-built game carrying 0.2.7 | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`), all 9 earlier legs + phase 14 + phase 15 green |
| Control | `GAME=$CONTROL_GAME`, unmodified Nightly | **`EXIT:1`** at phase 1 (`e2e-control.log`) |
| Ids-unknown control | `CONTROL=1` | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (door/harm/nonloot/owner/relaunch/deny) | `SELFTEST=1\|harming\|nonloot\|owner\|relaunch\|deny` | **`EXIT:1`** at each own assertion (`e2e-selftest*.log`) |
| SELFTEST (allowlist) | `SELFTEST=allow` | **`EXIT:1`** at phase 14 ("expected an allowed click not to power the keypad") after one transparent retry (`e2e-selftest-allow.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=11 ok=11`, exit 0 (`slice6-check-e2e-logs.log`) |

Phase 16 quoted from `e2e-launcher.log`:

```
denylist recipe result: securitycraft:denylist_module
denylist grid slots still holding an item: 0
coded denylist keypad: securitycraft keypad 22 101 10 code=set entered= mode=check signal=0 powered=false status=2 modules=none allow=0 deny=0 owner=set door=21,101,10:closed
after installing the denylist module: … modules=denylist allow=0 deny=0 owner=set door=21,101,10:closed
after adding the acting player to the denylist: … modules=denylist allow=0 deny=1 owner=set door=21,101,10:closed
denied click: screen=playing … powered=false status=8 modules=denylist allow=0 deny=1 owner=set door=21,101,10:closed
after swapping the denylist to a stranger: … modules=denylist allow=0 deny=1 owner=set door=21,101,10:closed
non-denied click: screen=container … powered=false status=0 modules=denylist allow=0 deny=1 owner=set door=21,101,10:closed
```

Both value pairs are fail-capable: `SELFTEST=deny` inverts the "denied click opens nothing"
assertion on the delivered build; the stranger differential proves the same click would
otherwise open the code screen. `src/runtime.rs` (`928743606d28…`) is byte-identical inside
the package. The pre-existing phase-11b module-stash flake recorded under R9 did not recur in
the PASS leg. In this wave `SELFTEST=allow` **did** stop at phase 11b once
(`slice6-allow-flake-11b.log`: `items: []`, "the installed module vanished with a level-side
removal", `EXIT:1`) before reaching its own assertion; the identical leg was retried
transparently and then failed at its own inverted phase-14 assertion (`e2e-selftest-allow.log`,
`EXIT:1`). Both logs are kept; the flake is not called green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:denylist_module` item (craft, give, install, drop) | **tested** — phase 16 recipe (id/count + emptied grid), install, `all_three_installed_modules_drop` |
| the denylist recipe (III/IPI/ISI, iron + paper + ink sac) | **tested** — phase 16: output id and an emptied grid |
| denied → no interaction (no screen, no power, door closed) | **tested** — phase 16: `screen=playing`, `powered=false`, door `open=false`, `status=8` |
| non-denied → ordinary code screen | **tested** — phase 16: after swapping to `stranger`, `screen=container`, still unpowered/closed |
| deny before allow | **unit test** `a_denied_player_is_refused` + the branch order in `on_use`; the in-game keypad carries only a denylist, so precedence is structural |
| 50-player cap, case-insensitive duplicate-free denylist | **unit test** `the_denylist_is_bounded_and_case_insensitive` |
| `affectEveryone` arm | **unit test** `a_denied_player_is_refused`; no in-game editor (gap) |
| team lists, customize screen, module chat messages | **not ported** — no SDK team surface, no module screen; recorded as deviations |
| disguise / smart modules and the rest of the gap list | **not ported** — unchanged from slices 1/3/4/5 |

### Deviations recorded by this slice

1. **The item's id is `securitycraft:denylist_module`, not the jar's `blacklist_module`.** The
   same rename convention as 0.2.6's `whitelist_module` → `allowlist_module`; recipe shape
   (with the ink sac), texture and lang are the jar's.
2. **Players are keyed by the 32-hex UUID used for `owner`, not by display name.** The pure
   rule keeps upstream's case-insensitive name comparison; the harness needs a deterministic
   stand-in for "the acting player" and "a stranger".
3. **`/securitycraft deny` sets the one list entry; upstream's customize screen adds/removes.**
   A harness addition, recorded as such.
4. **No team list and no in-game `affectEveryone` editor.** The pure rule carries both arms;
   only the player list is editable (harness command).
5. **A denied click reads `status=8` in the readout**, not a `messages.securitycraft` chat
   line (the mod's message keys are not carried); the panel has one failure line.
6. **Module data is still ids + separate player lists, not an `ItemStack` component**
   (slice 3's deviation); installing and dropping are faithful, a component round-trip is not.
7. **The owner exception in `isDenied` is not modelled in the pure rule.** The acting player is
   the owner of the harness keypad and is the one being denied, exactly as upstream's
   `affectEveryone` arm denies everyone *except* the owner; the port's single-player harness
   cannot stand a non-owner in front of the keypad, so the exception is a gap recorded here
   rather than a behaviour claimed.

### Changelog for the resubmission (0.2.7)

> Supersedes #1805→0.2.6 (the staged PR). Adds the denylist module carried from the jar
> (`blacklist_module`'s recipe with an ink sac, texture and lang, under the current
> `denylist_module` id) and upstream's `isDenied` branch: after `verifyPasscodeSet`, a listed
> player's click opens nothing and powers nothing, while everyone else falls through to the
> allowlist branch and then the code screen. A harness-only `/securitycraft deny` stands in for
> the customize screen, `/securitycraft info` reports `deny=` and the new module id, and the e2e
> proves the refusal and its stranger differential with an inverted SELFTEST. The SHA-256
> primitive, SDK-only dependency set and save format are unchanged.

## Next slice

**Family:** the **smart module gate on the retry cooldown** — from slice 3's recorded deviation
("the port's throttle is unconditional since review #1197, so a keypad without the smart module
still rate-limits") and the gap line "the smart and harming modules; the disguise module". It fits
tier **deep** in the same logic+machines shape: one more carried module item (the jar's
`smart_module` recipe/model/texture/lang), one more id in `modules`, the same owner install/drop
paths, and a pure rule that makes the existing `Throttle` conditional on the module being
installed — no new block, renderer or hook kind.

**Why it is the next one:** the module install/drop machinery, the `modules` list and the
server-side `Throttle` already exist and are proved; only one item id and one gate are new. It
also closes a real upstream deviation rather than adding inert content. The disguise module
needs a client tint path, which this pin may not expose, so it stays behind it.

**In-game assertion that would prove it:** on a coded keypad without any module, enter five wrong
codes and then the right one — `/securitycraft info` must read `status=3`, `powered=true` and the
adjacent door `open=true` (upstream has no cooldown without the smart module). Install the smart
module on a second coded keypad, repeat the five wrong codes, and the right code must instead be
refused with `status=6`, `powered=false` and the door `closed`. `SELFTEST=smart` must invert the
first (no-module) assertion and end `EXIT:1`; the deny/allow phases must stay green in the same
leg. If the pin cannot express the per-player cooldown without the module, stop and report the
gap instead of faking it.

## Slice 7 — the smart module gate on the retry cooldown (2026-11-24, SDK `0a875da`) — 0.2.8

**Slice.** The `## Next slice` above, from slice 3's deviation *"the port's throttle is
unconditional since review #1197, so a keypad without the smart module still rate-limits"* and the
gap line *"the smart and harming modules; the disguise module"*. Class **content**, tier **deep**
in the ledger; the delivered shape is the port's existing **logic + machines** half plus one
carried module item, one more id in `modules`, the same owner install/drop paths and one pure rule
making the existing `Throttle` conditional on the module — **no new block, renderer or hook kind**.
The deny-before-allow order in `on_use` is untouched.

### Upstream read (the artefact wins over the brief's name)

The jar (`ports/_shared/carry-work/securitycraft/securitycraft-1.10.2.1.jar`) carries the item id
**`securitycraft:smart_module`** — the same name the brief used, but read from the artefact first:
`assets/securitycraft/models/item/smart_module.json` (93 B),
`assets/securitycraft/textures/item/smart_module.png` (545 B, sha256 `c20c93b4…bac8c`),
`data/securitycraft/recipe/smart_module.json` and the `item.securitycraft.smart_module` /
`module.securitycraft.keypad.smart_module.description` lang lines. The recipe is
`III / IPI / ISI` with `I = c:ingots/iron`, `P = minecraft:paper`, **`S = c:ender_pearls`** — a
different last ingredient from the harming (arrow), allowlist (paper) and denylist (ink sac)
modules; the port uses `minecraft:ender_pearl` as the pack's tag resolves.

The pinned commit's Java source (`Geforce132/SecurityCraft` `c4d35b0c`, read from
`src/main/java/net/geforcemods/securitycraft/`, behaviour only) gave the exact rule:

| File | What it says |
|---|---|
| `api/IPasscodeProtected.java` (`onIncorrectPasscodeEntered`, lines 298–306) | on a wrong code, `isModuleEnabled(ModuleType.SMART)` → `startCooldown()`; the harming module's damage is a separate `if` after it. |
| `api/Option.java` (`SmartModuleCooldownOption`, lines 290–293) | the cooldown is a tick count, default **100** (5 s), range 20–400; its lang description says "requires Smart Module". |
| `network/server/CheckPasscode.java` (`handle`) | two gates before hashing: the **per-player** 250 ms spam guard (`PasscodeUtils.isOnCooldown(player)`) and the **keypad** cooldown (`passcodeProtected.isOnCooldown()`); the latter is the one the smart module starts. |

The port's `Throttle` (review #1197) is its own form of the keypad cooldown: five wrong codes start
a ten-second lockout. This slice does not redesign it, it **gates it on the module**: without a
smart module upstream starts no keypad cooldown, so five wrong codes must still let the right code
open the keypad. The per-player 250 ms spam guard is not modelled (recorded as a deviation).

### Red proof (TDD, before the rule existed)

`cooldown_allows` / `cooldown_failed` were added with stubs that kept the old unconditional
behaviour, and two tests were written first. Forwarded `cargo test --offline` (`slice7-red.log`):

```
---- runtime::tests::a_keypad_without_the_smart_module_has_no_cooldown stdout ----

thread 'runtime::tests::a_keypad_without_the_smart_module_has_no_cooldown' (257375) panicked at src/runtime.rs:724:9:
five wrong codes must not rate-limit a keypad without the smart module
note: run with `RUST_BACKTRACE=1` environment variable to display a backtrace

---- runtime::tests::the_smart_module_gates_the_existing_retry_budget stdout ----

thread 'runtime::tests::the_smart_module_gates_the_existing_retry_budget' (257408) panicked at src/runtime.rs:746:9:
the same budget is ignored without the module

test result: FAILED. 52 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out; finished in 0.01s
```

The rules became `!smart || throttle.allows(now_ms)` and `if smart { throttle.failed(now_ms) }`;
**54 passed**, 0 failed (`slice7-test.log`, regenerated into `sdk-test.log` for 0.2.8).

### What the slice implements

- **The pure rule** (`runtime::cooldown_allows`, `runtime::cooldown_failed`): the existing
  `Throttle` is consulted and filled only when a smart module is installed; no budget is recorded
  without one, so installing it later cannot inherit lockout failures earned before it was there.
  A correct code still calls `Throttle::succeeded()` and clears the budget.
- **The glue** (`support::apply_key`): the module is read from the saved `modules` list before the
  server's pre-comparison gate and before a wrong-code failure is recorded. A locked-out submit
  still returns before the digest comparison and reads `status=6`; the deny and allow branches in
  `on_use` and their order are unchanged.
- **Content.** `securitycraft:smart_module` (the jar's model, 16×16 texture and lang, the jar's
  recipe with `minecraft:ender_pearl` standing in for `c:ender_pearls`), its creative-tab entry,
  the resolved item key registered with the other three modules, and the drop paths
  (`block_changed` + `level_tick_post` and a player break).
- **Readout.** `/securitycraft info` now lists `smart` in `modules=`. No new harness command: the
  module is installed with the real held-item right-click, as the other three are.

### Verification (0.2.8, SDK `0a875da`, 2026-11-24)

Every Rust step ran in a **forwarded** `build-slot.sh` lease on `AdLf-PC` (`build-slot:
forwarding … to the remote runner`, relative `--port ports/securitycraft`, `CARGO_INCREMENTAL=0`,
**no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local (the e2e is
`--offscreen`). Logs are in `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Command | Result |
|---|---|---|
| Red | forwarded `cargo test --offline` with the rule stubbed | **52 passed / 2 failed** (`slice7-red.log`) |
| Tests | forwarded `cargo test --offline` | **54 passed**, 0 failed (`slice7-test.log`, `sdk-test.log`) |
| Format + lints | forwarded `cargo fmt --check && cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`slice7-lint.log`) |
| Package ×2 | `rm -f Cargo.lock` before each; two builds + `cmp` | **byte-identical** (`slice7-build.log`) |
| Delivered | `securitycraft.hmod` | **69,773 B**, SHA-256 `b93884158f168af3e41b84dd700ce47befcdacecf49ea0e5a759bd744c504051`, **61 entries**, **no `Cargo.lock`** |
| Registry check | forwarded `cargo horizon-mod check securitycraft.hmod` | `securitycraft 0.2.8 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 (`slice7-check-fits.log`) |
| Pinned build | forwarded `cargo horizon-mod fits … --build 0a875da` | `0a875da  made for`, EXIT 0, delivered SHA quoted (`slice7-check-fits.log`) |
| Another build | forwarded `cargo horizon-mod fits … --build 0b14f8a` | `0b14f8a  fits`, EXIT 0, same SHA (`slice7-check-fits.log`) |
| Gate | `verify-sdk-package.py securitycraft` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock, 54 tests (`slice7-verify-sdk-package.log`) |
| Clean launcher build | stale 0.2.7 tag moved aside, then `launcher-game.sh build securitycraft` | `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-6abd9a7c8302` (`slice7-launcher-build.log`) |
| In-game PASS | launcher-built game carrying 0.2.8 | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-launcher.log`) |
| Control | `GAME=$CONTROL_GAME`, unmodified Nightly | **`EXIT:1`** at phase 1 (`e2e-control.log`) |
| Ids-unknown control | `CONTROL=1` | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (smart) | `SELFTEST=smart` | **`EXIT:1`** at phase 3b, "expected a no-module keypad to be rate-limited" (`e2e-selftest-smart.log`) |
| SELFTEST (door/harm/nonloot/owner/relaunch/allow/deny) | `SELFTEST=1\|harming\|nonloot\|owner\|relaunch\|allow\|deny` | **`EXIT:1`** at each own assertion (`e2e-selftest*.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=13 ok=13`, exit 0 (`slice7-check-e2e-logs.log`) |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

Phase 17 quoted from `e2e-launcher.log`:

```
smart recipe result: securitycraft:smart_module
smart grid slots still holding an item: 0
coded smart keypad: securitycraft keypad 10 101 -2 code=set entered= mode=check signal=0 powered=false status=2 modules=none allow=0 deny=0 owner=set door=11,101,-2:closed
after installing the smart module: … modules=smart allow=0 deny=0 owner=set door=11,101,-2:closed
right code with the smart module: securitycraft keypad 10 101 -2 code=set entered= mode=check signal=0 powered=false status=6 modules=smart allow=0 deny=0 owner=set door=11,101,-2:closed
```

and phase 3b in the same leg:

```
right code after five wrong codes, with no module: securitycraft keypad 13 101 0 code=set entered= mode=check signal=57 powered=true status=3 modules=none allow=0 deny=0 owner=set door=12,101,0:open
```

Both value pairs are fail-capable: `SELFTEST=smart` inverts the no-module `status=3` / powered /
door-open assertion and fails exactly there (`EXIT:1`); the module leg's own assertion is proved by
the differential between the two keypads in the same run. The allowlist, denylist, owner and
relaunch legs stayed green unchanged in this leg.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:smart_module` item (give, craft, install, drop) | **tested** — phase 17 recipe (id/count + emptied grid), install, `all_four_installed_modules_drop` |
| the smart recipe (III/IPI/ISI, iron + paper + ender pearl) | **tested** — phase 17: output id and an emptied grid |
| with the module: five wrong codes then right → cooldown | **tested** — phase 17: `status=6`, `powered=false`, door `closed` |
| without the module: five wrong codes then right → opens | **tested** — phase 3b: `status=3`, `powered=true`, door `open`; inverted by `SELFTEST=smart` |
| a late install does not inherit old failures | **unit test** `a_keypad_without_the_smart_module_has_no_cooldown` |
| deny before allow is unchanged | **unit test** `a_denied_player_is_refused` + the unchanged branch order in `on_use`; phases 14/16 green in the PASS leg |
| the module's 100-tick default / configurable cooldown length | **not ported** — the port keeps review #1197's ten-second throttle, gated on the module; config is not exposed (recorded as a deviation) |
| customize screen (remove/toggle a module) | **not ported** — no module inventory screen |
| disguise module and the rest of the gap list | **not ported** — unchanged from slices 1/3/4/5/6 |

### Deviations recorded by this slice

1. **The cooldown is the port's review-#1197 throttle (five failures, ten seconds), not upstream's
   100-tick default.** Upstream starts a fresh fixed cooldown on each wrong code with the smart
   module; this port keeps the existing five-strike budget and merely makes it conditional on the
   module. The observable contract the slice proves is the same: no module → no keypad cooldown,
   module → the right code after five wrong ones is refused. The config option is not exposed.
2. **The per-player 250 ms spam guard is not modelled.** Upstream's `CheckPasscode` checks it
   before the keypad cooldown; the harness's key presses are several ticks apart, so it never
   decides an assertion here.
3. **The recipe's `S` is `minecraft:ender_pearl`**, the resolved member of the jar's
   `c:ender_pearls` tag (the same vanilla-id convention as the earlier modules' iron and arrow).
4. **Module data is still ids + separate player lists, not an `ItemStack` component** (slice 3's
   deviation); installing and dropping are faithful, a component round-trip is not.
5. **A transient first PASS-leg attempt stopped at phase 17's keypad placement** (`FAIL: the smart
   keypad did not place`, `EXIT:1`) after the smart recipe and install succeeded. No source or
   package byte changed before the retry; the retry only added a diagnostic echo of the target,
   inventory counts and the `ctl place` reply (extra ctl round-trips), after which the same place
   answered `changed:true` on air and the whole leg passed. Recorded, not called green; the
   terminal excerpt is `../_shared/evidence/securitycraft-e2e/e2e-smart-first-attempt-flake.log`.
   The previously recorded phase-11b module-stash flake did not recur in any leg this wave.

### Changelog for the resubmission (0.2.8)

> Supersedes #1805→0.2.7 (the staged PR). Adds the smart module carried from the jar
> (`smart_module`'s recipe with an ender pearl, texture, model and lang) and closes the deviation
> recorded in slice 3: upstream's keypad cooldown now applies only when that module is installed,
> so five wrong codes followed by the right one open a keypad without a module and are refused
> (`status=6`, unpowered, door closed) on one with it. The pure gate, the owner install/drop paths,
> the readout and two inverted-selftest phases prove it; the SHA-256 primitive, SDK-only dependency
> set, save format and deny-before-allow order are unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Slice 8 (0.2.9): the disguise module and its keypad tint

**Slice and gap line.** The last module-family gap from slice 3's line "the smart and harming
modules; the disguise module", now that harming, allowlist, denylist and smart are all ported. It
fits tier **deep**: it is a block-entity client render plus the carried item/recipe/texture/lang,
the same install/drop/readout paths as the other four modules, and no new block or machine.

**The pin gate — measured, not assumed.** Grep of `ports/_shared/sdk/0a875da/surface.json` is
**not zero-hit**: `register_block_tint_sources`, `register_item_tint_sources`,
`register_color_resolvers`, `block_entity_submit` (client, `entity: &ModBlockEntity` = the
server-synced saved data), `block_entity_update_tag` (server, sets what clients get) and the host's
`block_entity_sync(pos)`. `BlockEntityPart` carries both BE methods, so a mod can push the installed
modules to the client and draw from them. This is **not** buildinggadgets2's
`blocked(no-client-held-stack-components)` shape: that blocker was the *player's held item stack*,
which the client host cannot read with components (`player_inventory_slots` is server-only); here the
state driving the render lives in the **block entity**, which the client copy explicitly carries. A
block *tint source* cannot read it (`BlockAndTintGetter`: "Block entities are not part of the
region"), so the render is done in `block_entity_submit`, not as a tint-source callback.

**Red → green.** Adding the failing test first (`runtime::tests::a_disguised_keypad_tints_only_with_the_module`)
failed to compile: `error[E0425]: cannot find function 'disguise_tint' in this scope` (and the two
undefined constants), `slice8-red` via the forwarded slot. Defining `DISGUISE_MODULE`,
`DISGUISE_TINT` and `disguise_tint` in `runtime.rs` made it green. A second glue test,
`all_five_installed_modules_drop`, pins the fifth id through the drop path.

**What the jar supplied.** Item `securitycraft:disguise_module`, recipe III/IPI/ISI with
`I = minecraft:iron_ingot`, `P = minecraft:paper`, `S = minecraft:painting` (the jar's
`c:ingots/iron` and `minecraft:painting`, resolved to vanilla ids as for the other modules), the
item model, the 624-byte `disguise_module.png` texture and the en_us name/description. The
artefact's id wins over any name guessed from the mod's name.

**Render, as measured.** The first two in-game probes established, from frames and not from
reading Java: (1) `draw.cube`'s box is in **texels** (16 per block), not block units; (2) this engine
build does **not** multiply the cube's `tint` argument into its faces — a white-concrete cube tinted
`0xFF00FF00` rendered grey, and lime/red-concrete atlas sprites named through `CubeFace` drew
nothing. The working path is `host.block_key("minecraft:lime_concrete")` + `draw.block(...)`, which
draws the block's own green texels; block-entity models are unlit at this pin, so the green is dark
but green-dominant. The pure rule still gates the render on the installed module, and the server
pushes that state with `block_entity_sync(pos)` after the in-place install.

### Evidence (all forwarded to AdLf-PC except the launcher/e2e legs)

| Check | Evidence | Result |
|---|---|---|
| Red (forwarded `cargo test`) | new rule referenced before definition | `cannot find function 'disguise_tint'`, `EXIT:101` |
| Tests + clippy + fmt | `slice8-lint.log`, `sdk-test.log` (regenerated for 0.2.9) | **55 passed**, 0 failed, 0 warnings, fmt clean |
| Two builds + `cmp` | `slice8-build.log`, `slice8-build2.log` | byte-identical, `rm -f Cargo.lock` before each |
| Delivered package | `securitycraft.hmod` | **73,976 B**, SHA-256 `b9f614efd830c11a0e1b3416736ec841ea37855cb84cc7fa208b410b880`, **65 entries**, no `Cargo.lock`, version 0.2.9 |
| `cargo horizon-mod check` | `slice8-check-fits.log` | `securitycraft 0.2.9 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da` | `slice8-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a` | `slice8-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice8-verify-sdk-package.log` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock, 55 tests |
| Clean launcher build | stale `native-0a875da` tag moved aside, `launcher-game.sh build securitycraft` | `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-36c1a04c654d` (`slice8-launcher-build.log`) |
| In-game PASS | launcher-built game carrying 0.2.9 | **PASS + `EXIT:0`**, all 18 phases incl. phase 18 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `GAME=$CONTROL_GAME` | **`EXIT:1`** at phase 1, the package's ids are unknown (`e2e-control.log`) |
| Ids-unknown control | `CONTROL=1` | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| Prior SELFTESTs (door/harm/nonloot/owner/relaunch/allow/deny/smart) | `SELFTEST=1\|harming\|nonloot\|owner\|relaunch\|allow\|deny\|smart` | **`EXIT:1`** at each own assertion (`e2e-selftest*.log`) |
| SELFTEST (disguise) | `SELFTEST=disguise` | **`EXIT:1`** at phase 18, "expected the disguised keypad NOT to be green-dominant" (`e2e-selftest-disguise.log`) |
| Log checker | `check-e2e-logs.py securitycraft-e2e --strict` | `logs=15 ok=15`, exit 0 (`slice8-check-e2e-logs.log`) |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

Phase 18 in the PASS leg (`e2e-launcher.log`):

```
disguise recipe result: securitycraft:disguise_module
disguise grid slots still holding an item: 0
plain keypad pixel: PIXEL 176 176 176 sampled=441 at=640,260
disguised keypad pixel: PIXEL 6 11 2 sampled=441 at=640,260
parsed RGB: plain=(176,176,176) disguised=(6,11,2)
green-dominant: plain=0 disguised=1 sum: plain=528 disguised=19
```

The two screenshots are `securitycraft-e2e/disguise-plain.png` and
`securitycraft-e2e/disguise-disguised.png`. The inverted leg read `plain=0 disguised=1` and stopped
exactly there at `EXIT:1`. One pre-existing e2e flake was diagnosed and removed: temporarily
widening `info()` to `ctl messages 30` consistently broke phase 2's second key sequence (the
code was never stored); reverting it to `messages 8` made the whole leg green again. The render
diagnostics (cube texel units, ignored tint argument, atlas sprite vs `draw.block`) are recorded
above and their frames kept as `diag-unconditional.png`.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:disguise_module` item (give, craft, install, drop) | **tested** — phase 18 recipe (id/count + emptied grid), `modules=disguise` install, `all_five_installed_modules_drop` unit test |
| the disguise recipe (III/IPI/ISI, iron + paper + painting) | **tested** — phase 18: output id and an emptied grid |
| disguised keypad render (green-dominant pixel) | **tested** — phase 18: `--offscreen` screenshot of the same keypad before/after install, parsed RGB in the log; inverted by `SELFTEST=disguise` |
| deny-before-allow order, smart-module gate | unchanged — unit tests + phases 3b/14/16/17 green in the PASS leg |
| disguise block chosen by a module GUI | **not ported** — the pin stamps no module screen; the port fixes one appearance (deviation below) |

### Deviations recorded by this slice

1. **The disguise appearance is fixed, not GUI-chosen.** Upstream's `DisguiseModuleScreen` and
   `SetStateOnDisguiseModule` let a player pick any block state; no module screen is stamped at this
   pin, so the port renders a fixed lime-concrete disguise. The delivered behaviour is the visible
   disguise (a green-tinted keypad), not the selection UI.
2. **The cube's `tint` argument is ignored by this engine build** (measured above), so green comes
   from the block's own sprite; `DISGUISE_TINT` remains the pure rule's declared colour.
3. **The block-entity model is unlit**, so the green is dark but unambiguously green-dominant; the
   in-game assertion is a ratio/brightness comparison, not an absolute colour match.

### Changelog for the resubmission (0.2.9)

> Supersedes the staged 0.2.8 record. Carries the jar's `disguise_module` (recipe with a painting,
> texture, model and lang) as a fifth module through the same owner install/drop paths, and renders
> a disguised keypad with a green block-entity model: an `--offscreen` screenshot of the same keypad
> before and after installing the module differs in green-dominance and brightness, inverted by
> `SELFTEST=disguise`. The salted SHA-256, SDK-only dependency set, save format, deny-before-allow
> order and smart-module gate are unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Next slice

**Family:** the remaining **content families in the gap list** (the passcode chest/barrel/furnace/
smoker, keypad door and trapdoor, the universal block modifier), or, if the disguise selection UI is
wanted, a re-check at a pin that stamps a module screen. The disguise module family is now closed:
the five module ids are carried, proven in game and packaged. Before any new gap, re-read the pin
delta (`check-pin-updates.py`) — a module-screen or item-component surface would lift the two
recorded deviations. The in-game assertion for a carried container would be a placed block opened by
its owner with its code, reading its saved contents and an unknown id refused, with a differential
on an unprotected vanilla container.

## Slice 9 — the passcode barrel (2026-11-24, SDK `0a875da`) — 0.2.10

**Slice and gap line.** The last section's own `## Next slice` and the gap list's
*"the passcode chest/barrel/furnace/smoker, keypad door and trapdoor"*. From
that list this slice takes **the passcode barrel** (`securitycraft:keypad_barrel`),
the cheapest container the pin can express. Class **content**, tier **deep** in
the ledger; the delivered shape is the port's existing **logic + machines** half
(a block with saved state and a code-check path, no new entity or renderer beyond
what the block needs).

**The jar inventory — chosen from the artefact, not a name.** The jar
(`ports/_shared/carry-work/securitycraft/securitycraft-1.10.2.1.jar`, SHA-1
`8760079e…3251`) carries these passcode container families:
`keypad_barrel` (blockstate, two block models, five textures, loot table),
`keypad_chest` / `keypad_chest_double` (entity-rendered chest textures),
`keypad_furnace`, `keypad_smoker`, `keypad_blast_furnace` (lit + open states,
cook-time machines), `keypad_trapdoor`, `keypad_door`, `keypad_frame`, and the
`furnace_mine` / `smoker_mine` / `blast_furnace_mine` mine variants. The
**barrel** is the cheapest faithful choice: a 12-state blockstate (6 `facing`
× 2 `open`) against 26.3's barrel template, two models, five textures and one
loot table; no lit states, no double block, no entity renderer. The jar's own
48-variant blockstate (frog / lid_facing) is trimmed to the two properties the
target version has. Its item model is the jar's `keypad_barrel`.

**The pin gate — measured, not assumed.** The SDK stamps a 27-slot content menu
(`data/<id>/horizon/menu/`) and `Registrar::block_container`; the game backs its
slots with the mod block entity and the 27-slot screen is drawn through the
`screen` Part. This is the same path the keypad's 1-slot menu uses, so no new
menu surface is invented. The first probes established that a *native* menu
opened with `PlayerRef::open_menu` shows empty slots whose clicks do not reach
the block entity, and that `useItemOn` asks `useWithoutItem` next — so the
one-shot open gate must not be consumed by the first use call. Both findings
changed the implementation; the final leg proves the block-backed menu.

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained `ContainerAccess`, `container_access` (stubbed to
`WrongCode`) and `a_passcode_container_opens_for_its_owner_with_the_code`
first. Forwarded `cargo test --offline` (`slice9-red.log`) failed:

```
---- runtime::tests::a_passcode_container_opens_for_its_owner_with_the_code stdout ----

thread 'runtime::tests::a_passcode_container_opens_for_its_owner_with_the_code' (542393) panicked at src/runtime.rs:1190:9:
assertion `left == right` failed: the owner with the right code opens the container
  left: WrongCode
 right: Open

test result: FAILED. 55 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out
```

The rule became "owner first, then salted digests via the existing `submit`,
then an open/wrong verdict"; `container_access` is pure and uses the same
`may_set_code`/`submit` paths as the keypad, so deny-before-allow, the smart
gate, the SHA-256 digest and the disguise render are untouched. A glue test
(`the_barrel_container_uses_a_27_slot_mod_menu`) pins the slot count and menu.
All **57** tests pass.

### What the slice implements

- **The pure rule** (`runtime::container_access`, `ContainerAccess`): a stranger
  is refused before any digest work, a coded container with no code cannot be
  checked, and only the owner's matching salted SHA-256 grants an open.
- **Content.** `securitycraft:keypad_barrel` (the jar's block/item ids, 12-state
  blockstate, two models, five 16×16 textures, loot table, lang and creative-tab
  entry), plus the 27-slot menu type `securitycraft:keypad_barrel` and the
  pickaxe-tag entry. The jar's five textures were extracted byte-for-byte.
- **The gate.** The barrel's `BlockPart` cancels a right-click while no code has
  granted an open; once granted, it returns `None` and the carried barrel
  template opens its 27-slot menu. The grant is a saved integer, cleared when
  that menu closes (so one code entry opens one session). The two use hooks and
  the close hook are separate Part registrations — one Part type per block.
- **Harness controls** (recorded as harness additions, not gameplay):
  `/securitycraft cset <pos> <digits>` (owner sets the first code),
  `/securitycraft copen <pos> <digits>` (checks it and grants the one-shot open)
  and `/securitycraft cinfo <pos>` (reads `code=`, `open=`, `owner=`). A headless
  harness cannot type into a second drawn screen; the port already drives code
  entry through commands for the keypad.

### Verification (0.2.10, SDK `0a875da`, 2026-11-24)

Every Rust step ran in a **forwarded** `build-slot.sh` lease on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative
`--port ports/securitycraft`, `CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**);
the launcher build and the game legs stayed local (the e2e is `--offscreen`).
Logs are in `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Red | `slice9-red.log` | **55 passed / 1 failed** (the new rule) |
| Tests | `slice9-test.log`, `sdk-test.log` (regenerated for 0.2.10) | **57 passed**, 0 failed |
| Format + lints | `slice9-fmt.log`, `slice9-clippy.log` | exit 0, **0 warnings** |
| Two builds + `cmp` | `slice9-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **83,579 B**, SHA-256 `2829d08f2d21a71db2e47381215d0d50f3fbdaba0c18ee29b632fa20e1d41841`, **78 entries**, no `Cargo.lock`, version 0.2.10 |
| Registry check | `slice9-check-fits.log` | `securitycraft 0.2.10 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| Pinned build | `slice9-check-fits.log` | `0a875da  made for`, EXIT 0 |
| Another build | `slice9-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice9-verify-sdk-package.log` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock, 57 tests |
| Launcher build | `slice9-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-fa8e073dbac3 built` |
| In-game PASS | `securitycraft-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, all 19 phases incl. phase 19 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, the package's ids are unknown |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, both ids unknown |
| Prior SELFTESTs (`1`/harming/nonloot/owner/relaunch/allow/deny/smart/disguise) | `e2e-selftest*.log` | **`EXIT:1`** at each own assertion |
| SELFTEST (container) | `e2e-selftest-container.log` | **`EXIT:1`** at phase 19, "expected a wrong code to leave the barrel's contents unreadable" |
| Log checker | `slice9-check-e2e-logs.log` | `logs=16 ok=16`, exit 0 |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

Phase 19 in the PASS leg (`e2e-launcher.log`):

```
securitycraft barrel 13 101 12 code=set open=0 owner=set
wrong-code click: screen=playing container slots=0
securitycraft barrel 13 101 12 code=set open=1 owner=set
unlocked interact: … reply={...,"ok":true,"screen":"container"}
unlocked barrel container slots: 27
saved barrel slot 300: minecraft:iron_ingot x8
after closing: securitycraft barrel 13 101 12 code=set open=0 owner=set
unknown id reply: {"error":"unknown item securitycraft:no_such_block"}
barrel slot 300 after the relaunch: minecraft:iron_ingot x8
```

Both value pairs are fail-capable: `SELFTEST=container` inverts the "wrong code
opens nothing" assertion and fails exactly there; the vanilla barrel opened at
the same position without any code (27 slots) is the differential, and a wrong
code's click left `screen=playing` with zero container slots. The relaunch leg
reads the saved slot from the block entity after a fresh game start. Several
pre-existing harness flakes (a placement at phase 14/17 and one health read at
phase 10) stopped intermediate legs; each identical leg was retried unchanged
and the flake logs remain in `securitycraft-e2e/`. `ctl messages` stays at **8**
(the widened `30` broke phase 2 in slice 8).

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:keypad_barrel` block/item (give, place, read back) | **tested** — phase 19: `block_name` and `block_state` |
| owner recorded on placement | **tested** — phase 19: `owner=set` |
| the owner sets the first code; a second set is refused | **tested** — phase 19: `code=set`, "a second set" |
| wrong code → no permission, no menu, no slots | **tested** — phase 19: `open=0`, `screen=playing`, 0 slots; inverted by `SELFTEST=container` |
| right code → 27-slot container menu opens | **tested** — phase 19: `screen=container`, 27 slots |
| saved contents survive a restart | **tested** — phase 19: `minecraft:iron_ingot x8` before and after relaunch |
| an unknown id is refused | **tested** — phase 19: parsed `{"error":"unknown item …"}` |
| unprotected vanilla barrel (differential) | **tested** — phase 19: 27 slots, no code |
| the pure owner/code rule | **unit test** `a_passcode_container_opens_for_its_owner_with_the_code` |
| keypad chest / furnace / smoker / blast furnace, keypad door / trapdoor | **not ported** — the remaining gap list families |
| a drawn code GUI for the barrel | **not ported** — harness command recorded as a deviation below |
| disguise/allowlist/denylist/smart/harming modules on a barrel | **not ported** — modules install on keypads only |

### Deviations recorded by this slice

1. **The barrel's code check is a harness command, not a drawn second screen.**
   Upstream reuses the keypad's check GUI for every passcode container; the
   pin *can* stamp a screen, but a single `horizon-ctl` harness cannot type into
   a second panel while driving the keypad phases. The port's established
   convention for such paths is a harness command (`/securitycraft code`,
   `/owner`, `/allow`, `/deny`); `/securitycraft cset|copen|cinfo` follows it.
2. **A content menu type, not the vanilla `minecraft:generic_9x3` id.** A native
   menu opened with `PlayerRef::open_menu` showed empty slots whose clicks did
   not reach the block entity; the barrel therefore declares its own
   `securitycraft:keypad_barrel` 27-slot menu and draws a vanilla-shaped panel.
   The slot layout, count and saved items are those of a 9×3 chest.
3. **The one-shot grant is cleared at menu close, not at the granting right
   click.** `useItemOn` asks `useWithoutItem` next; consuming the grant in the
   first call made the second call cancel the very click that should open the
   menu (measured). The saved `open` integer is cleared by
   `player_container_close`, so one code entry opens one session.
4. **The blockstate is trimmed to 26.3's two properties.** The jar's
   `keypad_barrel` has 48 variants (`facing`, `open`, `frog`, `lid_facing`);
   the target version has only `facing` and `open`, so the carried file has 12.
5. **The loot table is simplified**: a survives-explosion pool dropping the
   barrel item, without the jar's `copy_components` custom-name transfer.
6. **Only the barrel is ported from the container family.** The chest needs an
   entity-rendered lid, and the furnace/smoker need lit states and cook-time
   machines; neither fits "the cheapest family the pin can express" as directly.

### Changelog for the resubmission (0.2.10)

> Supersedes the staged 0.2.9 record. Carries the jar's `keypad_barrel` (12-state
> blockstate, two models, five textures, loot table and lang) as a 27-slot
> passcode container: its placer is the owner, only the owner may set the first
> code, a wrong code leaves it closed with no readable slots, and the right code
> opens a 9×3 panel whose saved contents survive a relaunch. A new pure
> owner-and-digest access rule and a one-shot open gate are added; the SHA-256
> primitive, SDK-only dependency set, save format, deny-before-allow order,
> smart-module gate and disguise render are unchanged.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **passcode chest** (`securitycraft:keypad_chest`), the closest
companion of this barrel and the next line of the gap list
(*"the passcode chest/barrel/furnace/smoker"*). It fits tier **deep** in the same
logic+machines shape: a carried block with saved owner/code state, the same pure
`container_access` rule, the same one-shot gate and harness commands, a new block
id with the jar's entity-chest textures and a 27-slot menu — no new entity or
renderer beyond what the chest block requires. The barrel's machinery is now
proved, so only the chest's id/content and its double-chest loot need porting.

**In-game assertion that would prove it:** place a passcode chest, set its code
as the owner with `/securitycraft cset`, confirm a wrong `/securitycraft copen`
leaves `open=0`, `screen=playing` and zero container slots; the right code then
opens 27 slots, eight deposited ingots read back as `minecraft:iron_ingot x8`,
and after a quit-and-relaunch the same code opens the chest with the slot still
holding eight ingots. The differential is a vanilla chest at the same position
(the container opens with no code). `SELFTEST=chest` inverts the wrong-code
assertion and must end `EXIT:1`. If the chest's entity-rendered lid cannot be
expressed at this pin, stop with `blocked(<symbol>)` and evidence rather than
inventing a renderer.

## Slice 10 — the passcode chest is `blocked(register_block_entity_renderers)` (2026-11-24)

**Outcome: STOP at the artefact-inventory gate.** No version bump, no build, no
package, no e2e. The delivered package stays **0.2.10**
(`2829d08f…41841`) and its evidence stays as recorded in slice 9. The brief's
own stop condition applied: the chest needs an entity renderer the pin cannot
express, and substituting a `minecraft:chest`-template fake was explicitly
forbidden. Surface evidence:
[`slice10-chest-blocked-surface.log`](../../_shared/evidence/securitycraft/slice10-chest-blocked-surface.log).

### Artefact inventory (the jar, not the mod's name)

From `securitycraft-1.10.2.1.jar` (SHA-1 `8760079e…3251`), the chest family is:

- `assets/securitycraft/blockstates/keypad_chest.json` — 4 `facing` variants,
  one model `securitycraft:block/keypad_chest`.
- `assets/securitycraft/models/block/keypad_chest.json` — **`"parent":
  "builtin/entity"`**, only a `particle` texture (`block/iron_block`). No cube
  geometry, no textured elements — unlike the barrel's carried cube model.
- `assets/securitycraft/models/item/keypad_chest.json` — **`"parent":
  "builtin/entity"`**, display transforms only.
- Ten `assets/securitycraft/textures/entity/chest/*.png`: `active`,
  `inactive`, `left_active`, `left_inactive`, `right_active`,
  `right_inactive`, `christmas{,_left,_right}` (all 16×16).
- `net/geforcemods/securitycraft/renderers/KeypadChestRenderer.class` and
  `KeypadChestItemRenderer.class`, plus `KeypadChestBlockEntity.class` and the
  `KeypadChestBlock$Convertible` double-chest class.

The visible chest — the lid, its open/closed angle, the active/inactive and
left/right texture swap — is **entirely drawn by the two Java entity renderers**.
There is no static JSON mesh to carry; `builtin/entity` delegates the block's
geometry to a `BlockEntityRenderer` and the item's to an item renderer.

### The missing pin surface (measured, not assumed)

- The SDK's only render-registration hooks are `register_debug_renderers`,
  `register_entity_renderers` (entity **types**), `register_render_pipelines`
  and `register_special_model_renderer` (`minecraft:special` **item** models).
  There is **no `register_block_entity_renderers`** hook; the only block-entity
  render surface is `block_entity_render_bounding_box` (a bounds answer, not
  geometry). `surface.json` at `0a875da` was enumerated in full.
- The content `Block` declaration (`horizon-mods/src/content.rs`) has no renderer
  or texture-override field; block visuals come from the vanilla template plus
  the carried blockstate/model assets.
- The game has **no `builtin/entity` handling** anywhere in `horizon/crates/`,
  so carrying the jar's block/item model would draw no geometry from the chunk
  mesh.
- The game's block-entity chest renderer classifies by the block state's **own
  id** (`classify(&s.name, …)`) and matches only vanilla names (`chest`,
  `trapped_chest`, `ender_chest`, the copper chests); a `securitycraft:keypad_chest`
  block is not a chest to it. Those vanilla names use **hardcoded** textures
  `entity/chest/normal{,_left,_right}`; there is no state-driven
  active/inactive swap for a content block and no SDK binding for the mod's
  `entity/chest/*.png` textures.

Generic world-geometry hooks (`add_section_geometry`, `submit_custom_geometry`)
could only draw a hand-built mesh — i.e. inventing a renderer, which the brief
forbids — and still would not give the item's `builtin/entity` model a draw path.

### Why this is blocked rather than a thinner slice

The pure `container_access` rule, the one-shot gate, the 27-slot menu and the
harness commands are all reusable, but they port the **mechanics**, not the
chest. The artefact's defining content is the entity-rendered lid; a
`minecraft:chest`-template block carrying the mod's textures unused would be the
"fake barrel" the brief rules out, and the parity rule would list its entire
visual family as dead data. Stopping here keeps the recorded 0.2.10 package and
its 16 green e2e logs intact.

### Next slice proposal

The same gap line (*"…chest/barrel/**furnace/smoker**…"*): the **passcode
furnace/smoker** (`securitycraft:keypad_furnace`, `keypad_smoker`). Unlike the
chest, the pin has first-class `minecraft:furnace`/`minecraft:smoker`/
`minecraft:blast_furnace` container templates with cook-time machine behaviour
(`horizon-client-render::containers::FurnaceKind`, `recipe_type()`), so their lit
states and cook timers are expressible without a new renderer. Before dispatch
the next agent must inventory the furnace's blockstate/models/textures in the
jar and confirm the template's lit-state property names match 26.3, stopping
with `blocked(<symbol>)` if the artefact again needs a renderer.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices (no Rust change — artefact/surface audit only)

## Slice 11 — the passcode furnace (2026-11-24, SDK `0a875da`) — 0.2.11

**Slice and gap line.** The brief's own line, from slice 10's proposal and the port's gap list:
*"the passcode chest/barrel/**furnace/smoker**, keypad door and trapdoor"*. The chest stays
`blocked(register_block_entity_renderers)` (slice 10, measured — `builtin/entity` plus Java
renderers, no pin surface); this slice takes the **passcode furnace**
(`securitycraft:keypad_furnace`). Class **content**, tier **deep** in the ledger; the delivered
shape is the port's existing **logic + machines** half (block entity, container menu, redstone-free
one-shot gate) plus one carried block with cook-time state — no renderer, no new hook kind, no
re-tiering.

### Artefact inventory first (the gate the brief requires)

From the jar (`securitycraft-1.10.2.1.jar`, SHA-1 `8760079e…3251`), the `keypad_furnace` family:

| File | What the artefact contains |
|---|---|
| `assets/securitycraft/blockstates/keypad_furnace.json` | 16 variants: `facing`(4) × `lit`(2) × `open`(2), models `keypad_furnace_{closed,closed_lit,open,open_lit}` with quarter-turn `y` |
| `assets/securitycraft/models/block/base_keypad_furnace_closed.json` / `_open.json` | `"parent": "block/block"`, **10 `elements` with real cube geometry**, `render_type: cutout`, `#window`/`#furnace`/`#keypad` textures |
| the four `keypad_furnace_*` block models | parents to the two bases; `#furnace` = `block/furnace_front` / `block/furnace_front_on` (vanilla 26.3 textures), `#window` = the mod's window |
| `assets/securitycraft/models/item/keypad_furnace.json` | parents to `keypad_furnace_open` (a block model), display transforms only |
| five `assets/securitycraft/textures/block/keypad_furnace_*.png` | bottom, side, top_active, top_inactive, window (16×16) |
| `data/securitycraft/loot_table/blocks/keypad_furnace.json` | survives-explosion pool dropping `securitycraft:keypad_furnace` with `copy_components(custom_name)` |

**No model is `builtin/entity`** — checked with a per-file grep over all twelve furnace and smoker
block/item models (`slice10-furnace-inventory.log`): every one is `CLEAN`. The visible machine is a
static JSON mesh, unlike the chest (slice 10's blocker). **The lit-state property matches 26.3**:
the prepared `assets/minecraft/blockstates/furnace.json` has exactly `facing` × `lit`, and its
`textures/block/furnace_front{,_on}.png` are present. The jar's extra `open` property has no 26.3
counterpart, so the carried blockstate keeps the 8 `facing`/`lit` variants and the closed mesh for
both (the lid-open art is not expressible — recorded as a deviation). This is the same trim the
barrel's `frog`/`lid_facing` needed.

**Choice — furnace, not smoker.** The jar's smoker reuses `base_keypad_furnace_{closed,open}` and
adds only its own `keypad_smoker_window` texture, its own 16-variant blockstate and its own id/loot;
the furnace is the base artefact, has the full five-texture set, and is the first named in the gap
line. Both are expressible (the pin stamps `FurnaceKind::{Furnace,Smoker}` container behaviour —
`horizon-client-render::containers::FurnaceKind::recipe_type()`), so the cheaper, canonical furnace
is ported and the smoker stays a gap.

**Cook behaviour — expressible without a renderer.** `FurnaceKind::from_block` only classifies
vanilla ids, so a mod block gets a `BlockEntity::Mod`, not the engine's furnace BE; but the SDK
exposes everything the port needs: `Registrar::block_container`, `LevelRef::recipe_for` (the
engine's `minecraft:smelting` matcher), `Host::item_burn_time`, `Host::item_crafting_remainder` and
`set_block_property("lit", …)`. `ironfurnaces` already proves this exact pattern at this pin, so
the port drives cooking from its own block-entity tick with the game's own recipes and fuel values.

### Red proof (TDD, before the rule or glue existed)

`src/runtime.rs` gained `FurnaceState`/`FurnaceTick`/`FurnaceStep` and two tests, with
`furnace_access` stubbed to `false` and `furnace_tick` stubbed to `FurnaceStep::default()`. The
forwarded test step (`slice10-red.log`) failed:

```
---- runtime::tests::a_furnace_opens_for_its_owner_with_the_right_code stdout ----

thread 'runtime::tests::a_furnace_opens_for_its_owner_with_the_right_code' (948881) panicked at src/runtime.rs:1309:9:
the owner with the right code opens the furnace

---- runtime::tests::a_furnace_smelt_finishes_after_the_matched_recipes_time stdout ----

thread 'runtime::tests::a_furnace_smelt_finishes_after_the_matched_recipes_time' (948882) panicked at src/runtime.rs:1344:9:
the input smelts once the matched recipe's cooking time has passed

test result: FAILED. 57 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

The access rule became the existing owner-then-salted-digest verdict for the new id; the cook rule
became the burn/cook timer that smelts one input when the matched recipe's time completes. All
**59** tests then passed.

### What the slice implements

- **Pure rules** (`runtime::furnace_access`, `furnace_tick`, `FurnaceState`/`FurnaceTick`): owner
  before digest, and `AbstractFurnaceBlockEntity.serverTick`'s burn/cook/consume/smelt branch with
  no SDK types in `runtime.rs`.
- **Content**: `securitycraft:keypad_furnace` (the jar's block/item ids, 8-state blockstate, six
  models, five 16×16 textures, simplified loot, lang and creative-tab entry, pickaxe tag), plus a
  three-slot `securitycraft:keypad_furnace` menu and a drawn input/fuel/output panel.
- **The gate**: the same one-shot saved permission as the barrel — a wrong `copen` ends the click
  before the content block opens its menu, so the machine shows no slots; the right code grants one
  session, spent at menu close. The harness commands `cset`/`copen`/`cinfo` now dispatch by id and
  report `securitycraft barrel …` / `securitycraft furnace …`.
- **The cook tick**: matches `minecraft:smelting` for the input slot through `LevelRef::recipe_for`,
  reads the fuel slot's burn time through `Host::item_burn_time`, advances the four saved timing
  ints, consumes fuel, smelts one input into the output slot, and sets `lit` from `is_burning`. The
  saved ints and item slots survive a relaunch.

### Deviations recorded by this slice

1. **The `open` blockstate property is trimmed.** 26.3's furnace has only `facing` and `lit`; the
   jar's lid-open art (`base_keypad_furnace_open` and its models) is carried but unreferenced by the
   blockstate. The visible lid angle is not expressible; the menu opening is the observable "open".
2. **The loot table is simplified** to a survives-explosion drop of the furnace item, without the
   jar's `copy_components` custom-name transfer (as the barrel's was).
3. **The code check is a harness command** (`cset`/`copen`/`cinfo`), not a drawn second screen, as
   for every other passcode family in this port.
4. **Modules install on keypads only**, not on the furnace; upstream's per-container module lists
   remain a gap.

### Verification (0.2.11, SDK `0a875da`, 2026-11-24)

Every Rust step ran through forwarded `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Red | `slice10-red.log` | **57 passed / 2 failed**, both new furnace assertions |
| Tests | `slice10-test.log`, `sdk-test.log` (regenerated for 0.2.11) | **59 passed**, 0 failed |
| Format + lints | `slice10-lint.log` | exit 0, **0 warnings**, fmt clean |
| Two builds + `cmp` | `slice10-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **95,921 B**, SHA-256 `b3271e8884e04fc0a878eaf90a171bb7d49f8a6c34f36c94993448879a7e6f67`, **95 entries**, no `Cargo.lock`, version 0.2.11 |
| Registry check | `slice10-check-fits.log` | `securitycraft 0.2.11 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| Pinned build | `slice10-check-fits.log` | `0a875da  made for`, EXIT 0 |
| Another build | `slice10-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice10-verify-sdk-package.log` | **1/1**, incl. `package matches the tree`, SDK-only deps, no lock, 59 tests |
| Launcher build | `slice10-launcher-build.log` | stale 0.2.10 tag moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-9c1c70931f1c built` |
| In-game PASS | `securitycraft-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, all 20 phases incl. phase 20 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1 |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, ids unknown |
| SELFTEST (furnace) | `e2e-selftest-furnace.log` | **`EXIT:1`** at phase 20, "expected a wrong code to leave the furnace's contents unreadable" |
| Prior SELFTESTs (door/harm/nonloot/owner/relaunch/allow/deny/smart/disguise/container) | `e2e-selftest*.log` | **`EXIT:1`** at each own assertion |
| Log checker | `slice10-check-e2e-logs.log` | `logs=17 ok=17`, exit 0 |
| Recipe types | `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

Phase 20 in the PASS leg (`e2e-launcher.log`):

```
unprotected vanilla furnace container slots: 3
coded furnace: securitycraft furnace 24 101 12 code=set open=0 owner=set lit=false
wrong-code furnace click: screen=playing container slots=0
after the right furnace code: securitycraft furnace 24 101 12 code=set open=1 owner=set lit=false
unlocked furnace container slots: 3
furnace output slot 302: minecraft:iron_ingot x1
furnace state while burning: securitycraft:keypad_furnace[facing=west,lit=true]
furnace input slot 300 after the cook: empty
furnace output slot 302 after the relaunch: minecraft:iron_ingot
PASS-furnace: the passcode furnace saved its owner and code, a wrong code left no menu and no slots, the right code opened its three-slot block-backed menu, raw iron and coal cooked into one iron ingot with the input consumed and lit=true, and the code and output survived a relaunch; an unprotected vanilla furnace opened with no code
```

The wrong-code pair (slots 0, `screen=playing`) is fail-capable: `SELFTEST=furnace` inverts it and
fails at `EXIT:1`. The vanilla furnace at the same position opens with no code (differential). The
cook is driven by the game's own `minecraft:smelting` matcher and coal's burn time; the input is
consumed and the single iron ingot is read back from slot 302 before and after the relaunch.
`ctl messages` stays at **8** throughout (the widened `30` broke phase 2 in slice 8). The
pre-existing phase-11b module-stash flake did not recur in this wave's legs.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Next slice

**Family:** the **passcode smoker** (`securitycraft:keypad_smoker`), the remaining member of the
gap line *"the passcode chest/barrel/**furnace/smoker**, keypad door and trapdoor"* now that the
furnace is proved. It fits tier **deep** in the same logic+machines shape: the jar's 16-variant
`facing`/`lit` blockstate, its `keypad_smoker_*` models (which parent to the carried
`base_keypad_furnace_*` meshes) and its `keypad_smoker_window` texture, a second block id with the
same three-slot input/fuel/output container, the same `container_access`/`furnace_tick` rules and
the same harness commands; only the recipe type changes (`minecraft:smoking` instead of
`minecraft:smelting`, via `FurnaceKind::Smoker::recipe_type()`), so the same pure rule with a
different kind and a shorter cook time. No new renderer or hook kind.

**In-game assertion that would prove it:** place a passcode smoker beside the player with an
adjacent vanilla smoker as the no-code differential; `cset` a code as owner, confirm a wrong
`copen` leaves `open=0`, `screen=playing` and zero container slots; the right code must open three
slots, then `item replace block … container.0 with minecraft:raw_iron` and `container.1 with
minecraft:coal`, tick ~120 ticks (smoking is half the smelting time) and read slot 302 back as
`minecraft:iron_ingot x1` with `lit=true` and the input consumed, surviving a relaunch.
`SELFTEST=smoker` must invert the wrong-code/no-slots assertion and end `EXIT:1`. If the jar's
smoker model turns out to need a renderer, stop with `blocked(<symbol>)` instead of faking it.

The **keypad door and trapdoor**, the universal block modifier and the reinforced-block family
stay behind the smoker; the chest remains `blocked(register_block_entity_renderers)` until the pin
stamps a block-entity renderer surface.

## Slice 12 — the passcode smoker (2026-11-24, SDK `0a875da`) — 0.2.12

**Slice and gap line.** The brief's own line, from slice 11's `## Next slice` and the port's gap
list: *"the passcode chest/barrel/**furnace/smoker**, keypad door and trapdoor"*. The chest stays
`blocked(register_block_entity_renderers)` (slice 10, measured — `builtin/entity` plus two Java
renderers, no pin surface); this slice takes the **passcode smoker**
(`securitycraft:keypad_smoker`). Class **content**, tier **deep** in the ledger; the delivered
shape is the port's existing **logic + machines** half (saved owner/code, a three-slot
block-backed container, a one-shot code gate, a cook tick) plus one carried block — no renderer,
no new hook kind, no re-tiering. The furnace/smoker gap line is now closed.

### Inventory gate first (the brief's stop condition)

From the jar (`securitycraft-1.10.2.1.jar`, SHA-1 `8760079e…3251`), every smoker block and item
model was scanned for `builtin/entity`: all **seven** were `CLEAN` —
`keypad_smoker_{closed,closed_lit,open,open_lit}`, `keypad_smoker` (item), and the two
`smoker_mine` models (evidence: `slice10-furnace-inventory.log` extended by this slice's
`slice11-smoker-inventory.log`). The visible machine is a static JSON mesh: the four
`keypad_smoker_*` block models parent the already-carried
`base_keypad_furnace_{closed,open}` meshes and set `#furnace` to the vanilla
`block/smoker_front{,_on}` and `#window` to the jar's `keypad_smoker_window.png`
(365 B, SHA-256 `7baa43e86255cb1786070ac59dbf8d282db05ad9cfab03bde5a460c7e272cf32`,
extracted byte-for-byte). Both vanilla smoker-front textures are present in the prepared 26.3
root. **No renderer is needed**, so the brief's `blocked(<symbol>)` stop condition does not fire.

The jar's 16-variant blockstate (`facing` × `lit` × `open`) is trimmed to 26.3's **eight**
`facing` × `lit` variants: the prepared `assets/minecraft/blockstates/smoker.json` has exactly
`facing` and `lit`, no `open`. The open-lid models are carried but unreferenced, as for the
furnace (recorded as a deviation).

### Cook time and output — read from the artefact, not the brief

The brief proposed `raw_iron` + coal → `iron_ingot` and a 120-tick cook. The artefact disagrees,
and the artefact wins:

- `FurnaceKind::Smoker::recipe_type()` is **`minecraft:smoking`** (read from the pin's
  `horizon-client-render/src/containers.rs:71`), and `Recipes::cook` filters strictly by recipe
  type — there is no smelting fallback.
- The pack's **nine** `minecraft:smoking` recipes are all food (potato, beef, cod, chicken,
  mutton, rabbit, porkchop, salmon, kelp); each has `cookingtime: 200` and one output item.
  **There is no `iron_ingot_from_smoking` recipe** — raw iron can only be smelted or blasted.
  A real vanilla smoker cannot cook raw iron either, so the brief's proposed assertion cannot be
  faithful.
- The e2e therefore proves the recipe kind with a pair: `raw_iron` + coal leaves the output
  **empty** (the smoker is not using `minecraft:smelting`), then `minecraft:beef` + coal yields
  **`minecraft:cooked_beef` ×1** after 200 ticks with `lit=true` and the input consumed. Both
  the cook time and the output count come from the game data, not the brief. `SELFTEST=smoker`
  inverts the wrong-code/no-slots assertion and ends `EXIT:1`.

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained `CookKind { Furnace, Smoker }` with `recipe_type` stubbed to
`minecraft:smelting` for both arms, and `a_smoker_cooks_against_the_smoking_recipe_table` was
added first. A forwarded `cargo test --offline` (`slice11-red.log`) failed:

```
---- runtime::tests::a_smoker_cooks_against_the_smoking_recipe_table stdout ----

thread 'runtime::tests::a_smoker_cooks_against_the_smoking_recipe_table' panicked at src/runtime.rs:826:9:
assertion `left == right` failed
  left: "minecraft:smelting"
 right: "minecraft:smoking"

test result: FAILED. 59 passed; 1 failed; 0 ignored; 0 measured; 0 filtered out
```

The rule became `Furnace → minecraft:smelting`, `Smoker → minecraft:smoking`; the pure
`furnace_tick`, `FurnaceState` and `container_access` rules are reused unchanged. A glue test
`the_smoker_container_uses_a_three_slot_mod_menu` pins the new menu, giving **61** tests.

### What the slice implements

- **The rule** (`runtime::CookKind::recipe_type`): the only genuinely new pure rule — a smoker
  matches the smoking table. The burn/cook/consume/smelt timer and the owner-then-digest access
  verdict are the 0.2.11 rules, byte-shared with the furnace.
- **The glue** (`support.rs`): `cooking(host, level, stack, CookKind)` caches one `Identifier` per
  recipe type and calls `LevelRef::recipe_for`; `on_cooker_tick` is the shared tick and
  `on_furnace_tick`/`on_smoker_tick` pass the kind. The one-shot open gate, harness commands and
  menu-close spending are the barrel/furnace paths, with `cset`/`copen`/`cinfo` now labelling
  `securitycraft smoker …` by block id.
- **Content**: `securitycraft:keypad_smoker` (the jar's block/item ids, eight-state blockstate,
  four block models + item model, the window texture, simplified loot, lang and creative-tab
  entry, pickaxe tag), a three-slot `securitycraft:keypad_smoker` menu and a drawn input/fuel/
  output panel.
- **Parts** (`lib.rs`): `SmokerItem` records the placer as owner, `SmokerBlock` gates the click,
  `SmokerEntity` owns the block entity, tick and screen; registered as its own block-entity type.

### Verification (0.2.12, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `slice11-smoker-inventory.log` | seven smoker models `CLEAN`; 26.3 smoker = `facing` × `lit` |
| Red | `slice11-red.log` | **59 passed / 1 failed**, `left: "minecraft:smelting"` / `right: "minecraft:smoking"` |
| Tests | `slice11-test-lint.log`, `sdk-test.log` (regenerated for 0.2.12) | **61 passed**, 0 failed |
| Format + lints | `slice11-test-lint.log` | fmt clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `slice11-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **100,774 B**, SHA-256 `c71eefcf6df34528c2fedc5d9fd86fa15915b31339f0d3712a3a2274f11351d4`, **106 entries**, no `Cargo.lock`, version 0.2.12 |
| Registry check | `slice11-check-fits.log` | `securitycraft 0.2.12 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da` | `slice11-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a` | `slice11-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice11-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps, no lock, 61 tests |
| Launcher build | `slice11-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-75869b29741c built` |
| In-game PASS | `securitycraft-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, all 21 phases incl. phase 21 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1 |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, both ids unknown |
| SELFTEST (smoker) | `e2e-selftest-smoker.log` | **`EXIT:1`** at phase 21, "expected a wrong code to leave the smoker's contents unreadable" |
| Prior SELFTESTs (`1`/harming/nonloot/owner/relaunch/allow/deny/smart/disguise/container/furnace) | `e2e-selftest*.log` | **`EXIT:1`** at each own assertion |
| Log checker | `slice11-check-e2e-logs.log` | `logs=22 ok=22`, exit 0 |
| Recipe types | `slice11-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 21 in the PASS leg (`e2e-launcher.log`):

```
unprotected vanilla smoker container slots: 3
coded smoker: securitycraft smoker 22 101 8 code=set open=0 owner=set lit=false
wrong-code smoker click: screen=playing container slots=0
after the right smoker code: securitycraft smoker 22 101 8 code=set open=1 owner=set lit=false
unlocked smoker container slots: 3
smoker output after raw iron + coal: empty
smoker output slot 302: minecraft:cooked_beef x1
smoker state while burning: securitycraft:keypad_smoker[facing=west,lit=true]
smoker input slot 300 after the cook: empty
smoker output slot 302 after the relaunch: minecraft:cooked_beef
```

The wrong-code pair (0 slots, `screen=playing`) is fail-capable: `SELFTEST=smoker` inverts it and
fails at `EXIT:1`. The vanilla smoker at the same spot opens with no code (differential), and the
raw-iron no-output is the recipe-kind differential that would fail if the smoker used smelting.
`ctl messages` stays at **8** throughout. Three pre-existing placement flakes stopped intermediate
legs before their own assertions (phase 14 twice, phase 17 twice); each identical leg was retried
unchanged and the flake logs are kept (`e2e-smoker-first-attempt-flake.log`,
`e2e-smoker-flake-17.log`, `e2e-smoker-selftest-flake-17.log`,
`e2e-furnace-selftest-flake-14.log`) — none is called green. A transient `ctl place` reach/occupancy
problem in the new phase was diagnosed: the target was 3.5 blocks from the player and held a
reinforced door from an earlier phase; phase 21 now clears its own spot and places within reach.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:keypad_smoker` block/item (give, place, read back) | **tested** — phase 21: `block_name` and `block_state` |
| owner recorded on placement; first code saved | **tested** — phase 21: `owner=set`, `code=set` |
| wrong code → no permission, no menu, no slots | **tested** — phase 21: `open=0`, `screen=playing`, 0 slots; inverted by `SELFTEST=smoker` |
| right code → three-slot block-backed menu | **tested** — phase 21: `screen=container`, 3 slots |
| `minecraft:smoking` recipe kind (raw iron does not cook) | **tested** — phase 21: output stays `empty` |
| cook time and output count from the artefact (beef → cooked_beef ×1, 200 ticks) | **tested** — phase 21: slot 302 `minecraft:cooked_beef x1`, `lit=true`, input consumed |
| saved output and code survive a relaunch | **tested** — phase 21: slot 302 still cooked_beef after restart |
| unprotected vanilla smoker (differential) | **tested** — phase 21: 3 slots, no code |
| the smoker recipe-kind rule | **unit test** `a_smoker_cooks_against_the_smoking_recipe_table` |
| the three-slot smoker menu | **unit test** `the_smoker_container_uses_a_three_slot_mod_menu` |
| keypad chest / keypad door / trapdoor, universal block modifier, reinforced-block family | **not ported** — remaining gap list |
| the smoker's lid-open blockstate property | **not ported** — 26.3's smoker has only `facing`/`lit` (deviation) |
| modules installed on a smoker | **not ported** — modules install on keypads only |

### Deviations recorded by this slice

1. **The in-game cook uses a food recipe, not the brief's `raw_iron → iron_ingot`.** The pack's
   `minecraft:smoking` table is food-only (nine recipes, all `cookingtime: 200`, output ×1); raw
   iron has no smoking recipe in the artefact, so asserting iron would be unfaithful and would
   also fail on a vanilla smoker. The phase proves the recipe kind with raw iron's *no output*
   and the faithful output with beef. This is an artefact-over-brief ruling, recorded here.
2. **`open` blockstate property trimmed.** 26.3's smoker has only `facing` and `lit`; the jar's
   `base_keypad_furnace_open` models are carried but unreferenced. The menu opening is the
   observable "open".
3. **The loot table is simplified** to a survives-explosion drop of the smoker item, without the
   jar's `copy_components(custom_name)` transfer (as the barrel and furnace were).
4. **The code check is a harness command** (`cset`/`copen`/`cinfo`), not a drawn second screen, as
   for every other passcode family in this port.
5. **No faster cook multiplier.** The port's cook rule uses the matched recipe's `processing_time`
   unchanged; this pack's smoking recipes are all 200 ticks, so the smoker cooks at the same rate
   as the furnace here (the brief's "shorter cook time" is the vanilla 1.21.1 convention, not this
   pack's data). Recorded rather than applied as a made-up multiplier.

### Changelog for the resubmission (0.2.12)

> Supersedes #1805→0.2.11 (the staged PR). Carries the jar's `keypad_smoker` as a second cook-time
> machine beside the furnace: the same saved owner/code, three-slot container and one-shot code gate,
> ticked against the game's `minecraft:smoking` table via a new pure `CookKind::recipe_type` rule.
> The brief's raw-iron assertion was replaced from the artefact — the smoking table is food-only —
> and the in-game leg proves both that raw iron does not cook and that beef smokes into one
> cooked_beef with the input consumed and `lit=true`, surviving a relaunch. The salted SHA-256,
> SDK-only dependency set, save format, deny-before-allow order, smart gate and disguise render are
> unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Next slice

**Family:** the **keypad door and trapdoor** (`securitycraft:keypad_door`,
`securitycraft:keypad_trapdoor`), the next line of the gap list
(*"the passcode chest/barrel/furnace/smoker, **keypad door and trapdoor**"*) now that the
furnace/smoker pair is closed. It fits tier **deep** in the same logic+machines shape: a
passcode gate in front of a carried `minecraft:iron_door`/`minecraft:iron_trapdoor` template, the
same owner-and-code access rule, the same harness commands and the jar's blockstates/models.
Before dispatch, the next agent must inventory the door/trapdoor models for `builtin/entity`
and confirm the 26.3 door/trapdoor property names (`facing`, `half`, `hinge`, `open`, `powered`)
against the jar's variants, stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place a passcode door beside a keypad, set its code as
owner with `cset`, confirm a wrong `copen` leaves the door `open=false` and a right one flips it to
`open=true`; a vanilla iron door beside the player opens on redstone with no code (differential);
`SELFTEST=keypad-door` must invert the wrong-code/closed assertion and end `EXIT:1`. The
universal block modifier and the reinforced-block family stay behind it; the chest remains
`blocked(register_block_entity_renderers)`.

## Slice 13 — the keypad trapdoor (2026-11-24, SDK `0a875da`) — 0.2.13

**Slice and gap line.** The brief's own line, from slice 12's `## Next slice` and the port's gap
list: *"the passcode chest/barrel/furnace/smoker, **keypad door and trapdoor**"* now that the
furnace/smoker pair is closed. The chest stays `blocked(register_block_entity_renderers)` (slice 10,
measured); **do not retry it**. This slice takes the **keypad trapdoor**
(`securitycraft:keypad_trapdoor`). Class **content**, tier **deep** in the ledger; the delivered
shape is the port's existing **logic + machines** half (a block with saved owner/code, a code-gated
`open` flip and a closing tick) plus one carried block — no menu, renderer or new hook kind.

**Inventory gate first (the brief's stop condition).** Evidence:
[`slice12-keypad-door-inventory.log`](../../_shared/evidence/securitycraft/slice12-keypad-door-inventory.log).
Every door/trapdoor model in the jar (keypad, reinforced and scanner families, 37 files) was
scanned: **not one is `builtin/entity`** — all are static JSON meshes parented to vanilla
`block/door_*` / `block/template_trapdoor_*` models, and the three trapdoor parents exist in the
prepared 26.3 root. The jar's blockstates match 26.3 exactly: `keypad_door` 32 variants
(`facing`×`half`×`hinge`×`open`) = `iron_door`, `keypad_trapdoor` 16
(`facing`×`half`×`open`) = `iron_trapdoor`. Neither declares `powered`. **No renderer is needed,
no property is inexpressible → no `blocked` symbol.**

**Choice — the trapdoor first, because it is the cheaper expressible one.** 16 blockstate
variants against the door's 32, three static block models against eight, one block texture against
three, and a single block against a double-high two-block placement with `half`/`hinge`; the same
owner/code rule and harness commands cover both. The door is the next slice.

**The artefact's exact rule** (`KeypadTrapDoorBlock.java` / `KeypadTrapdoorBlockEntity.java`,
commit `c4d35b0c`, read for behaviour only): `useWithoutItem` answers `PASS` for an already-open
trapdoor with a signal length, checks `verifyPasscodeSet`, denies before allowing, then opens the
code screen; on a match `activate` cycles `OPEN`, plays the sound and schedules the off tick after
`signalLength` (default 60), and `tick` clears `OPEN`. `neighborChanged` is a **no-op**: the keypad
trapdoor never opens on redstone, while a vanilla iron trapdoor does — that is the differential.
`signalLength` is not configurable in this port (deviation below).

### Red proof (TDD, before the rule existed)

`src/runtime.rs` gained `TrapdoorChange`, `trapdoor_access` and `trapdoor_tick` with stubs that
kept the old behaviour, and two tests first. Forwarded `cargo test --offline`
([`slice12-red.log`](../../_shared/evidence/securitycraft/slice12-red.log)):

```
---- runtime::tests::a_right_code_flips_a_trapdoor_and_a_wrong_one_changes_nothing stdout ----
thread 'runtime::tests::a_right_code_flips_a_trapdoor_and_a_wrong_one_changes_nothing' panicked at src/runtime.rs:863:9:
assertion `left == right` failed: the owner's right code opens the trapdoor for signalLength ticks
  left: Unchanged
 right: Opened(60)

---- runtime::tests::a_trapdoor_closes_when_its_signal_length_elapses stdout ----
thread 'runtime::tests::a_trapdoor_closes_when_its_signal_length_elapses' panicked at src/runtime.rs:908:9:
assertion `left == right` failed
  left: (0, false)
 right: (1, false)

test result: FAILED. 61 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

The rules became `container_access` → `TrapdoorChange::Opened(signal_ticks)` only for the owner's
matching digest, and `trapdoor_tick = tick_signal`; all **64** tests pass.

### What the slice implements

- **Pure rules** (`runtime::TrapdoorChange`, `trapdoor_access`, `trapdoor_tick`): the owner-then-
  salted-SHA-256 verdict already proved for the containers, plus the artefact's flip and countdown.
- **Content**: `securitycraft:keypad_trapdoor` — the jar's block/item ids, byte-for-byte 16-state
  blockstate, three block models, item model and 532-byte texture, simplified loot, lang and
  creative-tab entry, pickaxe tag; a `minecraft:iron_trapdoor` template with the JAR's hardness,
  metal sounds and tool rule.
- **The gate** (`support::unlock_container`): `/securitycraft copen` calls the new rule; only a
  right code sets the saved countdown and `host.set_block_property(pos, "open", "true")`. A wrong
  code writes nothing, so `ctl block` still reads `open=false`. `/securitycraft cset` and `cinfo`
  dispatch by id; `cinfo` reports the block's own `open` state, parsed from the game, not the
  command's answer.
- **The close tick** (`support::on_trapdoor_tick`, a `BlockEntityPart` on its own block-entity
  type): when the saved 60 ticks elapse it clears `open` and the one-shot permission, as
  upstream's scheduled block tick does.
- **Right click** (`support::on_trapdoor_use`): an open trapdoor answers `PASS`; an iron trapdoor
  never opens by hand, so the carried template handles the rest (a headless harness cannot type
  into a second drawn panel — the established harness-command convention).

### Verification (0.2.13, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `slice12-keypad-door-inventory.log` | 37 models `CLEAN`; jar props = 26.3 props; no renderer |
| Red | `slice12-red.log` | **61 passed / 2 failed**, both new assertions (`Unchanged`/`Opened(60)`, `(0,false)`/`(1,false)`) |
| Tests | `slice12-test.log`, `sdk-test.log` (regenerated on the final tree) | **64 passed**, 0 failed |
| Format + lints | `slice12-lint.log`, `slice12-clippy.log` | fmt clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `slice12-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **106,065 B**, SHA-256 `5f8857c08e6ab2168f8932b63512b2a39b7d7fa78c24770e8e97fc497ad74814`, **115 entries**, no `Cargo.lock`, version 0.2.13 |
| Registry check | `slice12-check-fits.log` | `securitycraft 0.2.13 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da` | `slice12-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a` | `slice12-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice12-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 64 tests |
| Launcher build | `slice12-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-dc1e93ff95ab built` |
| In-game PASS | `securitycraft-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, all 22 phases incl. phase 22 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1 |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, ids unknown |
| SELFTEST (keypad trapdoor) | `e2e-selftest-keypad-trapdoor.log` | **`EXIT:1`** at phase 22, "expected the trapdoor OPEN after a wrong code" |
| SELFTEST (`keypad-door` alias) | `e2e-selftest-keypad-door.log` | **`EXIT:1`** at the same inverted phase-22 assertion |
| Prior SELFTEST (`1` door) | `e2e-selftest.log` | **`EXIT:1`** at phase 4, "expected the door OPEN after a wrong code" |
| Other prior SELFTESTs | `e2e-selftest*.log` | **`EXIT:1`** at each own assertion (logs kept green) |
| Log checker | `slice12-check-e2e-logs.log` | `logs=27 ok=27`, exit 0 |
| Recipe types | `slice12-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 22 in the PASS leg (`e2e-launcher.log`):

```
vanilla iron trapdoor on redstone: minecraft:iron_trapdoor[facing=south,half=bottom,open=true,powered=true,waterlogged=false]
trapdoor after place: securitycraft:keypad_trapdoor[facing=west,half=bottom,open=false,powered=false,waterlogged=false]
securitycraft trapdoor 17 101 9 code=set open=false owner=set signal=0
trapdoor state after a wrong code: securitycraft:keypad_trapdoor[facing=west,half=bottom,open=false,powered=false,waterlogged=false]
trapdoor state after the right code: securitycraft:keypad_trapdoor[facing=west,half=bottom,open=true,powered=false,waterlogged=false]
trapdoor state after its signal: securitycraft:keypad_trapdoor[facing=west,half=bottom,open=false,powered=false,waterlogged=false]
PASS-trapdoor: the passcode trapdoor saved its owner and code, a wrong code left its block state open=false, the owner's right code flipped it to open=true, and its scheduled tick closed it again; a vanilla iron trapdoor beside it opened on redstone with no code
```

Every assertion is on the parsed `ctl block` state; `SELFTEST=keypad-trapdoor` and its
`keypad-door` alias invert the wrong-code/closed assertion and fail exactly there. `ctl messages`
stays at **8** throughout. Three pre-existing harness placement flakes (phase 17 twice, phase 14
twice) stopped intermediate legs before their own assertions; each identical leg was retried
unchanged and the flake logs are kept (`e2e-trapdoor-flake-17.log`, `e2e-trapdoor-flake-14.log`,
`e2e-selftest-keypad-door-flake-14.log`) — none is called green. The earlier transient syntax
typo in the new phase was fixed before these legs; its log is the same PASS evidence above.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:keypad_trapdoor` block/item (give, place, read back) | **tested** — phase 22: `block_name` and parsed `block_state` |
| owner recorded on placement, first code saved | **tested** — phase 22: `owner=set`, `code=set` |
| wrong code → `open=false` | **tested** — phase 22: parsed block state; inverted by both trapdoor SELFTESTs |
| right code → `open=true` | **tested** — phase 22: parsed block state, readout `open=true` |
| scheduled close after `signalLength` | **tested** — phase 22: `open=false` after 90 ticks |
| redstone differential (vanilla iron trapdoor opens, keypad trapdoor ignores redstone) | **tested** — phase 22: vanilla `open=true` with no code |
| artefact's no-op `neighborChanged` | **unit test** `a_right_code_flips_a_trapdoor_and_a_wrong_one_changes_nothing` + the PASS leg's unchanged state while redstone was present |
| keypad door, universal block modifier, reinforced-block family | **not ported** — next gap lines |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |

### Deviations recorded by this slice

1. **The code check is a harness command** (`cset`/`copen`/`cinfo`), as for the barrel, furnace and
   smoker; a headless harness cannot type into upstream's second drawn check panel.
2. **`signalLength` is fixed at the upstream default 60** and not configurable; the port's config
   file remains a gap. The saved countdown survives a relaunch (the tick is on the block entity).
3. **No `open` sound, disguise module, allowlist/denylist modules or `disabled` option** on the
   trapdoor; upstream's module inventory and disguise state on that block are a gap, as on the
   other carried containers.
4. **The item model is the jar's, the block declaration uses the `minecraft:iron_trapdoor`
   template**; its `powered`/`waterlogged` states are template states, not the mod's own (the jar's
   blockstate has none), and are never driven by the port.

### Changelog for the resubmission (0.2.13)

> Supersedes #1805→0.2.12 (the staged PR). Carries the jar's `keypad_trapdoor` (16-state
> blockstate, three static block models, texture and lang on a `minecraft:iron_trapdoor` template)
> as a code-gated trapdoor: the placer owns it, only the owner may set the first code, a wrong
> `copen` leaves its `open` state false, the right one flips it true, and a saved 60-tick countdown
> closes it — while a vanilla iron trapdoor opens on redstone with no code. New pure
> `trapdoor_access`/`trapdoor_tick` rules and their inverted in-game leg prove it. The salted
> SHA-256, SDK-only dependency set, save format, deny-before-allow order, smart gate and disguise
> render are unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Next slice

**Family:** the **keypad door** (`securitycraft:keypad_door`), the other half of the same gap line
(*"…keypad door and trapdoor"*) now that the trapdoor is proved. It fits tier **deep** in the same
logic+machines shape: the jar's 32 `facing`/`half`/`hinge`/`open` blockstate matches 26.3's
`iron_door` exactly and all eight door models are static meshes (inventory gate evidence in
`slice12-keypad-door-inventory.log`), so the same `trapdoor_access`/`trapdoor_tick` rules, one-shot
gate and harness commands can drive a double-high carried door; only the block/item content and the
two-block placement differ. The cheap trapdoor was done first so the door reuses a proved path.

**In-game assertion that would prove it:** place a passcode door, `cset` its code as owner, confirm a
wrong `copen` leaves `open=false` and the right one flips both halves to `open=true` in the parsed
block state, then the scheduled tick closes it; a vanilla iron door beside the player opens on
redstone with no code (differential). `SELFTEST=keypad-door-full` must invert the wrong-code/closed
assertion and end `EXIT:1` (the existing `keypad-door` name is taken by the trapdoor alias). The
universal block modifier and the reinforced-block family stay behind it; the chest remains
`blocked(register_block_entity_renderers)` until the pin stamps a block-entity renderer surface.

## Slice 14 — the full keypad door (2026-11-24, SDK `0a875da`) — 0.2.14

**Slice and gap line.** The verbatim `## Next slice` above: *"the keypad door
(`securitycraft:keypad_door`), the other half of the same gap line … now that the trapdoor is
proved"*. Class **content**, tier **deep** in the ledger; the delivered shape is the port's
existing **logic + machines** half (a block with saved owner/code, a code-gated two-half `open`
flip and a closing tick) plus one carried double-high block — no menu, renderer or new hook kind.
The chest stays `blocked(register_block_entity_renderers)` (slice 10, measured); it was not retried.

**Inventory gate first (the brief's stop condition).**
Evidence: [`slice13-keypad-door-full-inventory.log`](../../_shared/evidence/securitycraft/slice13-keypad-door-full-inventory.log).
All eight jar door models (`keypad_door_{bottom,top}_{left,right}{,_open}`) and the item model are
static JSON meshes parented to vanilla `block/door_*`; **not one is `builtin/entity`**. The jar's
blockstate has exactly the 32 `facing`(4) × `half`(2) × `hinge`(2) × `open`(2) variants of 26.3's
`iron_door`, and its two block textures (539 B lower, 411 B upper — the latter already carried by
the reinforced door) exist in the prepared 26.3 root. No renderer is needed and no property is
inexpressible → **no `blocked` symbol**. The eight models, the blockstate and the two textures were
extracted byte-for-byte from the jar (SHA-1 `8760079e…3251`).

**Red proof (TDD, before the rule existed).** `src/runtime.rs` gained `door_halves`, `door_access`
and `door_tick` with stubs that kept the old behaviour, and two tests first. Forwarded
`cargo test --offline` ([`slice13-red.log`](../../_shared/evidence/securitycraft/slice13-red.log)):

```
---- runtime::tests::a_right_code_opens_both_halves_of_a_passcode_door stdout ----

thread 'runtime::tests::a_right_code_opens_both_halves_of_a_passcode_door' (1311098) panicked at src/runtime.rs:954:9:
assertion `left == right` failed: the owner's right code opens the double-high door for signalLength ticks
  left: Unchanged
 right: Opened(60)

---- runtime::tests::a_door_closes_when_its_signal_elapses stdout ----

thread 'runtime::tests::a_door_closes_when_its_signal_elapses' (1311088) panicked at src/runtime.rs:992:9:
assertion `left == right` failed
  left: (2, false)
 right: (1, false)

test result: FAILED. 64 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

The rules became the proved `trapdoor_access`/`trapdoor_tick` verdicts reached through the new
names, plus `door_halves(pos, half)` normalised to `(lower, upper)`; a glue test
`the_passcode_door_has_its_own_id_and_readout_label` pins the id and label. **67** tests pass.

### What the slice implements

- **Pure rules** (`runtime::door_halves`, `door_access`, `door_tick`): the owner-then-salted-SHA-256
  verdict and the 60-tick countdown of the trapdoor slice, with the double-high position rule new
  to this slice. No SDK types in `runtime.rs`.
- **Content**: `securitycraft:keypad_door` — the jar's block/item ids, byte-for-byte 32-state
  blockstate, eight block models, item model and 539-byte texture, simplified lower-half loot,
  lang and creative-tab entry, pickaxe tag, and a `minecraft:iron_door` template with the jar's
  hardness, metal sounds and tool rule.
- **The gate** (`support::unlock_container`): `/securitycraft copen` calls `door_access`; only the
  owner's matching digest saves the countdown and sets `open=true` on **both** halves, saving the
  other half's `x,y,z` in the block entity because `block_entity_tick` has no level to read `half`.
  A wrong code writes nothing, so `ctl block` still reads `open=false`.
- **The close tick** (`support::on_door_tick`): when the saved 60 ticks elapse it clears `open` on
  both halves and the one-shot permission, as upstream's scheduled block tick does.
- **Right click** (`support::on_door_use`): an open door answers `PASS`; an iron door never opens
  by hand, so the carried template handles the rest.
- **Readout**: `/securitycraft cinfo` now labels the new id `securitycraft door …`; the trapdoor's
  readout is unchanged (`securitycraft trapdoor …`). Harness addition, like every other gate.

### Verification (0.2.14, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `slice13-keypad-door-full-inventory.log` | 8 models `CLEAN`; jar props = 26.3 props; no renderer |
| Red | `slice13-red.log` | **64 passed / 2 failed**, both new assertions (`Unchanged`/`Opened(60)`, `(2,false)`/`(1,false)`) |
| Tests | `slice13-test.log`, `sdk-test.log` (regenerated on the final 0.2.14 tree) | **67 passed**, 0 failed |
| Format + lints | `slice13-lint.log` | fmt clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `slice13-build.log`, `slice13-build-cmp.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **113,206 B**, SHA-256 `fd39a05a0058ee0a3f11c6ba7c78f3523f16ccb333bd298e4092ce980cfb8a56`, **130 entries**, no `Cargo.lock`, version 0.2.14 |
| Registry check | `slice13-check-fits.log` | `securitycraft 0.2.14 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da` | `slice13-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a` | `slice13-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `slice13-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 67 tests |
| Launcher build | `slice13-launcher-build.log` | stale native tag moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-d7ae016d6da7 built` |
| In-game PASS | `securitycraft-e2e/e2e-launcher.log` | **PASS + `EXIT:0`**, all 23 phases incl. phase 23 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1 |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, ids unknown |
| SELFTEST (full door) | `e2e-selftest-keypad-door-full.log` | **`EXIT:1`** at phase 23, "expected the door OPEN after a wrong code" |
| Prior SELFTESTs (`1`/harming/nonloot/owner/relaunch/allow/deny/smart/disguise/container/furnace/smoker/keypad-trapdoor/keypad-door) | `e2e-selftest*.log` | **`EXIT:1`** at each own assertion (all re-run against 0.2.14) |
| Log checker | `slice13-check-e2e-logs.log` | `logs=36 ok=36`, exit 0 |
| Recipe types | `slice13-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 23 in the PASS leg (`e2e-launcher.log`):

```
vanilla iron door on redstone: minecraft:iron_door[facing=east,half=lower,hinge=left,open=true,powered=true]
door after place: lower=securitycraft:keypad_door[facing=south,half=lower,hinge=right,open=false,powered=false] upper=securitycraft:keypad_door[facing=south,half=upper,hinge=right,open=false,powered=false]
securitycraft door 19 101 10 code=set open=false owner=set signal=0
door halves after a wrong code: lower=false upper=false
door halves after the right code: lower=true upper=true
securitycraft door 19 101 10 code=set open=true owner=set signal=56
door halves after its signal: lower=false upper=false
PASS-keypad-door: the passcode door saved its owner and code, a wrong code left both halves open=false, the owner's right code flipped both halves to open=true, and its scheduled tick closed them both; a vanilla iron door beside it opened on redstone with no code
```

Every assertion is on a parsed `ctl block` state of **both** halves; `SELFTEST=keypad-door-full`
inverts the wrong-code/closed assertion and fails exactly there. `ctl messages` stays at **8**.
Pre-existing placement flakes at phases 14/17 stopped several legs before their own assertions;
each identical leg was retried unchanged and the flake logs are kept
(`e2e-selftest-keypad-door-full-flake-17.log`, `e2e-selftest-allow-flake-1.log`,
`e2e-selftest-disguise-flake-1.log`, `e2e-selftest-furnace-flake-1.log`,
`e2e-selftest-keypad-door-flake-{1,2,3,4}.log`) — none is called green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:keypad_door` block/item (give, place, read both halves back) | **tested** — phase 23: both `block_name`s and parsed `block_state`s |
| owner recorded on placement, first code saved | **tested** — phase 23: `owner=set`, `code=set` |
| wrong code → both halves `open=false` | **tested** — phase 23: parsed states; inverted by `SELFTEST=keypad-door-full` |
| right code → both halves `open=true` | **tested** — phase 23: parsed states, readout `open=true` |
| scheduled close after `signalLength` | **tested** — phase 23: both halves `open=false` after 90 ticks |
| redstone differential (vanilla iron door opens, keypad door ignores redstone) | **tested** — phase 23: vanilla door `open=true` with no code |
| artefact's `activate` on both halves | **unit test** `a_right_code_opens_both_halves_of_a_passcode_door` + both parsed states in game |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| universal block modifier, reinforced-block family, cameras/mines/lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The code check is a harness command** (`cset`/`copen`/`cinfo`), as for the barrel, furnace,
   smoker and trapdoor; a headless harness cannot type into upstream's second drawn check panel.
2. **`signalLength` is fixed at the upstream default 60** and not configurable; the saved countdown
   lives on the block entity, so both halves still close after a relaunch.
3. **The other half's position is saved in the block entity** (`other_half`) so a
   `block_entity_tick` without a level can close both halves; no other save field changes.
4. **The loot table is simplified** to a survives-explosion drop from the lower half only (the
   jar's lower-half `block_state_property` condition is kept; the `copy_name` function is not).
5. **No module inventory, disguise state, `open` sound or `disabled` option** on the door; as on
   the other passcode blocks, modules install on keypads only.

### Changelog for the resubmission (0.2.14)

> Supersedes #1805→0.2.13 (the staged PR). Carries the jar's `keypad_door` (32-state blockstate,
> eight static models, two textures and lang on a `minecraft:iron_door` template) as a double-high
> passcode door: the placer owns it, only the owner may set the first code, a wrong `copen` leaves
> both halves `open=false`, the right one flips both to `open=true`, and a saved 60-tick countdown
> closes them — while a vanilla iron door opens on redstone with no code. New pure
> `door_halves`/`door_access`/`door_tick` rules and their inverted in-game leg prove it. The salted
> SHA-256, SDK-only dependency set, save format, deny-before-allow order, smart gate and disguise
> render are unchanged.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

## Next slice

**Family:** the **universal block modifier and the reinforced-block family**, the next line of the
gap list (*"the universal block remover/reinforcer and the reinforced-block family"*) now that the
keypad door and trapdoor are closed. It fits tier **deep** in the same logic+machines shape: a
carried tool item (the jar's universal block remover/reinforcer) whose right-click converts a
reinforced block to/from its vanilla counterpart, with the owner/code state carried over and an
in-game differential (a vanilla block breaks normally; a reinforced one needs the tool). Before
dispatch, inventory the jar's tool items and the reinforced family's blockstates/models for
`builtin/entity` and confirm the 26.3 template names, stopping with `blocked(<symbol>)` if a
renderer is needed. The **keypad chest** remains `blocked(register_block_entity_renderers)` until
the pin stamps a block-entity renderer surface; cameras, mines and lasers stay behind this slice.

**In-game assertion that would prove it:** give the carried remover, right-click a placed reinforced
block and assert the block id changes to its vanilla counterpart while a plain vanilla block
breaks unchanged under the same tool; `SELFTEST=universal` inverts the conversion assertion and
ends `EXIT:1`. If the conversion cannot be expressed through the pin's block/item hooks without a
renderer, stop with `blocked(<symbol>)` and evidence instead of inventing a fake tool.

## Slice 15 — the universal block modifier and the reinforced family (2026-11-24, SDK `0a875da`) — 0.2.15

**Slice and gap line.** The verbatim `## Next slice` above: *"the universal block modifier and the
reinforced-block family … the jar's universal block remover/reinforcer whose right-click converts a
reinforced block to/from its vanilla counterpart, with the owner/code state carried over"*. Class
**content**, tier **deep** in the ledger; the delivered shape is the port's existing **logic +
machines** half (a carried tool item using the SDK's `ItemPart::use_on`, a position-keyed state stash
and a saved owner) — no new block entity type, renderer or hook kind. The keypad chest stays
`blocked(register_block_entity_renderers)` (slice 10, not retried); cameras, mines and lasers stay
behind this slice.

**Inventory gate first (the brief's stop condition).**
Evidence: [`universal-inventory.log`](../../_shared/evidence/securitycraft/universal-inventory.log).
Scanned every one of the jar's 1,905 models for `builtin/entity`: only `display_case`,
`keypad_chest` and `security_camera` carry it — **not** the tool models
(`universal_block_remover` is `item/generated`, `universal_block_reinforcer_lvl1` is
`minecraft:item/handheld`) and **not** the carried reinforced models (`reinforced_block` is a static
cube mesh; `reinforced_stone`/`reinforced_iron_block`/`reinforced_oak_planks` parent to
`reinforced_cube_all` with vanilla textures). The 26.3 prepared root has
`assets/minecraft/models/block/{stone,iron_block,oak_planks,cube_all}.json`, so the content templates
`minecraft:stone` / `minecraft:iron_block` / `minecraft:oak_planks` are present and valid. No
renderer, no missing template → **no `blocked` symbol**; the slice may proceed.

**Exact conversion rules read from the artefact (behaviour only, clean-room rewrite).** Read from
the pinned upstream clone `Geforce132/SecurityCraft@c4d35b0c`: `api/IReinforcedBlock.java`
(the two inverse `Map<Block,Block>` tables and the `convertTo*`: start from the target's default
state, copy every property the target also has), `items/UniversalBlockReinforcerItem.java`
(`convertBlock`: pick the counterpart, check `IOwnable`, then `convertStateWhileRetainingData` —
save BE NBT, set the new block, load the NBT back onto the new BE; if reinforcing, set the owner),
`items/UniversalBlockRemoverItem.java` (the separate in-world removal tool; the *unreinforcing*
conversion is the reinforcer item with the `UNREINFORCING` component), `SCContent.java`
(`reinforcedCopy(block) = Properties.ofFullCopy(block).explosionResistance(Float.MAX_VALUE)`, so
hardness and `requiresCorrectToolForDrops` are inherited; the remover recipe is shears + 2 iron).
The clone is read-only and was not shipped.

**Red proof (TDD, before the rule existed).** `src/runtime.rs` gained `converted_block` and
`may_convert` as stubs (`None` / `true`) and four tests first. Forwarded
`cargo test --offline` ([`universal-red.log`](../../_shared/evidence/securitycraft/universal-red.log)):

```
---- runtime::tests::a_reinforced_block_converts_to_its_vanilla_counterpart stdout ----
thread 'runtime::tests::a_reinforced_block_converts_to_its_vanilla_counterpart' (1408498) panicked at src/runtime.rs:1615:9:
assertion `left == right` failed
  left: None
 right: Some("minecraft:stone")

---- runtime::tests::a_vanilla_block_converts_to_its_reinforced_counterpart stdout ----
thread 'runtime::tests::a_vanilla_block_converts_to_its_reinforced_counterpart' (1408506) panicked at src/runtime.rs:1632:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_stone")

---- runtime::tests::only_the_owner_may_convert_a_guarded_block stdout ----
thread 'runtime::tests::only_the_owner_may_convert_a_guarded_block' (1408522) panicked at src/runtime.rs:1660:9:
a stranger cannot convert an owned block

test result: FAILED. 68 passed; 3 failed; 0 ignored; 0 measured; 0 filtered out
```

`converted_block` then became the inverse pair table (stone / iron_block / oak_planks) and
`may_convert` `owner.is_none_or(|o| o == player)`; **71 tests pass**.

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `runtime::may_convert`): the two inverse maps over the
  three carried pairs and the `IOwnable` gate. A block outside the table has no conversion, which is
  the differential.
- **Tool items**: `securitycraft:universal_block_remover` (jar's model, texture, shears+2-iron
  recipe) and `securitycraft:universal_block_reinforcer_lvl1` (jar's model and texture; its own
  recipe needs the unported `securitycraft:laser_block`, so it is not carried). Both are SDK-only
  items with a `ItemPart::use_on`: the remover unreinforces, the reinforcer reinforces.
- **Reinforced family**: `securitycraft:reinforced_stone` → `minecraft:stone`,
  `reinforced_iron_block` → `minecraft:iron_block`, `reinforced_oak_planks` → `minecraft:oak_planks`.
  Each is the jar's byte-for-byte blockstate/models/loot table on the vanilla template with the
  jar's hardness (1.5 / 5.0 / 2.0), 3.6e6 resistance, `requires_tool`, pickaxe tag, lang and
  creative-tab entries.
- **State carry-over**: the owner is recorded when a reinforced block's item places it, and a
  position-keyed stash holds `owner` + a salted code digest across the swap (upstream's save → set →
  load-back, recorded as a deviation because these simple blocks have no block entity). The
  `use_on` hook sets the counterpart state with `NEIGHBORS | CLIENTS` flags and writes the stash
  back after the swap.
- **Readout**: `/securitycraft rinfo <pos>` prints `securitycraft reinforced <id> owner=… code=…`;
  `/securitycraft rset <pos> <digits>` (op 2) stores a harness code. Both are harness additions,
  not gameplay (precedent: `/securitycraft cset`/`cinfo`).

### Verification (0.2.15, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and the game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `universal-inventory.log` | 0 `builtin/entity` in tools or carried cubes; 3 vanilla templates found; no renderer |
| Red | `universal-red.log` | **68 passed / 3 failed**, both conversion tables and the owner gate |
| Tests | `sdk-test.log` (regenerated on the final 0.2.15 tree), `universal-lint-test.log` | **71 passed**, 0 failed |
| Format + lints | `universal-lint.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `universal-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **127,108 B**, SHA-256 `6a85007bead03709ab190021a5cca7f9db0b239d288f70f10131d31eb30c35bb`, **161 entries**, no `Cargo.lock`, version 0.2.15 |
| Registry check | `universal-check-fits.log` | `securitycraft 0.2.15 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da` | `universal-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a` | `universal-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `universal-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, **71 tests** |
| Launcher build | `universal-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-12c79161ab08 built` |
| In-game PASS | `securitycraft-e2e/e2e-universal.log` | **PASS + `EXIT:0`**, all 24 phases incl. phase 24 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0` |
| SELFTEST (universal) | `e2e-selftest-universal.log` | **`EXIT:1`**, "expected the reinforced cube NOT to convert (minecraft:iron_block)" |
| Log checker | `slice14-check-e2e-logs.log` | `logs=42 ok=42`, exit 0 |

Phase 24 in the PASS leg (`e2e-universal.log`):

```
cube before: securitycraft:reinforced_iron_block
coded cube: securitycraft reinforced securitycraft:reinforced_iron_block owner=set code=set
remover interact reply: {"block":{"block":"minecraft:iron_block",...},"block_before":"securitycraft:reinforced_iron_block","changed":true,...,"ok":true,...}
cube after the remover: minecraft:iron_block
vanilla counterpart info: securitycraft reinforced minecraft:iron_block owner=set code=set
reinforcer interact reply: {"block":{"block":"securitycraft:reinforced_iron_block",...},"block_before":"minecraft:iron_block","changed":true,...,"ok":true,...}
restored cube info: securitycraft reinforced securitycraft:reinforced_iron_block owner=set code=set
vanilla stone under the remover: minecraft:stone
PASS-universal: the carried remover converted a placed reinforced iron block to minecraft:iron_block while its owner and code survived, the reinforcer converted it back with the same state, and a plain vanilla stone under the same tool stayed minecraft:stone
EXIT:0
```

Every assertion is a parsed `ctl block` / `ctl messages 8` value; `SELFTEST=universal` inverts the
conversion assertion and fails exactly there. `ctl messages` stays at **8**. Pre-existing placement
flakes at phase 17 and at the new phase's reach check stopped several legs before their own
assertions; each identical leg was retried until green and the flake logs are kept
(`e2e-universal-flake-17{,-2}.log`, `e2e-universal-flake-24{,-2}.log`) — none is called green. The
phase-24 reach check now teleports immediately before each right-click.

### Coverage added by this slice

| Family | Status |
|---|---|
| `universal_block_remover` / `universal_block_reinforcer_lvl1` items (give, select, right-click) | **tested** — phase 24: both tools used in game |
| `reinforced_iron_block` block/item → `minecraft:iron_block` conversion | **tested** — phase 24: parsed block id before/after; inverted by `SELFTEST=universal` |
| vanilla → reinforced reverse conversion | **tested** — phase 24: parsed block id after the reinforcer |
| owner + code survive both swaps | **tested** — phase 24: `rinfo` before, after and after the round trip |
| a plain vanilla block under the remover | **tested** — phase 24: `minecraft:stone` unchanged (differential) |
| the remover recipe (shears + 2 iron) | **carried, not crafted in game** — the gating proof is the conversion; recipe type checked by `check-recipe-types.py` |
| reinforced stone / oak planks conversions | **unit test** `a_reinforced_block_converts_to_its_vanilla_counterpart` (the iron pair is the in-game witness) |
| reinforcing via `BlockReinforcerMenu` (consume a reinforced block from inventory) | **not ported** — the port's reinforcer converts directly; the jar's menu and the lvl1 recipe's `laser_block` parent are gaps |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers, the wider reinforced family | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **State rides a position-keyed stash, not a block entity.** The three carried reinforced cubes
   are plain vanilla-template blocks with no block entity, so upstream's
   `convertStateWhileRetainingData` (save NBT → set → load back) has no BE to write to; the port
   keeps `owner` + a salted code digest in a process-local table keyed by dimension + position and
   writes it back after the swap. The owner/code round trip is proven in game; the stash is not
   saved to disk and is not shared across a relaunch.
2. **The reinforcer converts directly, without `BlockReinforcerMenu`.** Upstream opens a menu that
   consumes a reinforced block from inventory; the port's `ItemPart::use_on` converts on the click.
   Its lvl1 recipe names `securitycraft:laser_block` (unported), so only the item is carried.
3. **Sounds are `minecraft:iron_block` for all three.** Upstream inherits the vanilla block's sound
   group via `ofFullCopy`; the content schema's stable value in this port is the iron-block group.
4. **The remover's durability is not modelled.** Upstream's `hurtAndBreak(1)` is omitted; the tool
   does not wear out (a harness/tooling scope choice, not a behaviour the slice asserts).
5. **Property copying is exact for the carried pairs.** All three have no blockstate properties, so
   `converted_block`/the vanilla default state preserve everything; the generic property loop in
   upstream's `IReinforcedBlock` is not needed for this family (recorded for a future wider family).

### Changelog for the resubmission (0.2.15)

> Supersedes #1805→0.2.14 (the staged PR). Carries the jar's universal block remover and level-1
> reinforcer tools and a representative reinforced family — `reinforced_stone`, `reinforced_iron_block`
> and `reinforced_oak_planks`, each converting to/from its vanilla counterpart with the owner/code
> state carried across the swap. New pure `converted_block`/`may_convert` rules and their inverted
> in-game leg prove it; a plain vanilla block under the same tool is unchanged. The keypad, the five
> modules, the passcode containers, the trapdoor and the keypad door, the salted SHA-256, the SDK-only
> dependency set and the save format are unchanged.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port,rust-review

## Next slice

**Family:** the reinforcer's **inventory/menu path and the wider reinforced family** — the next line
of the gap list after this slice (*"the whole reinforced-block family"* minus the three cube pairs
proved here). It fits tier **deep** in the same logic+machines shape: a carried `BlockReinforcerMenu`
screen whose input slot consumes a reinforced block and whose result slot is the converted block,
extended to a property-bearing pair (e.g. `reinforced_oak_stairs` → `minecraft:oak_stairs`, where the
`facing`/`half`/`shape` properties must be copied by `IReinforcedBlock.convertTo*`). Before dispatch,
inventory the chosen pair's models for `builtin/entity` and confirm the 26.3 template and property
names; the keypad chest stays `blocked(register_block_entity_renderers)` until a renderer surface is
stamped, and cameras, mines and lasers stay behind it.

**In-game assertion that would prove it:** craft/give the lvl1 reinforcer, open its menu with a
reinforced block in the input slot, convert a vanilla property-bearing block and assert the block id
**and** that the property values (`facing`, `half`, `shape`) were copied, while the input count fell
by one; `SELFTEST=reinforcer-menu` inverts the copied-property assertion and ends `EXIT:1`.

## Slice 16 — the block reinforcer menu and the property-bearing stair pair (2026-11-24, SDK `0a875da`) — 0.2.16

**Slice and gap line.** The verbatim `## Next slice` above: *"the reinforcer's inventory/menu path and
the wider reinforced family … a carried `BlockReinforcerMenu` screen whose input slot consumes a
reinforced block and whose result slot is the converted block, extended to a property-bearing pair
… `reinforced_oak_stairs` → `minecraft:oak_stairs`, where facing/half/shape must be copied by
`IReinforcedBlock.convertTo*`."* Class **content**, tier **deep** in the ledger; the delivered shape
is the port's existing **logic + machines** half (one carried block/item pair, a two-slot menu, a
pure property-copy rule) — no new block entity type, renderer or hook kind. The keypad chest stays
`blocked(register_block_entity_renderers)` (slice 10, not retried); cameras, mines and lasers stay
behind it.

**Inventory gate first (the brief's stop condition).** Evidence:
[`reinforcer-menu-inventory.log`](../../_shared/evidence/securitycraft/reinforcer-menu-inventory.log).
All 65 stair blockstates/models in the jar were scanned: **zero** `builtin/entity`. The chosen chain
`reinforced_oak_stairs{,_inner,_outer}` parents to the static `reinforced_stairs` /
`reinforced_inner_stairs` / `reinforced_outer_stairs` meshes (parents `block/block` and the already
carried `reinforced_block`), with vanilla `oak_planks` textures. The jar blockstate declares exactly
`facing`, `half` and `shape` (32 variants), matching the 26.3 `minecraft:oak_stairs` blockstate and
its three models. No renderer, no missing template → **no `blocked` symbol**; the slice proceeded.

**Exact rules read from the artefact (behaviour only, clean-room rewrite).** Read from the pinned
upstream clone `Geforce132/SecurityCraft@c4d35b0c`: `inventory/BlockReinforcerMenu.java` — a
two-slot `SimpleContainer` (input 0, read-only result 1) in front of 36 player slots; the **lvl1**
input accepts blocks in `VANILLA_TO_SECURITYCRAFT` and the result is the reinforced counterpart with
count `min(input count, max damage − damage)` for a damageable tool (or the whole count otherwise);
`ReinforcerResultSlot.onTake` shrinks the input by the count taken; `api/IReinforcedBlock.java` —
`convertToVanilla` / `convertToReinforced` start from the target's default state and copy each
source property the target also has; `items/UniversalBlockReinforcerItem.java` —
`convertStateWhileRetainingData` saves the block entity, sets the converted state and loads the
data back. The clone is read-only and was not shipped.

**Red proof (TDD, before the rules existed).** `src/runtime.rs` gained `converted_state`,
`menu_result_count` and `menu_take` as stubs (returning the default state / uncapped count /
unchanged input), the stairs pair was left out of `converted_block`, and four tests were added first.
Forwarded `cargo test --offline`
([`reinforcer-menu-red.log`](../../_shared/evidence/securitycraft/reinforcer-menu-red.log)):

```
---- runtime::tests::a_property_bearing_pair_converts_both_ways stdout ----
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_oak_stairs")
---- runtime::tests::converting_copies_the_shared_blockstate_properties stdout ----
assertion `left == right` failed
  left: "minecraft:oak_stairs"
 right: "minecraft:oak_stairs[facing=east,half=top,shape=inner_left]"
---- runtime::tests::taking_the_result_consumes_the_input stdout ----
assertion `left == right` failed
  left: 5
 right: 3
---- runtime::tests::the_menu_result_is_capped_by_the_tools_remaining_durability stdout ----
assertion `left == right` failed: a damageable tool is capped at its remaining uses
  left: 5
 right: 3
test result: FAILED. 71 passed; 4 failed; 0 ignored; 0 measured; 0 filtered out
```

The pair was added to the map, `converted_state` copies only `facing`/`half`/`shape` from the source
state's serialised form in canonical order, `menu_result_count` caps by remaining durability and
`menu_take` saturating-subtracts — **75 tests pass**.

### What the slice implements

- **Carried pair**: `securitycraft:reinforced_oak_stairs` → `minecraft:oak_stairs` with the jar's
  32-state blockstate, three static block meshes, item model, loot table, lang, creative tab and
  pickaxe tag; hardness 2.0 (vanilla oak stairs, inherited by upstream's `ofFullCopy`), 3.6e6
  resistance, `requires_tool`, iron-block sounds (the port's reinforced-family convention).
- **Pure rules** (`runtime::converted_state`, `menu_result_count`, `menu_take`): property copy and
  the menu's slot counts/cost, each with a red-first unit test.
- **Menu**: `ItemPart::use_item` on the lvl1 reinforcer opens a one-row `open_menu` titled
  "Block Reinforcer"; `Hooks::menu_clicked` keeps the two-slot invariant (result mirrors the input's
  converted counterpart; taking the result shrinks the input via `menu_set_items`). The headless
  harness cannot click a mod-opened menu (`ctl menu` reports the inventory for it), so
  `/securitycraft rput|rtake|rmenu` stand in for the input click, the result take and the parsed
  readout, sharing the same `reinforcer_items` rule as the real hook — harness additions, not
  gameplay (precedent: `/securitycraft info`).
- **Property copy in world**: `on_conversion_use` now reads the clicked state with
  `level.block_state` / `host.block_state_string`, builds the target `/setblock` name with the
  shared properties and sets that state (upstream's `convertTo*`, which the three property-less
  cube pairs did not need).

### Verification (0.2.16, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `reinforcer-menu-inventory.log` | 0 `builtin/entity` in 65 stair models; 26.3 template and `facing`/`half`/`shape` confirmed |
| Red | `reinforcer-menu-red.log` | **71 passed / 4 failed**, both menu rules + property copy + pair map |
| Tests | `sdk-test.log` (regenerated on the final 0.2.16 tree), `reinforcer-menu-final-test.log` | **75 passed**, 0 failed |
| Format + lints | `reinforcer-menu-glue4-lint.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `reinforcer-menu-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **136,765 B**, SHA-256 `3d0c8726a08ef08128c903a6431e1e6c725345f5fd1cbb41f434911357439b31`, **171 entries**, no `Cargo.lock`, version 0.2.16 |
| Registry check | `reinforcer-menu-check-fits.log` | `securitycraft 0.2.16 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da…` | `reinforcer-menu-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8a…` | `reinforcer-menu-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `reinforcer-menu-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, **75 tests** |
| Launcher build | `reinforcer-menu-launcher-build.log` | stale `native-0a875da-c1336d0214e2` moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-0aab17c0b9e3 built` |
| In-game PASS | `securitycraft-e2e/e2e-reinforcer-menu.log` | **PASS + `EXIT:0`**, all 25 phases incl. phase 25 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown |
| Ids-unknown control (`CONTROL=1`) | `e2e-ids-unknown.log` | PASS + `EXIT:0`, ids unknown |
| SELFTEST (`reinforcer-menu`) | `e2e-selftest-reinforcer-menu.log` | **`EXIT:1`**, "expected the properties NOT to be copied (securitycraft:reinforced_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false])" |
| Log checker | `reinforcer-menu-e2e-run4.log` | `logs=46 ok=46`, exit 0 |
| Recipe types | `slice16-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 25 in the PASS leg (`e2e-reinforcer-menu.log`):

```
menu title: Block Reinforcer
rmenu after the input: securitycraft reinforcer window=2 input=minecraft:oak_stairsx1 result=securitycraft:reinforced_oak_stairsx1
rmenu after taking: securitycraft reinforcer window=2 input=empty result=empty
vanilla stairs before: minecraft:oak_stairs / minecraft:oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]
reinforcer on the vanilla stairs: {"block":{"block":"securitycraft:reinforced_oak_stairs",...,"state":"securitycraft:reinforced_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]"}}
stairs after the reinforcer: securitycraft:reinforced_oak_stairs / securitycraft:reinforced_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]
PASS-reinforcer-menu: the lvl1 reinforcer's menu consumed one vanilla oak stairs from its input, showed one securitycraft:reinforced_oak_stairs in its result, and emptied the input when the result was taken; a placed vanilla oak_stairs[facing=east,half=top,shape=inner_left] converted to securitycraft:reinforced_oak_stairs with facing=east, half=top and shape=inner_left copied
EXIT:0
```

Every assertion is a parsed `rmenu` chat reply or a parsed `ctl block` value; `ctl messages 8`
stays at 8. `SELFTEST=reinforcer-menu` inverts the copied-property assertion and fails exactly
there, so it is not vacuous. Pre-existing phase-10 (creative invulnerability) and phase-17/21
placement flakes stopped two legs before their own assertions; the identical legs were retried
unchanged and the flake logs are kept (`e2e-reinforcer-menu-flake10.log`,
`e2e-reinforcer-menu-flake21.log`, `reinforcer-menu-e2e-run{,2,3}.log`) — none is called green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `BlockReinforcerMenu` (lvl1 `use_item` opens it; input/result slots; take consumes input) | **tested** — phase 25: `rmenu` input/result ids and counts, input empty after take |
| `reinforced_oak_stairs` block/item → `minecraft:oak_stairs` conversion | **tested** — phase 25: parsed `ctl block` before/after |
| `facing`/`half`/`shape` copied by `convertTo*` | **tested** — phase 25: non-default values survive the swap; inverted by `SELFTEST=reinforcer-menu` |
| `menu_result_count` durability cap and `menu_take` saturation | **unit test** — `the_menu_result_is_capped_by_the_tools_remaining_durability`, `taking_the_result_consumes_the_input` |
| the wider reinforced family (all 65 stair variants, slabs, walls, fences) | **not ported** — this slice carries one representative property-bearing pair; the three cube pairs remain in 0.2.15 |
| lvl1 menu item actually clicked by `ctl click-slot` | **blocked(menu handle at SDK 0a875da)** — `ctl menu` reports the inventory for a mod-opened `open_menu`; the harness commands drive the same server rule (deviation below) |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The lvl1 menu's input is a vanilla block, not a reinforced one.** Upstream's
   `ReinforcerInputSlot.mayPlace` accepts `VANILLA_TO_SECURITYCRAFT` blocks for the lvl1 tool; the
   brief's "reinforced block in the input slot" describes the unreinforcing direction. The artefact
   wins: the in-game leg feeds one `minecraft:oak_stairs` and the result is one
   `securitycraft:reinforced_oak_stairs`, with the input consumed on take.
2. **The menu's two slots are the first two of a one-row `open_menu` chest** (9 storage slots plus
   the player's inventory), not upstream's bespoke 38-slot `AbstractContainerMenu`. The two used
   slots, their ids/counts and the take rule are faithful; the other seven are empty.
3. **The harness drives the menu through `/securitycraft rput|rtake|rmenu`.** `ctl menu` cannot see
   a mod-opened `open_menu` (it reports the inventory) and `host.menu(uuid, window)` does not
   resolve it, so the real click path cannot be scripted here. The three commands call the same
   `reinforcer_items` helper as `Hooks::menu_clicked`; the mirrored two-slot state is what the
   parsed readout reports. The game's client screen does not visibly update from `menu_set_items`
   in this harness — recorded as an SDK gap, not hidden.
4. **The reinforced stair's sound is `minecraft:iron_block`** (the port's reinforced-family
   convention), not the vanilla oak-planks sound upstream inherits from `ofFullCopy`.
5. **`waterlogged` is not copied.** The 26.3 state serialises it, but `CONVERTED_PROPERTIES` is
   exactly the `facing`/`half`/`shape` set declared by the artefact's 1.21.1 stair; only those are
   carried.

### Changelog for the resubmission (0.2.16)

> Supersedes #1805→0.2.15 (the staged PR). Carries the jar's block-reinforcer menu path and a
> property-bearing reinforced pair (`reinforced_oak_stairs` → `minecraft:oak_stairs`): the lvl1
> reinforcer opens a two-slot menu whose input is consumed and whose result is the converted block,
> and in-world conversion now copies `facing`/`half`/`shape` from the source state as
> `IReinforcedBlock.convertTo*` does. New pure rules and their inverted in-game leg prove it. The
> keypad, the five modules, the passcode containers, the trapdoor and the keypad door, the salted
> SHA-256, the SDK-only dependency set and the save format are unchanged.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port,rust-review

## Next slice

**Family:** the **wider reinforced family** — the next line of the gap list after the representative
pair proved here (*"the whole reinforced-block family"* minus the three cube pairs and the oak
stairs). It fits tier **deep** in the same logic+machines shape: extend the carried conversion tables
and content to another property-bearing shape (e.g. `reinforced_oak_slab` → `minecraft:oak_slab`,
`type`/`waterlogged`) or a rotated block (`reinforced_oak_log` → `minecraft:oak_log`, `axis`), with
the same `convertTo*` property copy and an in-game `ctl block` assertion on the copied values.
Before dispatch, inventory the chosen pair's models for `builtin/entity` and confirm the 26.3
template and property names; the keypad chest stays `blocked(register_block_entity_renderers)` until
a renderer surface is stamped, and cameras, mines and lasers stay behind it.

**In-game assertion that would prove it:** place a vanilla slab/log with a non-default property,
convert it with the carried reinforcer and assert the converted block id **and** the copied property
value; `SELFTEST=<family>` inverts the copied-property assertion and ends `EXIT:1`.

## Slice 17 — the wider reinforced family: the oak log pair (2026-11-24, SDK `0a875da`) — 0.2.17

**Slice and gap line.** The `## Next slice` above: *"the wider reinforced family — … extend the carried
conversion tables and content to another property-bearing shape (e.g. `reinforced_oak_slab` →
`minecraft:oak_slab`, `type`/`waterlogged`) or a rotated block (`reinforced_oak_log` →
`minecraft:oak_log`, `axis`), with the same `convertTo*` property copy and an in-game `ctl block`
assertion on the copied values."* Class **content**, tier **deep** in the ledger; the delivered
shape is the port's existing **logic + machines** half (one carried block/item pair, a static mesh,
a pure property-copy rule) — no new block entity type, renderer or hook kind. The two-slot
 reinforcer menu and the one-shot tool rule from 0.2.16 are **unchanged**; the keypad chest stays
`blocked(register_block_entity_renderers)` (slice 10, not retried); cameras, mines and lasers stay
behind this slice.

**Why the log pair, not the slab.** Both ids exist in the jar, but the artefact and the 26.3 schema
agree exactly only for the log: the jar's `blockstates/reinforced_oak_log.json` declares `axis=x|y|z`
and 26.3 `model-states.json` gives `minecraft:oak_log` exactly the same one property (3 states). The
slab's 26.3 schema adds `waterlogged` while the jar's blockstate declares only `type`, which would
force a judgement call inconsistent with 0.2.16's recorded deviation 5 ("`waterlogged` is not
copied"). The log's model chain is static meshes parenting to the already carried `reinforced_block`.

**Inventory gate first (the brief's stop condition).** Evidence:
[`wider-reinforced-inventory.log`](../../_shared/evidence/securitycraft/wider-reinforced-inventory.log).
Scanned 298 slab/log model+blockstate JSON entries in the jar: **zero** `builtin/entity`. The chosen
chain (`reinforced_oak_log`, `_horizontal`, `reinforced_cube_column`, `_horizontal`,
`reinforced_block`, the item model) is byte-for-byte from the jar and needs no renderer; the two
vanilla textures it names (`oak_log`, `oak_log_top`) are in the prepared 26.3 root. No renderer and
no missing template → **no `blocked` symbol**; the slice proceeded.

**Exact rule read from the artefact (behaviour only, clean-room rewrite).** The jar's blockstate
and `IReinforcedBlock.convertTo*`: start from the target's default state (`axis=y`) and copy each
source property the target also declares (`axis`). Upstream's `SCContent.reinforcedCopy` inherits
hardness (`oak_log` 2.0) via `ofFullCopy`; the port keeps the reinforced-family sound convention.

**Red proof (TDD, before the rules existed).** `converted_block` still had four pairs and
`converted_state` still copied only the stairs' three properties when the two tests were added.
Forwarded `cargo test --offline`
([`wider-reinforced-red.log`](../../_shared/evidence/securitycraft/wider-reinforced-red.log)):

```
---- runtime::tests::a_log_pair_converts_both_ways stdout ----
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_oak_log")

---- runtime::tests::converting_a_log_copies_the_axis stdout ----
assertion `left == right` failed
  left: "securitycraft:reinforced_oak_log"
 right: "securitycraft:reinforced_oak_log[axis=x]"

test result: FAILED. 75 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`converted_block` then gained the inverse pair, and `converted_properties(target)` selects the
stairs' `facing`/`half`/`shape` set or the log's `axis` set; `converted_state` copies the selected
set in canonical order. **77 tests pass.** The menu's `menu_result_count`/`menu_take` and the
tool's `may_convert` are untouched.

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `converted_properties`, `converted_state`): the fifth
  pair in both directions and a per-target property set. A target outside the table copies nothing,
  as upstream's `hasProperty` filter does.
- **Carried content**: `securitycraft:reinforced_oak_log` → `minecraft:oak_log` with the jar's
  three-state blockstate, two static block meshes, the `reinforced_cube_column*` parents, the item
  model, loot table, lang, creative-tab and pickaxe-tag entries; hardness 2.0, 3.6e6 resistance,
  `requires_tool`, iron-block sounds (the family convention). No new texture: the jar models use the
  vanilla `oak_log`/`oak_log_top` textures.
- **Glue**: one more `ItemPart` binding for the new block item (the placer becomes its owner); the
  existing `use_on` hook reads the clicked state and builds the `/setblock` name with the copied
  `axis`, so a rotated vanilla log keeps its orientation across the swap.
- **In-game leg**: phase 26 places `minecraft:oak_log[axis=x]`, converts it with the lvl1 reinforcer
  and reads the block id **and** state back with parsed `ctl block`; `SELFTEST=oak-log` inverts the
  copied-property assertion. No new harness command: the existing `rinfo`/`rput`/`rtake`/`rmenu`
  controls and `ctl messages 8` are unchanged.

### Verification (0.2.17, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the launcher build and game legs stayed local (the
e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `wider-reinforced-inventory.log` | 0 `builtin/entity` in 298 slab/log models; jar `axis` = 26.3 schema; no renderer |
| Red | `wider-reinforced-red.log` | **75 passed / 2 failed**, pair map + axis copy |
| Tests | `sdk-test.log` (regenerated on the final 0.2.17 tree), `wider-reinforced-test.log` | **77 passed**, 0 failed |
| Format + lints | `wider-reinforced-lint.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `wider-reinforced-build.log` | **byte-identical**; `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **140,262 B**, SHA-256 `45192a86be374d892b2a52159013b8d028e031e8bc4bfa5bd7c9c5f8549389d5`, **180 entries**, no `Cargo.lock`, version 0.2.17 |
| Registry check | `wider-reinforced-check-fits.log` | `securitycraft 0.2.17 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `wider-reinforced-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `wider-reinforced-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |
| Gate | `wider-reinforced-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, **77 tests** |
| Launcher build | `wider-reinforced-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-75bb034ddd60 built` |
| In-game PASS | `securitycraft-e2e/e2e-oak-log.log` | **PASS + `EXIT:0`**, all 26 phases incl. phase 26 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown |
| SELFTEST (oak-log) | `e2e-selftest-oak-log.log` | **`EXIT:1`**, "expected the axis NOT to be copied (`securitycraft:reinforced_oak_log[axis=x]`)" |
| Prior SELFTESTs | `e2e-selftest*.log` | unchanged green in the same PASS build |
| Log checker | `wider-reinforced-e2e-run11.log` | `logs=58 ok=58`, exit 0 |
| Recipe types | `slice16-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 26 in the PASS leg (`e2e-oak-log.log`):

```
== phase 26: the wider reinforced family copies axis for the oak log pair ==
vanilla log before: minecraft:oak_log / minecraft:oak_log[axis=x]
reinforcer on the vanilla log: {"block":{"block":"securitycraft:reinforced_oak_log",...,"state":"securitycraft:reinforced_oak_log[axis=x]"},"block_before":"minecraft:oak_log[axis=x]","changed":true,...,"ok":true,...}
log after the reinforcer: securitycraft:reinforced_oak_log / securitycraft:reinforced_oak_log[axis=x]
PASS-oak-log: a placed vanilla oak_log[axis=x] converted to securitycraft:reinforced_oak_log with axis=x copied (both read from parsed ctl block), while the reinforced oak stairs and the three cube pairs from the earlier phases stayed green
EXIT:0
```

`SELFTEST=oak-log` inverts the copied-property assertion and fails exactly there on the delivered
build, so the proof is not vacuous. **Harness defect found and fixed this slice:** phase 25's
mod-opened `BlockReinforcerMenu` was still the open container when phase 26 clicked, so
`ctl interact` refused the click ("the container screen is open"); an explicit `ctl close` before
the phase-26 click fixed it (`tools/e2e.sh` is **not packed**, so the delivered bytes are unchanged).
Pre-existing placement flakes at phases 17/21/24 stopped several legs before their own assertions;
the identical legs were retried unchanged and every failed log is kept
(`e2e-oak-log-flake*.log`, `e2e-oak-log-flake-attempt*.log`, `e2e-selftest-oak-log-flake1.log`) —
none is called green. `ctl messages` stays at **8**.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_oak_log` block/item → `minecraft:oak_log` conversion | **tested** — phase 26: parsed `ctl block` id before/after; inverted by `SELFTEST=oak-log` |
| `axis` copied by `convertTo*` (non-default `axis=x`) | **tested** — phase 26: the copied value is read back from the reinforced state |
| reverse conversion (reinforced → vanilla log) | **unit test** `converting_a_log_copies_the_axis` (the vanilla→reinforced direction is the in-game witness) |
| default-axis source leaves the target at its default | **unit test** `converting_a_log_copies_the_axis` |
| two-slot reinforcer menu and one-shot tool rule (0.2.16) | **tested** — phase 25 stays green in the same leg |
| `reinforced_oak_slab` (`type`/`waterlogged`) and the other 60+ reinforced pairs | **not ported** — the log was chosen because jar and 26.3 agree exactly on `axis`; slab needs a `waterlogged` ruling |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The log keeps the reinforced-family sound (`minecraft:iron_block`), not the vanilla wood
   sound** upstream inherits from `ofFullCopy` — the same convention as the cube and stair pairs.
2. **No 26.3 item definition was carried from the jar** (1.21.1 has none); the port adds one pointing
   at the jar's item model, as for the other reinforced blocks.
3. **The state rides the position-keyed stash**, as in 0.2.15/0.2.16: the simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by the stash, which is
   not saved to disk.
4. **Only `axis` is copied for the log pair.** Upstream copies every property the target declares;
   the artefact and 26.3 each declare exactly `axis`, so nothing is dropped here.

### Changelog for the resubmission (0.2.17)

> Supersedes #1805→0.2.16 (the staged PR). Carries the jar's `reinforced_oak_log` →
> `minecraft:oak_log` pair: a static-mesh block/item with the jar's three-state `axis` blockstate,
> and a per-target property-copy rule so a rotated vanilla log keeps `axis=x` when reinforced. The
> two-slot reinforcer menu, the one-shot tool rule, the keypad, the five modules, the passcode
> containers, the salted SHA-256, the SDK-only dependency set and the save format are unchanged.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-port,rust-review

## Next slice

**Family:** the **passcode slab pair** (`reinforced_oak_slab` → `minecraft:oak_slab`, `type` and
`waterlogged`) — the remaining property-bearing pair from this slice's coverage row. It fits tier
**deep** in the same logic+machines shape: a fifth conversion pair, its three jar meshes
(`reinforced_oak_slab`, `_top`, `reinforced_oak_planks` for `type=double`) and two parents
(`reinforced_slab`, `reinforced_slab_top`), and a judgement on `waterlogged` — upstream's 1.21.1
slab declares it, but the jar's blockstate only varies on `type`. Before dispatch, inventory the
chosen meshes for `builtin/entity` (the earlier 298-file slab/log scan found none) and confirm the
26.3 `type`/`waterlogged` schema; if the artefact cannot settle `waterlogged`, stop and report the
gap instead of inventing a copy rule. The keypad chest stays
`blocked(register_block_entity_renderers)`; cameras, mines and lasers stay behind it.

**In-game assertion that would prove it:** place `minecraft:oak_slab[type=top,waterlogged=true]`,
convert it with the carried reinforcer and assert the block id and both copied values with parsed
`ctl block`; `SELFTEST=oak-slab` inverts the copied-property assertion and ends `EXIT:1`. The phase-25
menu must be closed before the click (this slice's harness fix).

## Slice 18 — the passcode slab pair and the waterlogged ruling (2026-11-24, SDK `0a875da`) — 0.2.18

**Slice and gap line.** The verbatim `## Next slice` above: *"the passcode slab pair
(`reinforced_oak_slab` → `minecraft:oak_slab`, `type` and `waterlogged`) — the remaining
property-bearing pair from this slice's coverage row"*. Class **content**, tier **deep** in the
ledger; the delivered shape stays the port's existing **logic + machines** half (one carried
block/item pair, static jar meshes, one pure property-copy rule) — no new block entity, renderer
or hook kind, no re-tiering. The two-slot reinforcer menu and the one-shot tool rule from 0.2.16
are unchanged; the keypad chest stays `blocked(register_block_entity_renderers)` (slice 10, not
retried); cameras, mines and lasers stay behind it.

**The `waterlogged` ruling — as read, not invented.** Three pieces of artefact / 26.3 evidence
settle it, so the slice does **not** stop at `blocked(<gap>)`:

1. The jar's `assets/securitycraft/blockstates/reinforced_oak_slab.json` has exactly three
   variants, keyed only on `type=bottom|double|top`, naming `securitycraft:block/reinforced_oak_slab`,
   `reinforced_oak_slab_top` and `reinforced_oak_planks` (the `type=double` cube). A blockstate
   predicate may omit a property and wildcard it, so this alone does not prove absence.
2. The jar's `net/geforcemods/securitycraft/blocks/reinforced/ReinforcedSlabBlock.class` constant
   pool names **`WATERLOGGED`**, `SimpleWaterloggedBlock`, `SLAB_TYPE` and `SlabType`: the reinforced
   slab block class declares both `TYPE` and `WATERLOGGED`. This is a string-constant reading of the
   artefact's own class file, not a decompilation of its logic.
3. The 26.3 prepared `model-states.json` gives `minecraft:oak_slab` the schema `type`
   (bottom/double/top) × `waterlogged` (false/true), six states.

Upstream's `IReinforcedBlock.convertTo*` copies every source property the target also declares;
both blocks declare both, so **both `type` and `waterlogged` are copied**. Ruling: carry `type` and
`waterlogged` for this pair. This is an explicit, per-pair decision that differs from 0.2.16's
stair-specific simplification (*"`waterlogged` is not copied"*): for the slab the artefact class
itself declares the property, so copying it is faithful rather than invented. Evidence:
[`oak-slab-waterlogged-ruling.log`](../../_shared/evidence/securitycraft/oak-slab-waterlogged-ruling.log).

**Inventory gate first.** The six carried JSON files (blockstate, the `_slab`/`_slab_top`/`_planks`
meshes, the `reinforced_slab`/`reinforced_slab_top` parents; `reinforced_cube_all` was already
carried) are byte-for-byte from the jar, contain zero `builtin/entity`, and resolve against the
prepared 26.3 root (the parents' `block/block` is a built-in parent already used by this port). No
renderer and no missing template → no `blocked` symbol; the slice proceeded. Evidence:
[`oak-slab-inventory.log`](../../_shared/evidence/securitycraft/oak-slab-inventory.log).

**Red proof (TDD, before the rules existed).** Two tests were added to `src/runtime.rs` with
`converted_block`'s table still at five pairs and `converted_properties` still without the slab.
Forwarded `cargo test --offline`
([`oak-slab-red.log`](../../_shared/evidence/securitycraft/oak-slab-red.log)):

```
---- runtime::tests::a_slab_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_slab_pair_converts_both_ways' panicked at src/runtime.rs:1853:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_oak_slab")

---- runtime::tests::converting_a_slab_copies_type_and_waterlogged stdout ----
thread 'runtime::tests::converting_a_slab_copies_type_and_waterlogged' panicked at src/runtime.rs:1869:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_oak_slab"
 right: "securitycraft:reinforced_oak_slab[type=top,waterlogged=true]"

test result: FAILED. 77 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`converted_block`'s `PAIRS` then gained the sixth pair, `SLAB_PROPERTIES = ["type", "waterlogged"]`
was added, and `converted_properties` selects it for both slab ids. **79 tests pass.**

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `converted_properties`, `converted_state`): the sixth
  conversion pair in both directions and a per-target property set that copies `type` and
  `waterlogged` for the slab. A target outside the table copies nothing (upstream's `hasProperty`
  filter).
- **Carried content**: `securitycraft:reinforced_oak_slab` → `minecraft:oak_slab` with the jar's
  three-state blockstate, three static meshes and two parents, the 26.3 item definition/model,
  loot table, lang, creative-tab and pickaxe-tag entries; hardness 2.0, 3.6e6 resistance,
  `requires_tool`, iron-block sounds (the family convention). No new texture: the jar meshes use
  the vanilla `oak_planks` texture.
- **Glue**: one more `ItemPart` binding for the new block item (the placer becomes its owner);
  the existing `use_on` hook reads the clicked state and builds the `/setblock` name with the
  copied `type`/`waterlogged`, so a water-filled top slab keeps both across the swap.
- **In-game leg**: phase 27 places `minecraft:oak_slab[type=top,waterlogged=true]`, converts it with
  the lvl1 reinforcer and reads the block id and both values from parsed `ctl block`;
  `SELFTEST=oak-slab` inverts the `waterlogged` copy. The menu from phases 25/26 is closed before
  the phase-27 click (the 0.2.17 harness defect). `tools/e2e.sh` is not packed, so the delivered
  bytes are unchanged by the harness edit.

### Verification so far (0.2.18, SDK `0a875da`, 2026-11-24)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**). Evidence under
[`../_shared/evidence/securitycraft/`](../../_shared/evidence/securitycraft/).

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `oak-slab-inventory.log` | 6 jar files, 0 `builtin/entity`, parents resolve, no renderer |
| `waterlogged` ruling | `oak-slab-waterlogged-ruling.log` | jar class declares `WATERLOGGED`; 26.3 `type`×`waterlogged`, 6 states → copy both |
| Red | `oak-slab-red.log` | **77 passed / 2 failed**, pair map + both-property copy |
| Tests | `oak-slab-test.log`, `sdk-test.log` (regenerated on the final 0.2.18 tree) | **79 passed**, 0 failed |
| Format + lints | `oak-slab-lint.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `oak-slab-build.log` | **byte-identical**, `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **143,709 B**, SHA-256 `22b26d372f40db1cd9127e8f46f2880f1755b76eec10268e5a94d60d3c56d1c9`, **189 entries**, no `Cargo.lock`, version 0.2.18 |
| Registry check | `oak-slab-check-fits.log` | `securitycraft 0.2.18 (native-mod, format native-1/0a875da…/e59da90…, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `oak-slab-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `oak-slab-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA |

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_oak_slab` block/item → `minecraft:oak_slab` conversion | **tested** — phase 27 (in-game, below), inverted by `SELFTEST=oak-slab` |
| `type` and `waterlogged` copied by `convertTo*` (non-default `type=top`, `waterlogged=true`) | **tested** — phase 27: both values read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla slab) | **unit test** `converting_a_slab_copies_type_and_waterlogged` |
| the `waterlogged` ruling from the artefact's slab class | **unit test** + ruling evidence above |
| the double-slab → 2-item loot function in the jar | **deviation** — the port carries the reinforced-family single-item loot table, as for the other cube/stair/log pairs; not a crash behaviour this slice asserts in game |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **`waterlogged` is copied for the slab, unlike the stair.** The artefact's `ReinforcedSlabBlock`
   declares `WATERLOGGED` and 26.3's oak slab declares it; 0.2.16's stair pair drops it because
   that pair's carried `CONVERTED_PROPERTIES` is exactly the stair's `facing`/`half`/`shape` set.
   Both are faithful to their own artefact properties; the distinction is now explicit.
2. **The double-slab's `set_count` 2 function is not carried** — the port's reinforced-family loot
   table drops one item for every reinforced block, as carried for the cube/stair/log pairs.
3. **No 26.3 item definition was carried from the jar** (1.21.1 has none); the port adds one
   pointing at the jar's item model, as for the other reinforced blocks.
4. **The state rides the position-keyed stash**, as in 0.2.15/0.2.16/0.2.17: simple reinforced
   blocks have no block entity, so upstream's save→set→load-back is approximated by the stash,
   which is not saved to disk.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### In-game proof (0.2.18, launcher-built game)

| Check | Evidence | Result |
|---|---|---|
| Launcher build | `oak-slab-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-f5eb1b0fc3b2 built` |
| PASS leg | `securitycraft-e2e/e2e-oak-slab.log` | **PASS + `EXIT:0`**, all 27 phases incl. phase 27 |
| Control (unmodified Nightly) | `securitycraft-e2e/e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown (`the package is not loaded`) |
| SELFTEST (oak-slab) | `securitycraft-e2e/e2e-selftest-oak-slab.log` | **`EXIT:1`** at phase 27, "expected waterlogged NOT to be copied" |
| Prior SELFTESTs | `e2e-selftest*.log` | unchanged green in the same PASS build |
| Strict log checker | `oak-slab-check-e2e-logs.log` | `logs=73 ok=73`, missing-exit 0, bad-exit 0, exit 0 |
| Package gate | `oak-slab-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 79 tests |
| Recipe types | `oak-slab-check-recipe-types.log` | `securitycraft: ok`, exit 0 |

Phase 27 in the PASS leg (`e2e-oak-slab.log`):

```
== phase 27: the passcode slab pair copies type and waterlogged ==
vanilla slab before: minecraft:oak_slab / minecraft:oak_slab[type=top,waterlogged=true]
reinforcer on the vanilla slab: {"block":{"block":"securitycraft:reinforced_oak_slab",...,"state":"securitycraft:reinforced_oak_slab[type=top,waterlogged=true]"},"block_before":"minecraft:oak_slab[type=top,waterlogged=true]","changed":true,...,"ok":true,...}
slab after the reinforcer: securitycraft:reinforced_oak_slab / securitycraft:reinforced_oak_slab[type=top,waterlogged=true]
PASS-oak-slab: a placed vanilla oak_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_oak_slab with type=top and waterlogged=true both copied (read from parsed ctl block), while the log pair, the stair pair and the three cube pairs from the earlier phases stayed green
EXIT:0
```

`SELFTEST=oak-slab` inverts the `waterlogged` copy and fails exactly there on the delivered build,
so the proof is not vacuous. **Harness fixes this slice** (`tools/e2e.sh` is not packed, so the
delivered bytes are unchanged): (1) the phase-24 reinforced-cube placement and the phase-17 smart
keypad placement now retry the **placement action** (not the assertion) up to three times, re-aiming
at the exposed top face — under five concurrent headless game legs the box ran at load 24 and the
feet-level vantage intermittently found no visible face; (2) the phase-27 slab is clicked with
`ctl interact X Y Z` **without a fixed face**, because a half-height `type=top` slab occludes its
`up`/`south` faces from the teleported vantage (the tool picks any visible face); (3) the phase-25/26
mod-opened menu is closed before the phase-27 click, as in 0.2.17. Every failed attempt is kept as
`e2e-oak-slab-flake*.log` / `e2e-oak-slab-face-fix*.log` / `e2e-selftest-oak-slab-flake*.log` — none
is called green; the identical final leg passed unchanged.

### Changelog for the resubmission (0.2.18)

> Supersedes 0.2.17 (held unpublished with the upstream 404). Carries the jar's
> `reinforced_oak_slab` → `minecraft:oak_slab` pair: three jar meshes and two parents, a 26.3 item
> definition, and an explicit `waterlogged` ruling — the artefact's slab class declares
> `WATERLOGGED` and 26.3's oak slab declares `type`/`waterlogged`, so **both** properties are copied
> by `convertTo*` (unlike the stair's carried three-property set). The two-slot reinforcer menu, the
> one-shot tool rule, the keypad, the modules, the passcode containers, the salted SHA-256, the
> SDK-only dependency set and the save format are unchanged. Version 0.2.18.

## Next slice

**Family:** the **four-property fence-gate pair** (`reinforced_oak_fence_gate` →
`minecraft:oak_fence_gate`) — the next property-bearing shape in the gap list
(*"the whole reinforced-block family"* minus the cube, stair, log and slab pairs). It fits tier
**deep** in the same logic+machines shape: one more conversion pair, its jar blockstate/meshes and a
fourth per-target property set. The artefact has
`assets/securitycraft/blockstates/reinforced_oak_fence_gate.json` (1,954 B) and 26.3 declares
`facing`/`in_wall`/`open`/`powered` — a property set not yet exercised. Before dispatch, inventory
the fence-gate models for `builtin/entity` and confirm the 26.3 schema and the parent chain; keep
the keypad chest `blocked(register_block_entity_renderers)` and the cameras/mines/lasers behind it.

**In-game assertion that would prove it:** place
`minecraft:oak_fence_gate[facing=east,open=true,powered=false,in_wall=false]`, convert it with the
carried reinforcer and assert the reinforced id **and all four copied values** with parsed
`ctl block`; `SELFTEST=oak-fence-gate` inverts one copied property and ends `EXIT:1`. Click the
fence gate with `ctl interact X Y Z` (no fixed face — the same half-height/hitbox lesson as the
slab) and close any mod-opened reinforcer menu before the click.

## Slice 19 — the four-property fence-gate pair (2026-11-25, SDK `0a875da`) — 0.2.19

**Slice and gap line.** The verbatim `## Next slice` above: *"the four-property fence-gate pair
(`reinforced_oak_fence_gate` → `minecraft:oak_fence_gate`) — the next property-bearing shape in the
gap list (*'the whole reinforced-block family'* minus the cube, stair, log and slab pairs)"*.
Class **content**, tier **deep** in the ledger; the delivered shape stays the port's existing
**logic + machines** half (one more conversion pair, static jar meshes, one pure property-copy
rule, one block-scoped use part) — no new block entity, renderer, hook kind or re-tiering. The
keypad chest stays `blocked(register_block_entity_renderers)` (slice 10, not retried); cameras,
mines and lasers stay behind it.

**Gate first (no `blocked` symbol).** The jar's blockstate, four gate meshes, four template
meshes, the item model and the loot table were inventoried byte-for-byte; zero `builtin/entity`
hits; the four leaf models resolve through the four carried templates, whose chain ends at
`block/block` (a built-in parent already used here) or stands alone with eight elements; the
26.3 `minecraft:oak_fence_gate` schema declares `facing`/`in_wall`/`open`/`powered` (32 states)
and the `oak_planks` texture is present. No renderer and no missing parent → proceed. Evidence:
`oak-fence-gate-inventory.log` (all eleven jar shas and the schema dump).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held six pairs and `converted_properties` had no gate arm.
Forwarded `cargo test --offline`
([`oak-fence-gate-red.log`](../../_shared/evidence/securitycraft/oak-fence-gate-red.log)):

```
---- runtime::tests::a_fence_gate_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_fence_gate_pair_converts_both_ways' (2106527) panicked at src/runtime.rs:1935:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_oak_fence_gate")

---- runtime::tests::converting_a_fence_gate_copies_all_four_properties stdout ----
thread 'runtime::tests::converting_a_fence_gate_copies_all_four_properties' (2106556) panicked at src/runtime.rs:1950:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_oak_fence_gate"
 right: "securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]"

test result: FAILED. 79 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` then gained the seventh pair, `FENCE_GATE_PROPERTIES = ["facing", "in_wall", "open",
"powered"]` was added, and `converted_properties` selects it for both gate ids. **81 tests pass.**

**An engine gap found in game, and the closest supported API.** The first in-game leg reached
phase 28 but the vanilla gate merely toggled `open` instead of converting. A focused probe
(`oak-fence-gate-probe.log`, `-probe2.log`, `-probe3.log`, `-probe4.log`) established, with the
same launcher-built game, that (a) the reinforced gate's own state schema accepts all four
properties (`powered=true` reads back), (b) the held reinforcer is selected, yet (c) a temporary
broadcast at the top of `on_conversion_use` printed nothing — the item's `use_on` hook is
**never called** for a fence gate, because the gate's own `useItemOn` consumes the click before
`ItemStack.useOn` (the SDK's `hook:use_on` doc says it runs "once the block itself let the click
through"). This is not a state-id or a copy-rule bug. The closest supported surface is the
**block-scoped `BlockPart::use_item_on`**: the conversion core is factored into `convert_at`,
and a `FenceGate` part attached to both `minecraft:oak_fence_gate` and
`securitycraft:reinforced_oak_fence_gate` converts only when the held stack is one of the two
universal tools (every other click returns `None` and keeps vanilla's gate behaviour). The
temporary diagnostics and probe were removed from the delivered sources; the probe script was
retained under `tools/probe-fence.sh` as the record of the measurement. No new hook kind or
renderer was invented.

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `converted_properties`, `converted_state`): the
  seventh conversion pair in both directions and a fourth per-target set copying all four
  properties in canonical alphabetical order. A target outside the table copies nothing.
- **Carried content**: `securitycraft:reinforced_oak_fence_gate` → `minecraft:oak_fence_gate`
  with the jar's 16-variant blockstate, four gate meshes and four template meshes, the jar's
  item model plus a 26.3 item definition, a simplified single-item loot table, lang, creative-tab
  and pickaxe-tag entries; hardness 2.0, 3.6e6 resistance, `requires_tool`, iron-block sounds.
  No new texture: the leaf meshes use the vanilla `oak_planks` texture.
- **Glue**: the new block item is bound to `ReinforcedItem` (its placer becomes the owner), and
  the shared `convert_at` now serves both the tools' `ItemPart::use_on` (the earlier pairs) and
  the fence gates' `BlockPart::use_item_on` (this pair, both directions).
- **In-game leg**: phase 28 places
  `minecraft:oak_fence_gate[facing=east,open=true,powered=false,in_wall=false]`, closes any
  mod-opened menu, clicks with face-free `ctl interact`, and asserts the reinforced id and all
  four values from parsed `ctl block`; `SELFTEST=oak-fence-gate` inverts the copied `powered`
  value and fails exactly there. `tools/e2e.sh` is not packed, so the harness edits do not
  change the delivered bytes.

### Verification (0.2.19, SDK `0a875da`, 2026-11-25)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**). The launcher build and game legs stayed local
(the e2e is `--offscreen`). Evidence under `../_shared/evidence/securitycraft/` and
`../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `oak-fence-gate-inventory.log` | 11 jar files, 0 `builtin/entity`, parents resolve, 32 states |
| Red | `oak-fence-gate-red.log` | **79 passed / 2 failed**, pair map + four-property copy |
| Tests | `oak-fence-gate-final-test-run.log`, `sdk-test.log` | **81 passed**, 0 failed |
| Format + lints | `oak-fence-gate-fix-lint.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `oak-fence-gate-build.log` | **byte-identical**, `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **150,447 B**, SHA-256 `90f7c4ce0cb270105fb953b32edfe68fe2af35926c16e445338fa3e4c422e6a7`, **202 entries**, no `Cargo.lock`, version 0.2.19 |
| Registry check | `oak-fence-gate-check-fits.log` | `securitycraft 0.2.19 (native-mod, format native-1/0a875da91dbb0fdcb7ba8c42c11341aa229af51a/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `oak-fence-gate-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `oak-fence-gate-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA (short ids 404 on the API) |
| Gate | `oak-fence-gate-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 81 tests |
| Launcher build | `oak-fence-gate-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-adf0a4e0a8fb built` (stale 0.2.18 tag moved aside first) |
| Recipe types | `oak-fence-gate-check-recipe-types.log` | `securitycraft: ok`, EXIT 0 |

### In-game proof (0.2.19, launcher-built game)

| Check | Evidence | Result |
|---|---|---|
| PASS leg | `e2e-oak-fence-gate.log` | **PASS + `EXIT:0`**, all 28 phases incl. phase 28 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown (`the package is not loaded`) |
| SELFTEST (oak-fence-gate) | `e2e-selftest-oak-fence-gate.log` | **`EXIT:1`** at phase 28, "expected powered NOT to be copied" |
| Prior SELFTESTs | `e2e-selftest*.log` | unchanged green names in the same strict check; the earlier phases are green again in this PASS leg |
| Strict log checker | `oak-fence-gate-check-e2e-logs.log` | `logs=78 ok=78`, missing-exit 0, bad-exit 0, EXIT 0 |

Phase 28 in the PASS leg (`e2e-oak-fence-gate.log`):

```
== phase 28: the four-property fence-gate pair copies facing, in_wall, open and powered ==
vanilla fence gate before: minecraft:oak_fence_gate / minecraft:oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]
reinforcer on the vanilla fence gate: {"block":{"block":"securitycraft:reinforced_oak_fence_gate",...,"state":"securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]"},"block_before":"minecraft:oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]","changed":true,...,"ok":true,...}
fence gate after the reinforcer: securitycraft:reinforced_oak_fence_gate / securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]
PASS-oak-fence-gate: a placed vanilla oak_fence_gate[facing=east,open=true,powered=false,in_wall=false] converted to securitycraft:reinforced_oak_fence_gate with all four properties copied (read from parsed ctl block), while the slab, log, stair and cube pairs from the earlier phases stayed green
EXIT:0
```

`SELFTEST=oak-fence-gate` inverts only `powered` and fails at exactly that assertion on the
delivered build, so the four-value read is not vacuous. Three pre-existing placement/vantage
flakes stopped earlier legs (phase 21 "no visible face", phase 14 keypad placement, phase 26
"stone in the way"); each failed log is kept as `e2e-oak-fence-gate-flake21.log`, `-flake14.log`
and `-flake26.log`, none was called green, and the identical final leg passed unchanged.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_oak_fence_gate` block/item → `minecraft:oak_fence_gate` conversion | **tested** — phase 28 (in-game), inverted by `SELFTEST=oak-fence-gate` |
| `facing`/`in_wall`/`open`/`powered` copied by `convertTo*` (non-default values) | **tested** — phase 28: all four read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla gate) | **unit test** `converting_a_fence_gate_copies_all_four_properties`; the remover is bound in the same block part, not driven headlessly this slice |
| the four-property set from the jar blockstate + 26.3 schema | **unit test** + `oak-fence-gate-inventory.log` |
| the block-scoped use path for a click-consuming block | **tested** — probe 1–4 (hook never called) and phase 28 (conversion after the part) |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The conversion runs from a block-scoped `use_item_on` part, not the tool's `use_on`.**
   Measured in game: a fence gate consumes its own right click, so `ItemPart::use_on` is never
   reached (the SDK's `hook:use_on` contract says it runs after the block lets the click
   through). The part is attached only to the two gate ids and only answers for the held
   reinforcer/remover, so every other gate click keeps vanilla behaviour. This changes *where*
   the conversion is dispatched, not its rule or result.
2. **The jar's blockstate omits `powered`** (16 variants over `facing`/`in_wall`/`open`); 26.3
   declares it (32 states). The copy rule follows the target schema and copies `powered=false`
   explicitly; the reinforced gate reads all four values back in game.
3. **The jar's loot table copies the block entity's custom name; the port keeps the
   reinforced-family single-item loot table**, as for the cube/stair/log/slab pairs.
4. **The state rides the position-keyed stash**, as in 0.2.15–0.2.18: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by the stash, which
   is not saved to disk.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Changelog for the resubmission (0.2.19)

> Supersedes 0.2.18 (held unpublished with the upstream 404). Carries the jar's
> `reinforced_oak_fence_gate` → `minecraft:oak_fence_gate` pair: four gate meshes, four
> templates, a 26.3 item definition, and a fourth per-target property set that copies
> `facing`/`in_wall`/`open`/`powered`. Because a fence gate consumes its own right click before
> the tool's `use_on`, the conversion is dispatched through a block-scoped `use_item_on` part
> attached to both gates (measured in game); all other clicks keep vanilla behaviour. The
> reinforcer menu, the earlier pairs, the keypad, the modules, the passcode containers, the
> salted SHA-256, the SDK-only dependency set and the save format are unchanged. Version 0.2.19.

## Next slice

**Family:** the **reinforced oak fence pair** (`reinforced_oak_fence` → `minecraft:oak_fence`),
from the gap line *"the whole reinforced-block family"* minus the cube, stair, log, slab and
fence-gate pairs. The jar carries
`assets/securitycraft/blockstates/reinforced_oak_fence.json` (528 B) and 26.3 declares the
five-property set `east`/`north`/`south`/`west`/`waterlogged` (32 states) — a set not yet
exercised (five values, connection flags, and waterlogging outside the slab pair). It fits tier
**deep** in the same logic+machines shape: one more conversion pair, one more jar mesh chain and
a fifth per-target property set. Gate first: inventory the fence meshes for `builtin/entity`,
confirm the 26.3 schema and parent chain, and stop with `blocked(<symbol>)` if a renderer is
needed. The keypad chest stays `blocked(register_block_entity_renderers)`; cameras/mines/lasers
stay behind it.

**In-game assertion that would prove it:** place
`minecraft:oak_fence[east=true,north=false,south=true,west=false,waterlogged=false]` beside a
supporting post so the flags are not recomputed, convert with the carried reinforcer (close any
mod-opened menu first), and assert the reinforced id and all five values from parsed
`ctl block`; `SELFTEST=oak-fence` inverts one copied connection flag and ends `EXIT:1`.


## Slice 20 — the reinforced oak fence pair (2026-11-25, SDK `0a875da`) — 0.2.20

**Slice and gap line.** The verbatim `## Next slice` above: *"the reinforced oak fence pair
(`reinforced_oak_fence` → `minecraft:oak_fence`) … from the gap line 'the whole reinforced-block
family' minus the cube, stair, log, slab and fence-gate pairs"*. Class **content**, tier **deep**
in the ledger; the delivered shape stays the port's existing **logic + machines** half (one more
conversion pair, static jar meshes, one pure property-copy rule, one block-scoped use part) — no
new block entity, renderer, hook kind or re-tiering. The keypad chest stays
`blocked(register_block_entity_renderers)` (slice 10, not retried); cameras, mines and lasers stay
behind it.

**Gate first (no `blocked` symbol).** The jar's blockstate, three leaf meshes, three parents, the
item model and the loot table were inventoried byte-for-byte (nine files, all shas in
`oak-fence-inventory.log`); zero `builtin/entity`; the leaf chain ends at `block/block` (a built-in
parent already used here) or at a standalone model with elements; 26.3's `minecraft:oak_fence`
schema declares exactly `east`/`north`/`waterlogged`/`south`/`west`, 32 states, and the
`oak_planks` texture is present. No renderer and no missing parent → proceed.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held seven pairs and `converted_properties` had no fence arm.
Forwarded `cargo test --offline`
([`oak-fence-red.log`](../../_shared/evidence/securitycraft/oak-fence-red.log)):

```
---- runtime::tests::a_fence_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_fence_pair_converts_both_ways' (2380451) panicked at src/runtime.rs:1994:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_oak_fence")

---- runtime::tests::converting_a_fence_copies_all_five_properties stdout ----
thread 'runtime::tests::converting_a_fence_copies_all_five_properties' (2380484) panicked at src/runtime.rs:2009:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_oak_fence"
 right: "securitycraft:reinforced_oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]"

test result: FAILED. 81 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` then gained the eighth pair, `FENCE_PROPERTIES = ["east", "north", "south",
"waterlogged", "west"]` was added, and `converted_properties` selects it for both fence ids.
**83 tests pass.**

**The `waterlogged` ruling — as read, not invented.** The jar's `reinforced_oak_fence.json` is a
five-way multipart keyed only on the four connection flags; a blockstate predicate may omit a
property, so that alone does not prove absence. 26.3 declares `waterlogged` on the oak fence, and
upstream's `convertTo*` copies every source property the target declares, so all five are copied
in canonical alphabetical order. This is per-pair, like the slab's ruling (the stair's carried
set drops `waterlogged`).

**The click-consuming block, proven in game.** Slice 19 measured that a fence gate consumes its
own right click before the tool's `use_on`. This slice binds the same tool-gated block-scoped
`use_item_on` part to both oak-fence ids, and phase 29 proves it two ways: a stone click leaves
the fence vanilla (`changed=false`), while the reinforcer click converts it. The shared
`convert_at` core is unchanged; only the dispatch site is block-scoped.

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `converted_properties`, `converted_state`): the
  eighth conversion pair in both directions and a fifth per-target set copying all five
  properties. A target outside the table copies nothing.
- **Carried content**: `securitycraft:reinforced_oak_fence` → `minecraft:oak_fence` with the jar's
  multipart blockstate, three leaf meshes and three parents, the jar's item model plus a 26.3 item
  definition, the jar's single-item loot table, lang, creative-tab and pickaxe-tag entries;
  hardness 2.0, 3.6e6 resistance, `requires_tool`, iron-block sounds. No new texture: the meshes
  use the vanilla `oak_planks` texture.
- **Glue**: the new block item is bound to `ReinforcedItem` (its placer becomes the owner), and
  the tool-gated `on_click_consuming_block_use` now serves both the gate and the fence parts.
- **In-game leg**: phase 29 places
  `minecraft:oak_fence[east=true,north=false,south=true,west=false,waterlogged=false]` beside
  **solid** same-height neighbours, checks that a non-tool click leaves it alone, converts with
  the carried reinforcer after closing any menu, and asserts the reinforced id and all five
  values from parsed `ctl block`; `SELFTEST=oak-fence` inverts the copied `east` flag.
  `tools/e2e.sh` is not packed, so the harness edits do not change the delivered bytes.

### Verification (0.2.20, SDK `0a875da`, 2026-11-25)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**). The SDK, launcher and game legs stayed local.
Evidence under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `oak-fence-inventory.log` | 9 jar files, 0 `builtin/entity`, parents resolve, 32 states |
| Red | `oak-fence-red.log` | **81 passed / 2 failed**, pair map + five-property copy |
| Tests | `oak-fence-test.log`, `sdk-test.log` (regenerated on the final 0.2.20 tree) | **83 passed**, 0 failed |
| Format + lints | `oak-fence-lint.log`, `sdk-clippy.log` | `cargo fmt --check` clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `oak-fence-build.log` | **byte-identical**, `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **154,881 B**, SHA-256 `661f64b6d38c73b68b5a37382589add3875b20895c347e0876ffc7f16c4e6149`, **213 entries**, no `Cargo.lock`, version 0.2.20 |
| Registry check | `oak-fence-check-fits.log` | `securitycraft 0.2.20 (native-mod, format native-1/0a875da91dbb0fdcb7ba8c42c11341aa229af51a/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `oak-fence-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `oak-fence-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA (40-hex ids; short ids 404) |
| Gate | `oak-fence-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 83 tests |
| Launcher build | `oak-fence-launcher-build.log` | `Compiling securitycraft (1 of 1)`, `native-0a875da-7dc6693cee61 built` |
| Recipe types | `oak-fence-check-recipe-types.log` | `securitycraft: ok`, EXIT 0 |

### In-game proof (0.2.20, launcher-built game)

| Check | Evidence | Result |
|---|---|---|
| PASS leg | `e2e-oak-fence.log` | **PASS + `EXIT:0`**, all 29 phases incl. phase 29 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown (`the package is not loaded`) |
| SELFTEST (oak-fence) | `e2e-selftest-oak-fence.log` | **`EXIT:1`** at phase 29, "expected east NOT to be copied" |
| Prior SELFTESTs | `e2e-selftest*.log` | unchanged green names in the same strict check; earlier phases green again in this PASS build |
| Strict log checker | `oak-fence-check-e2e-logs.log` | `logs=81 ok=81`, missing-exit 0, bad-exit 0, EXIT 0 |

Phase 29 in the PASS leg (`e2e-oak-fence.log`):

```
== phase 29: the five-property fence pair copies east, north, south, waterlogged and west ==
vanilla fence before: minecraft:oak_fence / minecraft:oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]
stone on the vanilla fence: {"block":{"block":"minecraft:oak_fence",...,"state":"minecraft:oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]"},"changed":false,...,"ok":true,...}
reinforcer on the vanilla fence: {"block":{"block":"securitycraft:reinforced_oak_fence",...,"state":"securitycraft:reinforced_oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]"},"block_before":"minecraft:oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]","changed":true,...,"ok":true,...}
fence after the reinforcer: securitycraft:reinforced_oak_fence / securitycraft:reinforced_oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]
PASS-oak-fence: a placed vanilla oak_fence[east=true,north=false,south=true,west=false,waterlogged=false] converted to securitycraft:reinforced_oak_fence with all five properties copied (read from parsed ctl block), a stone click left the same fence vanilla, and the gate, slab, log, stair and cube pairs from the earlier phases stayed green
EXIT:0
```

`SELFTEST=oak-fence` inverts only `east` and fails exactly there on the delivered build, so the
five-value read is not vacuous. Three harness defects were diagnosed and fixed while reaching
phase 29, none in the package: (1) `ctl select ITEM` needs the item in the hotbar, so the stone
control is now given first; (2) the rig sits outside the main platform and the player fell out
of reach, so the north-west vantage now has its own floor and is re-aimed after the control;
(3) the support posts must be **solid** at the same height — the engine's `fence_connects_to`
attaches to a solid face or a same-tag fence, and the reinforced fence is not in the fences tag,
so vanilla fence posts recomputed all four flags to false on the swap. Every failed attempt is
kept as `e2e-oak-fence-flake*.log` / `e2e-selftest-oak-fence-flake26.log`; none is called green,
and the identical final legs passed unchanged.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_oak_fence` block/item → `minecraft:oak_fence` conversion | **tested** — phase 29 (in-game), inverted by `SELFTEST=oak-fence` |
| `east`/`north`/`south`/`waterlogged`/`west` copied by `convertTo*` (non-default flags) | **tested** — phase 29: all five read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla fence) | **unit test** `converting_a_fence_copies_all_five_properties`; the remover is bound in the same block part, not driven headlessly this slice |
| the five-property set from the 26.3 schema | **unit test** + `oak-fence-inventory.log` |
| the block-scoped use path answers only for the held tool | **tested** — phase 29 stone click (`changed=false`) vs reinforcer click |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The jar's blockstate omits `waterlogged`** (a five-way multipart over the connection flags);
   26.3 declares it (32 states). The copy rule follows the target schema and copies
   `waterlogged=false` explicitly, as for the slab and gate pairs.
2. **The conversion runs from a block-scoped `use_item_on` part**, as measured for the gate: a
   fence consumes its own right click before the tool's `use_on`. The part is attached only to the
   two fence ids and only answers for the reinforcer/remover; a stone click keeps vanilla
   behaviour. This changes *where* the conversion is dispatched, not its rule or result.
3. **The phase-29 supports are solid stone, not fence posts.** On the swap the engine recomputes
   connection flags from neighbours; a reinforced fence is not in the `fences` tag, so posts of
   the vanilla fence lose the connection. Solid neighbours keep the asserted flags stable on both
   sides of the conversion — a harness rig choice, not a change to the copy rule.
4. **The jar's fence recipe is not carried** (it needs `securitycraft:reinforced_oak_planks`, a
   carried block, but the reinforcer menu supplies the converted block in this port); as for the
   other reinforced pairs, no new recipe was added.
5. **The state rides the position-keyed stash**, as in 0.2.15–0.2.19: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by the stash, which is
   not saved to disk.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices

### Changelog for the resubmission (0.2.20)

> Supersedes 0.2.19 (held unpublished). Carries the jar's `reinforced_oak_fence` →
> `minecraft:oak_fence` pair: the five-way multipart blockstate, three leaf meshes and three
> parents, a 26.3 item definition, and a fifth per-target property set that copies
> `east`/`north`/`south`/`waterlogged`/`west`. Like the fence gate, the fence consumes its own
> right click, so the conversion is dispatched by a tool-gated block-scoped `use_item_on` part
> attached to both fence ids (proved by a non-tool control click in game). The reinforcer menu,
> the earlier pairs, the keypad, the modules, the passcode containers, the salted SHA-256, the
> SDK-only dependency set and the save format are unchanged. Version 0.2.20.

## Next slice

**Family:** the **cobblestone wall pair** (`reinforced_cobblestone_wall` →
`minecraft:cobblestone_wall`), from the gap line *"the whole reinforced-block family"* minus the
cube, stair, log, slab, fence-gate and fence pairs. The jar carries
`assets/securitycraft/blockstates/reinforced_cobblestone_wall.json` (a multipart over `up` and
`north`/`east`/`south`/`west` low/mid/tall) and 26.3 declares
`east`/`north`/`south`/`up`/`waterlogged`/`west` (324 states) — a sixth per-target property set
with a new shape (`up`, and three-valued side states) not yet exercised. It fits tier **deep** in
the same logic+machines shape: one more conversion pair, its jar mesh chain, and a new pure
property-copy rule; no renderer, block entity or hook kind. Gate first: inventory the wall meshes
for `builtin/entity`, confirm the 26.3 schema and parent chain, and stop with `blocked(<symbol>)`
if a renderer is needed. The keypad chest stays `blocked(register_block_entity_renderers)`;
cameras/mines/lasers stay behind it.

**In-game assertion that would prove it:** place
`minecraft:cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]` with
solid same-height neighbours (the fence rig's `fence_connects_to` lesson), convert with the
carried reinforcer after closing any menu, and assert the reinforced id and **all six copied
values** from parsed `ctl block`; `SELFTEST=oak-wall` inverts one copied side value and ends
`EXIT:1`.

## Slice 21 — the six-property cobblestone wall pair (2026-11-25, SDK `0a875da`) — 0.2.21

**Slice and gap line.** The verbatim `## Next slice` above: the **cobblestone wall pair**
(`reinforced_cobblestone_wall` → `minecraft:cobblestone_wall`) from the gap line *"the whole
reinforced-block family"* minus the cube, stair, log, slab, fence-gate and fence pairs. Class
**content**, tier **deep** in the ledger; the delivered shape stays the port's logic+machines
half (one more conversion pair, static jar meshes, one pure property-copy rule, one
block-scoped tool-gated `use_item_on`) — no new block entity, renderer, hook kind or re-tiering.
The keypad chest stays `blocked(register_block_entity_renderers)` (slice 10, not retried);
cameras, mines and lasers stay behind it.

**Gate first — no `blocked` symbol.** The jar's nine-way multipart blockstate, four leaf
meshes, four parents, item model and loot table were inventoried byte-for-byte
([`cobblestone-wall-inventory.log`](../../_shared/evidence/securitycraft/cobblestone-wall-inventory.log)):
zero `builtin/entity`; the parent chain ends at `block/block` (already used here) or at a
standalone model with elements. The prepared 26.3 `model-states.json` declares exactly
`east`/`north`/`south`/`up`/`waterlogged`/`west` for `minecraft:cobblestone_wall`, **324 states**
(the four side flags are `low`/`none`/`tall`, not the brief's guessed `low`/`mid`/`tall` — the
artefact wins). No renderer, no missing parent → proceed.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held eight pairs and `converted_properties` had no wall arm.
Forwarded `cargo test --offline`
([`cobblestone-wall-red.log`](../../_shared/evidence/securitycraft/cobblestone-wall-red.log)):

```
---- runtime::tests::a_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_wall_pair_converts_both_ways' (2480620) panicked at src/runtime.rs:2045:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_cobblestone_wall")

---- runtime::tests::converting_a_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_wall_copies_all_six_properties' (2480633) panicked at src/runtime.rs:2060:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_cobblestone_wall"
 right: "securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 83 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the ninth pair, `WALL_PROPERTIES = ["east", "north", "south", "up",
"waterlogged", "west"]` was added and selected for both wall ids. **85 tests pass.**

### What the slice implements

- **Pure rules** (`runtime::converted_block`, `converted_properties`, `converted_state`): the
  ninth conversion pair in both directions and a sixth per-target set copying all six
  properties in canonical alphabetical order. A target outside the table copies nothing.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, four parents,
  item model and single-item loot table byte-for-byte; a 26.3 item definition, block
  declaration (`minecraft:cobblestone_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/cobblestone`).
- **Glue**: the new block item is bound to `ReinforcedItem` (its placer becomes the owner), and a
  new block-scoped, tool-gated `Wall` `use_item_on` part is attached to both wall ids — the
  engine recomputes wall connections on the swap, so only the held tool may convert.
- **In-game leg**: phase 30 places a wall with three solid neighbours and a block above, converts
  with the carried reinforcer after closing any menu, and asserts the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=oak-wall` inverts `east` and ends `EXIT:1`.
  `tools/e2e.sh` is not packed, so harness fixes do not change the delivered bytes.

### Verification (0.2.21, SDK `0a875da`, 2026-11-25)

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC`
(`build-slot: forwarding … to the remote runner`, relative `--port ports/securitycraft`,
`CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); the SDK, launcher and game legs stayed local.
Evidence under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `cobblestone-wall-inventory.log` | 8 jar files, 0 `builtin/entity`, parents resolve, 324 states |
| Red | `cobblestone-wall-red.log` | **83 passed / 2 failed**, pair map + six-property copy |
| Tests | `cobblestone-wall-test.log`, `sdk-test.log` (regenerated on the final 0.2.21 tree) | **85 passed**, 0 failed |
| Format + lints | `cobblestone-wall-lint.log`, `sdk-clippy.log` | fmt clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `cobblestone-wall-build.log` | **byte-identical**, `rm -f Cargo.lock` before each |
| Delivered | `securitycraft.hmod` | **160,201 B**, SHA-256 `d5dec8143cb7f97f234d20f447aecb0f2594e0844d4e7c6df32666fa6fdda306`, **226 entries**, no `Cargo.lock`, version 0.2.21 |
| Registry check | `cobblestone-wall-check-fits.log` | `securitycraft 0.2.21 (native-mod, format native-1/0a875da91dbb0fdcb7ba8c42c11341aa229af51a/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `cobblestone-wall-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `cobblestone-wall-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA (short ids 404, full 40-hex used) |
| Gate | `cobblestone-wall-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 85 tests |
| Launcher build | `cobblestone-wall-launcher-build.log` | `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-59d1b8c052bb built` |
| Recipe types | `cobblestone-wall-check-recipe-types.log` | `securitycraft: ok`, EXIT 0 |

### In-game proof (0.2.21, launcher-built game)

| Check | Evidence | Result |
|---|---|---|
| PASS leg | `securitycraft-e2e/e2e-oak-wall.log` | **PASS + `EXIT:0`**, all 30 phases incl. phase 30 |
| Control (unmodified Nightly) | `e2e-control.log` | **`EXIT:1`** at phase 1, ids unknown (`the package is not loaded`) |
| Ids-unknown control | `e2e-ids-unknown.log` | PASS + `EXIT:0`, ids unknown |
| SELFTEST (oak-wall) | `e2e-selftest-oak-wall.log` | **`EXIT:1`** at phase 30, "expected east NOT to be copied" |
| Prior SELFTESTs (20 names, re-run on 0.2.21) | `e2e-selftest*.log` | each `EXIT:1` at its own assertion |
| Strict log checker | `cobblestone-wall-check-e2e-logs.log` | `logs=94 ok=94`, missing-exit 0, bad-exit 0, EXIT 0 |

Phase 30 in the PASS leg (`e2e-oak-wall.log`):

```
== phase 30: the six-property wall pair copies east, north, south, up, waterlogged and west ==
vanilla wall before: minecraft:cobblestone_wall / minecraft:cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
reinforcer on the vanilla wall: {"block":{"block":"securitycraft:reinforced_cobblestone_wall","loaded":true,"pos":[37,101,28],"state":"securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]"},"block_before":"minecraft:cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]","changed":true,...,"ok":true,...}
wall after the reinforcer: securitycraft:reinforced_cobblestone_wall / securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-oak-wall: a placed vanilla cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_cobblestone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green
EXIT:0
```

`SELFTEST=oak-wall` inverts only `east` and fails exactly there on the delivered build, so the
six-value read is not vacuous. Harness-only defects diagnosed and fixed on the way, none in the
package: the stone used for the fence's non-tool control can land on the fence's upper face and
occlude the reinforcer's raycast (cleared after the control); a 3×3 air pocket clears terrain
above that off-platform rig; and bounded retries of the known flaky placement **actions**
(allowlist keypad, both smoker differentials) stop chunk-streaming races. Every failed attempt is
kept as an `e2e-oak-wall-flake*.log` / `e2e-selftest-*-flake*.log`; none is called green, and the
identical final legs passed unchanged.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_cobblestone_wall` block/item → `minecraft:cobblestone_wall` conversion | **tested** — phase 30 (in-game), inverted by `SELFTEST=oak-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` (non-default values) | **tested** — phase 30: all six read from parsed `ctl block` |
| three-valued side enum (`low`/`none`/`tall`) and the 26.3 324-state schema | **unit test** + `cobblestone-wall-inventory.log` |
| reverse conversion (reinforced → vanilla wall) | **unit test** `a_wall_pair_converts_both_ways`; the remover is bound in the same block part, not driven headlessly this slice |
| the block-scoped part answers only for the held tool | unchanged — phase 29 stone click (`changed=false`) vs reinforcer click |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The three side values are `low`/`none`/`tall`, not the brief's `low`/`mid`/`tall`.** Read
   from the prepared 26.3 `model-states.json` (324 states) and the jar's multipart predicates;
   the artefact wins. The rule copies the names the target schema declares.
2. **The in-game wall has `west=none`, not `west=low`.** With solid neighbours on all four sides
   and a block above, the wall has **no exposed face** and `ctl interact` refuses with "no face
   of block … is visible" (measured in three attempts). Leaving the west side open recomputes it
   to `none`, which is one of the three copied values; all six are still asserted from the parsed
   state. A harness rig choice, not a change to the copy rule or to the carried blockstate.
3. **The jar's wall recipe is not carried** (it needs `securitycraft:reinforced_cobblestone`, a
   separate carried block); as for the other reinforced pairs, the reinforcer supplies the
   converted block.
4. **The state rides the position-keyed stash**, as in 0.2.15–0.2.20: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by the stash, which is
   not saved to disk.

Skills: superpowers/using-superpowers, brainstorming, writing-plans, test-driven-development, systematic-debugging, verification-before-completion; BeautifulRust/rust-best-practices, rust-review, rust-port

### Changelog for the resubmission (0.2.21)

> Supersedes 0.2.20 (held unpublished). Carries the jar's `reinforced_cobblestone_wall` →
> `minecraft:cobblestone_wall` pair: the nine-way multipart blockstate, four leaf meshes, four
> parents, item model and loot table, and a sixth per-target property set copying
> `east`/`north`/`south`/`up`/`waterlogged`/`west` in canonical order (the sides are
> `low`/`none`/`tall` in 26.3's 324-state schema). The conversion is dispatched by a
> tool-gated block-scoped `use_item_on` attached to both wall ids, as measured for the fence and
> gate, and proven in game with all six values read from parsed `ctl block` plus an inverted
> `SELFTEST=oak-wall`. The reinforcer menu, the earlier pairs, the keypad, the modules, the
> passcode containers, the salted SHA-256, the SDK-only dependency set and the save format are
> unchanged. Version 0.2.21.

## Next slice

**Family:** the **mossy cobblestone wall pair** (`reinforced_mossy_cobblestone_wall` →
`minecraft:mossy_cobblestone_wall`), the next wall in the jar and the same gap line *"the whole
reinforced-block family"*. The jar carries its blockstate, four leaf meshes (`keypad_mossy_*`
style names via `reinforced_mossy_cobblestone_wall_*`) and item model; its leaf meshes parent to
the **already-carried** `template_reinforced_wall_*` chain, so only four leaves, a block/item
definition, loot, lang, creative-tab and tag entries are new. 26.3 declares the same six
properties and 324 states. It fits tier **deep** in the same conversion shape; no renderer,
block entity or hook kind. Gate first: inventory the jar's mossy-wall meshes and confirm the
26.3 schema and parents, stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (leaving west open for a clickable face), convert with the
carried reinforcer after closing any menu, and assert the reinforced id and all six values from
parsed `ctl block`; `SELFTEST=mossy-wall` must invert `north` and end `EXIT:1`. The cobblestone
wall phase and the earlier pairs must stay green in the same leg.

## Slice 22 — the six-property mossy cobblestone wall pair (2026-11-25, SDK `0a875da`) — HELD

**Status: `blocked(in-game-green: launcher-sdk-assets)`.** Every non-game check is green; the
in-game leg could not be run because the launcher's SDK runtime asset is missing campaign-wide
(orchestrator notice, 2026-11-25). **No version was advanced: 0.2.21 remains the delivered/held
version.** The tree and the package on disk carry the unverified mossy-wall work under that held
version; the package is a **candidate** (163,670 B, SHA-256
`9372442c82d640bc5c8c788889c3c316f7d18df24caea5c6e2283a4be9f6c889`) and **must not be submitted**
or recorded as 0.2.21's published bytes (those were 160,201 B, `d5dec814…a306`).

**Slice and gap line.** The verbatim `## Next slice` above: the **mossy cobblestone wall pair**
(`reinforced_mossy_cobblestone_wall` → `minecraft:mossy_cobblestone_wall`), the next wall in the
jar and the same gap line *"the whole reinforced-block family"*. Class **content**, tier **deep**
in the ledger; the delivered shape stays the port's logic+machines half (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering. The keypad chest stays
`blocked(register_block_entity_renderers)` (slice 10, not retried); cameras, mines and lasers stay
behind it.

**Gate first — no renderer gap.** The jar's nine-way multipart blockstate, four leaf meshes, four
parents, item model and loot table were inventoried byte-for-byte
([`mossy-wall-inventory.log`](../../_shared/evidence/securitycraft/mossy-wall-inventory.log)):
zero `builtin/entity`; every leaf parents to the **already-carried** `template_reinforced_wall_*`
chain and `reinforced_wall_inventory`, so only four leaves, a block/item definition, loot, lang,
creative-tab and tag entries are new. The prepared 26.3 `model-states.json` declares exactly
`east`/`north`/`south`/`up`/`waterlogged`/`west` for `minecraft:mossy_cobblestone_wall`, **324
states**, side enum `low`/`none`/`tall` (not the brief's guessed `low`/`mid`/`tall`). No renderer,
no missing parent → proceed.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held nine pairs and `converted_properties` had no mossy-wall arm.
Forwarded `cargo test --offline`
([`mossy-wall-red.log`](../../_shared/evidence/securitycraft/mossy-wall-red.log)):

```
---- runtime::tests::a_mossy_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_mossy_wall_pair_converts_both_ways' (2604055) panicked at src/runtime.rs:2107:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_mossy_cobblestone_wall")

---- runtime::tests::converting_a_mossy_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_mossy_wall_copies_all_six_properties' (2604080) panicked at src/runtime.rs:2122:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_mossy_cobblestone_wall"
 right: "securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 85 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the tenth pair, both mossy-wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`. **87 tests pass.**

### What the slice adds (unverified in game)

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the tenth conversion pair
  in both directions and a sixth per-target set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:mossy_cobblestone_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/mossy_cobblestone`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both mossy-wall ids — the same tool-gated, block-scoped
  conversion proven for the cobblestone wall.
- **Harness**: `tools/e2e.sh` phase 31 is written and fail-capable — place
  `minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the solid-neighbour rig (west open for a clickable face), close any menu, convert with the
  reinforcer, assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=mossy-wall` inverts `north` and is written to end `EXIT:1`. It has **not been run**.

### Verification (SDK `0a875da`, 2026-11-25) — non-game only

Every Rust step ran through **forwarded** `build-slot.sh` leases on `AdLf-PC` (relative
`--port ports/securitycraft`, `CARGO_INCREMENTAL=0`, **no `BUILD_LOCAL=1`**); SDK steps stayed local.
Evidence under `../_shared/evidence/securitycraft/`.

| Check | Evidence | Result |
|---|---|---|
| Inventory gate | `mossy-wall-inventory.log` | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states |
| Red | `mossy-wall-red.log` | **85 passed / 2 failed**, pair map + six-property copy (verbatim above) |
| Tests | `mossy-wall-test.log`, `mossy-wall-final-test.log`, `sdk-test.log` | **87 passed**, 0 failed |
| Format + lints | `mossy-wall-lint.log` | fmt clean, clippy exit 0, **0 warnings** |
| Two builds + `cmp` | `mossy-wall-build.log` | **byte-identical**, `rm -f Cargo.lock` before each, sha `9372442c…c889` |
| Delivered candidate | `securitycraft.hmod` | **163,670 B**, SHA-256 `9372442c82d640bc5c8c788889c3c316f7d18df24caea5c6e2283a4be9f6c889`, **235 entries**, no `Cargo.lock`, held version **0.2.21** |
| Registry check | `mossy-wall-check-fits.log` | `securitycraft 0.2.21 (native-mod, format native-1/0a875da91dbb0fdcb7ba8c42c11341aa229af51a/e59da9094f0c2fdda6c627fe9eff22dec6a906f0, for 26.3)`, same SHA, EXIT 0 |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` | `mossy-wall-check-fits.log` | `0a875da  made for`, EXIT 0 |
| `fits --build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `mossy-wall-check-fits.log` | `0b14f8a  fits`, EXIT 0, same SHA (full 40-hex ids used) |
| Gate | `mossy-wall-verify-sdk-package.log` | **1/1**, `package matches the tree`, SDK-only deps (R9), no lock, 87 tests |
| Recipe types | `mossy-wall-check-recipe-types.log` | `securitycraft: ok`, EXIT 0 |
| Launcher build | `mossy-wall-launcher-build.log` | **FAILED** — see blocker below; no `Compiling securitycraft (1 of 1)`, no game built |
| In-game phase 31 / control / `SELFTEST=mossy-wall` | — | **not run** — no game carrying this package could be built |

**Blocker (verbatim, `mossy-wall-launcher-build.log`):**

```
launcher-game.sh: native-build securitycraft against nightly-2026-11-20-0a875da (the mod compiles; the game is prebuilt)
Checking 1 mod
Getting the mod tools for the Nov 20 update: 0 of 102 MB
error: The mod tools for the Nov 20 update were refused: missing SDK assets: runtime-x86_64-unknown-linux-gnu.tar.xz
launcher-game.sh: horizon-launcher native-build failed for securitycraft 10
```

The orchestrator measured the cached asset as **155 bytes of saved HTTP error body**, with no valid
copy anywhere on disk; the same failure was reproduced independently by `smithingtemplateviewer`,
`keybindbundles`, `moreoverlays`, `ironfurnaces` and `overloadedarmorbar`. Offline mode,
`HORIZON_SDK_BASE` and SDK-cache repair do not help, and GitHub's release API is 404 campaign-wide.
**This is an environment outage, not a defect in this slice.** Per instruction the game half is
`blocked(in-game-green: launcher-sdk-assets)`: the harness is written and fail-capable, but no
green gameplay result is claimed.

**Re-check after the orchestrator's offline repair (same session).** The repaired
`native/prebuilt/0a875da…-x86_64-unknown-linux-gnu-client/{runtime,api}` slices have valid stamps
(677 files each, zero missing/mismatched/extra), but the launcher still refused a fresh
`native-build` with the **verbatim** `error: The mod tools for the Nov 20 update were refused:
missing SDK assets: runtime-x86_64-unknown-linux-gnu.tar.xz`
(`../_shared/evidence/securitycraft/mossy-wall-launcher-build-final.log`). Offline mode,
`HORIZON_LAUNCHER_LINUX_TOOLS`, `HORIZON_LAUNCHER_DEVELOPER_SDK`, a bare `native-build` without
`--instance`, and reconstructing the tarball from the repaired slice were all refused; the probe
was removed, leaving the shared cache in its repaired state. No game carrying the candidate was
produced, so phase 31 and `SELFTEST=mossy-wall` remain unrun.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_mossy_cobblestone_wall` block/item → `minecraft:mossy_cobblestone_wall` conversion | **`blocked(in-game-green: launcher-sdk-assets)`** — unit-tested pair + written phase 31, not run in game |
| `east`/`north`/south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **unit test** `converting_a_mossy_wall_copies_all_six_properties`; in-game assertion written, not run |
| reverse conversion (reinforced → vanilla mossy wall) | **unit test** `a_mossy_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `mossy-wall-inventory.log` |
| cobblestone wall and earlier pairs | **unchanged** — source and content untouched; their prior in-game evidence stands |
| keypad chest | **`blocked(register_block_entity_renderers)`** — slice 10, unchanged |
| cameras / mines / lasers | **not ported** — remaining gap list |

### Deviations recorded by this slice

1. **The held version is unchanged (0.2.21).** The slice's work is present in the tree and in a
   deterministic candidate package, but without an in-game leg it is **not a version** and must not
   be submitted or recorded as published 0.2.21 bytes.
2. **The jar's mossy-wall recipe is not carried**, exactly as for the cobblestone wall: it needs
   `securitycraft:reinforced_mossy_cobblestone`, a separate carried block; the reinforcer supplies
   the converted block instead.
3. **The state rides the position-keyed stash**, as in 0.2.15–0.2.21: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
4. **The west side is `none` in the written rig** (a fully enclosed wall has no clickable face),
   the same harness choice recorded for the cobblestone wall.

Skills: superpowers/using-superpowers,brainstorming,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

### Changelog (NOT submitted; held)

> The mossy cobblestone wall pair is implemented and verified offline: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table, a tenth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. **No version was made** — 0.2.21 stays delivered; the in-game leg is
> `blocked(in-game-green: launcher-sdk-assets)` because the launcher's SDK runtime asset is a
> saved HTTP error body campaign-wide. Re-run phase 31 and `SELFTEST=mossy-wall` when the asset is
> restored, then bump the version normally.

## Next slice

**Family:** the **mossy cobblestone wall pair's in-game leg** (`reinforced_mossy_cobblestone_wall`
→ `minecraft:mossy_cobblestone_wall`), *not* a new family: re-run the already-written fail-capable
phase 31 once the launcher's `runtime-x86_64-unknown-linux-gnu.tar.xz` is restored. It is the
sixth property-bearing wall pair in the gap line *"the whole reinforced-block family"*, tier
**deep** in the same conversion shape; no renderer, block entity or hook kind. Gate first: confirm
the launcher build prints `Compiling securitycraft (1 of 1)` before running the leg.

**In-game assertion that would prove it:** place
`minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the solid-neighbour rig (west open for a clickable face), close any menu, convert with the
carried reinforcer, and assert the reinforced id and all six values from parsed `ctl block`;
`SELFTEST=mossy-wall` inverts `north` and must end `EXIT:1`. The cobblestone wall phase 30 and the
earlier pairs must stay green in the same leg. Only after that green leg bump the version to 0.2.22
and publish. If a *new* family is wanted instead, the next jar wall in the same gap line is the
**mossy stone-brick wall pair** (`reinforced_mossy_stone_bricks`), gate its meshes for
`builtin/entity` first.

## Slice 23 — re-cut to `11cd443` and the mossy cobblestone wall in-game leg — 0.2.22

**Slice.** The verbatim `## Next slice` above: *"the **mossy cobblestone wall pair's in-game leg**
(`reinforced_mossy_cobblestone_wall` → `minecraft:mossy_cobblestone_wall`) … re-run the
already-written fail-capable phase 31"*, gated on re-cutting to pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged) and on the launcher
printing `Compiling securitycraft (1 of 1)`. Class **content**, tier **deep**; the delivered shape is
unchanged (no new content, code, renderer or hook kind) — the mossy pair's code and content are
slice 22's, now proven in game at the new pin.

**Red (before the re-cut).** `launcher-game.sh build securitycraft` at pin `0a875da` refused:
"pins horizon `0a875da…`, the launcher's Nightly is `11cd443…`", **EXIT 5**, no compile
(`../_shared/evidence/securitycraft/repin-11cd443/red-launcher-build-oldpin.log`). The runtime TDD red
for the pair itself is slice 22's `mossy-wall-red.log` (85 passed / 2 failed); no rule changed here.

**Re-cut.** `repin-port.sh securitycraft --bump none --print-diff` (dry-run), then `--apply`:
`horizon` → `11cd443…`, SDK staged from `ports/_shared/sdk/11cd443/`, retired-pin caches removed
(`repin-11cd443/repin-dryrun.log`, `repin-apply.log`). Version stayed 0.2.21 through the in-game leg;
it was bumped to **0.2.22 only after the leg was green**, per slice 22's instruction.

**Ladder** (all through `build-slot.sh`; `BUILD_LOCAL` unset, so test/lint/build forwarded to the
remote runner — the logs say "forwarding … to the remote runner"; `fits` ran in a local lease with
`HORIZON_SDK_BASE=…/sdk/11cd443/channel` exported, because the remote runner has no access to that
channel and its `fits` answers the release-assets 404; game legs stayed local, `--offscreen`):

| Check | Result |
|---|---|
| `cargo test --offline` | **87 passed**, 0 failed (`repin-11cd443/unit.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`repin-11cd443/lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (0.2.21 candidate) + `cmp` | byte-identical, `9551b375…7fcd` (`repin-11cd443/build1.log`, `build2.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` | `0.2.21 (native-mod, format native-1/11cd443…/e59da909…)`, `11cd443 made for`, EXIT 0 (`repin-11cd443/check-fits-local.log`) |
| Launcher build (0.2.21) | `Compiling securitycraft (1 of 1)`, `native-0a875da` refusal gone, `native-11cd443-05a0edc578b8 built`, EXIT 0 (`repin-11cd443/launcher-build.log`) |
| In-game PASS (`tools/e2e.sh`, phases 1–31) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-default2.log`) |
| `SELFTEST=mossy-wall` | **`EXIT:1`** at phase 31 (`securitycraft-e2e/e2e-11cd443-selftest-mossy-wall.log`) |
| Package ×2 at 0.2.22 + `cmp` | byte-identical (`repin-11cd443/build-0222-{1,2}.log`) |
| `check` + `fits` at 0.2.22 | `0.2.22 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`repin-11cd443/check-fits-0222.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, 87 tests (fresh `sdk-test.log`/`sdk-clippy.log`), EXIT 0 (`repin-11cd443/verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`repin-11cd443/check-recipe-types.log`) |
| Launcher build (0.2.22) | `Compiling securitycraft (1 of 1)`, `native-11cd443-55170c846991 built`, EXIT 0 (`repin-11cd443/launcher-build-0222.log`) |

Phase 31 quoted from `e2e-11cd443-default2.log`:

```
vanilla mossy wall before: minecraft:mossy_cobblestone_wall / minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
mossy wall after the reinforcer: securitycraft:reinforced_mossy_cobblestone_wall / securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-mossy-wall: a placed vanilla mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mossy_cobblestone_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall) and every earlier phase
stay green in the same leg. `SELFTEST=mossy-wall` inverts `north` and fails exactly there:
"expected north NOT to be copied", `EXIT:1`.

**Recorded capture incident (not a gameplay result).** The first default capture
(`e2e-11cd443-default.log`) ended at phase 23 with no `EXIT:` line in all three captures (tee file,
slot log, guard log) although the lease released `exit 0` and the live tail showed the PASS lines;
the truncated file was deleted and the identical leg re-run unchanged as
`e2e-11cd443-default2.log` (PASS + `EXIT:0`). The truncated slot capture is kept at
`repin-11cd443/slot-default-truncated.log` (renamed out of the `e2e*.log` glob the checkers scan;
the canonical PASS/FAIL copies for this slice live in `repin-11cd443/e2e-11cd443-*.log`). No screenshot leg: the claim is parsed `ctl block` state, and
the run is `--offscreen` with no rendered assertion for this pair (phase 18's disguise screenshot is
unchanged and green in the same leg).

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_mossy_cobblestone_wall` block/item → `minecraft:mossy_cobblestone_wall` conversion | **tested** — phase 31 (in-game at `11cd443`), inverted by `SELFTEST=mossy-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 31: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla mossy wall) | **unit test** `a_mossy_wall_pair_converts_both_ways` |
| cobblestone wall phase 30 and earlier pairs | **tested** — green again in the same leg at `11cd443` |
| package at pin `11cd443` | **tested** — launcher `Compiling securitycraft (1 of 1)` at both 0.2.21 and 0.2.22; `fits` = `made for` |

**Package.** `securitycraft.hmod`, **0.2.22**, **163,738 B**, SHA-256
`5fc2ba093c65df6a84507477706e741ea1e9cfe68a58761e35e66ed8c135b546`, **235 entries**, no packed
`Cargo.lock`. Supersedes the held 0.2.21 candidate (`9372442c…c889`, unverified) and the delivered
0.2.21 (`d5dec814…a306`): the bytes differ by the pin identity, the version string, and slice 22's
mossy-wall content/code now proven in game.

### Changelog (0.2.22)

> Re-cut to Horizon `11cd443` / mixins `e59da909` and proven in game at that pin: the mossy
> cobblestone wall pair's phase 31 now runs green — a placed
> `minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> converts to `securitycraft:reinforced_mossy_cobblestone_wall` with all six properties copied
> (parsed `ctl block`), inverted by `SELFTEST=mossy-wall`; the cobblestone wall phase 30 and all
> earlier phases stay green in the same leg. The launcher build prints
> `Compiling securitycraft (1 of 1)`. Version 0.2.22.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **mossy stone-brick wall pair** (`reinforced_mossy_stone_bricks` →
`minecraft:mossy_stone_brick_wall`), the next jar wall in the same gap line *"the whole
reinforced-block family"* (slice 22's `## Next slice`, now reachable after the mossy cobblestone
leg). Tier **deep** in the same conversion shape; no renderer, block entity or hook kind expected.
Gate first: inventory the jar's mossy stone-brick wall meshes, confirm zero `builtin/entity`,
parents resolving to the carried wall template chain, and the 26.3 six-property schema, stopping
with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST` value must invert one property (e.g. `north`) and end `EXIT:1`. The
mossy cobblestone wall phase 31 and the earlier pairs must stay green in the same leg.

## Slice 24 — the six-property mossy stone-brick wall pair — 0.2.23

**Slice.** The verbatim `## Next slice` above: the **mossy stone-brick wall pair**
(`reinforced_mossy_stone_bricks` → `minecraft:mossy_stone_brick_wall` in the brief's shorthand) in
the same conversion shape as phases 30–31, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id correction proved from the jar (recorded, not guessed).** The `## Next slice` shorthand
`reinforced_mossy_stone_bricks` is the jar's separate *cube* block ("Reinforced Mossy Stone
Bricks"). The wall's own id — its blockstate/model/loot filenames, the loot entry's `name`, the
shaped recipe's result id and the lang line "Reinforced Mossy Stone Brick Wall" — is
**`securitycraft:reinforced_mossy_stone_brick_wall`**, and that is the id this slice carries and
converts to/from `minecraft:mossy_stone_brick_wall`.

**Gate first — no renderer gap.**
[`mossy-stone-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/mossy-stone-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`**; every leaf parents to the
**already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/mossy_stone_bricks` texture, no new texture); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:mossy_stone_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceed.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held ten pairs and `converted_properties` had no mossy stone-brick
arm. Forwarded `cargo test --offline`
([`mossy-stone-brick-wall-red.log`](../../_shared/evidence/securitycraft/mossy-stone-brick-wall-red.log)):

```
---- runtime::tests::a_mossy_stone_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_mossy_stone_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2155:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_mossy_stone_brick_wall")

---- runtime::tests::converting_a_mossy_stone_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_mossy_stone_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2170:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_mossy_stone_brick_wall"
 right: "securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 87 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the eleventh pair, both mossy stone-brick wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**89 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the eleventh conversion pair
  in both directions and the third wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:mossy_stone_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/mossy_stone_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both mossy stone-brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone and mossy cobblestone walls.
- **Harness**: `tools/e2e.sh` phase 32 — place
  `minecraft:mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face), close any menu, convert with
  the carried reinforcer, assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=mossy-stone-brick` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.23** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.23)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped `check`/`fits` local lease
(remote `fits` answers the release-assets 404, as in slice 23) and the launcher steps the port's
ladder already requires (`launcher-game.sh build`/`env`). Logs in
`../_shared/evidence/securitycraft/` (copies in `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`mossy-stone-brick-wall-inventory.log`) |
| Red | **87 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **89 passed**, 0 failed (`mossy-stone-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`mossy-stone-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before each) + `cmp` | byte-identical (`mossy-stone-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.23 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`mossy-stone-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, 89 tests, EXIT 0 (`mossy-stone-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`mossy-stone-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-19b3746f94bb built`, EXIT 0 (`mossy-stone-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–32) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-mossy-stone-brick-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=mossy-stone-brick` | **FAIL + `EXIT:1`** at phase 32 (`securitycraft-e2e/e2e-11cd443-selftest-mossy-stone-brick.log`, copy in `repin-11cd443/`) |

Phase 32 quoted from the default leg:

```
vanilla mossy stone-brick wall before: minecraft:mossy_stone_brick_wall / minecraft:mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
mossy stone-brick wall after the reinforcer: securitycraft:reinforced_mossy_stone_brick_wall / securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-mossy-stone-brick-wall: a placed vanilla mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mossy_stone_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall) and every earlier phase stay green in the same leg. `SELFTEST=mossy-stone-brick`
inverts `north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new
screenshot leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's
pre-existing phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first `check-e2e-logs.py securitycraft
--strict` run after the legs failed on one pre-existing file,
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical to slice 23's recorded
truncated capture `slot-default-truncated.log` (83,144 B, `cmp` clean) — a slot-wrapper capture,
not a verdict log — so it was renamed to `slot-default-capture.log`, following slice 23's own
practice of keeping slot wrapper logs out of the `e2e*.log` glob. The gate is then green (10/10);
the canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_mossy_stone_brick_wall` block/item → `minecraft:mossy_stone_brick_wall` conversion | **tested** — phase 32 (in-game at `11cd443`), inverted by `SELFTEST=mossy-stone-brick` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 32: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla mossy stone-brick wall) | **unit test** `a_mossy_stone_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `mossy-stone-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.23**, **167,112 B**, SHA-256
`544ffbabbf3068217ca37c0a5dd5682a1177b2727dd44b9dae6a8ef84f7048a2`, **244 entries**, no packed
`Cargo.lock`. Supersedes 0.2.22 (`5fc2ba09…b546`, 163,738 B, 235 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's mossy stone-brick wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_mossy_stone_bricks`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.22: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the cobblestone and mossy cobblestone walls.

### Changelog (0.2.23)

> The mossy stone-brick wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), an eleventh conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 32 converts a placed
> `minecraft:mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_mossy_stone_brick_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=mossy-stone-brick`; phases 30–31 and all earlier phases stay
> green in the same leg. Version 0.2.23.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **stone-brick wall pair** (`reinforced_stone_brick_wall` →
`minecraft:stone_brick_wall`), the un-mossy sibling and the next jar wall in the same gap line
*"the whole reinforced-block family"*. Tier **deep** in the same conversion shape; no renderer,
block entity or hook kind expected. Gate first: inventory the jar's stone-brick wall meshes,
confirm zero `builtin/entity`, parents resolving to the carried wall template chain, and the 26.3
six-property schema (324 states, verified present for the proposal), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=stone-brick-wall` must invert `north` and end `EXIT:1`. The mossy
stone-brick wall phase 32 and the earlier pairs must stay green in the same leg.

## Slice 25 — the six-property stone-brick wall pair — 0.2.24

**Slice.** The verbatim `## Next slice` above: the **stone-brick wall pair**
(`reinforced_stone_brick_wall` → `minecraft:stone_brick_wall`), the un-mossy sibling in the same
conversion shape as phases 30–32, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id proved from the jar (no correction needed this time).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Stone Brick Wall" — is **`securitycraft:reinforced_stone_brick_wall`**, distinct from
the jar's separate cube `reinforced_stone_bricks` ("Reinforced Stone Bricks"). That is the id this
slice carries and converts to/from `minecraft:stone_brick_wall`.

**Gate first — no renderer gap.**
[`stone-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/stone-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/stone_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:stone_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held eleven pairs and `converted_properties` had no stone-brick
arm. Forwarded `cargo test --offline`
([`stone-brick-wall-red.log`](../../_shared/evidence/securitycraft/stone-brick-wall-red.log)):

```
---- runtime::tests::a_stone_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_stone_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2207:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_stone_brick_wall")

---- runtime::tests::converting_a_stone_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_stone_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2222:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_stone_brick_wall"
 right: "securitycraft:reinforced_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 89 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the twelfth pair, both stone-brick wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**91 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twelfth conversion pair
  in both directions and the fourth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:stone_brick_wall` template, hardness 2.0), lang line, creative-tab and pickaxe-tag
  entries. No new texture (the meshes use `minecraft:block/stone_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both stone-brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone and mossy stone-brick
  walls.
- **Harness**: `tools/e2e.sh` phase 33 — place
  `minecraft:stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 32's cell, see
  the recorded flake below), close any menu, convert with the carried reinforcer, assert the
  reinforced id and all six values from parsed `ctl block`; `SELFTEST=stone-brick-wall` inverts
  `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.24** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.24)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; the remote `fits` answers the release-assets 404, as in
slices 23–24), the launcher step (`launcher-game.sh build`) and the `--offscreen` e2e legs the
port's ladder already requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies
in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`stone-brick-wall-inventory.log`) |
| Red | **89 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **91 passed**, 0 failed (`stone-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`stone-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + `cmp` | byte-identical (`stone-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.24 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`stone-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, 91 tests, EXIT 0 (`stone-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`stone-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-61da2eb372bf built`, EXIT 0 (`stone-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–33) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-stone-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=stone-brick-wall` | **FAIL + `EXIT:1`** at phase 33 (`securitycraft-e2e/e2e-11cd443-selftest-stone-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 33 quoted from the default leg:

```
vanilla stone-brick wall before: minecraft:stone_brick_wall / minecraft:stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
stone-brick wall after the reinforcer: securitycraft:reinforced_stone_brick_wall / securitycraft:reinforced_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-stone-brick-wall: a placed vanilla stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_stone_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall) and every earlier phase stay green in the
same leg. `SELFTEST=stone-brick-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg.

**Recorded harness flake (not a gameplay result).** The first default leg placed phase 33 by
recomputing `+24` from the player's phase-32 vantage, landing at `(112,101,102)`; the interact
answered `"block [112, 101, 102] is 34.0 blocks away, out of reach (5.0)"` and the leg ended
`EXIT:1` at phase 33 with phases 30–32 green (kept as
`securitycraft-e2e/e2e-11cd443-stone-brick-wall-flake33.log`). The fix is harness-only: phase 33
reuses phase 32's proven cell (`$SWALL_X/$SWALL_Y/$SWALL_Z`, rig re-set identically) — `tools/e2e.sh`
is not packed, and the delivered package's sha256 is unchanged by the fix. The identical leg then
passed unchanged (`PASS` + `EXIT:0` above).

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical to slice 24's already
renamed truncated capture `slot-default-capture.log` / `slot-default-truncated.log` (83,144 B,
`cmp` clean both ways) — a duplicate reintroduced by a remote-evidence pullback — so it was renamed
to `slot-default-capture-2.log`, following slice 23/24's practice of keeping slot wrapper logs out
of the `e2e*.log` glob. The canonical PASS/FAIL verdict logs are untouched, and the gate is then
green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_stone_brick_wall` block/item → `minecraft:stone_brick_wall` conversion | **tested** — phase 33 (in-game at `11cd443`), inverted by `SELFTEST=stone-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 33: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla stone-brick wall) | **unit test** `a_stone_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `stone-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.24**, **170,285 B**, SHA-256
`01953ae564135f0c4fcbfc6cc4cede7e107991ad1ef7b92cd3f0a7fd871605a`, **253 entries**, no packed
`Cargo.lock`. Supersedes 0.2.23 (`544ffbab…7048a2`, 167,112 B, 244 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's stone-brick wall recipe is not carried**, exactly as for the other walls: it needs
   `securitycraft:reinforced_stone_bricks`, the separate cube block (not yet carried); the
   reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.23: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the cobblestone, mossy cobblestone and mossy stone-brick walls.

### Changelog (0.2.24)

> The stone-brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a twelfth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 33 converts a placed
> `minecraft:stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_stone_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=stone-brick-wall`; phases 30–32 and all earlier phases stay green in the
> same leg. Version 0.2.24.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **end stone-brick wall pair** (`reinforced_end_stone_brick_wall` →
`minecraft:end_stone_brick_wall`), the next `*_stone_brick_wall` sibling in the same gap line
*"the whole reinforced-block family"*. Tier **deep** in the same conversion shape; no renderer,
block entity or hook kind expected. Gate first: inventory the jar's end stone-brick wall meshes
(textures `minecraft:block/end_stone_bricks`, leaf parents into the carried
`template_reinforced_wall_*` chain — verified present in the jar), confirm zero `builtin/entity`
and the 26.3 six-property schema (324 states, verified present for `minecraft:end_stone_brick_wall`),
stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 33's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=end-stone-brick-wall` must invert `north` and end `EXIT:1`. The
stone-brick wall phase 33 and the earlier pairs must stay green in the same leg.

## Slice 26 — the six-property end stone-brick wall pair — 0.2.25

**Slice.** The verbatim `## Next slice` above: the **end stone-brick wall pair**
(`reinforced_end_stone_brick_wall` → `minecraft:end_stone_brick_wall`), the next
`*_stone_brick_wall` sibling in the same conversion shape as phases 30–33, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced End Stone Brick Wall" — is **`securitycraft:reinforced_end_stone_brick_wall`**, distinct
from the jar's separate cube `reinforced_end_stone_bricks` ("Reinforced End Stone Bricks"). That is
the id this slice carries and converts to/from `minecraft:end_stone_brick_wall`.

**Gate first — no renderer gap.**
[`end-stone-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/end-stone-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/end_stone_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:end_stone_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twelve pairs and `converted_properties` had no end stone-brick
arm. Forwarded `cargo test --offline`
([`end-stone-brick-wall-red.log`](../../_shared/evidence/securitycraft/end-stone-brick-wall-red.log)):

```
---- runtime::tests::an_end_stone_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::an_end_stone_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2257:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_end_stone_brick_wall")

---- runtime::tests::converting_an_end_stone_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_an_end_stone_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2272:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_end_stone_brick_wall"
 right: "securitycraft:reinforced_end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 91 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the thirteenth pair, both end stone-brick wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**93 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the thirteenth conversion pair
  in both directions and the fifth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:end_stone_brick_wall` template, hardness 2.0), lang line, creative-tab and pickaxe-tag
  entries. No new texture (the meshes use `minecraft:block/end_stone_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both end stone-brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick and
  stone-brick walls.
- **Harness**: `tools/e2e.sh` phase 34 — place
  `minecraft:end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 33's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=end-stone-brick-wall` inverts `north` and ends `EXIT:1`
  (below).
- **Version**: bumped to **0.2.25** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.25)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; the remote `fits` answers the release-assets 404, as in
slices 23–25), the launcher step (`launcher-game.sh build`) and the `--offscreen` e2e legs the
port's ladder already requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies
in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`end-stone-brick-wall-inventory.log`) |
| Red | **91 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **93 passed**, 0 failed (`end-stone-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`end-stone-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + `cmp` | byte-identical (`end-stone-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.25 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`end-stone-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`end-stone-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`end-stone-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-c8c9b1b2a5a7 built`, EXIT 0 (`end-stone-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–34) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-end-stone-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=end-stone-brick-wall` | **FAIL + `EXIT:1`** at phase 34 (`securitycraft-e2e/e2e-11cd443-selftest-end-stone-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 34 quoted from the default leg:

```
vanilla end stone-brick wall before: minecraft:end_stone_brick_wall / minecraft:end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
end stone-brick wall after the reinforcer: securitycraft:reinforced_end_stone_brick_wall / securitycraft:reinforced_end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-end-stone-brick-wall: a placed vanilla end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_end_stone_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall) and every earlier
phase stay green in the same leg. `SELFTEST=end-stone-brick-wall` inverts `north` and fails exactly
there: "expected north NOT to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim
is parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot
assertion is unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` — a duplicate again reintroduced by a
remote-evidence pullback — so it was renamed to `slot-default-capture-3.log`, following slices
23–25. The canonical PASS/FAIL verdict logs are untouched, and the gate is then green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_end_stone_brick_wall` block/item → `minecraft:end_stone_brick_wall` conversion | **tested** — phase 34 (in-game at `11cd443`), inverted by `SELFTEST=end-stone-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 34: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla end stone-brick wall) | **unit test** `an_end_stone_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `end-stone-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.25**, **173,531 B**, SHA-256
`c591c7495b24b876cc03f6ee9b0e370470303401dc3f2e68330356499c66fcd2`, **262 entries**, no packed
`Cargo.lock`. Supersedes 0.2.24 (`01953ae5…1605a`, 170,285 B, 253 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's end stone-brick wall recipe is not carried**, exactly as for the other walls: it needs
   `securitycraft:reinforced_end_stone_bricks`, the separate cube block (not yet carried); the
   reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.24: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the cobblestone, mossy cobblestone, mossy stone-brick and stone-brick
   walls.

### Changelog (0.2.25)

> The end stone-brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a thirteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 34 converts a placed
> `minecraft:end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_end_stone_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=end-stone-brick-wall`; phases 30–33 and all earlier phases stay green in the
> same leg. Version 0.2.25.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Slice 27 — the six-property andesite wall pair — 0.2.26

**Slice.** The verbatim `## Next slice` above: the **andesite wall pair**
(`reinforced_andesite_wall` → `minecraft:andesite_wall`), the first remaining jar wall in the
same conversion shape as phases 30–34, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Andesite Wall" — is **`securitycraft:reinforced_andesite_wall`**, distinct
from the jar's separate cube `reinforced_andesite` ("Reinforced Andesite"). That is
the id this slice carries and converts to/from `minecraft:andesite_wall`.

**Gate first — no renderer gap.**
[`andesite-wall-inventory.log`](../../_shared/evidence/securitycraft/andesite-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/andesite` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:andesite_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirteen pairs and `converted_properties` had no andesite
arm. Forwarded `cargo test --offline`
([`andesite-wall-red.log`](../../_shared/evidence/securitycraft/andesite-wall-red.log)):
93 passed / 2 failed — pair map `None` vs
`Some("securitycraft:reinforced_andesite_wall")`; six-property copy left the bare id.
(The previous agent's first red attempt died on a provider error mid-run, leaving a truncated
log; the recorded log is the completed re-run, which overwrote it. A further remote-`cd`
attempt failed before any test ran — the same quirk slices 24/25/26 recorded — and was
corrected by running from inside the port directory.)

```
---- runtime::tests::an_andesite_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::an_andesite_wall_pair_converts_both_ways' panicked at src/runtime.rs:2307:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_andesite_wall")

---- runtime::tests::converting_an_andesite_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_an_andesite_wall_copies_all_six_properties' panicked at src/runtime.rs:2322:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_andesite_wall"
 right: "securitycraft:reinforced_andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 93 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the fourteenth pair, both andesite wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**95 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the fourteenth conversion pair
  in both directions and the sixth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:andesite_wall` template, hardness 2.0), lang line, creative-tab and pickaxe-tag
  entries. No new texture (the meshes use `minecraft:block/andesite`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both andesite wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick and end stone-brick walls.
- **Harness**: `tools/e2e.sh` phase 35 — place
  `minecraft:andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 34's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=andesite-wall` inverts `north` and ends `EXIT:1`
  (below).
- **Version**: bumped to **0.2.26** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.26)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; the remote `fits` answers the release-assets 404, as in
slices 23–26), the launcher step (`launcher-game.sh build`) and the `--offscreen` e2e legs the
port's ladder already requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies
in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`andesite-wall-inventory.log`) |
| Red | **93 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **95 passed**, 0 failed (`andesite-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`andesite-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`andesite-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.26 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`andesite-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`andesite-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`andesite-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-949dbdd180ff built`, EXIT 0 (`andesite-wall-launcher-build.log`). The first attempt was refused with exit 10 ("A native build or cache cleanup is running") while another port's `native-build` held the launcher lock; after that holder finished, the retry succeeded unchanged. |
| In-game PASS (phases 1–35) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-andesite-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=andesite-wall` | **FAIL + `EXIT:1`** at phase 35 (`securitycraft-e2e/e2e-11cd443-selftest-andesite-wall.log`, copy in `repin-11cd443/`) |

Phase 35 quoted from the default leg:

```
vanilla andesite wall before: minecraft:andesite_wall / minecraft:andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
andesite wall after the reinforcer: securitycraft:reinforced_andesite_wall / securitycraft:reinforced_andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-andesite-wall: a placed vanilla andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_andesite_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall) and every earlier phase stay green in the same leg. `SELFTEST=andesite-wall`
inverts `north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new
screenshot leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's
pre-existing phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` / `slot-default-capture-3.log` — a
duplicate again reintroduced by a remote-evidence pullback — so it was renamed to
`slot-default-capture-4.log`, following slices 23–26. The canonical PASS/FAIL verdict logs are
untouched, and the gate is then green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_andesite_wall` block/item → `minecraft:andesite_wall` conversion | **tested** — phase 35 (in-game at `11cd443`), inverted by `SELFTEST=andesite-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 35: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla andesite wall) | **unit test** `an_andesite_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `andesite-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.26**, **176,656 B**, SHA-256
`5614c27a2640ca8fb05975d1861bdcce61471d8f3398e8781e8c865d5fff7f14`, **271 entries**, no packed
`Cargo.lock`. Supersedes 0.2.25 (`c591c749…66fcd2`, 173,531 B, 262 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's andesite wall recipe is not carried**, exactly as for the other walls: it needs
   `securitycraft:reinforced_andesite`, the separate cube block (not yet carried); the
   reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.25: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the cobblestone, mossy cobblestone, mossy stone-brick, stone-brick
   and end stone-brick walls.

### Changelog (0.2.26)

> The andesite wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a fourteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 35 converts a placed
> `minecraft:andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_andesite_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=andesite-wall`; phases 30–34 and all earlier phases stay green in the
> same leg. Version 0.2.26.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **blackstone wall pair** (`reinforced_blackstone_wall` →
`minecraft:blackstone_wall`), the next remaining jar wall in the same gap line *"the whole
reinforced-block family"* (19 jar walls remain after this slice; blackstone's jar
blockstate/model/loot filenames, loot `name` and lang line "Reinforced Blackstone Wall" were
spot-checked during this slice's gate, distinct from the jar's separate cube
`reinforced_blackstone`). Tier **deep**, same conversion shape; no renderer, block entity or hook kind
expected. Gate first: inventory the jar's blackstone wall meshes (textures
`minecraft:block/blackstone`, leaf parents into the carried `template_reinforced_wall_*` chain —
spot-verified present in the jar), confirm zero `builtin/entity` and the 26.3 six-property schema
(324 states, verified present for `minecraft:blackstone_wall` in the prepared root), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 35's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=blackstone-wall` must invert `north` and end `EXIT:1`. The
andesite wall phase 35 and the earlier pairs must stay green in the same leg.

## Slice 28 — the six-property blackstone wall pair — 0.2.27

**Slice.** The verbatim `## Next slice` above: the **blackstone wall pair**
(`reinforced_blackstone_wall` → `minecraft:blackstone_wall`), the next remaining jar wall in the
same conversion shape as phases 30–35, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Blackstone Wall" — is **`securitycraft:reinforced_blackstone_wall`**, distinct
from the jar's separate cube `reinforced_blackstone` ("Reinforced Blackstone"). That is
the id this slice carries and converts to/from `minecraft:blackstone_wall`.

**Gate first — no renderer gap.**
[`blackstone-wall-inventory.log`](../../_shared/evidence/securitycraft/blackstone-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/blackstone` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:blackstone_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
6 carried before this slice, 19 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held fourteen pairs and `converted_properties` had no blackstone
arm. Forwarded `cargo test --offline`
([`blackstone-wall-red.log`](../../_shared/evidence/securitycraft/blackstone-wall-red.log)):
93+2 — **95 passed / 2 failed** — pair map `None` vs
`Some("securitycraft:reinforced_blackstone_wall")`; six-property copy left the bare id.
(The remote runner's cwd is the synced port directory, so the first attempt's `cd ports/securitycraft`
failed before any test ran — the same quirk slices 24–27 recorded — and the recorded red is the
completed re-run without it.)

```
---- runtime::tests::a_blackstone_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_blackstone_wall_pair_converts_both_ways' panicked at src/runtime.rs:2356:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_blackstone_wall")

---- runtime::tests::converting_a_blackstone_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_blackstone_wall_copies_all_six_properties' panicked at src/runtime.rs:2371:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_blackstone_wall"
 right: "securitycraft:reinforced_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 95 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the fifteenth pair, both blackstone wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**97 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the fifteenth conversion pair
  in both directions and the seventh wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:blackstone_wall` template, hardness 2.0), lang line, creative-tab and pickaxe-tag
  entries. No new texture (the meshes use `minecraft:block/blackstone`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both blackstone wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick and andesite walls.
- **Harness**: `tools/e2e.sh` phase 36 — place
  `minecraft:blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 35's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=blackstone-wall` inverts `north` and ends `EXIT:1`
  (below).
- **Version**: bumped to **0.2.27** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.27)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; the remote `fits` answers the release-assets 404, as in
slices 23–27), the launcher step (`launcher-game.sh build`) and the `--offscreen` e2e legs the
port's ladder already requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies
in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`blackstone-wall-inventory.log`) |
| Red | **95 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **97 passed**, 0 failed (`blackstone-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`blackstone-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`blackstone-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.27 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`blackstone-wall-check-fits-local.log`; the lease queued behind other ports' e2e legs and completed in the background) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`blackstone-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`blackstone-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-08d04b6be68a built`, EXIT 0 (`blackstone-wall-launcher-build.log`) |
| In-game PASS (phases 1–36) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-blackstone-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=blackstone-wall` | **FAIL + `EXIT:1`** at phase 36 (`securitycraft-e2e/e2e-11cd443-selftest-blackstone-wall.log`, copy in `repin-11cd443/`) |

Phase 36 quoted from the default leg:

```
vanilla blackstone wall before: minecraft:blackstone_wall / minecraft:blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
blackstone wall after the reinforcer: securitycraft:reinforced_blackstone_wall / securitycraft:reinforced_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-blackstone-wall: a placed vanilla blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_blackstone_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall) and every earlier phase stay green in the same
leg. `SELFTEST=blackstone-wall` inverts `north` and fails exactly there: "expected north NOT to
be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block` state,
stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is unchanged and
green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` / `slot-default-capture-3.log` /
`slot-default-capture-4.log` — a duplicate again reintroduced by a remote-evidence pullback — so
it was renamed to `slot-default-capture-5.log`, following slices 23–27. The canonical PASS/FAIL
verdict logs are untouched, and the gate is then green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_blackstone_wall` block/item → `minecraft:blackstone_wall` conversion | **tested** — phase 36 (in-game at `11cd443`), inverted by `SELFTEST=blackstone-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 36: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla blackstone wall) | **unit test** `a_blackstone_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `blackstone-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.27**, **179,794 B**, SHA-256
`d905478dac6357f7b0996bf6a8111dc38c477bcf9fb45430f6c197b01fa04d1a`, **280 entries**, no packed
`Cargo.lock`. Supersedes 0.2.26 (`5614c27a…fff7f14`, 176,656 B, 271 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's blackstone wall recipe is not carried**, exactly as for the other walls: it needs
   `securitycraft:reinforced_blackstone`, the separate cube block (not yet carried); the
   reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.26: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the cobblestone, mossy cobblestone, mossy stone-brick, stone-brick,
   end stone-brick and andesite walls.

### Changelog (0.2.27)

> The blackstone wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a fifteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 36 converts a placed
> `minecraft:blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_blackstone_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=blackstone-wall`; phases 30–35 and all earlier phases stay green in the
> same leg. Version 0.2.27.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Next slice

**Family:** the **brick wall pair** (`reinforced_brick_wall` →
`minecraft:brick_wall`), the next remaining jar wall in the jar's lang/alphabetical wall order
(andesite, blackstone, **brick**, cobbled deepslate, cobblestone, …) and the same gap line *"the
whole reinforced-block family"* (18 jar walls remain after this slice; brick's jar
blockstate/model/loot filenames, loot `name` and lang line "Reinforced Brick Wall" were
spot-checked during this slice's gate, distinct from the jar's separate cube
`reinforced_bricks`, texture `minecraft:block/bricks`). Tier **deep**, same conversion shape; no
renderer, block entity or hook kind expected. Gate first: inventory the jar's brick wall meshes
(textures `minecraft:block/bricks`, leaf parents into the carried `template_reinforced_wall_*`
chain — spot-verified present in the jar), confirm zero `builtin/entity` and the 26.3 six-property
schema (324 states, verified present for `minecraft:brick_wall` in the prepared root), stopping
with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 36's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=brick-wall` must invert `north` and end `EXIT:1`. The blackstone wall
phase 36 and the earlier pairs must stay green in the same leg.

## Slice 29 — the six-property brick wall pair — 0.2.28

**Slice.** The verbatim `## Next slice` above: the **brick wall pair**
(`reinforced_brick_wall` → `minecraft:brick_wall`), the next remaining jar wall in the
jar's lang/alphabetical wall order, in the same conversion shape as phases 30–36, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair, static jar meshes, one
pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new block entity, renderer,
hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Brick Wall" — is **`securitycraft:reinforced_brick_wall`**, distinct
from the jar's separate cube `reinforced_bricks` ("Reinforced Bricks"). That is
the id this slice carries and converts to/from `minecraft:brick_wall`.

**Gate first — no renderer gap.**
[`brick-wall-inventory.log`](../../_shared/evidence/securitycraft/brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
7 carried before this slice, 18 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held fifteen pairs and `converted_properties` had no brick
arm. Forwarded `cargo test --offline`
([`brick-wall-red.log`](../../_shared/evidence/securitycraft/brick-wall-red.log)):
**97 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_brick_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2407:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_brick_wall")

---- runtime::tests::converting_a_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2422:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_brick_wall"
 right: "securitycraft:reinforced_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 97 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the sixteenth pair, both brick wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**99 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the sixteenth conversion pair
  in both directions and the eighth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:brick_wall` template, hardness 2.0), lang line, creative-tab and pickaxe-tag
  entries. No new texture (the meshes use `minecraft:block/bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite and blackstone walls.
- **Harness**: `tools/e2e.sh` phase 37 — place
  `minecraft:brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 36's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=brick-wall` inverts `north` and ends `EXIT:1`
  (below).
- **Version**: bumped to **0.2.28** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.28)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; the remote `fits` answers the release-assets 404, as in
slices 23–28), the launcher step (`launcher-game.sh build`) and the `--offscreen` e2e legs the
port's ladder already requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies
in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`brick-wall-inventory.log`) |
| Red | **97 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **99 passed**, 0 failed (`brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.28 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-acf14d0cad93 built`, EXIT 0 (`brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–37) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=brick-wall` | **FAIL + `EXIT:1`** at phase 37 (`securitycraft-e2e/e2e-11cd443-selftest-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 37 quoted from the default leg:

```
vanilla brick wall before: minecraft:brick_wall / minecraft:brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
brick wall after the reinforcer: securitycraft:reinforced_brick_wall / securitycraft:reinforced_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-brick-wall: a placed vanilla brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall) and every earlier
phase stay green in the same leg. `SELFTEST=brick-wall` inverts `north` and fails exactly there:
"expected north NOT to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is
parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot
assertion is unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` / `slot-default-capture-3.log` /
`slot-default-capture-4.log` / `slot-default-capture-5.log` — a duplicate again reintroduced — so
it was renamed to `slot-default-capture-6.log`, following slices 23–28. The canonical PASS/FAIL
verdict logs are untouched, and the gate is then green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_brick_wall` block/item → `minecraft:brick_wall` conversion | **tested** — phase 37 (in-game at `11cd443`), inverted by `SELFTEST=brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 37: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla brick wall) | **unit test** `a_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.28**, **182,755 B**, SHA-256
`8f98c4f65c01cb0dc435f4a0ca5079d12c3751f497d6267afc10e4d94e303c3b`, **289 entries**, no packed
`Cargo.lock`. Supersedes 0.2.27 (`d905478d…04d1a`, 179,794 B, 280 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's brick wall recipe is not carried**, exactly as for the other walls: it needs
   `securitycraft:reinforced_bricks`, the separate cube block (not yet carried); the
   reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.27: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.28)

> The brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a sixteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 37 converts a placed
> `minecraft:brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=brick-wall`; phases 30–36 and all earlier phases stay green in the
> same leg. Version 0.2.28.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Slice 30 — the six-property cobbled deepslate wall pair — 0.2.29

**Slice.** The verbatim `## Next slice` of slice 29: the **cobbled deepslate wall pair**
(`reinforced_cobbled_deepslate_wall` → `minecraft:cobbled_deepslate_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–37,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Cobbled Deepslate Wall" — is **`securitycraft:reinforced_cobbled_deepslate_wall`**,
distinct from the jar's separate cube `reinforced_cobbled_deepslate`
("Reinforced Cobbled Deepslate"). That is the id this slice carries and converts to/from
`minecraft:cobbled_deepslate_wall`.

**Gate first — no renderer gap.**
[`cobbled-deepslate-wall-inventory.log`](../../_shared/evidence/securitycraft/cobbled-deepslate-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/cobbled_deepslate` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:cobbled_deepslate_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
8 carried before this slice, 17 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held sixteen pairs and `converted_properties` had no cobbled
deepslate arm. Forwarded `cargo test --offline`
([`cobbled-deepslate-wall-red.log`](../../_shared/evidence/securitycraft/cobbled-deepslate-wall-red.log)):
**99 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_cobbled_deepslate_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_cobbled_deepslate_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_cobbled_deepslate_wall_pair_converts_both_ways' panicked at src/runtime.rs:2456:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_cobbled_deepslate_wall")

---- runtime::tests::converting_a_cobbled_deepslate_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_cobbled_deepslate_wall_copies_all_six_properties' panicked at src/runtime.rs:2471:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_cobbled_deepslate_wall"
 right: "securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 99 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the seventeenth pair, both cobbled deepslate wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**101 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the seventeenth conversion pair
  in both directions and the ninth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:cobbled_deepslate_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/cobbled_deepslate`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both cobbled deepslate wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone and brick walls.
- **Harness**: `tools/e2e.sh` phase 38 — place
  `minecraft:cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 37's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=cobbled-deepslate-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.29** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.29)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`; `fits` against the pinned build sha), the launcher
step (`launcher-game.sh build`) and the `--offscreen` e2e legs the port's ladder already requires.
Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`cobbled-deepslate-wall-inventory.log`) |
| Red | **99 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **101 passed**, 0 failed (`cobbled-deepslate-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`cobbled-deepslate-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`cobbled-deepslate-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.29 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`cobbled-deepslate-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`cobbled-deepslate-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`cobbled-deepslate-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-bfde6e9f9173 built`, EXIT 0 (`cobbled-deepslate-wall-launcher-build.log`) |
| In-game PASS (phases 1–38) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-cobbled-deepslate-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=cobbled-deepslate-wall` | **FAIL + `EXIT:1`** at phase 38 (`securitycraft-e2e/e2e-11cd443-selftest-cobbled-deepslate-wall.log`, copy in `repin-11cd443/`) |

Phase 38 quoted from the default leg:

```
vanilla cobbled deepslate wall before: minecraft:cobbled_deepslate_wall / minecraft:cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
cobbled deepslate wall after the reinforcer: securitycraft:reinforced_cobbled_deepslate_wall / securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-cobbled-deepslate-wall: a placed vanilla cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_cobbled_deepslate_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall)
and every earlier phase stay green in the same leg. `SELFTEST=cobbled-deepslate-wall` inverts
`north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot
leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing
phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` / `slot-default-capture-3.log` /
`slot-default-capture-4.log` / `slot-default-capture-5.log` / `slot-default-capture-6.log` — a
duplicate again reintroduced — so it was renamed to `slot-default-capture-7.log`, following
slices 23–29. The canonical PASS/FAIL verdict logs are untouched, and the gate is then green.

**Recorded flake (not hidden).** The first `SELFTEST=cobbled-deepslate-wall` leg flaked at
phase 26 (oak log "9.8 blocks away, out of reach" — the known slice-25 vantage flake) and never
reached phase 38; that log was overwritten by the re-run, which reached phase 38 and failed
exactly at the inverted `north` assertion (`EXIT:1`, canonical log above). The default leg was
unaffected.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_cobbled_deepslate_wall` block/item → `minecraft:cobbled_deepslate_wall` conversion | **tested** — phase 38 (in-game at `11cd443`), inverted by `SELFTEST=cobbled-deepslate-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 38: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla cobbled deepslate wall) | **unit test** `a_cobbled_deepslate_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `cobbled-deepslate-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.29**, **186,148 B**, SHA-256
`be3cb682ef5642da3777f8658b4415a3bca69a17a72fd00781125c684ed6a03d`, **298 entries**, no packed
`Cargo.lock`. Supersedes 0.2.28 (`8f98c4f6…03c3b`, 182,755 B, 289 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's cobbled deepslate wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_cobbled_deepslate`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.28: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.29)

> The cobbled deepslate wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a seventeenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 38 converts a placed
> `minecraft:cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_cobbled_deepslate_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=cobbled-deepslate-wall`; phases 30–37 and all earlier phases stay green in the
> same leg. Version 0.2.29.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Slice 31 — the six-property deepslate brick wall pair — 0.2.30

**Slice.** The verbatim `## Next slice` of slice 30: the **deepslate brick wall pair**
(`reinforced_deepslate_brick_wall` → `minecraft:deepslate_brick_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–38,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Deepslate Brick Wall" — is **`securitycraft:reinforced_deepslate_brick_wall`**,
distinct from the jar's separate cube `reinforced_deepslate_bricks`
("Reinforced Deepslate Bricks"). That is the id this slice carries and converts to/from
`minecraft:deepslate_brick_wall`.

**Gate first — no renderer gap.**
[`deepslate-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/deepslate-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/deepslate_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:deepslate_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
9 carried before this slice, 16 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held seventeen pairs and `converted_properties` had no deepslate
brick arm. Forwarded `cargo test --offline`
([`deepslate-brick-wall-red.log`](../../_shared/evidence/securitycraft/deepslate-brick-wall-red.log)):
**101 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_deepslate_brick_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_deepslate_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_deepslate_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2507:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_deepslate_brick_wall")

---- runtime::tests::converting_a_deepslate_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_deepslate_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2522:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_deepslate_brick_wall"
 right: "securitycraft:reinforced_deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"

test result: FAILED. 101 passed; 2 failed; 0 ignored; 0 measured; 0 filtered out
```

`PAIRS` gained the eighteenth pair, both deepslate brick wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**103 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the eighteenth conversion pair
  in both directions and the tenth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:deepslate_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/deepslate_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both deepslate brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick and cobbled deepslate walls.
- **Harness**: `tools/e2e.sh` phase 39 — place
  `minecraft:deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 38's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=deepslate-brick-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.30** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.30)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner") and set **only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`deepslate-brick-wall-inventory.log`) |
| Red | **101 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **103 passed**, 0 failed (`deepslate-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`deepslate-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`deepslate-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.30 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`deepslate-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`deepslate-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`deepslate-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-08ea6242f6a2 built`, EXIT 0 (`deepslate-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–39) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-deepslate-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=deepslate-brick-wall` | **FAIL + `EXIT:1`** at phase 39 (`securitycraft-e2e/e2e-11cd443-selftest-deepslate-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 39 quoted from the default leg:

```
vanilla deepslate brick wall before: minecraft:deepslate_brick_wall / minecraft:deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
deepslate brick wall after the reinforcer: securitycraft:reinforced_deepslate_brick_wall / securitycraft:reinforced_deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-deepslate-brick-wall: a placed vanilla deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_deepslate_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall) and every earlier phase stay green in the same leg.
`SELFTEST=deepslate-brick-wall` inverts `north` and fails exactly there: "expected north NOT to
be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block` state,
stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is unchanged and
green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…`) to the already-renamed truncated captures `slot-default-capture.log` /
`slot-default-truncated.log` / `slot-default-capture-2.log` / `slot-default-capture-3.log` /
`slot-default-capture-4.log` / `slot-default-capture-5.log` / `slot-default-capture-6.log` /
`slot-default-capture-7.log` — a duplicate again reintroduced — so it was renamed to
`slot-default-capture-8.log`, following slices 23–30. The canonical PASS/FAIL verdict logs are
untouched, and the gate is then green.

**Recorded flake (not hidden).** The first default leg flaked at phase 26 (oak log "no face of
block [31, 101, 14] is visible from here: minecraft:stone at [31, 100, 14] is in the way" — the
known slice-25 vantage flake) and never reached phase 39; that log was overwritten by the re-run,
which reached phase 39 and passed (`EXIT:0`, canonical log above). The `SELFTEST` leg was
unaffected.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_deepslate_brick_wall` block/item → `minecraft:deepslate_brick_wall` conversion | **tested** — phase 39 (in-game at `11cd443`), inverted by `SELFTEST=deepslate-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 39: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla deepslate brick wall) | **unit test** `a_deepslate_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `deepslate-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.30**, **189,391 B**, SHA-256
`5ac3cf6b73da06c2922605aea1bcf0d4e0a7a106543ea80c7db5f54c35ac12bd`, **307 entries**, no packed
`Cargo.lock`. Supersedes 0.2.29 (`be3cb682…03d`, 186,148 B, 298 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's deepslate brick wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_deepslate_bricks`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.29: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.30)

> The deepslate brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), an eighteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 39 converts a placed
> `minecraft:deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_deepslate_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=deepslate-brick-wall`; phases 30–38 and all earlier phases stay green in the
> same leg. Version 0.2.30.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Slice 32 — the six-property deepslate tile wall pair — 0.2.31

**Slice.** The verbatim `## Next slice` of slice 31: the **deepslate tile wall pair**
(`reinforced_deepslate_tile_wall` → `minecraft:deepslate_tile_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–39,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Respawn record.** The first agent on this slice died on a provider free-usage limit after the
inventory, the red run and the green test/lint legs (06:12–06:27) and with the delivered package
still the 0.2.30 bytes. A respawn agent re-verified those artifacts (inventory log, red
103 passed / 2 failed, green 105 passed, lint exit 0 — all after the final source mtimes), added
only the missing `SELFTEST=deepslate-tile-wall` header comment to `tools/e2e.sh`, and re-ran only
the missing/stale legs: build ×2 + delivered copy, check/fits, verify/recipe gates, launcher
build, and both in-game legs. No verified work was redone.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Deepslate Tile Wall" — is **`securitycraft:reinforced_deepslate_tile_wall`**,
distinct from the jar's separate cube `reinforced_deepslate_tiles`
("Reinforced Deepslate Tiles"). That is the id this slice carries and converts to/from
`minecraft:deepslate_tile_wall`.

**Gate first — no renderer gap.**
[`deepslate-tile-wall-inventory.log`](../../_shared/evidence/securitycraft/deepslate-tile-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/deepslate_tiles` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:deepslate_tile_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
10 carried before this slice, 15 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, deepslate tile, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held eighteen pairs and `converted_properties` had no deepslate
tile arm. Forwarded `cargo test --offline`
([`deepslate-tile-wall-red.log`](../../_shared/evidence/securitycraft/deepslate-tile-wall-red.log)):
**103 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_deepslate_tile_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_deepslate_tile_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_deepslate_tile_wall_pair_converts_both_ways' panicked at src/runtime.rs:2557:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_deepslate_tile_wall")

---- runtime::tests::converting_a_deepslate_tile_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_deepslate_tile_wall_copies_all_six_properties' panicked at src/runtime.rs:2572:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_deepslate_tile_wall"
 right: "securitycraft:reinforced_deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the nineteenth pair, both deepslate tile wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**105 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the nineteenth conversion pair
  in both directions and the eleventh wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:deepslate_tile_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/deepslate_tiles`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both deepslate tile wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate and deepslate brick walls.
- **Harness**: `tools/e2e.sh` phase 40 — place
  `minecraft:deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 39's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=deepslate-tile-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.31** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.31)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner — the logs say
"forwarding … to the remote runner", or a local slot where the runner kept it) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`deepslate-tile-wall-inventory.log`) |
| Red | **103 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **105 passed**, 0 failed (`deepslate-tile-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`deepslate-tile-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`deepslate-tile-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.31 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`deepslate-tile-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`deepslate-tile-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`deepslate-tile-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-7e173f38e67d built`, EXIT 0 (`deepslate-tile-wall-launcher-build.log`; two earlier attempts were refused with EXIT:10 while other agents' native builds held the launcher lock, then succeeded) |
| In-game PASS (phases 1–40) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-deepslate-tile-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=deepslate-tile-wall` | **FAIL + `EXIT:1`** at phase 40 (`securitycraft-e2e/e2e-11cd443-selftest-deepslate-tile-wall.log`, copy in `repin-11cd443/`) |

Phase 40 quoted from the default leg:

```
vanilla deepslate tile wall before: minecraft:deepslate_tile_wall / minecraft:deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
deepslate tile wall after the reinforcer: securitycraft:reinforced_deepslate_tile_wall / securitycraft:reinforced_deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-deepslate-tile-wall: a placed vanilla deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_deepslate_tile_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall) and every earlier phase stay
green in the same leg. `SELFTEST=deepslate-tile-wall` inverts `north` and fails exactly there:
"expected north NOT to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is
parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot
assertion is unchanged and green in the same PASS leg. Neither in-game leg flaked on this slice:
both reached phase 40 on their first run.

**Recorded contention (not hidden).** The first two launcher-build attempts were refused by the
launcher (`EXIT:10`, "A native build or cache cleanup is running") because other agents'
`native-build` runs held the launcher lock. The build was retried only after the lock cleared
(`native-11cd443-7e173f38e67d built`, EXIT 0). No gameplay claim rests on the refused attempts.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_deepslate_tile_wall` block/item → `minecraft:deepslate_tile_wall` conversion | **tested** — phase 40 (in-game at `11cd443`), inverted by `SELFTEST=deepslate-tile-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 40: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla deepslate tile wall) | **unit test** `a_deepslate_tile_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `deepslate-tile-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.31**, **192,630 B**, SHA-256
`3d4b728ef5dd5b2e1951fe8272a36a50b4b1054a440b01e37064cb3e361990e8`, **316 entries**, no packed
`Cargo.lock`. Supersedes 0.2.30 (`5ac3cf6b…c12bd`, 189,391 B, 307 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's deepslate tile wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_deepslate_tiles`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.30: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.31)

> The deepslate tile wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a nineteenth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 40 converts a placed
> `minecraft:deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_deepslate_tile_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=deepslate-tile-wall`; phases 30–39 and all earlier phases stay green in the
> same leg. Version 0.2.31.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices,rust-review,rust-port

## Slice 33 — the six-property diorite wall pair — 0.2.32

**Slice.** The verbatim `## Next slice` of slice 32: the **diorite wall pair**
(`reinforced_diorite_wall` → `minecraft:diorite_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–40,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Diorite Wall" — is **`securitycraft:reinforced_diorite_wall`**,
distinct from the jar's separate cube `reinforced_diorite`
("Reinforced Diorite"). That is the id this slice carries and converts to/from
`minecraft:diorite_wall`.

**Gate first — no renderer gap.**
[`diorite-wall-inventory.log`](../../_shared/evidence/securitycraft/diorite-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/diorite` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:diorite_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
11 carried before this slice, 14 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, deepslate tile,
diorite, …).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held nineteen pairs and `converted_properties` had no diorite
arm. Forwarded `cargo test --offline`
([`diorite-wall-red.log`](../../_shared/evidence/securitycraft/diorite-wall-red.log)):
**105 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_diorite_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_diorite_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_diorite_wall_pair_converts_both_ways' panicked at src/runtime.rs:2607:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_diorite_wall")

---- runtime::tests::converting_a_diorite_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_diorite_wall_copies_all_six_properties' panicked at src/runtime.rs:2622:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_diorite_wall"
 right: "securitycraft:reinforced_diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twentieth pair, both diorite wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**107 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twentieth conversion pair
  in both directions and the twelfth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:diorite_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/diorite`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both diorite wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick and
  deepslate tile walls.
- **Harness**: `tools/e2e.sh` phase 41 — place
  `minecraft:diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 40's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=diorite-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.32** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.32)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`diorite-wall-inventory.log`) |
| Red | **105 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **107 passed**, 0 failed (`diorite-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`diorite-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`diorite-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.32 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`diorite-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`diorite-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`diorite-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-e5e9a53300a8 built`, EXIT 0 (`diorite-wall-launcher-build.log`; the first attempt was refused with EXIT:10 while another native build held the launcher lock, the retry inside the next lease succeeded) |
| In-game PASS (phases 1–41) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-diorite-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=diorite-wall` | **FAIL + `EXIT:1`** at phase 41 (`securitycraft-e2e/e2e-11cd443-selftest-diorite-wall.log`, copy in `repin-11cd443/`) |

Phase 41 quoted from the default leg:

```
vanilla diorite wall before: minecraft:diorite_wall / minecraft:diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
diorite wall after the reinforcer: securitycraft:reinforced_diorite_wall / securitycraft:reinforced_diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-diorite-wall: a placed vanilla diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_diorite_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40 (deepslate tile wall)
and every earlier phase stay green in the same leg. `SELFTEST=diorite-wall` inverts `north` and
fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot leg for this
pair: the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg. Neither in-game leg
flaked: both reached phase 41 on their first run.

**Recorded contention (not hidden).** The first launcher-build attempt was refused by the
launcher (`EXIT:10`, "A native build or cache cleanup is running") because another agent's
`native-build` held the launcher lock. The build was retried inside the next slot lease
(`native-11cd443-e5e9a53300a8 built`, EXIT 0). No gameplay claim rests on the refused attempt.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c04…` full `40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`) to the
already-renamed truncated captures `slot-default-capture.log` through `slot-default-capture-8.log`
— a duplicate again reintroduced — so it was renamed to `slot-default-capture-9.log`, following
slices 23–31. The canonical PASS/FAIL verdict logs are untouched, and the gate is then green.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_diorite_wall` block/item → `minecraft:diorite_wall` conversion | **tested** — phase 41 (in-game at `11cd443`), inverted by `SELFTEST=diorite-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 41: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla diorite wall) | **unit test** `a_diorite_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `diorite-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.32**, **195,672 B**, SHA-256
`046f0e446f08fd4f5b27974b05c02a061318a33469219359053896a19879a9f5`, **325 entries**, no packed
`Cargo.lock`. Supersedes 0.2.31 (`3d4b728e…990e8`, 192,630 B, 316 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's diorite wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_diorite`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.31: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.32)

> The diorite wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a twentieth conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 41 converts a placed
> `minecraft:diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_diorite_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=diorite-wall`; phases 30–40 and all earlier phases stay green in the
> same leg. Version 0.2.32.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 34 — the six-property granite wall pair — 0.2.33

**Slice.** The verbatim `## Next slice` of slice 33: the **granite wall pair**
(`reinforced_granite_wall` → `minecraft:granite_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–41,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Granite Wall" — is **`securitycraft:reinforced_granite_wall`**,
distinct from the jar's separate cube `reinforced_granite`
("Reinforced Granite"). That is the id this slice carries and converts to/from
`minecraft:granite_wall`.

**Gate first — no renderer gap.**
[`granite-wall-inventory.log`](../../_shared/evidence/securitycraft/granite-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/granite` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:granite_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
12 carried before this slice, 13 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, deepslate tile,
diorite, end stone-brick, granite, …); next after granite in lang order is `reinforced_mud_brick_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty pairs and `converted_properties` had no granite
arm. Forwarded `cargo test --offline`
([`granite-wall-red.log`](../../_shared/evidence/securitycraft/granite-wall-red.log)):
**107 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_granite_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_granite_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_granite_wall_pair_converts_both_ways' panicked at src/runtime.rs:2656:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_granite_wall")

---- runtime::tests::converting_a_granite_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_granite_wall_copies_all_six_properties' panicked at src/runtime.rs:2671:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_granite_wall"
 right: "securitycraft:reinforced_granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-first pair (and grew to 21 entries), both granite wall ids were added to the
`WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**109 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-first conversion pair
  in both directions and the thirteenth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:granite_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/granite`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both granite wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile and diorite walls.
- **Harness**: `tools/e2e.sh` phase 42 — place
  `minecraft:granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 41's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=granite-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.33** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.33)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`granite-wall-inventory.log`) |
| Red | **107 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **109 passed**, 0 failed (`granite-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`granite-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`granite-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`) | `0.2.33 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`granite-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`granite-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`granite-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-ad7b72f2d770 built`, EXIT 0 (`granite-wall-launcher-build.log`; the first attempt was refused with EXIT:10 while another native build held the launcher lock, the retry inside the next lease succeeded) |
| In-game PASS (phases 1–42) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-granite-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=granite-wall` | **FAIL + `EXIT:1`** at phase 42 (`securitycraft-e2e/e2e-11cd443-selftest-granite-wall.log`, copy in `repin-11cd443/`) |

Phase 42 quoted from the default leg:

```
vanilla granite wall before: minecraft:granite_wall / minecraft:granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
granite wall after the reinforcer: securitycraft:reinforced_granite_wall / securitycraft:reinforced_granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-granite-wall: a placed vanilla granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_granite_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40 (deepslate tile wall),
phase 41 (diorite wall) and every earlier phase stay green in the same leg. `SELFTEST=granite-wall`
inverts `north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot
leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing
phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg. Neither in-game leg flaked: both reached phase 42 on their first run.

**Recorded evidence tidy (not a gameplay result).** The first
`check-e2e-logs.py securitycraft --strict` run after the legs failed on
`repin-11cd443/e2e-default-slot.log` (no `EXIT:` line). It is byte-identical (83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`) to the already-renamed
truncated captures `slot-default-capture.log` through `slot-default-capture-9.log` — a duplicate
again reintroduced — so it was renamed to `slot-default-capture-10.log`, following slices 23–33.
The canonical PASS/FAIL verdict logs are untouched, and the gate is then green.

**Recorded harness corrections (not gameplay results).** The first local `check`/`fits` lease ran from the slot root rather than the port (`securitycraft.hmod: No such file or directory`, CHECK_EXIT:1) and `--build nightly` found no SDK at `channel/nightly/sdk.json` (FITS_EXIT:2); both were corrected to running from `ports/securitycraft` with `--build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` and are green in the canonical log. The first launcher attempt was refused EXIT:10 on lock contention (above).

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_granite_wall` block/item → `minecraft:granite_wall` conversion | **tested** — phase 42 (in-game at `11cd443`), inverted by `SELFTEST=granite-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 42: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla granite wall) | **unit test** `a_granite_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `granite-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.33**, **198,706 B**, SHA-256
`90961ff95b0e19fba02403d263a55ef1cb39f713b3e9efcd41bff4816d21c2ba`, **334 entries**, no packed
`Cargo.lock`. Supersedes 0.2.32 (`046f0e44…79a9f5`, 195,672 B, 325 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's granite wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_granite`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.32: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.33)

> The granite wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a twenty-first conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 42 converts a placed
> `minecraft:granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_granite_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=granite-wall`; phases 30–41 and all earlier phases stay green in the
> same leg. Version 0.2.33.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 35 — the six-property mud brick wall pair — 0.2.34

**Slice.** The verbatim `## Next slice` of slice 34: the **mud brick wall pair**
(`reinforced_mud_brick_wall` → `minecraft:mud_brick_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–42,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name`, the shaped recipe's result id and the lang line
"Reinforced Mud Brick Wall" — is **`securitycraft:reinforced_mud_brick_wall`**,
distinct from the jar's separate cube `reinforced_mud_bricks`
("Reinforced Mud Bricks", the recipe ingredient). That is the id this slice carries and converts to/from
`minecraft:mud_brick_wall`.

**Gate first — no renderer gap.**
[`mud-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/mud-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/mud_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:mud_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
13 carried before this slice, 12 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, deepslate tile,
diorite, end stone-brick, granite, mossy cobblestone, mossy stone-brick, mud brick, …); next after mud brick in lang order is `reinforced_nether_brick_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-one pairs and `converted_properties` had no mud brick
arm. Forwarded `cargo test --offline`
([`mud-brick-wall-red.log`](../../_shared/evidence/securitycraft/mud-brick-wall-red.log)):
**109 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_mud_brick_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_mud_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_mud_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2679:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_mud_brick_wall")

---- runtime::tests::converting_a_mud_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_mud_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2694:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_mud_brick_wall"
 right: "securitycraft:reinforced_mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-second pair (and grew to 22 entries, the size discipline recorded after granite's E0308),
both mud brick wall ids were added to the `WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**111 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-second conversion pair
  in both directions and the fourteenth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:mud_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/mud_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both mud brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite and granite walls.
- **Harness**: `tools/e2e.sh` phase 43 — place
  `minecraft:mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 42's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=mud-brick-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.34** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.34)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`mud-brick-wall-inventory.log`) |
| Red | **109 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **111 passed**, 0 failed (`mud-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`mud-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`mud-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.34 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`mud-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`mud-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`mud-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-f4a62f6d0b9f built`, EXIT 0 (`mud-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–43) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-mud-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=mud-brick-wall` | **FAIL + `EXIT:1`** at phase 43 (`securitycraft-e2e/e2e-11cd443-selftest-mud-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 43 quoted from the default leg:

```
vanilla mud brick wall before: minecraft:mud_brick_wall / minecraft:mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
mud brick wall after the reinforcer: securitycraft:reinforced_mud_brick_wall / securitycraft:reinforced_mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-mud-brick-wall: a placed vanilla mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mud_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40 (deepslate tile wall),
phase 41 (diorite wall), phase 42 (granite wall) and every earlier phase stay green in the same leg. `SELFTEST=mud-brick-wall`
inverts `north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot
leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing
phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg. Neither in-game leg flaked: both reached phase 43 on their first run.

**Recorded evidence tidy (not a gameplay result).** The same duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to `slot-default-capture-10.log`)
was again present; it was renamed to `slot-default-capture-11.log`, following slices 23–34.
The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_mud_brick_wall` block/item → `minecraft:mud_brick_wall` conversion | **tested** — phase 43 (in-game at `11cd443`), inverted by `SELFTEST=mud-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 43: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla mud brick wall) | **unit test** `a_mud_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `mud-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.34**, **201,800 B**, SHA-256
`18e6c6d076b950bf2a08107fa1e04b1b8d4d61573eab10d332a8d28abf886c93`, **343 entries**, no packed
`Cargo.lock`. Supersedes 0.2.33 (`90961ff9…21c2ba`, 198,706 B, 334 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's mud brick wall recipe is not carried**, exactly as for the other walls: it
   needs `securitycraft:reinforced_mud_bricks`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.33: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.34)

> The mud brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a twenty-second conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 43 converts a placed
> `minecraft:mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_mud_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=mud-brick-wall`; phases 30–42 and all earlier phases stay green in the
> same leg. Version 0.2.34.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **nether brick wall pair** (`reinforced_nether_brick_wall` →
`minecraft:nether_brick_wall`), the next remaining jar wall in the jar's lang/alphabetical wall
order (…, mud brick (carried, phase 43), **nether brick**, polished blackstone brick, …) and
the same gap line *"the whole reinforced-block family"* (11 jar walls remain after this slice;
verified from the jar during this slice's walk: lang-order remaining walls are
reinforced_nether_brick_wall, reinforced_polished_blackstone_brick_wall,
reinforced_polished_blackstone_wall, reinforced_polished_deepslate_wall,
reinforced_polished_tuff_wall, reinforced_prismarine_wall,
reinforced_red_nether_brick_wall, reinforced_red_sandstone_wall,
reinforced_sandstone_wall, reinforced_tuff_brick_wall, reinforced_tuff_wall).
Tier **deep**, same conversion shape; no renderer, block entity or hook kind expected. Gate first: inventory the jar's
nether brick wall meshes (leaf parents into the carried `template_reinforced_wall_*` chain),
confirm zero `builtin/entity` and the 26.3 six-property schema (324 states), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 43's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=nether-brick-wall` must invert `north` and end `EXIT:1`. The mud brick
wall phase 43 and the earlier pairs must stay green in the same leg.

## Slice 36 — the six-property nether brick wall pair — 0.2.35

**Slice.** The verbatim `## Next slice` of slice 35: the **nether brick wall pair**
(`reinforced_nether_brick_wall` → `minecraft:nether_brick_wall`), the next remaining jar
wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–43,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Respawn note.** This slice was first taken by a predecessor cancelled by the provider. Its
mesh inventory and its two TDD tests were on disk and were **adopted only after re-verification**
here: the seven jar files re-hashed byte-identical to its inventory log, and its red log was
truncated mid-compile (no verdict), so the red run was repeated in full before any implementation
(the complete log replaces the truncated one at the same path).

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/
loot filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id and the
lang line "Reinforced Nether Brick Wall" — is **`securitycraft:reinforced_nether_brick_wall`**,
distinct from the jar's separate cube `reinforced_nether_bricks`
("Reinforced Nether Bricks", the recipe ingredient). That is the id this slice carries and converts to/from
`minecraft:nether_brick_wall`.

**Gate first — no renderer gap.**
[`nether-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/nether-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/nether_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:nether_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no missing
parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
14 carried before this slice, 11 remaining, in the jar's lang/alphabetical wall order
(andesite, blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, deepslate tile,
diorite, end stone-brick, granite, mossy cobblestone, mossy stone-brick, mud brick, nether brick, …); next after nether brick in lang order is `reinforced_polished_blackstone_brick_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` (by the
cancelled predecessor, adopted here) while `converted_block`'s table still held twenty-two pairs and
`converted_properties` had no nether brick arm. Forwarded `cargo test --offline`
([`nether-brick-wall-red.log`](../../_shared/evidence/securitycraft/nether-brick-wall-red.log)):
**111 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_nether_brick_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_nether_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_nether_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:2728:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_nether_brick_wall")

---- runtime::tests::converting_a_nether_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_nether_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:2743:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_nether_brick_wall"
 right: "securitycraft:reinforced_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-third pair (and grew to 23 entries, the size discipline recorded after granite's E0308),
both nether brick wall ids were added to the `WALL_PROPERTIES` arm, and the item and both wall ids were bound in `Hooks::register`.
**113 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-third conversion pair
  in both directions and the fifteenth wall set copying all six properties in canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:nether_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/nether_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both nether brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite and mud brick walls.
- **Harness**: `tools/e2e.sh` phase 44 — place
  `minecraft:nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 43's cell, see
  below), close any menu, convert with the carried reinforcer, assert the reinforced id and all six
  values from parsed `ctl block`; `SELFTEST=nether-brick-wall` inverts `north` and ends
  `EXIT:1` (below).
- **Version**: bumped to **0.2.35** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.35)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`nether-brick-wall-inventory.log`) |
| Red | **111 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **113 passed**, 0 failed (`nether-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`nether-brick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`nether-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.35 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`nether-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`nether-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`nether-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-d3edede86932 built`, EXIT 0 (`nether-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–44) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-nether-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=nether-brick-wall` | **FAIL + `EXIT:1`** at phase 44 (`securitycraft-e2e/e2e-11cd443-selftest-nether-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 44 quoted from the default leg:

```
vanilla nether brick wall before: minecraft:nether_brick_wall / minecraft:nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
nether brick wall after the reinforcer: securitycraft:reinforced_nether_brick_wall / securitycraft:reinforced_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-nether-brick-wall: a placed vanilla nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_nether_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`, `west=none`)
are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase 31 (mossy
cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall), phase 34
(end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37 (brick wall),
phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40 (deepslate tile wall),
phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick wall) and every earlier phase stay green in the same leg. `SELFTEST=nether-brick-wall`
inverts `north` and fails exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot
leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing
phase-18 disguise screenshot assertion is unchanged and green in the same PASS leg. Neither in-game leg flaked: both reached phase 44 on their first run.

**Recorded evidence tidy (not a gameplay result).** The same duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to `slot-default-capture-10.log`
and `slot-default-capture-11.log`) was again present; it was renamed to `slot-default-capture-12.log`,
following slices 23–35. The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_nether_brick_wall` block/item → `minecraft:nether_brick_wall` conversion | **tested** — phase 44 (in-game at `11cd443`), inverted by `SELFTEST=nether-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 44: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla nether brick wall) | **unit test** `a_nether_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `nether-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.35**, **204,985 B**, SHA-256
`c2c7247b0e6506b2b1f0b837fd96a311498562748cf304b1ef91006359908391`, **352 entries**, no packed
`Cargo.lock`. Supersedes 0.2.34 (`18e6c6d0…c93`, 201,800 B, 343 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's nether brick wall recipes are not carried**, exactly as for the other walls: they
   need `securitycraft:reinforced_nether_bricks`, the separate cube block (not yet carried);
   the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.34: simple reinforced blocks have
   no block entity, so upstream's save→set→load-back is approximated by a stash that is not saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.

### Changelog (0.2.35)

> The nether brick wall pair is carried and proven in game at pin `11cd443`: the jar's nine-way
> multipart blockstate, four leaf meshes, item model and loot table (zero `builtin/entity`,
> parents into the carried wall template chain), a twenty-third conversion pair copying all six wall
> properties in canonical order, and the tool-gated block-scoped tool part bound to both ids.
> Phase 44 converts a placed
> `minecraft:nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_nether_brick_wall` with all six values read from parsed `ctl block`,
> inverted by `SELFTEST=nether-brick-wall`; phases 30–43 and all earlier phases stay green in the
> same leg. Version 0.2.35.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished blackstone brick wall pair** (`reinforced_polished_blackstone_brick_wall` →
`minecraft:polished_blackstone_brick_wall`), the next remaining jar wall in the jar's lang/alphabetical wall
order (…, nether brick (carried, phase 44), **polished blackstone brick**, polished blackstone, …) and
the same gap line *"the whole reinforced-block family"* (10 jar walls remain after this slice;
verified from the jar during this slice's inventory walk: lang-order remaining walls are
reinforced_polished_blackstone_brick_wall, reinforced_polished_blackstone_wall,
reinforced_polished_deepslate_wall, reinforced_polished_tuff_wall,
reinforced_prismarine_wall, reinforced_red_nether_brick_wall,
reinforced_red_sandstone_wall, reinforced_sandstone_wall, reinforced_tuff_brick_wall,
reinforced_tuff_wall). Tier **deep**, same conversion shape; no renderer, block entity or hook kind expected. Gate first: inventory the jar's
polished blackstone brick wall meshes (leaf parents into the carried `template_reinforced_wall_*` chain),
confirm zero `builtin/entity` and the 26.3 six-property schema (324 states), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 44's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=polished-blackstone-brick-wall` must invert `north` and end `EXIT:1`. The nether brick
wall phase 44 and the earlier pairs must stay green in the same leg.

## Slice 37 — the six-property polished blackstone brick wall pair — 0.2.36

**Slice.** The verbatim `## Next slice` of slice 36: the **polished blackstone brick wall pair**
(`reinforced_polished_blackstone_brick_wall` → `minecraft:polished_blackstone_brick_wall`), the
next remaining jar wall in the jar's lang/alphabetical wall order, in the same conversion shape
as phases 30–44, gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins
`e59da909…` unchanged). Class **content**, tier **deep**; the delivered shape is unchanged (one
more conversion pair, static jar meshes, one pure property-copy rule, one block-scoped
tool-gated `use_item_on`) — no new block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id and the
lang line "Reinforced Polished Blackstone Brick Wall" — is
**`securitycraft:reinforced_polished_blackstone_brick_wall`**, distinct from the jar's separate
cube `reinforced_polished_blackstone_bricks` ("Reinforced Polished Blackstone Bricks", the
recipe ingredient). That is the id this slice carries and converts to/from
`minecraft:polished_blackstone_brick_wall`.

**Gate first — no renderer gap.**
[`polished-blackstone-brick-wall-inventory.log`](../../_shared/evidence/securitycraft/polished-blackstone-brick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every
leaf parents to the **already-carried** `template_reinforced_wall_*` chain /
`reinforced_wall_inventory` (`minecraft:block/polished_blackstone_bricks` texture, no new
texture/template); the prepared 26.3 `model-states.json` declares exactly
`east`/`north`/`south`/`up`/`waterlogged`/`west` for `minecraft:polished_blackstone_brick_wall`,
**324 states**, sides `low`/`none`/`tall`. No renderer, no missing parent → proceeded (no
`blocked(<symbol>)`). The same inventory walks the jar's 25 walls: 15 carried before this slice,
10 remaining, in the jar's lang/alphabetical wall order (… nether brick (carried, phase 44),
polished blackstone brick, polished blackstone, …); next after polished blackstone brick in
lang order is `reinforced_polished_blackstone_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-three pairs and `converted_properties` had no
polished blackstone brick arm. Forwarded `cargo test --offline`
([`polished-blackstone-brick-wall-red.log`](../../_shared/evidence/securitycraft/polished-blackstone-brick-wall-red.log)):
**113 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_polished_blackstone_brick_wall")`; six-property copy left the
bare id.

```
---- runtime::tests::a_polished_blackstone_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_polished_blackstone_brick_wall_pair_converts_both_ways' (200059) panicked at src/runtime.rs:2780:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_polished_blackstone_brick_wall")

---- runtime::tests::converting_a_polished_blackstone_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_polished_blackstone_brick_wall_copies_all_six_properties' (200097) panicked at src/runtime.rs:2795:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_polished_blackstone_brick_wall"
 right: "securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-fourth pair (and grew to 24 entries, the size discipline recorded after
granite's E0308), both polished blackstone brick wall ids were added to the `WALL_PROPERTIES`
arm, and the item and both wall ids were bound in `Hooks::register`.
**115 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-fourth
  conversion pair in both directions and the sixteenth wall set copying all six properties in
  canonical order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:polished_blackstone_brick_wall` template, hardness 2.0), lang line, creative-tab
  and pickaxe-tag entries. No new texture (the meshes use
  `minecraft:block/polished_blackstone_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both polished blackstone brick wall ids — the same
  tool-gated, block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy
  stone-brick, stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate,
  deepslate brick, deepslate tile, diorite, granite, mud brick and nether brick walls.
- **Harness**: `tools/e2e.sh` phase 45 — place
  `minecraft:polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 44's cell,
  see below), close any menu, convert with the carried reinforcer, assert the reinforced id and
  all six values from parsed `ctl block`; `SELFTEST=polished-blackstone-brick-wall` inverts
  `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.36** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.36)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`polished-blackstone-brick-wall-inventory.log`) |
| Red | **113 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **115 passed**, 0 failed (`polished-blackstone-brick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`polished-blackstone-brick-wall-lint.log`, copied to `sdk-clippy.log`; first attempt EXIT:1 on one fmt line join in the new test, fixed and re-run) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`polished-blackstone-brick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.36 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`polished-blackstone-brick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`polished-blackstone-brick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`polished-blackstone-brick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-7ad9ea37dc37 built`, EXIT 0 (`polished-blackstone-brick-wall-launcher-build.log`) |
| In-game PASS (phases 1–45) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-polished-blackstone-brick-wall-default.log`, copy in `repin-11cd443/`) after the reach-flake tidy below |
| `SELFTEST=polished-blackstone-brick-wall` | **FAIL + `EXIT:1`** at phase 45 (`securitycraft-e2e/e2e-11cd443-selftest-polished-blackstone-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 45 quoted from the default leg:

```
vanilla polished blackstone brick wall before: minecraft:polished_blackstone_brick_wall / minecraft:polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
polished blackstone brick wall after the reinforcer: securitycraft:reinforced_polished_blackstone_brick_wall / securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-polished-blackstone-brick-wall: a placed vanilla polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_blackstone_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall) and every earlier phase stay green in the same leg.
`SELFTEST=polished-blackstone-brick-wall` inverts `north` and fails exactly there: "expected
north NOT to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed
`ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot
assertion is unchanged and green in the same PASS leg.

**Recorded harness tidy (reach flake, not a gameplay change).** The default leg flaked four
times under the loaded slot table before passing, all in the pre-existing wall rigs (phases
30–31), never in the new phase 45: the teleport spot has no floor, so the falling player drifts
out of reach (`block … is 6.0/6.6 blocks away, out of reach (5.0)`) or loses face visibility
under load — the slice-25 flake shape. The four failed runs are preserved as
`polished-blackstone-brick-wall-default-flake{1,2,3,4}.log` in
`../_shared/evidence/securitycraft/` (flake 4 is the first fix attempt: a floor at wall-base
height raised the eye so the ray clipped the rig's above-wall stone). The final fix sets one
stone two blocks below each wall phase's teleport spot (phases 30–45; south-west diagonal of
the wall, so no wall connection changes), stopping the fall at wall-face eye height; no
assertion, state, or conversion changed. The canonical PASS/FAIL verdict logs are from the
tidied harness.

**Recorded evidence tidy (not a gameplay result).** The same duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-12.log`) was again present; it was renamed to
`slot-default-capture-13.log`, following slices 23–36. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_polished_blackstone_brick_wall` block/item → `minecraft:polished_blackstone_brick_wall` conversion | **tested** — phase 45 (in-game at `11cd443`), inverted by `SELFTEST=polished-blackstone-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 45: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla polished blackstone brick wall) | **unit test** `a_polished_blackstone_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `polished-blackstone-brick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.36**, **208,588 B**, SHA-256
`29f76c61158f0b2e7d5f1b36e4c7cc5682be557cc38aae5b89685df116450728`, **361 entries**, no packed
`Cargo.lock`. Supersedes 0.2.35 (`c2c7247b…8391`, 204,985 B, 352 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue. (The
harness floor tidy touches only `tools/e2e.sh`, which is not packed; the package sha above is
the twice-built artifact verified before the e2e legs.)

### Deviations recorded by this slice

1. **The jar's polished blackstone brick wall recipes are not carried**, exactly as for the other
   walls: they need `securitycraft:reinforced_polished_blackstone_bricks`, the separate cube
   block (not yet carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.35: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–45): one diagonal stone two
   blocks below the tp point, stopping the fall at wall-face eye height. Recorded above with
   its four flake logs; no gameplay assertion changed.

### Changelog (0.2.36)

> The polished blackstone brick wall pair is carried and proven in game at pin `11cd443`: the
> jar's nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-fourth conversion
> pair copying all six wall properties in canonical order, and the tool-gated block-scoped tool
> part bound to both ids. Phase 45 converts a placed
> `minecraft:polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_polished_blackstone_brick_wall` with all six values read from
> parsed `ctl block`, inverted by `SELFTEST=polished-blackstone-brick-wall`; phases 30–44 and
> all earlier phases stay green in the same leg. Version 0.2.36.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished blackstone wall pair** (`reinforced_polished_blackstone_wall` →
`minecraft:polished_blackstone_wall`), the next remaining jar wall in the jar's lang/alphabetical
wall order (…, polished blackstone brick (carried, phase 45), **polished blackstone**, polished
deepslate, …) and the same gap line *"the whole reinforced-block family"* (9 jar walls remain
after this slice; verified from the jar during this slice's inventory walk: lang-order remaining
walls are reinforced_polished_blackstone_wall, reinforced_polished_deepslate_wall,
reinforced_polished_tuff_wall, reinforced_prismarine_wall,
reinforced_red_nether_brick_wall, reinforced_red_sandstone_wall,
reinforced_sandstone_wall, reinforced_tuff_brick_wall, reinforced_tuff_wall). Tier **deep**,
same conversion shape; no renderer, block entity or hook kind expected. Gate first: inventory
the jar's polished blackstone wall meshes (leaf parents into the carried
`template_reinforced_wall_*` chain), confirm zero `builtin/entity` and the 26.3 six-property
schema (324 states), stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 45's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=polished-blackstone-wall` must invert `north` and end `EXIT:1`. The
polished blackstone brick wall phase 45 and the earlier pairs must stay green in the same leg.

## Slice 38 — the six-property polished blackstone wall pair — 0.2.37

**Slice.** The verbatim `## Next slice` of slice 37: the **polished blackstone wall pair**
(`reinforced_polished_blackstone_wall` → `minecraft:polished_blackstone_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–45,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_polished_blackstone`) and the lang line "Reinforced Polished Blackstone
Wall" — is **`securitycraft:reinforced_polished_blackstone_wall`**, distinct from the jar's separate
cubes `reinforced_polished_blackstone` (singular, "Reinforced Polished Blackstone", the recipe
ingredient, texture `minecraft:block/polished_blackstone`) and
`reinforced_polished_blackstone_bricks` (the brick cube carried as phase 45's ingredient). That is
the id this slice carries and converts to/from `minecraft:polished_blackstone_wall`.

**Gate first — no renderer gap.**
[`polished-blackstone-wall-inventory.log`](../../_shared/evidence/securitycraft/polished-blackstone-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded); **zero `builtin/entity`** (0 hits in 7 files); every leaf
parents to the **already-carried** `template_reinforced_wall_*` chain /
`reinforced_wall_inventory` (`minecraft:block/polished_blackstone` texture, no new
texture/template); the prepared 26.3 `model-states.json` declares exactly
`east`/`north`/`south`/`up`/`waterlogged`/`west` for `minecraft:polished_blackstone_wall`,
**324 states**, sides `low`/`none`/`tall`. No renderer, no missing parent → proceeded (no
`blocked(<symbol>)`). The same inventory walks the jar's 25 walls: 16 carried before this slice,
9 remaining, in the jar's lang/alphabetical wall order (… polished blackstone brick (carried,
phase 45), polished blackstone, polished deepslate, …); next after polished blackstone in lang
order is `reinforced_polished_deepslate_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-four pairs and `converted_properties` had no polished
blackstone arm. Forwarded `cargo test --offline`
([`polished-blackstone-wall-red.log`](../../_shared/evidence/securitycraft/polished-blackstone-wall-red.log)):
**115 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_polished_blackstone_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_polished_blackstone_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_polished_blackstone_wall_pair_converts_both_ways' panicked at src/runtime.rs:2833:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_polished_blackstone_wall")

---- runtime::tests::converting_a_polished_blackstone_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_polished_blackstone_wall_copies_all_six_properties' panicked at src/runtime.rs:2848:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_polished_blackstone_wall"
 right: "securitycraft:reinforced_polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-fifth pair (and grew to 25 entries, the size discipline recorded after
granite's E0308), both polished blackstone wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**117 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-fifth conversion
  pair in both directions and the seventeenth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:polished_blackstone_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/polished_blackstone`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both polished blackstone wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite, mud brick, nether brick and polished blackstone brick walls.
- **Harness**: `tools/e2e.sh` phase 46 — place
  `minecraft:polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 45's cell and
  its diagonal-stone floor lines, see below), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=polished-blackstone-wall` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.37** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.37)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`polished-blackstone-wall-inventory.log`) |
| Red | **115 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **117 passed**, 0 failed (`polished-blackstone-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`polished-blackstone-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`polished-blackstone-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.37 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`polished-blackstone-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`polished-blackstone-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`polished-blackstone-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-9aebc973aef5 built`, EXIT 0 (`polished-blackstone-wall-launcher-build.log`) |
| In-game PASS (phases 1–46) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-polished-blackstone-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=polished-blackstone-wall` | **FAIL + `EXIT:1`** at phase 46 (`securitycraft-e2e/e2e-11cd443-selftest-polished-blackstone-wall.log`, copy in `repin-11cd443/`; first attempt flaked at phase 11b, preserved below) |

Phase 46 quoted from the default leg:

```
vanilla polished blackstone wall before: minecraft:polished_blackstone_wall / minecraft:polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
polished blackstone wall after the reinforcer: securitycraft:reinforced_polished_blackstone_wall / securitycraft:reinforced_polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-polished-blackstone-wall: a placed vanilla polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_blackstone_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall) and every earlier
phase stay green in the same leg. `SELFTEST=polished-blackstone-wall` inverts `north` and fails
exactly there: "expected north NOT to be copied", `EXIT:1`. No new screenshot leg for this pair:
the claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise
screenshot assertion is unchanged and green in the same PASS leg.

**Recorded flakes and interruptions (none hidden, no gameplay change).** (1) The first default-leg
invocation was aborted by a server restart before the harness wrote its canonical log (the slot
capture was 0 bytes, no SecurityCraft process survived); the leg was re-run from that point and
passed as above. (2) The first `SELFTEST=polished-blackstone-wall` attempt failed at the
pre-existing phase 11b rig ("the installed module vanished with a level-side removal", the R9
intermittent recorded below), never reaching phase 46; that attempt is preserved as
`polished-blackstone-wall-selftest-flake1.log` in `../_shared/evidence/securitycraft/`
(sha256 `777f87092bd746ec3ca9f38eaf24f3fe7941cc0a911fc4f5e9323d66ed7b108d`) and the leg was re-run
to the canonical phase-46 `EXIT:1` above. Neither interruption touches the new pair: the default
leg converted at phase 46 on its first completed run.

**Recorded evidence tidy (not a gameplay result).** The same duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-13.log`) was again present; it was renamed to
`slot-default-capture-14.log`, following slices 23–37. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_polished_blackstone_wall` block/item → `minecraft:polished_blackstone_wall` conversion | **tested** — phase 46 (in-game at `11cd443`), inverted by `SELFTEST=polished-blackstone-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 46: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla polished blackstone wall) | **unit test** `a_polished_blackstone_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `polished-blackstone-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.37**, **211,885 B**, SHA-256
`470bda7e9ca006887364b9f29cdef2e84e81455916fdebdd22564439ce656b40`, **370 entries**, no packed
`Cargo.lock`. Supersedes 0.2.36 (`29f76c61…0728`, 208,588 B, 361 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's polished blackstone wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_polished_blackstone`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.36: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–46): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 46); no gameplay assertion changed.

### Changelog (0.2.37)

> The polished blackstone wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-fifth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 46 converts a placed
> `minecraft:polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_polished_blackstone_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=polished-blackstone-wall`; phases 30–45 and all earlier
> phases stay green in the same leg. Version 0.2.37.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished deepslate wall pair** (`reinforced_polished_deepslate_wall` →
`minecraft:polished_deepslate_wall`), the next remaining jar wall in the jar's lang/alphabetical
wall order (…, polished blackstone (carried, phase 46), **polished deepslate**, polished tuff, …)
and the same gap line *"the whole reinforced-block family"* (8 jar walls remain after this slice;
verified from the jar during this slice's inventory walk: lang-order remaining walls are
reinforced_polished_deepslate_wall, reinforced_polished_tuff_wall,
reinforced_prismarine_wall, reinforced_red_nether_brick_wall,
reinforced_red_sandstone_wall, reinforced_sandstone_wall, reinforced_tuff_brick_wall,
reinforced_tuff_wall). Tier **deep**, same conversion shape; no renderer, block entity or hook
kind expected. Gate first: inventory the jar's polished deepslate wall meshes (leaf parents into
the carried `template_reinforced_wall_*` chain), confirm zero `builtin/entity` and the 26.3
six-property schema (324 states), stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 46's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=polished-deepslate-wall` must invert `north` and end `EXIT:1`. The
polished blackstone wall phase 46 and the earlier pairs must stay green in the same leg.

## Slice 39 — the six-property polished deepslate wall pair — 0.2.38

**Slice.** The verbatim `## Next slice` of slice 38: the **polished deepslate wall pair**
(`reinforced_polished_deepslate_wall` → `minecraft:polished_deepslate_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–46,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_polished_deepslate`) and the lang line "Reinforced Polished Deepslate
Wall" — is **`securitycraft:reinforced_polished_deepslate_wall`**, distinct from the jar's separate
cube `reinforced_polished_deepslate` (singular, "Reinforced Polished Deepslate", the recipe
ingredient, texture `minecraft:block/polished_deepslate`). That is the id this slice carries and
converts to/from `minecraft:polished_deepslate_wall`. Cube-vs-wall disambiguation is in the
inventory log (cube blockstate/model/loot present with the singular id).

**Gate first — no renderer gap.**
[`polished-deepslate-wall-inventory.log`](../../_shared/evidence/securitycraft/polished-deepslate-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `5c511170…`, post `66caadc4…`, side
`3458af67…`, side_tall `9eda0d9b…`, inventory/item `c2003275…`, loot `e4c78075…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/polished_deepslate` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:polished_deepslate_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
17 carried before this slice, 8 remaining, in the jar's lang/alphabetical wall order (… polished
blackstone (carried, phase 46), polished deepslate, polished tuff, …); next after polished
deepslate in lang order is `reinforced_polished_tuff_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-five pairs and `converted_properties` had no polished
deepslate arm. Forwarded `cargo test --offline`
([`polished-deepslate-wall-red.log`](../../_shared/evidence/securitycraft/polished-deepslate-wall-red.log)):
**117 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_polished_deepslate_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_polished_deepslate_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_polished_deepslate_wall_pair_converts_both_ways' panicked at src/runtime.rs:2885:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_polished_deepslate_wall")

---- runtime::tests::converting_a_polished_deepslate_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_polished_deepslate_wall_copies_all_six_properties' panicked at src/runtime.rs:2900:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_polished_deepslate_wall"
 right: "securitycraft:reinforced_polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-sixth pair (and grew to 26 entries, the size discipline recorded after
granite's E0308), both polished deepslate wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**119 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-sixth conversion
  pair in both directions and the eighteenth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:polished_deepslate_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/polished_deepslate`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both polished deepslate wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite, mud brick, nether brick, polished blackstone brick and
  polished blackstone walls.
- **Harness**: `tools/e2e.sh` phase 47 — place
  `minecraft:polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 46's cell and
  its diagonal-stone floor lines, see below), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=polished-deepslate-wall` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.38** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.38)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`polished-deepslate-wall-inventory.log`) |
| Red | **117 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **119 passed**, 0 failed (`polished-deepslate-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`polished-deepslate-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`polished-deepslate-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.38 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`polished-deepslate-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`polished-deepslate-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`polished-deepslate-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-6105d1f96756 built`, EXIT 0 (`polished-deepslate-wall-launcher-build.log`) |
| In-game PASS (phases 1–47) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-polished-deepslate-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=polished-deepslate-wall` | **FAIL + `EXIT:1`** at phase 47 (`securitycraft-e2e/e2e-11cd443-selftest-polished-deepslate-wall.log`, copy in `repin-11cd443/`) |

Phase 47 quoted from the default leg:

```
vanilla polished deepslate wall before: minecraft:polished_deepslate_wall / minecraft:polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
polished deepslate wall after the reinforcer: securitycraft:reinforced_polished_deepslate_wall / securitycraft:reinforced_polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-polished-deepslate-wall: a placed vanilla polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_deepslate_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall) and every earlier phase stay green in the same leg.
`SELFTEST=polished-deepslate-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg.

**Recorded harness correction (not a gameplay result).** The first default-leg invocation used
the script path `tools/e2e.sh` from the campaign root and ended `EXIT:127` before a game
launched; it was re-run with `ports/securitycraft/tools/e2e.sh` through the same slot lease
(`BUILD_LOCAL=1`, launcher-game env) and passed as above. No assertion, state or conversion
changed; `tools/e2e.sh` is not packed (package sha unchanged by the retry).

**Recorded evidence tidy (not a gameplay result).** The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log`) was again present; it was renamed to
`slot-default-capture-15.log`, following slices 23–38. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_polished_deepslate_wall` block/item → `minecraft:polished_deepslate_wall` conversion | **tested** — phase 47 (in-game at `11cd443`), inverted by `SELFTEST=polished-deepslate-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 47: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla polished deepslate wall) | **unit test** `a_polished_deepslate_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `polished-deepslate-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.38**, **215,153 B**, SHA-256
`88aef5cb0e9ff910cd6dbeb618f4a50d3da1c2d55a903799816b5e9c50a15ed5`, **379 entries**, no packed
`Cargo.lock`. Supersedes 0.2.37 (`470bda7e…656b40`, 211,885 B, 370 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's polished deepslate wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_polished_deepslate`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.37: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–47): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 47); no gameplay assertion changed.

### Changelog (0.2.38)

> The polished deepslate wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-sixth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 47 converts a placed
> `minecraft:polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_polished_deepslate_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=polished-deepslate-wall`; phases 30–46 and all earlier
> phases stay green in the same leg. Version 0.2.38.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished tuff wall pair** (`reinforced_polished_tuff_wall` →
`minecraft:polished_tuff_wall`), the next remaining jar wall in the jar's lang/alphabetical wall
order (…, polished deepslate (carried, phase 47), **polished tuff**, prismarine, …) and the same
gap line *"the whole reinforced-block family"* (7 jar walls remain after this slice; verified
from the jar during this slice's inventory walk: lang-order remaining walls are
reinforced_polished_tuff_wall, reinforced_prismarine_wall, reinforced_red_nether_brick_wall,
reinforced_red_sandstone_wall, reinforced_sandstone_wall, reinforced_tuff_brick_wall,
reinforced_tuff_wall). Tier **deep**, same conversion shape; no renderer, block entity or hook
kind expected. Gate first: inventory the jar's polished tuff wall meshes (leaf parents into the
carried `template_reinforced_wall_*` chain), confirm zero `builtin/entity` and the 26.3
six-property schema (324 states), stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 47's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=polished-tuff-wall` must invert `north` and end `EXIT:1`. The
polished deepslate wall phase 47 and the earlier pairs must stay green in the same leg.

## Slice 40 — the six-property polished tuff wall pair — 0.2.39

**Slice.** The verbatim `## Next slice` of slice 39: the **polished tuff wall pair**
(`reinforced_polished_tuff_wall` → `minecraft:polished_tuff_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–47,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_polished_tuff`) and the lang line "Reinforced Polished Tuff
Wall" — is **`securitycraft:reinforced_polished_tuff_wall`**, distinct from the jar's separate
cube `reinforced_polished_tuff` (singular, "Reinforced Polished Tuff", the recipe
ingredient, texture `minecraft:block/polished_tuff`). That is the id this slice carries and
converts to/from `minecraft:polished_tuff_wall`. Cube-vs-wall disambiguation is in the
inventory log (cube blockstate/model/loot present with the singular id).

**Gate first — no renderer gap.**
[`polished-tuff-wall-inventory.log`](../../_shared/evidence/securitycraft/polished-tuff-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `f072ea22…`, post `bda1c2b8…`, side
`a505667b…`, side_tall `4b446b7c…`, inventory/item `61d92e4c…`, loot `cdb40086…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/polished_tuff` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:polished_tuff_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
18 carried before this slice, 7 remaining, in the jar's lang/alphabetical wall order (… polished
deepslate (carried, phase 47), polished tuff, prismarine, …); next after polished
tuff in lang order is `reinforced_prismarine_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-six pairs and `converted_properties` had no polished
tuff arm. Forwarded `cargo test --offline`
([`polished-tuff-wall-red.log`](../../_shared/evidence/securitycraft/polished-tuff-wall-red.log)):
**119 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_polished_tuff_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_polished_tuff_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_polished_tuff_wall_pair_converts_both_ways' panicked at src/runtime.rs:2935:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_polished_tuff_wall")

---- runtime::tests::converting_a_polished_tuff_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_polished_tuff_wall_copies_all_six_properties' panicked at src/runtime.rs:2950:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_polished_tuff_wall"
 right: "securitycraft:reinforced_polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-seventh pair (and grew to 27 entries, the size discipline recorded after
granite's E0308), both polished tuff wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**121 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-seventh conversion
  pair in both directions and the nineteenth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:polished_tuff_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/polished_tuff`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both polished tuff wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite, mud brick, nether brick, polished blackstone brick,
  polished blackstone and polished deepslate walls.
- **Harness**: `tools/e2e.sh` phase 48 — place
  `minecraft:polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 47's cell and
  its diagonal-stone floor lines, see below), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=polished-tuff-wall` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.39** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.39)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`polished-tuff-wall-inventory.log`) |
| Red | **119 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **121 passed**, 0 failed (`polished-tuff-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`polished-tuff-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`polished-tuff-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.39 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`polished-tuff-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`polished-tuff-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`polished-tuff-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-ead0fece0cb9 built`, EXIT 0 (`polished-tuff-wall-launcher-build.log`) |
| In-game PASS (phases 1–48) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-polished-tuff-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=polished-tuff-wall` | **FAIL + `EXIT:1`** at phase 48 (`securitycraft-e2e/e2e-11cd443-selftest-polished-tuff-wall.log`, copy in `repin-11cd443/`) |

Phase 48 quoted from the default leg:

```
vanilla polished tuff wall before: minecraft:polished_tuff_wall / minecraft:polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
polished tuff wall after the reinforcer: securitycraft:reinforced_polished_tuff_wall / securitycraft:reinforced_polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-polished-tuff-wall: a placed vanilla polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_tuff_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall) and every earlier phase stay green
in the same leg.
`SELFTEST=polished-tuff-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg.

**Recorded evidence tidy (not a gameplay result).** The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log`) was again present; it was renamed to
`slot-default-capture-16.log`, following slices 23–39. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_polished_tuff_wall` block/item → `minecraft:polished_tuff_wall` conversion | **tested** — phase 48 (in-game at `11cd443`), inverted by `SELFTEST=polished-tuff-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 48: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla polished tuff wall) | **unit test** `a_polished_tuff_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `polished-tuff-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.39**, **218,352 B**, SHA-256
`63e32175e2c90c8a383d2ef5b2b121029879441164a059dded36d5ac8ef464a6`, **388 entries**, no packed
`Cargo.lock`. Supersedes 0.2.38 (`88aef5cb…15ed5`, 215,153 B, 379 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's polished tuff wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_polished_tuff`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.38: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–48): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 48); no gameplay assertion changed.

### Changelog (0.2.39)

> The polished tuff wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-seventh conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 48 converts a placed
> `minecraft:polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_polished_tuff_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=polished-tuff-wall`; phases 30–47 and all earlier
> phases stay green in the same leg. Version 0.2.39.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **prismarine wall pair** (`reinforced_prismarine_wall` →
`minecraft:prismarine_wall`), the next remaining jar wall in the jar's lang/alphabetical wall
order (…, polished tuff (carried, phase 48), **prismarine**, red nether brick, …) and the same
gap line *"the whole reinforced-block family"* (6 jar walls remain after this slice; verified
from the jar during this slice's inventory walk: lang-order remaining walls are
reinforced_prismarine_wall, reinforced_red_nether_brick_wall,
reinforced_red_sandstone_wall, reinforced_sandstone_wall, reinforced_tuff_brick_wall,
reinforced_tuff_wall). Tier **deep**, same conversion shape; no renderer, block entity or hook
kind expected. Gate first: inventory the jar's prismarine wall meshes (leaf parents into the
carried `template_reinforced_wall_*` chain), confirm zero `builtin/entity` and the 26.3
six-property schema (324 states), stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 48's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=prismarine-wall` must invert `north` and end `EXIT:1`. The
polished tuff wall phase 48 and the earlier pairs must stay green in the same leg.

## Slice 41 — the six-property prismarine wall pair — 0.2.40

**Slice.** The verbatim `## Next slice` of slice 40: the **prismarine wall pair**
(`reinforced_prismarine_wall` → `minecraft:prismarine_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–48,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_prismarine`) and the lang line "Reinforced Prismarine
Wall" — is **`securitycraft:reinforced_prismarine_wall`**, distinct from the jar's separate
cube `reinforced_prismarine` (singular, "Reinforced Prismarine", the recipe
ingredient). That is the id this slice carries and
converts to/from `minecraft:prismarine_wall`. Cube-vs-wall disambiguation is in the
inventory log (cube blockstate/model/loot present with the singular id).

**Gate first — no renderer gap.**
[`prismarine-wall-inventory.log`](../../_shared/evidence/securitycraft/prismarine-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `daa39336…`, post `f4f0aca4…`, side
`a60cd5e4…`, side_tall `9b221699…`, inventory/item `a9c6632d…`, loot `bb6ec575…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/prismarine` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:prismarine_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
19 carried before this slice, 6 remaining, in the jar's lang/alphabetical wall order (… polished
tuff (carried, phase 48), prismarine, red nether brick, …); next after prismarine
in lang order is `reinforced_red_nether_brick_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-seven pairs and `converted_properties` had no prismarine
arm. Forwarded `cargo test --offline`
([`prismarine-wall-red.log`](../../_shared/evidence/securitycraft/prismarine-wall-red.log)):
**121 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_prismarine_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_prismarine_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_prismarine_wall_pair_converts_both_ways' panicked at src/runtime.rs:2987:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_prismarine_wall")

---- runtime::tests::converting_a_prismarine_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_prismarine_wall_copies_all_six_properties' panicked at src/runtime.rs:3002:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_prismarine_wall"
 right: "securitycraft:reinforced_prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-eighth pair (and grew to 28 entries, the size discipline recorded after
granite's E0308), both prismarine wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**123 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-eighth conversion
  pair in both directions and the twentieth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:prismarine_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/prismarine`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both prismarine wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite, mud brick, nether brick, polished blackstone brick,
  polished blackstone, polished deepslate and polished tuff walls.
- **Harness**: `tools/e2e.sh` phase 49 — place
  `minecraft:prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 48's cell and
  its diagonal-stone floor lines, see below), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=prismarine-wall` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.40** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.40)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`prismarine-wall-inventory.log`) |
| Red | **121 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **123 passed**, 0 failed (`prismarine-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`prismarine-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`prismarine-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.40 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`prismarine-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`prismarine-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`prismarine-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-64a72b7054a0 built`, EXIT 0 (`prismarine-wall-launcher-build.log`) |
| In-game PASS (phases 1–49) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-prismarine-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=prismarine-wall` | **FAIL + `EXIT:1`** at phase 49 (`securitycraft-e2e/e2e-11cd443-selftest-prismarine-wall.log`, copy in `repin-11cd443/`) |

Phase 49 quoted from the default leg:

```
vanilla prismarine wall before: minecraft:prismarine_wall / minecraft:prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
prismarine wall after the reinforcer: securitycraft:reinforced_prismarine_wall / securitycraft:reinforced_prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-prismarine-wall: a placed vanilla prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_prismarine_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall) and every earlier phase stay green
in the same leg.
`SELFTEST=prismarine-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg.

**Recorded flakes/tidies (not gameplay results).** The first default-leg attempt stopped at
phase 26 ("the log did not convert", the reinforcer reply reporting the block out of reach —
`prismarine-wall-e2e-default-slot.log` was overwritten by the retry, so the attempt survives
only in this note); no source or package byte changed before the identical retry, which passed
phases 1–49. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log`) was again present; it was renamed to
`slot-default-capture-17.log`, following slices 23–40. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_prismarine_wall` block/item → `minecraft:prismarine_wall` conversion | **tested** — phase 49 (in-game at `11cd443`), inverted by `SELFTEST=prismarine-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 49: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla prismarine wall) | **unit test** `a_prismarine_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `prismarine-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.40**, **221,471 B**, SHA-256
`1652896fa6024565d0dbea52b8fa06b67620473d644db64bcae91b4257fdabee`, **397 entries**, no packed
`Cargo.lock`. Supersedes 0.2.39 (`63e32175…464a6`, 218,352 B, 388 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's prismarine wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_prismarine`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.39: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–49): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 49); no gameplay assertion changed.

### Changelog (0.2.40)

> The prismarine wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-eighth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 49 converts a placed
> `minecraft:prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_prismarine_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=prismarine-wall`; phases 30–48 and all earlier
> phases stay green in the same leg. Version 0.2.40.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices


## Slice 42 — the six-property red nether brick wall pair — 0.2.41

**Slice.** The verbatim `## Next slice` of slice 41: the **red nether brick wall pair**
(`reinforced_red_nether_brick_wall` → `minecraft:red_nether_brick_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–49,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_red_nether_bricks`) and the lang line "Reinforced Red Nether Brick
Wall" — is **`securitycraft:reinforced_red_nether_brick_wall`**, distinct from the jar's separate
cube `reinforced_red_nether_bricks` (plural, "Reinforced Red Nether Bricks", the recipe
ingredient; there is no singular `reinforced_red_nether_brick` cube). That is the id this slice carries and
converts to/from `minecraft:red_nether_brick_wall`. Cube-vs-wall disambiguation is in the
inventory log (the plural cube's blockstate/model/loot present with the plural id).

**Gate first — no renderer gap.**
[`rednetherbrick-wall-inventory.log`](../../_shared/evidence/securitycraft/rednetherbrick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `4f78ca85…`, post `1c90d405…`, side
`324815ca…`, side_tall `e6a047e7…`, inventory/item `5dfd6699…`, loot `a21abd6a…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/red_nether_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:red_nether_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
20 carried before this slice, 5 remaining, in the jar's lang/alphabetical wall order (… prismarine
(carried, phase 49), red nether brick, red sandstone, …); next after red nether brick
in lang order is `reinforced_red_sandstone_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-eight pairs and `converted_properties` had no red nether brick
arm. Forwarded `cargo test --offline`
([`rednetherbrick-wall-red.log`](../../_shared/evidence/securitycraft/rednetherbrick-wall-red.log)):
**123 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_red_nether_brick_wall")`; six-property copy left the bare id.

```
---- runtime::tests::a_red_nether_brick_wall_pair_converts_both_ways stdout ----
thread 'runtime::tests::a_red_nether_brick_wall_pair_converts_both_ways' panicked at src/runtime.rs:3037:9:
assertion `left == right` failed
  left: None
 right: Some("securitycraft:reinforced_red_nether_brick_wall")

---- runtime::tests::converting_a_red_nether_brick_wall_copies_all_six_properties stdout ----
thread 'runtime::tests::converting_a_red_nether_brick_wall_copies_all_six_properties' panicked at src/runtime.rs:3052:9:
assertion `left == right` failed
  left: "securitycraft:reinforced_red_nether_brick_wall"
 right: "securitycraft:reinforced_red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
```

`PAIRS` gained the twenty-ninth pair (and grew to 29 entries), both red nether brick wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**125 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the twenty-ninth conversion
  pair in both directions and the twenty-first wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:red_nether_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/red_nether_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both red nether brick wall ids — the same tool-gated,
  block-scoped conversion proven for the cobblestone, mossy cobblestone, mossy stone-brick,
  stone-brick, end stone-brick, andesite, blackstone, brick, cobbled deepslate, deepslate brick,
  deepslate tile, diorite, granite, mud brick, nether brick, polished blackstone brick,
  polished blackstone, polished deepslate, polished tuff and prismarine walls.
- **Harness**: `tools/e2e.sh` phase 50 — place
  `minecraft:red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 49's cell and
  its diagonal-stone floor lines, see below), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=red-nether-brick-wall` inverts `north` and ends `EXIT:1` (below).
- **Version**: bumped to **0.2.41** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.41)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`rednetherbrick-wall-inventory.log`) |
| Red | **123 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **125 passed**, 0 failed (`rednetherbrick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`rednetherbrick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`rednetherbrick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.41 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`rednetherbrick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`rednetherbrick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`rednetherbrick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-127fd1344f35 built`, EXIT 0 (`rednetherbrick-wall-launcher-build.log`) |
| In-game PASS (phases 1–50) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-red-nether-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=red-nether-brick-wall` | **FAIL + `EXIT:1`** at phase 50 (`securitycraft-e2e/e2e-11cd443-selftest-red-nether-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 50 quoted from the default leg:

```
vanilla red nether brick wall before: minecraft:red_nether_brick_wall / minecraft:red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
red nether brick wall after the reinforcer: securitycraft:reinforced_red_nether_brick_wall / securitycraft:reinforced_red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-red-nether-brick-wall: a placed vanilla red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_red_nether_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall),
phase 49 (prismarine wall) and every earlier phase stay green
in the same leg.
`SELFTEST=red-nether-brick-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 50.

**Recorded flakes/tidies (not gameplay results).** None in the gameplay legs: the default leg
passed phases 1–50 on its first attempt and the selftest failed at its own assertion on its
first attempt. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log`) was again present; it was renamed to
`slot-default-capture-18.log`, following slices 23–41. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_red_nether_brick_wall` block/item → `minecraft:red_nether_brick_wall` conversion | **tested** — phase 50 (in-game at `11cd443`), inverted by `SELFTEST=red-nether-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 50: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla red nether brick wall) | **unit test** `a_red_nether_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `rednetherbrick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48, prismarine wall phase 49 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.41**, **224,727 B**, SHA-256
`d972e569bc7bcdfe19627eb3a10ff7b69e37eb6d01d39ec0ec28a692627936e8`, **406 entries**, no packed
`Cargo.lock`. Supersedes 0.2.40 (`1652896f…be`, 221,471 B, 397 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's red nether brick wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_red_nether_bricks`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.40: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–50): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 50); no gameplay assertion changed.

### Changelog (0.2.41)

> The red nether brick wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a twenty-ninth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 50 converts a placed
> `minecraft:red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_red_nether_brick_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=red-nether-brick-wall`; phases 30–49 and all earlier
> phases stay green in the same leg. Version 0.2.41.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices




## Slice 43 — the six-property red sandstone wall pair — 0.2.42

**Slice.** The verbatim `## Next slice` of slice 42: the **red sandstone wall pair**
(`reinforced_red_sandstone_wall` → `minecraft:red_sandstone_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–50,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_red_sandstone`) and the lang line "Reinforced Red Sandstone
Wall" — is **`securitycraft:reinforced_red_sandstone_wall`**, distinct from the jar's separate
cube `reinforced_red_sandstone` (the recipe ingredient; the cube id is the wall stem without
`_wall`, and there is no plural `reinforced_red_sandstones`). That is the id this slice carries and
converts to/from `minecraft:red_sandstone_wall`. Cube-versus-wall disambiguation is in the
inventory log (the cube's blockstate/model/loot present with the cube id).

**Gate first — no renderer gap.**
[`redsandstone-wall-inventory.log`](../../_shared/evidence/securitycraft/redsandstone-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `b196f5f1…`, post `3604a907…`, side
`276606e8…`, side_tall `26e5099a…`, inventory/item `2dc3170a…`, loot `07f3c4fe…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/red_sandstone` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:red_sandstone_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
21 carried before this slice, 4 remaining, in the jar's lang/alphabetical wall order (… red nether brick
(carried, phase 50), red sandstone, sandstone, tuff brick, tuff); next after red sandstone
in lang order is `reinforced_sandstone_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held twenty-nine pairs and `converted_properties` had no red sandstone
arm. Forwarded `cargo test --offline`
([`redsandstone-wall-red.log`](../../_shared/evidence/securitycraft/redsandstone-wall-red.log)):
**125 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_red_sandstone_wall")`; six-property copy left the bare id.

`PAIRS` gained the thirtieth pair (and grew to 30 entries), both red sandstone wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**127 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the thirtieth conversion
  pair in both directions and the twenty-second wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:red_sandstone_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/red_sandstone`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both red sandstone wall ids — the same tool-gated,
  block-scoped conversion proven for the earlier walls.
- **Harness**: `tools/e2e.sh` phase 51 — place
  `minecraft:red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 50's cell and
  its diagonal-stone floor lines), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=red-sandstone-wall` inverts `north` and ends `EXIT:1`.
- **Version**: bumped to **0.2.42** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.42)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`redsandstone-wall-inventory.log`) |
| Red | **125 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **127 passed**, 0 failed (`redsandstone-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`redsandstone-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`redsandstone-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.42 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`redsandstone-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`redsandstone-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`redsandstone-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-8c43fcdb7115 built`, EXIT 0 (`redsandstone-wall-launcher-build.log`) |
| In-game PASS (phases 1–51) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-red-sandstone-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=red-sandstone-wall` | **FAIL + `EXIT:1`** at phase 51 (`securitycraft-e2e/e2e-11cd443-selftest-red-sandstone-wall.log`, copy in `repin-11cd443/`) |

Phase 51 quoted from the default leg:

```
vanilla red sandstone wall before: minecraft:red_sandstone_wall / minecraft:red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
red sandstone wall after the reinforcer: securitycraft:reinforced_red_sandstone_wall / securitycraft:reinforced_red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-red-sandstone-wall: a placed vanilla red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_red_sandstone_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall),
phase 49 (prismarine wall), phase 50 (red nether brick wall) and every earlier phase stay green
in the same leg.
`SELFTEST=red-sandstone-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 51.

**Recorded flakes/tidies (not gameplay results).** None in the gameplay legs: the default leg
passed phases 1–51 on its first attempt and the selftest failed at its own assertion on its
first attempt. The launcher build needed retries for the machine-wide native-build lock
(other ports' `native-build` runs): two attempts exited 10 with "A native build or cache
cleanup is running", then a retrying lease succeeded (`redsandstone-wall-launcher-build.log`).
The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log` and the other captures) was again present; it was renamed to
`slot-default-capture-19.log`, following slices 23–42. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_red_sandstone_wall` block/item → `minecraft:red_sandstone_wall` conversion | **tested** — phase 51 (in-game at `11cd443`), inverted by `SELFTEST=red-sandstone-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 51: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla red sandstone wall) | **unit test** `a_red_sandstone_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `redsandstone-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48, prismarine wall phase 49, red nether brick wall phase 50 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.42**, **227,913 B**, SHA-256
`88878c6a9aa00d617c2ed896c1b01139bd0971cc3f93d64fe007f2c12198ac40`, **415 entries**, no packed
`Cargo.lock`. Supersedes 0.2.41 (`d972e569…e8`, 224,727 B, 406 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's red sandstone wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_red_sandstone`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.41: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–51): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 51); no gameplay assertion changed.

### Changelog (0.2.42)

> The red sandstone wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a thirtieth conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 51 converts a placed
> `minecraft:red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_red_sandstone_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=red-sandstone-wall`; phases 30–50 and all earlier
> phases stay green in the same leg. Version 0.2.42.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **sandstone wall pair** (`reinforced_sandstone_wall` →
`minecraft:sandstone_wall`), the next remaining jar wall in the jar's lang/alphabetical wall
order (…, red sandstone (carried, phase 51), **sandstone**, tuff brick, tuff) and the same
gap line *"the whole reinforced-block family"* (3 jar walls remain after this slice; verified
from the jar during this slice's inventory walk: lang-order remaining walls are
reinforced_sandstone_wall, reinforced_tuff_brick_wall, reinforced_tuff_wall). Tier **deep**, same conversion shape; no
renderer, block entity or hook kind expected. Gate first: inventory the jar's sandstone
wall meshes (leaf parents into the carried `template_reinforced_wall_*` chain), confirm
zero `builtin/entity` and the 26.3 six-property schema (324 states), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place
`minecraft:sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
with the same solid-neighbour rig (west open for a clickable face; reuse phase 51's cell, do not
recompute `+24` from the player's vantage — the slice-25 flake), convert with the carried
reinforcer after closing any menu, and assert the reinforced id and all six values from parsed
`ctl block`; a new `SELFTEST=sandstone-wall` must invert `north` and end `EXIT:1`. The
red sandstone wall phase 51 and the earlier pairs must stay green in the same leg.

## Slice 44 — the six-property sandstone wall pair — 0.2.43

**Slice.** The verbatim `## Next slice` of slice 43: the **sandstone wall pair**
(`reinforced_sandstone_wall` → `minecraft:sandstone_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–51,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_sandstone`) and the lang line "Reinforced Sandstone
Wall" — is **`securitycraft:reinforced_sandstone_wall`**, distinct from the jar's separate
cube `reinforced_sandstone` (the recipe ingredient; the cube id is the wall stem without
`_wall`, and there is no plural `reinforced_sandstones`). That is the id this slice carries and
converts to/from `minecraft:sandstone_wall`. Cube-versus-wall disambiguation is in the
inventory log (the cube's blockstate/model/loot present with the cube id).

**Gate first — no renderer gap.**
[`sandstone-wall-inventory.log`](../../_shared/evidence/securitycraft/sandstone-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `6a43cb6d…`, post `2deff516…`, side
`bd368364…`, side_tall `03ad11e3…`, inventory/item `daef1218…`, loot `3fd6c4fb…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/sandstone` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:sandstone_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
22 carried before this slice, 3 remaining, in the jar's lang/alphabetical wall order (… red sandstone
(carried, phase 51), sandstone, tuff brick, tuff); next after sandstone
in lang order is `reinforced_tuff_brick_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty pairs and `converted_properties` had no sandstone
arm. Forwarded `cargo test --offline`
([`sandstone-wall-red.log`](../../_shared/evidence/securitycraft/sandstone-wall-red.log)):
**127 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_sandstone_wall")`; six-property copy left the bare id.

`PAIRS` gained the thirty-first pair (and grew to 31 entries), both sandstone wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**129 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the thirty-first conversion
  pair in both directions and the twenty-third wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:sandstone_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/sandstone`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both sandstone wall ids — the same tool-gated,
  block-scoped conversion proven for the earlier walls.
- **Harness**: `tools/e2e.sh` phase 52 — place
  `minecraft:sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 51's cell and
  its diagonal-stone floor lines), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=sandstone-wall` inverts `north` and ends `EXIT:1`.
- **Version**: bumped to **0.2.43** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.43)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`sandstone-wall-inventory.log`) |
| Red | **127 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **129 passed**, 0 failed (`sandstone-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`sandstone-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`sandstone-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.43 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`sandstone-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`sandstone-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`sandstone-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-a78c9ad02a47 built`, EXIT 0 (`sandstone-wall-launcher-build.log`) |
| In-game PASS (phases 1–52) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-sandstone-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=sandstone-wall` | **FAIL + `EXIT:1`** at phase 52 (`securitycraft-e2e/e2e-11cd443-selftest-sandstone-wall.log`, copy in `repin-11cd443/`) |

Phase 52 quoted from the default leg:

```
vanilla sandstone wall before: minecraft:sandstone_wall / minecraft:sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
sandstone wall after the reinforcer: securitycraft:reinforced_sandstone_wall / securitycraft:reinforced_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-sandstone-wall: a placed vanilla sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_sandstone_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall),
phase 49 (prismarine wall), phase 50 (red nether brick wall), phase 51 (red sandstone wall) and every earlier phase stay green
in the same leg.
`SELFTEST=sandstone-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 52.

**Recorded flakes/tidies (not gameplay results).** None in the gameplay legs: the default leg
passed phases 1–52 on its first attempt and the selftest failed at its own assertion on its
first attempt. The launcher build's slot lease queued behind the machine's busy slots (14 waiters
ahead at one point) and then succeeded on its first leased attempt; the final launcher log records
no native-build lock collision. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log` and the other captures) was again present; it was renamed to
`slot-default-capture-20.log`, following slices 23–43. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_sandstone_wall` block/item → `minecraft:sandstone_wall` conversion | **tested** — phase 52 (in-game at `11cd443`), inverted by `SELFTEST=sandstone-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 52: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla sandstone wall) | **unit test** `a_sandstone_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `sandstone-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48, prismarine wall phase 49, red nether brick wall phase 50, red sandstone wall phase 51 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.43**, **230,924 B**, SHA-256
`6be6d2396edc34f3bbe65ec9cd4abe666afa9cee59b19e14543d354497083ccb`, **424 entries**, no packed
`Cargo.lock`. Supersedes 0.2.42 (`88878c6a…ac40`, 227,913 B, 415 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's sandstone wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_sandstone`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.42: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–52): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 52); no gameplay assertion changed.

### Changelog (0.2.43)

> The sandstone wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a thirty-first conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 52 converts a placed
> `minecraft:sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_sandstone_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=sandstone-wall`; phases 30–51 and all earlier
> phases stay green in the same leg. Version 0.2.43.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 45 — the six-property tuff brick wall pair — 0.2.44

**Slice.** The verbatim `## Next slice` of slice 44: the **tuff brick wall pair**
(`reinforced_tuff_brick_wall` → `minecraft:tuff_brick_wall`), the next remaining
jar wall in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–52,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_tuff_bricks`) and the lang line "Reinforced Tuff Brick
Wall" — is **`securitycraft:reinforced_tuff_brick_wall`**, distinct from the jar's separate
cube `reinforced_tuff_bricks` (plural bricks, "Reinforced Tuff Bricks", the recipe
ingredient; there is no singular `reinforced_tuff_brick` cube). That is the id this slice carries and
converts to/from `minecraft:tuff_brick_wall`. Cube-versus-wall disambiguation is in the
inventory log (the plural cube's blockstate/model/loot present with the plural id).

**Gate first — no renderer gap.**
[`tuffbrick-wall-inventory.log`](../../_shared/evidence/securitycraft/tuffbrick-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `e28bfb06…`, post `3e5de1b5…`, side
`f0e8be9a…`, side_tall `9b96e6c3…`, inventory/item `0e4ca46a…`, loot `ee311cba…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/tuff_bricks` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:tuff_brick_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
23 carried before this slice, 2 remaining, in the jar's lang/alphabetical wall order (… sandstone
(carried, phase 52), tuff brick, tuff); next after tuff brick
in lang order is `reinforced_tuff_wall`.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-one pairs and `converted_properties` had no tuff brick
arm. Forwarded `cargo test --offline`
([`tuffbrick-wall-red.log`](../../_shared/evidence/securitycraft/tuffbrick-wall-red.log)):
**129 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_tuff_brick_wall")`; six-property copy left the bare id.

`PAIRS` gained the thirty-second pair (and grew to 32 entries), both tuff brick wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**131 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the thirty-second conversion
  pair in both directions and the twenty-fourth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:tuff_brick_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/tuff_bricks`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both tuff brick wall ids — the same tool-gated,
  block-scoped conversion proven for the earlier walls.
- **Harness**: `tools/e2e.sh` phase 53 — place
  `minecraft:tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 52's cell and
  its diagonal-stone floor lines), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=tuff-brick-wall` inverts `north` and ends `EXIT:1`.
- **Version**: bumped to **0.2.44** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.44)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`tuffbrick-wall-inventory.log`) |
| Red | **129 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **131 passed**, 0 failed (`tuffbrick-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`tuffbrick-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`tuffbrick-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.44 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`tuffbrick-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`tuffbrick-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`tuffbrick-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-73a570f2d71a built`, EXIT 0 (`tuffbrick-wall-launcher-build.log`) |
| In-game PASS (phases 1–53) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-tuff-brick-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=tuff-brick-wall` | **FAIL + `EXIT:1`** at phase 53 (`securitycraft-e2e/e2e-11cd443-selftest-tuff-brick-wall.log`, copy in `repin-11cd443/`) |

Phase 53 quoted from the default leg:

```
vanilla tuff brick wall before: minecraft:tuff_brick_wall / minecraft:tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
tuff brick wall after the reinforcer: securitycraft:reinforced_tuff_brick_wall / securitycraft:reinforced_tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-tuff-brick-wall: a placed vanilla tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_tuff_brick_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall),
phase 49 (prismarine wall), phase 50 (red nether brick wall), phase 51 (red sandstone wall),
phase 52 (sandstone wall) and every earlier phase stay green
in the same leg.
`SELFTEST=tuff-brick-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 53.

**Recorded flakes/tidies (not gameplay results).** None in the gameplay legs: the default leg
passed phases 1–53 on its first attempt and the selftest failed at its own assertion on its
first attempt. The launcher build's slot lease queued behind the machine's busy slots and then
succeeded on its first leased attempt; the final launcher log records no native-build lock
collision. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log` and the other captures) was again present; it was renamed to
`slot-default-capture-21.log`, following slices 23–44. The canonical PASS/FAIL verdict logs are
untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_tuff_brick_wall` block/item → `minecraft:tuff_brick_wall` conversion | **tested** — phase 53 (in-game at `11cd443`), inverted by `SELFTEST=tuff-brick-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 53: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla tuff brick wall) | **unit test** `a_tuff_brick_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `tuffbrick-wall-inventory.log` |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48, prismarine wall phase 49, red nether brick wall phase 50, red sandstone wall phase 51, sandstone wall phase 52 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.44**, **234,014 B**, SHA-256
`8e1fb7d4c8a6476ce7c2cb577841a18f45068b35974c262c2dbe986616cbb29a`, **433 entries**, no packed
`Cargo.lock`. Supersedes 0.2.43 (`6be6d239…ccb`, 230,924 B, 424 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's tuff brick wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_tuff_bricks`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.43: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–53): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 53); no gameplay assertion changed.

### Changelog (0.2.44)

> The tuff brick wall pair is carried and proven in game at pin `11cd443`: the jar's
> nine-way multipart blockstate, four leaf meshes, item model and loot table (zero
> `builtin/entity`, parents into the carried wall template chain), a thirty-second conversion pair
> copying all six wall properties in canonical order, and the tool-gated block-scoped tool part
> bound to both ids. Phase 53 converts a placed
> `minecraft:tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_tuff_brick_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=tuff-brick-wall`; phases 30–52 and all earlier
> phases stay green in the same leg. Version 0.2.44.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 46 — the six-property tuff wall pair — 0.2.45

**Slice.** The verbatim `## Next slice` of slice 45: the **tuff wall pair**
(`reinforced_tuff_wall` → `minecraft:tuff_wall`), the **last remaining jar wall**
in the jar's lang/alphabetical wall order, in the same conversion shape as phases 30–53,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair,
static jar meshes, one pure property-copy rule, one block-scoped tool-gated `use_item_on`) — no new
block entity, renderer, hook kind or re-tiering. **With this slice the jar wall walk is
complete: 25 of 25 jar walls carried, remaining walls: none.**

**Id proved from the jar (no correction needed).** The wall's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the shaped recipe's result id (from
`securitycraft:reinforced_tuff`) and the lang line "Reinforced Tuff Wall" — is
**`securitycraft:reinforced_tuff_wall`**, distinct from the jar's separate cube
`reinforced_tuff` ("Reinforced Tuff", the recipe ingredient; its blockstate/model/loot are
present in the jar with the cube id, and there is no `models/block/reinforced_tuff_wall.json`
single cube model — the wall's meshes are the post/side/side_tall/inventory set). That is the id
this slice carries and converts to/from `minecraft:tuff_wall`. Cube-versus-wall disambiguation
is in the inventory log (both ids' presence verified from the jar, not assumed).

**Gate first — no renderer gap.**
[`tuff-wall-inventory.log`](../../_shared/evidence/securitycraft/tuff-wall-inventory.log):
the jar's nine-way multipart blockstate, four leaf meshes, item model and loot table inventoried
byte-for-byte (7 files, sha256s recorded: blockstate `f00df7b5…`, post `eedb3620…`, side
`dc4375b6…`, side_tall `523dff93…`, inventory/item `a41b636c…`, loot `cfbf2a3a…`); **zero
`builtin/entity`** (0 hits in 7 files); every leaf parents to the **already-carried**
`template_reinforced_wall_*` chain / `reinforced_wall_inventory`
(`minecraft:block/tuff` texture, no new texture/template); the prepared 26.3
`model-states.json` declares exactly `east`/`north`/`south`/`up`/`waterlogged`/`west` for
`minecraft:tuff_wall`, **324 states**, sides `low`/`none`/`tall`. No renderer, no
missing parent → proceeded (no `blocked(<symbol>)`). The same inventory walks the jar's 25 walls:
24 carried before this slice, 1 remaining (this one), in the jar's lang/alphabetical wall order
(… tuff brick (carried, phase 53), tuff); after this slice none remain — the wall walk is complete.

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-two pairs and `converted_properties` had no tuff
arm. Forwarded `cargo test --offline`
([`tuff-wall-red.log`](../../_shared/evidence/securitycraft/tuff-wall-red.log)):
**131 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("securitycraft:reinforced_tuff_wall")`; six-property copy left the bare id.

`PAIRS` gained the thirty-third pair (and grew to 33 entries), both tuff wall ids were added to the `WALL_PROPERTIES` arm, and
the item and both wall ids were bound in `Hooks::register`.
**133 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`, `converted_properties`): the thirty-third conversion
  pair in both directions and the twenty-fifth wall set copying all six properties in canonical
  order.
- **Carried content**: the jar's nine-way multipart blockstate, four leaf meshes, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:tuff_wall` template, hardness 2.0), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the meshes use `minecraft:block/tuff`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner), and a
  `Wall` `use_item_on` part attached to both tuff wall ids — the same tool-gated,
  block-scoped conversion proven for the earlier walls.
- **Harness**: `tools/e2e.sh` phase 54 — place
  `minecraft:tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
  with the same solid-neighbour rig (west open for a clickable face; reusing phase 53's cell and
  its diagonal-stone floor lines), close any menu, convert with the carried reinforcer,
  assert the reinforced id and all six values from parsed `ctl block`;
  `SELFTEST=tuff-wall` inverts `north` and ends `EXIT:1`.
- **Version**: bumped to **0.2.45** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.45)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 7 jar files, 0 `builtin/entity`, parents resolve to the carried chain, 324 states (`tuff-wall-inventory.log`) |
| Red | **131 passed / 2 failed**, pair map + six-property copy (above) |
| `cargo test --offline` | **133 passed**, 0 failed (`tuff-wall-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** — the first lint run flagged only rustfmt collapsing of the two new spots, fixed and re-run clean (`tuff-wall-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`tuff-wall-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.45 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`tuff-wall-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`tuff-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`tuff-wall-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-356fac3337f6 built`, EXIT 0 (`tuff-wall-launcher-build.log`) |
| In-game PASS (phases 1–54) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-tuff-wall-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=tuff-wall` | **FAIL + `EXIT:1`** at phase 54 (`securitycraft-e2e/e2e-11cd443-selftest-tuff-wall.log`, copy in `repin-11cd443/`) |

Phase 54 quoted from the default leg:

```
vanilla tuff wall before: minecraft:tuff_wall / minecraft:tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
tuff wall after the reinforcer: securitycraft:reinforced_tuff_wall / securitycraft:reinforced_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]
PASS-tuff-wall: a placed vanilla tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_tuff_wall with all six properties copied (read from parsed ctl block); …
EXIT:0
```

All six values (`east=low`, `north=low`, `south=low`, `up=true`, `waterlogged=false`,
`west=none`) are read from the parsed `ctl block` state, and phase 30 (cobblestone wall), phase
31 (mossy cobblestone wall), phase 32 (mossy stone-brick wall), phase 33 (stone-brick wall),
phase 34 (end stone-brick wall), phase 35 (andesite wall), phase 36 (blackstone wall), phase 37
(brick wall), phase 38 (cobbled deepslate wall), phase 39 (deepslate brick wall), phase 40
(deepslate tile wall), phase 41 (diorite wall), phase 42 (granite wall), phase 43 (mud brick
wall), phase 44 (nether brick wall), phase 45 (polished blackstone brick wall), phase 46
(polished blackstone wall), phase 47 (polished deepslate wall), phase 48 (polished tuff wall),
phase 49 (prismarine wall), phase 50 (red nether brick wall), phase 51 (red sandstone wall),
phase 52 (sandstone wall), phase 53 (tuff brick wall) and every earlier phase stay green
in the same leg.
`SELFTEST=tuff-wall` inverts `north` and fails exactly there: "expected north NOT
to be copied", `EXIT:1`. No new screenshot leg for this pair: the claim is parsed `ctl block`
state, stated explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 54.

**Recorded flakes/tidies (not gameplay results).** None in the gameplay legs: the default leg
passed phases 1–54 on its first attempt and the selftest failed at its own assertion on its
first attempt. The scoped-local check/fits lease queued behind the machine's busy slots
(20 minutes in the wait queue) and then succeeded on its first leased attempt; the launcher and
e2e legs succeeded on their first leased attempts. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log` and the other captures) was again present before the legs; it was
renamed to `slot-default-capture-22.log`, following slices 23–45, and no new stray slot log
appeared after the legs. The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_tuff_wall` block/item → `minecraft:tuff_wall` conversion | **tested** — phase 54 (in-game at `11cd443`), inverted by `SELFTEST=tuff-wall` |
| `east`/`north`/`south`/`up`/`waterlogged`/`west` copied by `convertTo*` | **tested** — phase 54: all six read from parsed `ctl block` |
| reverse conversion (reinforced → vanilla tuff wall) | **unit test** `a_tuff_wall_pair_converts_both_ways` |
| carried jar meshes / parent chain / 26.3 324-state schema | **tested** — `tuff-wall-inventory.log` |
| all 25 jar walls carried (wall walk complete) | **tested** — phases 30–54 green in the same leg at `11cd443`; remaining walls: none |
| cobblestone wall phase 30, mossy cobblestone wall phase 31, mossy stone-brick wall phase 32, stone-brick wall phase 33, end stone-brick wall phase 34, andesite wall phase 35, blackstone wall phase 36, brick wall phase 37, cobbled deepslate wall phase 38, deepslate brick wall phase 39, deepslate tile wall phase 40, diorite wall phase 41, granite wall phase 42, mud brick wall phase 43, nether brick wall phase 44, polished blackstone brick wall phase 45, polished blackstone wall phase 46, polished deepslate wall phase 47, polished tuff wall phase 48, prismarine wall phase 49, red nether brick wall phase 50, red sandstone wall phase 51, sandstone wall phase 52, tuff brick wall phase 53 and earlier pairs | **tested** — green again in the same leg at `11cd443` |

**Package.** `securitycraft.hmod`, **0.2.45**, **236,890 B**, SHA-256
`638db067364ef7b2dbe609837a4993798e408ac9a1386038d8c48432c7c0d6ea`, **442 entries**, no packed
`Cargo.lock`. Supersedes 0.2.44 (`8e1fb7d4…29a`, 234,014 B, 433 entries): the bytes differ by the
version string and this pair's nine new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's tuff wall recipes are not carried**, exactly as for the other walls:
   they need `securitycraft:reinforced_tuff`, the separate cube block (not yet
   carried); the reinforcer supplies the converted block instead.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.44: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **The west side is `none` in the rig** (a fully enclosed wall has no clickable face), the same
   harness choice recorded for the earlier walls.
4. **Harness floor under the wall teleport spots** (phases 30–54): one diagonal stone two blocks
   below the tp point, stopping the fall at wall-face eye height (slice 37's fix, reused verbatim
   in phase 54 via phase 53's cell); no gameplay assertion changed.

### Changelog (0.2.45)

> The tuff wall pair is carried and proven in game at pin `11cd443` — the last jar wall, so the
> wall walk is complete (25 of 25): the jar's nine-way multipart blockstate, four leaf meshes,
> item model and loot table (zero `builtin/entity`, parents into the carried wall template
> chain), a thirty-third conversion pair copying all six wall properties in canonical order, and
> the tool-gated block-scoped tool part bound to both ids. Phase 54 converts a placed
> `minecraft:tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
> to `securitycraft:reinforced_tuff_wall` with all six values read from parsed
> `ctl block`, inverted by `SELFTEST=tuff-wall`; phases 30–53 and all earlier
> phases stay green in the same leg. Version 0.2.45.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **tuff cube pair** (`reinforced_tuff` → `minecraft:tuff`), the next
reinforced-block family member after the completed wall walk, from the same gap line
*"the whole reinforced-block family"* (walls: none remaining, 25 of 25 carried; the jar's
`reinforced_tuff` cube is present in the jar — blockstate/model/loot verified in this slice's
inventory — and is the ingredient the uncarried tuff wall recipes need). Tier **deep**, same
conversion shape (a propertyless cube pair); no renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_tuff` cube files (blockstate/model/item/loot with
sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried chain or a carried
cube parent, and the 26.3 `minecraft:tuff` schema/state count cited), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place `minecraft:tuff`, convert with the carried
reinforcer after closing any menu, and assert `securitycraft:reinforced_tuff` from parsed
`ctl block`; a new `SELFTEST=tuff-cube` must invert the converted id and end `EXIT:1`. Phase 54
(tuff wall) and the earlier pairs must stay green in the same leg.

## Slice 47 — the propertyless tuff cube pair — 0.2.46

**Slice.** The verbatim `## Next slice` of slice 46: the **tuff cube pair**
(`reinforced_tuff` → `minecraft:tuff`), the next reinforced-block family member after the
completed wall walk, in the same conversion shape as the covered cube pairs, gate-green at pin
**`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged). Class **content**,
tier **deep**; the delivered shape is unchanged (one more conversion pair in the existing single
`PAIRS` table, static jar meshes, the tool-gated `ItemPart::use_on` conversion the earlier cubes
use) — no new block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The cube's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the lang line "Reinforced Tuff" and the
recipes that consume `securitycraft:reinforced_tuff` as an ingredient — is
**`securitycraft:reinforced_tuff`**, distinct from the jar's separate wall
`reinforced_tuff_wall` (carried in slice 46; there is no `models/block/reinforced_tuff_wall.json`
single cube model) and from the plural-bricks cube `reinforced_tuff_bricks` (not yet carried).
That is the id this slice carries and converts to/from `minecraft:tuff`. Cube-versus-wall
disambiguation is in the inventory log (both ids' presence verified from the jar, not assumed).

**Gate first — no renderer gap.**
[`tuff-cube-inventory.log`](../../_shared/evidence/securitycraft/tuff-cube-inventory.log):
the jar's single-variant cube blockstate, cube mesh, item model and loot table inventoried
byte-for-byte (4 files, sha256s recorded: blockstate `b6095b50…`, block model `0f3587f7…`, item
model `7874e179…`, loot `6ca32ad6…`); **zero `builtin/entity`** (0 hits in 4 files); the leaf
parents to the **already-carried** `reinforced_cube_all`
(`securitycraft:block/reinforced_block` inside it, texture `minecraft:block/tuff`, no new
texture/template; the jar has no `reinforced_tuff_mirrored` variant); the prepared 26.3
`model-states.json` declares an **empty schema** for `minecraft:tuff`, **1 state**, no
properties to copy. No renderer, no missing parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-three pairs.
Forwarded `cargo test --offline`
([`tuff-cube-red.log`](../../_shared/evidence/securitycraft/tuff-cube-red.log)):
**133 passed / 2 failed**, EXIT 101 — pair map `None` vs `Some("minecraft:tuff")` and
`Some("securitycraft:reinforced_tuff")`.

`PAIRS` gained the thirty-fourth pair (and grew to 34 entries) — the same single table the walls
and the earlier cubes all ride; no second cube table was invented, and no `converted_properties`
arm was added (the cube pair copies nothing, the default empty set the stone/iron-block/oak-planks
cubes use). The item was bound in `Hooks::register` to `ReinforcedItem` only (the cube
precedent: conversion runs on the tool's `ItemPart::use_on`, no block-scoped part).
**135 tests pass.**

### What the slice adds

- **Pure rules** (`runtime::converted_block`): the thirty-fourth conversion pair in both
  directions, propertyless (`converted_state` returns the bare target id).
- **Carried content**: the jar's single-variant blockstate, cube mesh, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:tuff` template, hardness 1.5), lang line, creative-tab and pickaxe-tag entries.
  No new texture (the mesh uses `minecraft:block/tuff` through the carried `reinforced_cube_all`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner) — nothing
  else; the tool parts already bound convert it.
- **Harness**: `tools/e2e.sh` phase 55 — place `minecraft:tuff` in phase 54's cell, close any
  menu, convert with the carried reinforcer, assert the reinforced id (bare, no properties) from
  parsed `ctl block`; `SELFTEST=tuff-cube` inverts the converted id and ends `EXIT:1`.
- **Version**: bumped to **0.2.46** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.46)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`; `BUILD_LOCAL`
was left **unset** for test/lint/build (forwarded to the remote runner) and set **only**
for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 4 jar files, 0 `builtin/entity`, parent `reinforced_cube_all` already carried, 26.3 `minecraft:tuff` empty schema / 1 state (`tuff-cube-inventory.log`) |
| Red | **133 passed / 2 failed**, pair map both directions (above) |
| `cargo test --offline` | **135 passed**, 0 failed (`tuff-cube-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`tuff-cube-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`tuff-cube-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.46 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`tuff-cube-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`tuff-cube-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`tuff-cube-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-3500a16af98d built`, EXIT 0 (`tuff-cube-launcher-build.log`) |
| In-game PASS (phases 1–55) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-tuff-cube-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=tuff-cube` | **FAIL + `EXIT:1`** at phase 55 (`securitycraft-e2e/e2e-11cd443-selftest-tuff-cube.log`, copy in `repin-11cd443/`) |

Phase 55 quoted from the default leg:

```
vanilla tuff cube before: minecraft:tuff / minecraft:tuff
tuff cube after the reinforcer: securitycraft:reinforced_tuff / securitycraft:reinforced_tuff
PASS-tuff-cube: a placed vanilla minecraft:tuff converted to securitycraft:reinforced_tuff with no properties to copy (read from parsed ctl block); …
EXIT:0
```

The converted id and bare state are read from the parsed `ctl block`, and phase 54 (tuff wall),
phase 53 (tuff brick wall), phases 30–52 (the remaining walls) and every earlier phase stay green
in the same leg. `SELFTEST=tuff-cube` inverts the converted id and fails exactly there:
"expected the tuff cube NOT to convert (securitycraft:reinforced_tuff)", `EXIT:1`. No new
screenshot leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the
leg's pre-existing phase-18 disguise screenshot assertion is unchanged and green in the same PASS
leg. No screenshot was taken for phase 55.

**Recorded flakes/tidies (not gameplay results).** The default leg passed phases 1–55 on its
first attempt. The selftest leg's first full-log attempt stopped at phase 27's slab conversion
(`e2e-11cd443-selftest-tuff-cube-flake-slab.log`, kept in both evidence dirs) before reaching
phase 55; the identical leg was retried unchanged and then failed at its own phase-55 assertion.
The duplicate truncated capture `repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B,
sha256 `40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-14.log` and the other captures) was again present before the legs; it was
renamed to `slot-default-capture-23.log`, following slices 23–46, and no new stray slot log
appeared after the legs. The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_tuff` block/item → `minecraft:tuff` conversion | **tested** — phase 55 (in-game at `11cd443`), inverted by `SELFTEST=tuff-cube` |
| propertyless conversion (no properties exist to copy; 26.3 empty schema, 1 state) | **tested** — phase 55: bare id read from parsed `ctl block`; unit tests `a_reinforced_tuff_cube_converts_to_its_vanilla_counterpart`, `a_vanilla_tuff_converts_to_its_reinforced_counterpart` |
| reverse conversion (reinforced tuff → vanilla tuff) | **unit test** (above) |
| carried jar mesh / parent chain / 26.3 1-state schema | **tested** — `tuff-cube-inventory.log` |
| walls 25/25 complete; cube pair count now 4 (stone, iron block, oak planks, tuff) of 34 total pairs | **tested** — phases 1–55 green in the same leg at `11cd443` |
| remaining reinforced family | **not ported** — 487 of the jar's 521 reinforced blockstates remain uncarried, including the tuff-family remainder (`reinforced_chiseled_tuff`, `reinforced_chiseled_tuff_bricks`, `reinforced_polished_tuff`, `reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`, `reinforced_tuff_stairs`) and the other wood/stone/glass/copper families |

**Package.** `securitycraft.hmod`, **0.2.46**, **238,859 B**, SHA-256
`926f697f5846491215d80b8c4c79365e4666c599b4b9a86ea379e429330c4ed6`, **448 entries**, no packed
`Cargo.lock`. Supersedes 0.2.45 (`638db067…c0d6ea`, 236,890 B, 442 entries): the bytes differ by the
version string and this pair's six new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's recipes that consume `reinforced_tuff` are not carried**, exactly as for the other
   pairs: the tuff slab/stairs/wall shaped and stonecutting recipes, and the chiseled/polished
   tuff stonecutting recipes, cite the cube as an ingredient; the reinforcer supplies the
   converted blocks instead, and the derived tuff blocks are not yet carried.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.45: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is not
   saved.
3. **No mirrored variant**: unlike `reinforced_stone`, the jar's tuff cube blockstate is a single
   variant with no mirrored mesh, carried byte-for-byte as found.
4. **Hardness 1.5, iron-block sounds**: the port's reinforced-family convention (inherited vanilla
   tuff hardness; the stable sound group used for every reinforced pair).

### Changelog (0.2.46)

> The tuff cube pair is carried and proven in game at pin `11cd443`: the jar's single-variant
> cube blockstate, cube mesh, item model and loot table (zero `builtin/entity`, parent into the
> already-carried `reinforced_cube_all` with the vanilla `minecraft:block/tuff` texture), a
> thirty-fourth conversion pair in the existing single pair table copying no properties (26.3
> `minecraft:tuff` has an empty schema, one state), and the block item bound to the reinforced
> item part. Phase 55 converts a placed `minecraft:tuff` to `securitycraft:reinforced_tuff`
> read from parsed `ctl block`, inverted by `SELFTEST=tuff-cube`; phase 54 and all earlier
> phases stay green in the same leg. Version 0.2.46.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished tuff cube pair** (`reinforced_polished_tuff` → `minecraft:polished_tuff`),
the next reinforced-block family member after the tuff cube, from the same gap line *"the whole
reinforced-block family"* (34 pairs carried of the jar's 521 reinforced blockstates; the tuff
family remainder is `reinforced_chiseled_tuff`, `reinforced_chiseled_tuff_bricks`,
`reinforced_polished_tuff`, `reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`,
`reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`,
`reinforced_tuff_slab`, `reinforced_tuff_stairs`). Tier **deep**, same conversion shape (a
propertyless cube pair); no renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_polished_tuff` cube files (blockstate/model/item/loot
with sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried chain or a
carried cube parent, and the 26.3 `minecraft:polished_tuff` schema/state count cited), stopping
with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place `minecraft:polished_tuff`, convert with the
carried reinforcer after closing any menu, and assert `securitycraft:reinforced_polished_tuff`
from parsed `ctl block`; a new `SELFTEST=polished-tuff-cube` must invert the converted id and
end `EXIT:1`. Phase 55 (tuff cube), phase 54 (tuff wall) and the earlier pairs must stay green
in the same leg.

## Review fix — command authorization for the reinforcer harness commands (2026-12-12, SDK `11cd443`) — 0.2.47

**Finding (PR #1805 review, levzzz items 1/2/5).** The five reinforcer harness commands were
registered at level 0 (`Command::new`): `/securitycraft ropen` + `rput` opened a live reinforcer
menu and conjured items into it without consuming inventory (item duplication), and
`/securitycraft rinfo <pos>` printed `block_at` for ANY block at ANY coordinates (a remote
probing oracle). Verified in the tree before the fix: `src/lib.rs` registrations were
`Command::new` for `rinfo`/`rmenu`/`ropen`/`rput`/`rtake`, and `src/support.rs::command` answered
them for any player source with no permission check (the other harness commands — `code`, `owner`,
`allow`, `deny`, `cset`, `copen`, `rset` — were already `Command::op(..., 2)`).

**Fix.** All five usages are now `Command::op(..., 2)`, and the handler re-checks
`event.source.permission()` before dispatch (`support::may_use_reinforcer_command`,
`OPERATOR_LEVEL = 2`): a below-level source is answered `securitycraft <cmd> needs an operator
(permission level 2).` and reaches no block read, no menu open and no item write. The handler
check is defence in depth behind the dispatcher's registration gate (the same pattern as
`ironfurnaces`/`enderstorage`): it covers a source that reaches the handler without the
registration check. The level-0 `info`/`cinfo` readouts are out of this finding's scope and are
unchanged; the real (non-harness) reinforcer menu path — right-clicking the carried reinforcer
item — is gameplay, not a command, and is unchanged.

**Red proof (TDD).** `support::tests::the_reinforcer_harness_commands_need_an_operator` was added
with `may_use_reinforcer_command` stubbed to the old level-0 behaviour; the forwarded test step
failed 135 passed / 1 failed (`commandauthz-red.log`), at "every player must not probe or conjure
through the reinforcer commands". The predicate became `permission.level() >= OPERATOR_LEVEL`;
**136 passed**.

**In game (phase 56).** `op`/`deop` cannot make a non-operator on an integrated server (the
single-player owner keeps level 4 whatever `deop` says — measured by earlier ports, and the
reason an earlier deop probe matched the failed `deop`'s own refusal), so the low-permission
caller is a **LAN guest**: `lan open 0` (guest commands off, guests join at level 0) and a
differential — the same guest runs `/help` and `/list` (level-0 commands answer), and only then
is its refusal of the five gated usages evidence. The guest's parsed window must refuse each of
`rinfo`/`ropen`/`rput`/`rmenu`/`rtake` and contain no `securitycraft reinforced` readout, no
`securitycraft reinforcer` readout and no "Put … vanilla stairs" line. (No guest-screen
assertion: a headless guest's `screen` query times out waiting for the game's reply — measured
in `commandauthz-guest-probe.log` — so menu-opening is proven by the parsed refusal plus the
owner's untouched menu below.) The owner path is re-proved after the guest leaves (`rinfo` answers
`owner=set code=set`, `rmenu` shows the untouched empty menu), and phases 24/25/55's parsed
conversions stand in the same leg. `SELFTEST=commandauthz` inverts the guest-`rinfo` refusal
and ends `EXIT:1`. Honest rig note: the in-game leg proves the registration gate (the dispatcher
refuses a level-0 player before the handler runs, so the guest sees the refusal, not the
handler's line); the handler predicate itself is proven by the unit test above.

### Verification (0.2.47, pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`;
`BUILD_LOCAL` was left **unset** for test/lint/build (forwarded to the remote runner) and set
**only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and the
`--offscreen` e2e legs. Logs in `../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Red | **135 passed / 1 failed** (`commandauthz-red.log`) |
| `cargo test --offline` | **136 passed**, 0 failed (`commandauthz-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`commandauthz-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before each) + `cmp` | byte-identical (`commandauthz-build.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`) | `0.2.47 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`commandauthz-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`commandauthz-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`commandauthz-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-6b52deacee2f built`, EXIT 0 (`commandauthz-launcher-build.log`) |
| In-game PASS (phases 1–56) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-commandauthz-default.log`) |
| `SELFTEST=commandauthz` | **FAIL + `EXIT:1`** at phase 56 (`securitycraft-e2e/e2e-11cd443-selftest-commandauthz.log`) |

Recorded attempts (not gameplay results): the first default leg stopped at phase 56's own
harness regex (the guest refusal is "Incorrect argument for command", absent from the first
pattern — `e2e-11cd443-commandauthz-attempt1-regex.log`); the second stopped at the guest
`screen` assertion (a headless guest's `screen` query times out — probe above, assertion
removed — `e2e-11cd443-commandauthz-attempt2-screen.log`); the third stopped at phase 26's oak-log
conversion (the pre-existing conversion flake family — `e2e-11cd443-commandauthz-attempt3-flake-oaklog.log`);
the SELFTEST leg's first attempt stopped at phase 11b's documented module-stash flake
(`e2e-11cd443-selftest-commandauthz-attempt1-flake-11b.log`). Each identical leg was retried
unchanged (harness assertion fixes only) and then reached its verdict. The recurring truncated
duplicate capture `repin-11cd443/e2e-default-slot.log` (byte-identical, sha256 `40019c04…c48`, to
`slot-default-capture-23.log`) was again present and failing the `securitycraft` e2e-log form; it
was renamed to `slot-default-capture-24.log`, following slices 23–47, and no new stray slot log
appeared after the legs. No screenshot was taken
for phase 56: the claim is parsed chat/state, stated explicitly; phase 18's pre-existing
disguise screenshot assertion is unchanged and green in the same PASS leg.

**Package.** `securitycraft.hmod`, **0.2.47**, **239,726 B**, SHA-256
`039720f47d6b6c4de9f979bf61014dfb19e1aef807c898465165428d55b9e618`, **448 entries**, no packed
`Cargo.lock`. Supersedes 0.2.46 (`926f697f…c0d6ea`, 238,859 B): the bytes differ by the version
string, the five `Command::op` registrations, the handler gate and its test.

### Coverage added by this fix

| Family | Status |
|---|---|
| `rinfo` below operator level (probing oracle) | **tested** — phase 56: level-0 LAN guest refused, no `securitycraft reinforced` readout in its parsed window; unit test `the_reinforcer_harness_commands_need_an_operator` |
| `ropen`/`rput` below operator level (menu + conjured items) | **tested** — phase 56: guest refused both (parsed refusal windows), no "Put … vanilla stairs" line; owner's menu unchanged after (the headless guest's `screen` query times out — probe log — so no screen assertion is made) |
| `rmenu`/`rtake` below operator level | **tested** — phase 56: guest refused, no readout / no take line in its window |
| handler permission predicate under the registration gate | **unit test** — `the_reinforcer_harness_commands_need_an_operator` (136 tests) |
| owner (op) path: `rinfo`/`rmenu` answers, reinforcer conversion | **tested** — phase 56 owner reads before/after the guest; phases 24/25/55 parsed conversions green in the same leg |
| level-0 `info`/`cinfo` readouts | unchanged — out of the finding's scope (recorded, not gated here) |

### Changelog (0.2.47)

> The reinforcer harness commands `rinfo`, `rmenu`, `ropen`, `rput` and `rtake` are now
> operator level 2 (`Command::op`), with the handler re-checking the source's permission before
> any block is probed or any item is conjured into a live reinforcer menu (PR #1805 review:
> level 0 let any player probe any block and duplicate items through the menu). Phase 56 proves
> a level-0 LAN guest is refused all five while the owner's op path still answers, inverted by
> `SELFTEST=commandauthz`; the conversion rules, save format and all earlier phases are
> unchanged. Version 0.2.47.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished tuff cube pair** (`reinforced_polished_tuff` → `minecraft:polished_tuff`),
carried over unchanged from slice 47's `## Next slice`: the next reinforced-block family member
after the tuff cube, from the same gap line *"the whole reinforced-block family"* (34 pairs
carried of the jar's 521 reinforced blockstates; the tuff-family remainder is
`reinforced_chiseled_tuff`, `reinforced_chiseled_tuff_bricks`, `reinforced_polished_tuff`,
`reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`,
`reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`,
`reinforced_tuff_stairs`). Tier **deep**, same conversion shape (a propertyless cube pair); no
renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_polished_tuff` cube files (blockstate/model/item/loot
with sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried chain or a
carried cube parent, and the 26.3 `minecraft:polished_tuff` schema/state count cited), stopping
with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place `minecraft:polished_tuff`, convert with the
carried reinforcer after closing any menu, and assert `securitycraft:reinforced_polished_tuff`
from parsed `ctl block`; a new `SELFTEST=polished-tuff-cube` must invert the converted id and
end `EXIT:1`. Phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and
the earlier pairs must stay green in the same leg.

## Slice 48 — the propertyless polished tuff cube pair — 0.2.48

**Slice.** The verbatim `## Next slice` of slice 47 (carried over unchanged by the 0.2.47
command-authorization fix): the **polished tuff cube pair**
(`reinforced_polished_tuff` → `minecraft:polished_tuff`), the next reinforced-block family
member after the tuff cube, in the same conversion shape as the covered cube pairs,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair
in the existing single `PAIRS` table, static jar meshes, the tool-gated `ItemPart::use_on`
conversion the earlier cubes use) — no new block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The cube's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the lang line "Reinforced Polished
Tuff" and the shaped recipe consuming `securitycraft:reinforced_polished_tuff` as its
ingredient (`reinforced_tuff_bricks`) plus the recipes producing it from
`securitycraft:reinforced_tuff` — is **`securitycraft:reinforced_polished_tuff`**, distinct
from the jar's separate wall `reinforced_polished_tuff_wall` (carried earlier; there is no
`models/block/reinforced_polished_tuff_wall.json` single cube model) and from the slab/stairs
`reinforced_polished_tuff_slab` / `reinforced_polished_tuff_stairs` (not yet carried). That is
the id this slice carries and converts to/from `minecraft:polished_tuff`.
Cube-versus-wall disambiguation is in the inventory log (both ids' presence verified from
the jar, not assumed).

**Gate first — no renderer gap.**
[`polishedtuff-cube-inventory.log`](../../_shared/evidence/securitycraft/polishedtuff-cube-inventory.log):
the jar's single-variant cube blockstate, cube mesh, item model and loot table inventoried
byte-for-byte (4 files, sha256s recorded: blockstate `e926e961…`, block model `343e1acc…`,
item model `07505dce…`, loot `7566df96…`); **zero `builtin/entity`** (0 hits in 4 files);
the leaf parents to the **already-carried** `reinforced_cube_all`
(`securitycraft:block/reinforced_block` inside it, texture
`minecraft:block/polished_tuff`, no new texture/template; the jar has no
`reinforced_polished_tuff_mirrored` variant); the prepared 26.3 `model-states.json` declares
an **empty schema** for `minecraft:polished_tuff`, **1 state**, no properties to copy. No
renderer, no missing parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-four pairs. Forwarded `cargo test --offline`
([`polishedtuff-cube-red.log`](../../_shared/evidence/securitycraft/polishedtuff-cube-red.log)):
**136 passed / 2 failed**, EXIT 101 — pair map `None` vs `Some("minecraft:polished_tuff")`
and `Some("securitycraft:reinforced_polished_tuff")`.

`PAIRS` gained the thirty-fifth pair (and grew to 35 entries) — the same single table the
walls and the earlier cubes all ride; no second cube table was invented, and no
`converted_properties` arm was added (the cube pair copies nothing, the default empty set the
stone/iron-block/oak-planks/tuff cubes use). The item was bound in `Hooks::register` to
`ReinforcedItem` only (the cube precedent: conversion runs on the tool's `ItemPart::use_on`,
no block-scoped part). **138 tests pass.**

**Authorization note (why phase 57 is unaffected by 0.2.47).** The harness calls the
reinforcer in phase 57 as the owner (op) player through gameplay `ctl interact` with the
carried reinforcer item selected — the same path phases 24/25/55 use — not through the
`rinfo`/`rmenu`/`ropen`/`rput`/`rtake` harness commands that slice 0.2.47 op-gated. Phase 56's
level-0 guest refusal therefore cannot block the conversion, and it stays green in the same
leg (owner op path answers `rinfo`/`rmenu` after the guest leaves).

### What the slice adds

- **Pure rules** (`runtime::converted_block`): the thirty-fifth conversion pair in both
  directions, propertyless (`converted_state` returns the bare target id).
- **Carried content**: the jar's single-variant blockstate, cube mesh, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:polished_tuff` template, hardness 1.5), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the mesh uses `minecraft:block/polished_tuff`
  through the carried `reinforced_cube_all`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner) —
  nothing else; the tool parts already bound convert it.
- **Harness**: `tools/e2e.sh` phase 57 — place `minecraft:polished_tuff` in phase 55's cell,
  close any menu, convert with the carried reinforcer (gameplay interact by the owner),
  assert the reinforced id (bare, no properties) from parsed `ctl block`;
  `SELFTEST=polished-tuff-cube` inverts the converted id and ends `EXIT:1`.
- **Version**: bumped to **0.2.48** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.48)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`;
`BUILD_LOCAL` was left **unset** for test/lint/build (forwarded to the remote runner) and set
**only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and
the `--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 4 jar files, 0 `builtin/entity`, parent `reinforced_cube_all` already carried, 26.3 `minecraft:polished_tuff` empty schema / 1 state (`polishedtuff-cube-inventory.log`) |
| Red | **136 passed / 2 failed**, pair map both directions (above) |
| `cargo test --offline` | **138 passed**, 0 failed (`polishedtuff-cube-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`polishedtuff-cube-lint.log`, copied to `sdk-clippy.log`; one fmt diff in the new test fixed before the green run) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical (`polishedtuff-cube-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.48 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`polishedtuff-cube-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`polishedtuff-cube-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`polishedtuff-cube-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-0f8a2060f41d built`, EXIT 0 (`polishedtuff-cube-launcher-build.log`) |
| In-game PASS (phases 1–57) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-polishedtuff-cube-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=polished-tuff-cube` | **FAIL + `EXIT:1`** at phase 57 (`securitycraft-e2e/e2e-11cd443-selftest-polishedtuff-cube.log`, copy in `repin-11cd443/`) |

Phase 57 quoted from the default leg:

```
vanilla polished tuff cube before: minecraft:polished_tuff / minecraft:polished_tuff
polished tuff cube after the reinforcer: securitycraft:reinforced_polished_tuff / securitycraft:reinforced_polished_tuff
PASS-polished-tuff-cube: a placed vanilla minecraft:polished_tuff converted to securitycraft:reinforced_polished_tuff with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and bare state are read from the parsed `ctl block`, and phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall), phase 53 (tuff brick wall),
phases 30–52 (the remaining walls) and every earlier phase stay green in the same leg.
`SELFTEST=polished-tuff-cube` inverts the converted id and fails exactly there: "expected the
polished tuff cube NOT to convert (securitycraft:reinforced_polished_tuff)", `EXIT:1`. No new
screenshot leg for this pair: the claim is parsed `ctl block` state, stated explicitly; the
leg's pre-existing phase-18 disguise screenshot assertion is unchanged and green in the same
PASS leg. No screenshot was taken for phase 57.

**Recorded flakes/tidies (not gameplay results).** The default leg's first attempt stopped at
phase 26's oak-log conversion (`e2e-11cd443-polishedtuff-cube-attempt1-flake-oaklog.log`,
kept in both evidence dirs) before reaching phase 57; the identical leg was retried unchanged
and passed phases 1–57. The selftest leg's first attempt stopped at the same phase-26 flake
(`e2e-11cd443-selftest-polishedtuff-cube-attempt1-flake-oaklog.log`, kept in both evidence
dirs); the identical leg was retried unchanged and failed at its own phase-57 assertion. The
duplicate truncated capture `repin-11cd443/e2e-default-slot.log` (byte-identical, 83,144 B,
sha256 `40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`, to
`slot-default-capture-24.log`) was again present before the legs; it was renamed to
`slot-default-capture-25.log`, following slices 23–47, and no new stray slot log appeared
after the legs. The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_polished_tuff` block/item → `minecraft:polished_tuff` conversion | **tested** — phase 57 (in-game at `11cd443`), inverted by `SELFTEST=polished-tuff-cube` |
| propertyless conversion (no properties exist to copy; 26.3 empty schema, 1 state) | **tested** — phase 57: bare id read from parsed `ctl block`; unit tests `a_reinforced_polished_tuff_cube_converts_to_its_vanilla_counterpart`, `a_vanilla_polished_tuff_converts_to_its_reinforced_counterpart` |
| reverse conversion (reinforced polished tuff → vanilla polished tuff) | **unit test** (above) |
| carried jar mesh / parent chain / 26.3 1-state schema | **tested** — `polishedtuff-cube-inventory.log` |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | **tested** — phase 56 guest refusal + owner reads, and phase 57 conversion via gameplay interact, green in the same leg |
| walls 25/25 complete; cube pair count now 5 (stone, iron block, oak planks, tuff, polished tuff) of 35 total pairs | **tested** — phases 1–57 green in the same leg at `11cd443` |
| remaining reinforced family | **not ported** — 486 of the jar's 521 reinforced blockstates remain uncarried, including the tuff-family remainder (`reinforced_chiseled_tuff`, `reinforced_chiseled_tuff_bricks`, `reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`, `reinforced_tuff_stairs`) and the other wood/stone/glass/copper families |

**Package.** `securitycraft.hmod`, **0.2.48**, **241,665 B**, SHA-256
`86e0ed771bad78ad56bd7f187ced2408d7974b25b81cdfd56228cbeafeab3ea8`, **454 entries**, no packed
`Cargo.lock`. Supersedes 0.2.47 (`039720f4…b618`, 239,726 B, 448 entries): the bytes differ by
the version string and this pair's six new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's recipes that consume or produce `reinforced_polished_tuff` are not carried**,
   exactly as for the other pairs: the shaped brick recipe, the stonecutting slab/stairs/wall
   recipes and the `reinforced_tuff` stonecutting route cite it as ingredient or result; the
   reinforcer supplies the converted blocks instead, and the derived tuff blocks are not yet
   carried.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.47: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is
   not saved.
3. **No mirrored variant**: unlike `reinforced_stone`, the jar's polished tuff cube blockstate
   is a single variant with no mirrored mesh, carried byte-for-byte as found.
4. **Hardness 1.5, iron-block sounds**: the port's reinforced-family convention (inherited
   vanilla polished tuff hardness; the stable sound group used for every reinforced pair).

### Changelog (0.2.48)

> The polished tuff cube pair is carried and proven in game at pin `11cd443`: the jar's
> single-variant cube blockstate, cube mesh, item model and loot table (zero
> `builtin/entity`, parent into the already-carried `reinforced_cube_all` with the vanilla
> `minecraft:block/polished_tuff` texture), a thirty-fifth conversion pair in the existing
> single pair table copying no properties (26.3 `minecraft:polished_tuff` has an empty
> schema, one state), and the block item bound to the reinforced item part. Phase 57 converts
> a placed `minecraft:polished_tuff` to `securitycraft:reinforced_polished_tuff` read from
> parsed `ctl block` via the owner's gameplay interact (the op-gated harness commands of
> phase 56 are not used and stay green), inverted by `SELFTEST=polished-tuff-cube`; phase 56
> and all earlier phases stay green in the same leg. Version 0.2.48.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **chiseled tuff cube pair** (`reinforced_chiseled_tuff` →
`minecraft:chiseled_tuff`), the next reinforced-block family member after the polished tuff
cube, from the same gap line *"the whole reinforced-block family"* (35 pairs carried of the
jar's 521 reinforced blockstates, 486 remaining; the tuff-family remainder is
`reinforced_chiseled_tuff`, `reinforced_chiseled_tuff_bricks`,
`reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`,
`reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`,
`reinforced_tuff_slab`, `reinforced_tuff_stairs`). Tier **deep**, same conversion shape (a
propertyless cube pair); no renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_chiseled_tuff` cube files (blockstate/model/item/
loot with sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried chain
or a carried cube parent, and the 26.3 `minecraft:chiseled_tuff` schema/state count cited),
stopping with `blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place `minecraft:chiseled_tuff`, convert with the
carried reinforcer after closing any menu, and assert `securitycraft:reinforced_chiseled_tuff`
from parsed `ctl block`; a new `SELFTEST=chiseled-tuff-cube` must invert the converted id and
end `EXIT:1`. Phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff
cube), phase 54 (tuff wall) and the earlier pairs must stay green in the same leg.

## Slice 49 — the propertyless chiseled tuff cube pair — 0.2.49

**Slice.** The verbatim `## Next slice` of slice 48: the **chiseled tuff cube pair**
(`reinforced_chiseled_tuff` → `minecraft:chiseled_tuff`), the next reinforced-block family
member after the polished tuff cube, in the same conversion shape as the covered cube pairs,
gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`** (mixins `e59da909…` unchanged).
Class **content**, tier **deep**; the delivered shape is unchanged (one more conversion pair
in the existing single `PAIRS` table, static jar meshes, the tool-gated `ItemPart::use_on`
conversion the earlier cubes use) — no new block entity, renderer, hook kind or re-tiering.

**Respawn adoption (recorded, not hidden).** Two prior agents on this slice died after the
implementation, the green ladder and the launcher build but before the in-game legs and this
notes section. This respawn verified the orphan work before adopting it unchanged: the mesh
gate was re-derived from the jar directly (jar SHA-256 `75ac9e73c60caf58df7069f167dbacc00a640e1418207dff654f56a5fdb5f229`,
5,193,371 B; the four carried files below are byte-identical to the jar entries; the parent
`reinforced_cube_column` is already carried byte-identical), the red log was re-read, and the
unit/lint/build/check/fits/verify/recipes/launcher steps were re-run fresh into the same
evidence logs. No orphan code, content or harness change was needed.

**Id proved from the jar (no correction needed).** The cube's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the lang line "Reinforced Chiseled
Tuff", the shaped recipe producing it from two `securitycraft:reinforced_tuff_slab` and the
stonecutting recipe producing it from `securitycraft:reinforced_tuff` — is
**`securitycraft:reinforced_chiseled_tuff`**, distinct from the jar's separate
`reinforced_chiseled_tuff_bricks` cube and existing in no wall variant (there is no
`reinforced_chiseled_tuff_wall` in the jar). That is the id this slice carries and converts
to/from `minecraft:chiseled_tuff`. Cube-versus-bricks disambiguation is in the inventory log
(both ids' presence verified from the jar, not assumed).

**Gate first — no renderer gap.**
[`chiseledtuff-cube-inventory.log`](../../_shared/evidence/securitycraft/chiseledtuff-cube-inventory.log):
the jar's single-variant cube blockstate, cube mesh, item model and loot table inventoried
byte-for-byte (4 files, sha256s recorded: blockstate `bcac9965…`, block model `99a1b5eb…`,
item model `e3f55192…`, loot `8e9e33ea…`); **zero `builtin/entity`** (0 hits in 4 files);
the leaf parents to the **already-carried** `reinforced_cube_column`
(`securitycraft:block/reinforced_block` inside it, textures
`minecraft:block/chiseled_tuff` / `minecraft:block/chiseled_tuff_top`, no new texture/template;
the jar has no `reinforced_chiseled_tuff_mirrored` variant); the prepared 26.3
`model-states.json` declares an **empty schema** for `minecraft:chiseled_tuff`, **1 state**,
no properties to copy. No renderer, no missing parent → proceeded (no `blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-five pairs. Forwarded `cargo test --offline`
([`chiseledtuff-cube-red.log`](../../_shared/evidence/securitycraft/chiseledtuff-cube-red.log)):
**138 passed / 2 failed**, EXIT 101 — pair map `None` vs `Some("minecraft:chiseled_tuff")`
and `Some("securitycraft:reinforced_chiseled_tuff")`.

`PAIRS` gained the thirty-sixth pair (and grew to 36 entries) — the same single table the
walls and the earlier cubes all ride; no second cube table was invented, and no
`converted_properties` arm was added (the cube pair copies nothing, the default empty set the
stone/iron-block/oak-planks/tuff/polished-tuff cubes use). The item was bound in
`Hooks::register` to `ReinforcedItem` only (the cube precedent: conversion runs on the tool's
`ItemPart::use_on`, no block-scoped part). **140 tests pass.**

**Authorization note (why phase 58 is unaffected by 0.2.47).** The harness calls the
reinforcer in phase 58 as the owner (op) player through gameplay `ctl interact` with the
carried reinforcer item selected — the same path phases 24/25/55/57 use — not through the
`rinfo`/`rmenu`/`ropen`/`rput`/`rtake` harness commands that slice 0.2.47 op-gated. Phase 56's
level-0 guest refusal therefore cannot block the conversion, and it stays green in the same
leg (owner op path answers after the guest leaves).

### What the slice adds

- **Pure rules** (`runtime::converted_block`): the thirty-sixth conversion pair in both
  directions, propertyless (`converted_state` returns the bare target id).
- **Carried content**: the jar's single-variant blockstate, cube mesh, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:chiseled_tuff` template, hardness 1.5), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the mesh uses `minecraft:block/chiseled_tuff` and
  `minecraft:block/chiseled_tuff_top` through the carried `reinforced_cube_column`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner) —
  nothing else; the tool parts already bound convert it.
- **Harness**: `tools/e2e.sh` phase 58 — place `minecraft:chiseled_tuff` in phase 55's cell,
  close any menu, convert with the carried reinforcer (gameplay interact by the owner),
  assert the reinforced id (bare, no properties) from parsed `ctl block`;
  `SELFTEST=chiseled-tuff-cube` inverts the converted id and ends `EXIT:1`.
- **Version**: bumped to **0.2.49** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.49)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`;
`BUILD_LOCAL` was left **unset** for test/lint/build (forwarded to the remote runner) and set
**only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and
the `--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 4 jar files, 0 `builtin/entity`, parent `reinforced_cube_column` already carried byte-identical, 26.3 `minecraft:chiseled_tuff` empty schema / 1 state (`chiseledtuff-cube-inventory.log`) |
| Red | **138 passed / 2 failed**, pair map both directions (above) |
| `cargo test --offline` | **140 passed**, 0 failed (`chiseledtuff-cube-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`chiseledtuff-cube-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical, `bf6c694f…5469b0` both times (`chiseledtuff-cube-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.49 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`chiseledtuff-cube-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`chiseledtuff-cube-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`chiseledtuff-cube-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-d7f155c3e89a built`, EXIT 0 (`chiseledtuff-cube-launcher-build.log`) |
| In-game PASS (phases 1–58) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-chiseledtuff-cube-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=chiseled-tuff-cube` | **FAIL + `EXIT:1`** at phase 58 (`securitycraft-e2e/e2e-11cd443-selftest-chiseledtuff-cube.log`, copy in `repin-11cd443/`) |

Phase 58 quoted from the default leg:

```
vanilla chiseled tuff cube before: minecraft:chiseled_tuff / minecraft:chiseled_tuff
screen before the chiseled tuff cube conversion: playing
chiseled tuff cube after the reinforcer: securitycraft:reinforced_chiseled_tuff / securitycraft:reinforced_chiseled_tuff
PASS-chiseled-tuff-cube: a placed vanilla minecraft:chiseled_tuff converted to securitycraft:reinforced_chiseled_tuff with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff cube, tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and bare state are read from the parsed `ctl block`, and phase 57 (polished
tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall),
phase 53 (tuff brick wall), phases 30–52 (the remaining walls) and every earlier phase stay
green in the same leg. `SELFTEST=chiseled-tuff-cube` inverts the converted id and fails
exactly there: "expected the chiseled tuff cube NOT to convert
(securitycraft:reinforced_chiseled_tuff)", `EXIT:1`. No new screenshot leg for this pair: the
claim is parsed `ctl block` state, stated explicitly; the leg's pre-existing phase-18 disguise
screenshot assertion is unchanged and green in the same PASS leg. No screenshot was taken for
phase 58.

**Recorded tidies (not gameplay results).** The first default-leg invocation named the harness
relative to the campaign root and exited 127 before any game launch; the identical leg with the
absolute harness path then passed phases 1–58 on its first game attempt, and the selftest leg
failed at its own phase-58 assertion on its first game attempt. The duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24/25, 83,144 B,
sha256 `40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`) was again present
before the legs; it was renamed to `slot-default-capture-26.log`, following slices 23–48, and no
new stray slot log appeared after the legs. The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_chiseled_tuff` block/item → `minecraft:chiseled_tuff` conversion | **tested** — phase 58 (in-game at `11cd443`), inverted by `SELFTEST=chiseled-tuff-cube` |
| propertyless conversion (no properties exist to copy; 26.3 empty schema, 1 state) | **tested** — phase 58: bare id read from parsed `ctl block`; unit tests `a_reinforced_chiseled_tuff_cube_converts_to_its_vanilla_counterpart`, `a_vanilla_chiseled_tuff_converts_to_its_reinforced_counterpart` |
| reverse conversion (reinforced chiseled tuff → vanilla chiseled tuff) | **unit test** (above) |
| carried jar mesh / parent chain / 26.3 1-state schema | **tested** — `chiseledtuff-cube-inventory.log` |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | **tested** — phase 56 guest refusal + owner reads, and phase 58 conversion via gameplay interact, green in the same leg |
| walls 25/25 complete; cube pair count now 6 (stone, iron block, oak planks, tuff, polished tuff, chiseled tuff) of 36 total pairs | **tested** — phases 1–58 green in the same leg at `11cd443` |
| remaining reinforced family | **not ported** — 485 of the jar's 521 reinforced blockstates remain uncarried, including the tuff-family remainder (`reinforced_chiseled_tuff_bricks`, `reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`, `reinforced_tuff_stairs`) and the other wood/stone/glass/copper families |

**Package.** `securitycraft.hmod`, **0.2.49**, **243,633 B**, SHA-256
`bf6c694fba0b145e7d8da26041e43dd6aa9ed16c2272c2e46c057df8045469b0`, **460 entries**, no packed
`Cargo.lock`. Supersedes 0.2.48 (`86e0ed77…ab3ea8`, 241,665 B, 454 entries): the bytes differ by
the version string and this pair's six new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's recipes that produce `reinforced_chiseled_tuff` are not carried**, exactly as
   for the other pairs: the shaped recipe from two `reinforced_tuff_slab` and the stonecutting
   recipe from `reinforced_tuff` cite it as result; the reinforcer supplies the converted
   blocks instead, and the derived tuff blocks are not yet carried.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.48: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is
   not saved.
3. **No mirrored variant**: unlike `reinforced_stone`, the jar's chiseled tuff cube blockstate
   is a single variant with no mirrored mesh, carried byte-for-byte as found.
4. **Hardness 1.5, iron-block sounds**: the port's reinforced-family convention (inherited
   vanilla chiseled tuff hardness; the stable sound group used for every reinforced pair).

### Changelog (0.2.49)

> The chiseled tuff cube pair is carried and proven in game at pin `11cd443`: the jar's
> single-variant cube blockstate, cube mesh, item model and loot table (zero
> `builtin/entity`, parent into the already-carried `reinforced_cube_column` with the vanilla
> `minecraft:block/chiseled_tuff` and `minecraft:block/chiseled_tuff_top` textures), a
> thirty-sixth conversion pair in the existing single pair table copying no properties
> (26.3 `minecraft:chiseled_tuff` has an empty schema, one state), and the block item bound to
> the reinforced item part. Phase 58 converts a placed `minecraft:chiseled_tuff` to
> `securitycraft:reinforced_chiseled_tuff` read from parsed `ctl block` via the owner's
> gameplay interact (the op-gated harness commands of phase 56 are not used and stay green),
> inverted by `SELFTEST=chiseled-tuff-cube`; phase 57 and all earlier phases stay green in the
> same leg. Version 0.2.49.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **chiseled tuff bricks cube pair** (`reinforced_chiseled_tuff_bricks` →
`minecraft:chiseled_tuff_bricks`), the next reinforced-block family member after the chiseled
tuff cube, from the same gap line *"the whole reinforced-block family"* (36 pairs carried of
the jar's 521 reinforced blockstates, 485 remaining; the tuff-family remainder is
`reinforced_chiseled_tuff_bricks`, `reinforced_polished_tuff_slab`,
`reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`,
`reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`,
`reinforced_tuff_stairs`). Tier **deep**, same conversion shape (a propertyless cube pair);
no renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_chiseled_tuff_bricks` cube files (blockstate/model/
item/loot with sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried
chain or a carried cube parent, and the 26.3 `minecraft:chiseled_tuff_bricks` schema/state
count cited — re-derived at that slice's gate, not assumed from this one), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place `minecraft:chiseled_tuff_bricks`, convert
with the carried reinforcer after closing any menu, and assert
`securitycraft:reinforced_chiseled_tuff_bricks` from parsed `ctl block`; a new
`SELFTEST=chiseled-tuff-bricks-cube` must invert the converted id and end `EXIT:1`. Phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55
(tuff cube), phase 54 (tuff wall) and the earlier pairs must stay green in the same leg.

## Slice 50 — the propertyless chiseled tuff bricks cube pair — 0.2.50

**Slice.** The verbatim `## Next slice` of slice 49: the **chiseled tuff bricks cube pair**
(`reinforced_chiseled_tuff_bricks` → `minecraft:chiseled_tuff_bricks`), the next
reinforced-block family member after the chiseled tuff cube, in the same conversion shape as
the covered cube pairs, gate-green at pin **`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`**
(mixins `e59da909…` unchanged). Class **content**, tier **deep**; the delivered shape is
unchanged (one more conversion pair in the existing single `PAIRS` table, static jar meshes,
the tool-gated `ItemPart::use_on` conversion the earlier cubes use) — no new block entity,
renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The cube's own id — blockstate/model/loot
filenames, the loot entry's `name` and `random_sequence`, the lang line "Reinforced Chiseled
Tuff Bricks", the shaped recipe producing it from two `reinforced_tuff_brick_slab` and the
stonecutting recipes producing it from `reinforced_polished_tuff`, `reinforced_tuff_bricks`
and `reinforced_tuff` — is **`securitycraft:reinforced_chiseled_tuff_bricks`**, distinct from
the jar's separate `reinforced_chiseled_tuff` cube (slice 49) and `reinforced_tuff_bricks`
cube (not yet carried); there is no `reinforced_chiseled_tuff_bricks_wall` and no
`reinforced_chiseled_tuff_wall` in the jar. That is the id this slice carries and converts
to/from `minecraft:chiseled_tuff_bricks`. Cube-versus-wall/bricks disambiguation is in the
inventory log (both ids' presence verified from the jar, not assumed).

**Gate first — no renderer gap.**
[`chiseledtuffbricks-cube-inventory.log`](../../_shared/evidence/securitycraft/chiseledtuffbricks-cube-inventory.log):
the jar's single-variant cube blockstate, cube mesh, item model and loot table inventoried
byte-for-byte (4 files, sha256s recorded: blockstate `f4f80d11…`, block model `62e02dc6…`,
item model `6403ef5c…`, loot `54418585…`); **zero `builtin/entity`** (0 hits in 4 files);
the leaf parents to the **already-carried** `reinforced_cube_column`
(`securitycraft:block/reinforced_block` inside it, textures
`minecraft:block/chiseled_tuff_bricks` / `minecraft:block/chiseled_tuff_bricks_top`, no new
texture/template; the jar has no `reinforced_chiseled_tuff_bricks_mirrored` variant; the
parent is byte-identical to the jar entry, sha256 `5d858d23…`); the prepared 26.3
`model-states.json` declares an **empty schema** for `minecraft:chiseled_tuff_bricks`,
**1 state**, no properties to copy. No renderer, no missing parent → proceeded (no
`blocked(<symbol>)`).

**Red proof (TDD, before the rule existed).** Two tests were added to `src/runtime.rs` while
`converted_block`'s table still held thirty-six pairs. Forwarded `cargo test --offline`
`BUILD_LOCAL` unset ([`chiseledtuffbricks-cube-red.log`](../../_shared/evidence/securitycraft/chiseledtuffbricks-cube-red.log)):
**140 passed / 2 failed**, EXIT 101 — pair map `None` vs
`Some("minecraft:chiseled_tuff_bricks")` and
`Some("securitycraft:reinforced_chiseled_tuff_bricks")`.

`PAIRS` gained the thirty-seventh pair (and grew to 37 entries) — the same single table the
walls and the earlier cubes all ride; no second cube table was invented, and no
`converted_properties` arm was added (the cube pair copies nothing, the default empty set the
stone/iron-block/oak-planks/tuff/polished-tuff/chiseled-tuff cubes use). The item was bound in
`Hooks::register` to `ReinforcedItem` only (the cube precedent: conversion runs on the tool's
`ItemPart::use_on`, no block-scoped part). **142 tests pass.**

**Authorization note (why phase 59 is unaffected by 0.2.47).** The harness calls the
reinforcer in phase 59 as the owner (op) player through gameplay `ctl interact` with the
carried reinforcer item selected — the same path phases 24/25/55/57/58 use — not through the
`rinfo`/`rmenu`/`ropen`/`rput`/`rtake` harness commands that slice 0.2.47 op-gated. Phase 56's
level-0 guest refusal therefore cannot block the conversion, and it stays green in the same
leg (owner op path answers after the guest leaves).

### What the slice adds

- **Pure rules** (`runtime::converted_block`): the thirty-seventh conversion pair in both
  directions, propertyless (`converted_state` returns the bare target id).
- **Carried content**: the jar's single-variant blockstate, cube mesh, item model and
  single-item loot table byte-for-byte; a 26.3 item definition, block declaration
  (`minecraft:chiseled_tuff_bricks` template, hardness 1.5), lang line, creative-tab and
  pickaxe-tag entries. No new texture (the mesh uses `minecraft:block/chiseled_tuff_bricks`
  and `minecraft:block/chiseled_tuff_bricks_top` through the carried
  `reinforced_cube_column`).
- **Glue**: the new block item bound to `ReinforcedItem` (its placer becomes the owner) —
  nothing else; the tool parts already bound convert it.
- **Harness**: `tools/e2e.sh` phase 59 — place `minecraft:chiseled_tuff_bricks` in phase 55's
  cell, close any menu, convert with the carried reinforcer (gameplay interact by the owner),
  assert the reinforced id (bare, no properties) from parsed `ctl block`;
  `SELFTEST=chiseled-tuff-bricks-cube` inverts the converted id and ends `EXIT:1`.
- **Version**: bumped to **0.2.50** (`horizon-mod.toml` + `Cargo.toml`).

### Verification (pin `11cd443`, 0.2.50)

Every Rust step ran through `ports/tools/build-slot.sh` with `CARGO_INCREMENTAL=0`;
`BUILD_LOCAL` was left **unset** for test/lint/build (forwarded to the remote runner) and set
**only** for the scoped local `check`/`fits` lease
(`HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from the port dir, fits `--build
11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`), the launcher step (`launcher-game.sh build`) and
the `--offscreen` e2e legs the port's ladder already requires. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | 4 jar files, 0 `builtin/entity`, parent `reinforced_cube_column` already carried byte-identical, 26.3 `minecraft:chiseled_tuff_bricks` empty schema / 1 state (`chiseledtuffbricks-cube-inventory.log`) |
| Red | **140 passed / 2 failed**, pair map both directions (above) |
| `cargo test --offline` | **142 passed**, 0 failed (`chiseledtuffbricks-cube-test.log`, copied to `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | exit 0, **0 warnings** (`chiseledtuffbricks-cube-lint.log`, copied to `sdk-clippy.log`) |
| `cargo horizon-mod build` ×2 (`rm -f Cargo.lock` before the first) + sha compare | byte-identical, `f1bd4a05…1720cd2` both times (`chiseledtuffbricks-cube-build{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (local lease, `BUILD_LOCAL=1`, `HORIZON_SDK_BASE=…/sdk/11cd443/channel`, from `ports/securitycraft`) | `0.2.50 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`chiseledtuffbricks-cube-check-fits-local.log`) |
| `verify-sdk-package.py securitycraft` | **1/1**, `package matches the tree`, EXIT 0 (`chiseledtuffbricks-cube-verify-sdk-package.log`; re-run after the notes edit, still 1/1) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`chiseledtuffbricks-cube-check-recipe-types.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-3eed4c9d4e81 built`, EXIT 0 (`chiseledtuffbricks-cube-launcher-build.log`) |
| In-game PASS (phases 1–59) | **PASS + `EXIT:0`** (`securitycraft-e2e/e2e-11cd443-chiseledtuffbricks-cube-default.log`, copy in `repin-11cd443/`) |
| `SELFTEST=chiseled-tuff-bricks-cube` | **FAIL + `EXIT:1`** at phase 59 (`securitycraft-e2e/e2e-11cd443-selftest-chiseledtuffbricks-cube.log`, copy in `repin-11cd443/`) |

Phase 59 quoted from the default leg:

```
vanilla chiseled tuff bricks cube before: minecraft:chiseled_tuff_bricks / minecraft:chiseled_tuff_bricks
screen before the chiseled tuff bricks cube conversion: playing
chiseled tuff bricks cube after the reinforcer: securitycraft:reinforced_chiseled_tuff_bricks / securitycraft:reinforced_chiseled_tuff_bricks
PASS-chiseled-tuff-bricks-cube: a placed vanilla minecraft:chiseled_tuff_bricks converted to securitycraft:reinforced_chiseled_tuff_bricks with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the chiseled tuff cube, polished tuff cube, tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and bare state are read from the parsed `ctl block`, and phase 58 (chiseled
tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff
cube), phase 54 (tuff wall), phase 53 (tuff brick wall), phases 30–52 (the remaining walls)
and every earlier phase stay green in the same leg. `SELFTEST=chiseled-tuff-bricks-cube`
inverts the converted id and fails exactly there: "expected the chiseled tuff bricks cube NOT
to convert (securitycraft:reinforced_chiseled_tuff_bricks)", `EXIT:1`. No new screenshot leg
for this pair: the claim is parsed `ctl block` state, stated explicitly; the leg's
pre-existing phase-18 disguise screenshot assertion is unchanged and green in the same PASS
leg. No screenshot was taken for phase 59.

**Recorded tidies (not gameplay results).** Both legs reached their verdicts on their first
game attempts (default phases 1–59 `PASS` + `EXIT:0`; selftest failed at its own phase-59
assertion, `EXIT:1`). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24/25/26, 83,144 B, sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`) was again present before
the legs; it was renamed to `slot-default-capture-27.log`, following slices 23–49, and no new
stray slot log appeared after the legs. The slot-wrapper captures are kept as
`chiseledtuffbricks-cube-e2e-{default,selftest}-slot.log`. The canonical PASS/FAIL verdict logs
are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| `securitycraft:reinforced_chiseled_tuff_bricks` block/item → `minecraft:chiseled_tuff_bricks` conversion | **tested** — phase 59 (in-game at `11cd443`), inverted by `SELFTEST=chiseled-tuff-bricks-cube` |
| propertyless conversion (no properties exist to copy; 26.3 empty schema, 1 state) | **tested** — phase 59: bare id read from parsed `ctl block`; unit tests `a_reinforced_chiseled_tuff_bricks_cube_converts_to_its_vanilla_counterpart`, `a_vanilla_chiseled_tuff_bricks_converts_to_its_reinforced_counterpart` |
| reverse conversion (reinforced chiseled tuff bricks → vanilla chiseled tuff bricks) | **unit test** (above) |
| carried jar mesh / parent chain / 26.3 1-state schema | **tested** — `chiseledtuffbricks-cube-inventory.log` |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | **tested** — phase 56 guest refusal + owner reads, and phase 59 conversion via gameplay interact, green in the same leg |
| walls 25/25 complete; cube pair count now 7 (stone, iron block, oak planks, tuff, polished tuff, chiseled tuff, chiseled tuff bricks) of 37 total pairs | **tested** — phases 1–59 green in the same leg at `11cd443` |
| remaining reinforced family | **not ported** — 484 of the jar's 521 reinforced blockstates remain uncarried, including the tuff-family remainder (`reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`, `reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`, `reinforced_tuff_slab`, `reinforced_tuff_stairs`) and the other wood/stone/glass/copper families |

**Package.** `securitycraft.hmod`, **0.2.50**, **245,703 B**, SHA-256
`f1bd4a059b55375d39ec0cc8f61d2af874a33f344a66c824c88ff1eaa1720cd2`, **466 entries**, no packed
`Cargo.lock`. Supersedes 0.2.49 (`bf6c694f…5469b0`, 243,633 B, 460 entries): the bytes differ by the
version string and this pair's six new content entries plus its conversion rule/glue.

### Deviations recorded by this slice

1. **The jar's recipes that produce `reinforced_chiseled_tuff_bricks` are not carried**, exactly
   as for the other pairs: the shaped recipe from two `reinforced_tuff_brick_slab` and the
   stonecutting recipes from `reinforced_polished_tuff`, `reinforced_tuff_bricks` and
   `reinforced_tuff` cite it as result; the reinforcer supplies the converted blocks instead,
   and the derived tuff blocks are not yet carried.
2. **The state rides the position-keyed stash**, as in 0.2.15–0.2.49: simple reinforced blocks
   have no block entity, so upstream's save→set→load-back is approximated by a stash that is
   not saved.
3. **No mirrored variant**: unlike `reinforced_stone`, the jar's chiseled tuff bricks cube
   blockstate is a single variant with no mirrored mesh, carried byte-for-byte as found.
4. **Hardness 1.5, iron-block sounds**: the port's reinforced-family convention (inherited
   vanilla chiseled tuff bricks hardness; the stable sound group used for every reinforced
   pair).

### Changelog (0.2.50)

> The chiseled tuff bricks cube pair is carried and proven in game at pin `11cd443`: the jar's
> single-variant cube blockstate, cube mesh, item model and loot table (zero
> `builtin/entity`, parent into the already-carried `reinforced_cube_column` with the vanilla
> `minecraft:block/chiseled_tuff_bricks` and `minecraft:block/chiseled_tuff_bricks_top`
> textures), a thirty-seventh conversion pair in the existing single pair table copying no
> properties (26.3 `minecraft:chiseled_tuff_bricks` has an empty schema, one state), and the
> block item bound to the reinforced item part. Phase 59 converts a placed
> `minecraft:chiseled_tuff_bricks` to `securitycraft:reinforced_chiseled_tuff_bricks` read from
> parsed `ctl block` via the owner's gameplay interact (the op-gated harness commands of phase
> 56 are not used and stay green), inverted by `SELFTEST=chiseled-tuff-bricks-cube`; phase 58
> and all earlier phases stay green in the same leg. Version 0.2.50.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

**Family:** the **polished tuff slab pair** (`reinforced_polished_tuff_slab` →
`minecraft:polished_tuff_slab`), the next reinforced-block family member after the chiseled
tuff bricks cube, from the same gap line *"the whole reinforced-block family"* (37 pairs
carried of the jar's 521 reinforced blockstates, 484 remaining; the tuff-family remainder is
`reinforced_polished_tuff_slab`, `reinforced_polished_tuff_stairs`,
`reinforced_tuff_brick_slab`, `reinforced_tuff_brick_stairs`, `reinforced_tuff_bricks`,
`reinforced_tuff_slab`, `reinforced_tuff_stairs`). Tier **deep**, same conversion shape (a
slab pair copying its `type` and `waterlogged` properties, as the oak slab pair and its
phase already do); no renderer, block entity or hook kind expected.
Gate first: inventory the jar's `reinforced_polished_tuff_slab` files (blockstate/model/item/
loot with sha256s, zero `builtin/entity`, leaf parents resolving to an already-carried chain
or a carried slab parent, and the 26.3 `minecraft:polished_tuff_slab` schema/state count cited
— re-derived at that slice's gate, not assumed from this one), stopping with
`blocked(<symbol>)` if a renderer is needed.

**In-game assertion that would prove it:** place a `minecraft:polished_tuff_slab` with a
non-default state (e.g. `type=top,waterlogged=true`), convert with the carried reinforcer
after closing any menu, and assert `securitycraft:reinforced_polished_tuff_slab` with both
properties copied from parsed `ctl block`; a new `SELFTEST=polished-tuff-slab` must invert the
copied state and end `EXIT:1`. Phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff
cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube),
phase 54 (tuff wall) and the earlier pairs must stay green in the same leg.

## Slice 51 — the polished tuff slab pair copying type and waterlogged — 0.2.51

**Slice.** The verbatim Next slice of slice 50: the polished tuff slab pair
(`reinforced_polished_tuff_slab` -> `minecraft:polished_tuff_slab`), the next
reinforced-block family member after the chiseled tuff bricks cube, in the
oak slab conversion shape, gate-green at pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`
(mixins `e59da909` unchanged). Class content, tier deep; the delivered shape is
unchanged (one more conversion pair in the existing single pair table, static
jar meshes, the tool-gated item conversion the earlier pairs use, and the
slab property set) — no new block entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The slab's own id —
blockstate, slab and slab-top model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Polished Tuff Slab"
and the stonecutting recipe producing it from reinforced tuff — is
`securitycraft:reinforced_polished_tuff_slab`. Its blockstate has three
variants keyed only on type (bottom naming the slab mesh, top naming the
slab-top mesh, double naming the already-carried reinforced polished tuff
cube mesh). That is the id this slice carries and converts to and from
`minecraft:polished_tuff_slab`.

**Gate first — no renderer gap.**
[`polishedtuffslab-inventory.log`](../../_shared/evidence/securitycraft/polishedtuffslab-inventory.log):
the jar's blockstate, slab mesh, slab-top mesh, item model and loot table
inventoried byte-for-byte (sha256s recorded: blockstate `8d770d58`, slab model
`3fabfb37`, slab-top model `e418ecbc`, item model `8d21dc01`, loot
`e5217a65`); zero builtin/entity (0 hits in 10 files scanned, including the
parents); the leaf parents into the already-carried slab parents
(`reinforced_slab` and `reinforced_slab_top`, both byte-identical to the jar,
sha256 `fda4a0d7` and `08c4b85d`), the double variant names the
already-carried `reinforced_polished_tuff` cube mesh (byte-identical,
`343e1acc`), and the chain ends at `reinforced_cube_all` and
`reinforced_block` (both byte-identical); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the oak slab)
declares `minecraft:polished_tuff_slab` with schema type
(bottom/double/top) by waterlogged (false/true), 6 states; the artefact
ReinforcedSlabBlock class constant pool names WATERLOGGED, SLAB_TYPE and
SimpleWaterloggedBlock, as for the oak slab. Both properties are therefore
copied, exactly as the oak slab pair does. No renderer, no missing parent ->
proceeded (no blocked symbol).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held thirty-seven pairs and the
slab set covered only the oak slab. Forwarded `cargo test --offline`
`BUILD_LOCAL` unset
([`polishedtuffslab-red.log`](../../_shared/evidence/securitycraft/polishedtuffslab-red.log)):
142 passed / 2 failed, EXIT 101 — pair map None vs the polished tuff slab,
and converted state bare id vs the expected type and waterlogged copy.

The pair table gained the thirty-eighth pair (grew to 38 entries) — the same
single table the walls, cubes and oak slab ride; `converted_properties`
selects the existing slab set for both polished tuff slab ids; the item was
bound in `Hooks::register` to the reinforced item part only (the cube and
oak slab precedent: conversion runs on the tool use, no block-scoped part).
144 tests pass.

**Authorization note (why phase 60 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 60 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58 and 59 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the thirty-eighth conversion pair in both directions,
  copying type and waterlogged for the slab.
- Carried content: the jar's three-variant blockstate, slab mesh, slab-top
  mesh and item model byte-for-byte, a 26.3 item definition, block
  declaration (polished tuff slab template, hardness 1.5), single-item loot
  table (see deviation 2), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla polished tuff
  texture through the carried reinforced slab parents, and the double
  variant reuses the carried reinforced polished tuff cube mesh.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 60 — place
  `minecraft:polished_tuff_slab[type=top,waterlogged=true]` in phase 55's
  cell, close any menu, convert with the carried reinforcer (gameplay
  interact by the owner, no fixed face for the half-height top slab as in
  phase 27), assert the reinforced id with both properties copied from
  parsed ctl block; `SELFTEST=polished-tuff-slab` inverts the waterlogged
  copy and ends EXIT:1.
- Version: bumped to 0.2.51 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.51)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset for forwarded
test/lint/build and set only for the scoped local check/fits lease
(`HORIZON_SDK_BASE` to the 11cd443 channel, from the port dir, fits against
the full pin), the launcher step and the offscreen e2e legs the port's
ladder requires. Logs in `../_shared/evidence/securitycraft/` (canonical e2e
copies in `../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_slab, reinforced_slab_top and the double mesh already carried byte-identical, 26.3 polished tuff slab type by waterlogged, 6 states (polishedtuffslab-inventory.log) |
| Red | 142 passed / 2 failed, pair map and both-property copy (above) |
| `cargo test --offline` | 144 passed, 0 failed (polishedtuffslab-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (polishedtuffslab-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 0b66b99a both times (polishedtuffslab-build1.log, build2.log) |
| check + fits (local lease, BUILD_LOCAL=1, HORIZON_SDK_BASE to the 11cd443 channel, from ports/securitycraft) | 0.2.51 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (polishedtuffslab-check-fits-local.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (polishedtuffslab-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (polishedtuffslab-check-recipe-types.log) |
| Launcher build | compiling securitycraft (1 of 1), native-11cd443-4c53e0d2498d built, EXIT 0 (polishedtuffslab-launcher-build.log) |
| In-game PASS (phases 1-60) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-polishedtuffslab-default.log, copy in repin-11cd443/) |
| SELFTEST=polished-tuff-slab | FAIL + EXIT:1 at phase 60 (securitycraft-e2e/e2e-11cd443-selftest-polishedtuffslab.log, copy in repin-11cd443/) |

Phase 60 quoted from the default leg:

```
vanilla polished tuff slab before: minecraft:polished_tuff_slab / minecraft:polished_tuff_slab[type=top,waterlogged=true]
screen before the polished tuff slab conversion: playing
reinforcer on the vanilla polished tuff slab: {"block":{"block":"securitycraft:reinforced_polished_tuff_slab","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_polished_tuff_slab[type=top,waterlogged=true]"},"block_before":"minecraft:polished_tuff_slab[type=top,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
polished tuff slab after the reinforcer: securitycraft:reinforced_polished_tuff_slab / securitycraft:reinforced_polished_tuff_slab[type=top,waterlogged=true]
PASS-polished-tuff-slab: a placed vanilla minecraft:polished_tuff_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_tuff_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 59
(chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57
(polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube),
phase 54 (tuff wall) and every earlier phase stay green in the same leg.
`SELFTEST=polished-tuff-slab` inverts the waterlogged copy and fails exactly
there: expected waterlogged NOT to be copied, EXIT:1. No new screenshot leg
for this pair: the claim is parsed ctl block state, stated explicitly; the
leg's pre-existing phase-18 disguise screenshot assertion is unchanged and
green in the same PASS leg. No screenshot was taken for phase 60.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-60 PASS + EXIT:0; selftest failed
at its own phase-60 assertion, EXIT:1). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-27,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-28.log`, following slices 23-50, and no new stray
slot log appeared after the legs. The slot-wrapper captures are kept as
`polishedtuffslab-e2e-{default,selftest}-slot.log` (written with braces in
the slice report). The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_polished_tuff_slab block/item -> minecraft:polished_tuff_slab conversion | tested — phase 60 in game at 11cd443, inverted by SELFTEST=polished-tuff-slab |
| type and waterlogged copied (non-default type=top, waterlogged=true) | tested — phase 60, both values read from parsed ctl block; unit tests a_polished_tuff_slab_pair_converts_both_ways and converting_a_polished_tuff_slab_copies_type_and_waterlogged |
| reverse conversion (reinforced polished tuff slab -> vanilla slab) | unit test (above) |
| carried jar meshes, parent chain and 26.3 6-state schema | tested — polishedtuffslab-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 60 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-59 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube) green in the same leg | tested — phases 1-60 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 483 of the jar's 521 reinforced blockstates remain uncarried (38 carried), including the tuff-family remainder (reinforced_polished_tuff_stairs, reinforced_tuff_brick_slab, reinforced_tuff_brick_stairs, reinforced_tuff_bricks, reinforced_tuff_slab, reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.51, 248,349 B, SHA-256
`0b66b99a0325fd88650b245c8f6fece4ef4e3a3bff77ace647007f90885a0e80`, 473
entries, no packed Cargo.lock. Supersedes 0.2.50 (`f1bd4a05`, 245,703 B,
466 entries): the bytes differ by the version string and this pair's seven
new content entries plus its conversion rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_polished_tuff_slab is not carried,
   exactly as for the other pairs: the stonecutting recipe from reinforced
   tuff (result count 2) cites it; the reinforcer supplies the converted
   blocks instead.
2. The double-slab set_count 2 loot function is not carried — the port
   carries the reinforced-family single-item loot table, as for the oak slab
   pair (slice 18 deviation 2); the jar loot is inventoried in the gate log.
3. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
4. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla polished tuff hardness; the stable sound group used
   for every reinforced pair).

### Changelog (0.2.51)

> The polished tuff slab pair is carried and proven in game at pin 11cd443:
> the jar three-variant blockstate, slab and slab-top meshes and item model
> byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced slab parents, double variant reusing the carried reinforced
> polished tuff cube mesh), a thirty-eighth conversion pair in the existing
> single pair table copying type and waterlogged (26.3
> minecraft:polished_tuff_slab declares type by waterlogged, six states, and
> the artefact slab class declares WATERLOGGED), and the block item bound to
> the reinforced item part. Phase 60 converts a placed
> minecraft:polished_tuff_slab[type=top,waterlogged=true] to
> securitycraft:reinforced_polished_tuff_slab with both properties copied,
> read from parsed ctl block via the owner's gameplay interact after closing
> any menu (the op-gated harness commands of phase 56 are not used and stay
> green), inverted by SELFTEST=polished-tuff-slab; phases 59, 58, 57, 56, 55
> and 54 and all earlier phases stay green in the same leg. Version 0.2.51.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 52 — the polished tuff stairs pair copying facing, half, shape and waterlogged — 0.2.52

**Slice.** The verbatim Next slice of slice 51: the polished tuff stairs pair
(`reinforced_polished_tuff_stairs` -> `minecraft:polished_tuff_stairs`), the next
reinforced-block family member after the polished tuff slab, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Polished Tuff Stairs"
and the stonecutting recipe producing it from reinforced tuff — is
`securitycraft:reinforced_polished_tuff_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:polished_tuff_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`polishedtuffstairs-inventory.log`](../../_shared/evidence/securitycraft/polishedtuffstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `f56bf08b`, straight model
`a53bb936`, inner model `1d2db8bf`, outer model `83c5f9f3`, item model
`66ddb702`, loot `a75ac838`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block` and
`reinforced_block`, byte-identical); the prepared 26.3 `model-states.json`
(re-derived at this gate, not assumed from the oak stairs) declares
`minecraft:polished_tuff_stairs` with schema facing (east/north/south/west) by
half (bottom/top) by shape (inner_left/inner_right/outer_left/outer_right/
straight) by waterlogged (false/true), 80 states — the same schema as
`minecraft:oak_stairs`.

The ruling the brief required settling explicitly: the jar blockstate's forty
variants omit waterlogged because the meshes do not vary by it (the same
omission as the wall and fence blockstates, whose slices copy waterlogged),
and slice 16's oak-stair set (`CONVERTED_PROPERTIES`, facing/half/shape only)
followed the blockstate and dropped it. Against that, the artefact class
`ReinforcedStairsBlock` declares its own `public static final BooleanProperty
WATERLOGGED` alongside FACING, HALF and SHAPE, implements
`SimpleWaterloggedBlock`, and its constructor registers the default state
facing=north, half=bottom, shape=straight, waterlogged=false (javap of the
jar class, quoted in the gate log). Upstream `convertTo*` copies every source
property the target declares, and the target declares waterlogged, so the
settled ruling is: copy facing, half, shape and waterlogged. The same
correction is applied to the oak stair set in this slice: slice 16's in-game
leg placed waterlogged=false, the default, so its expected converted state is
unchanged and phase 25 stays green in the same leg. No renderer, no missing
parent -> proceeded (no blocked symbol, and not blocked on the ruling).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` (plus the corrected oak waterlogged expectation) while the
pair table still held thirty-eight pairs and the stairs set held three.
Forwarded `cargo test --offline` `BUILD_LOCAL` unset
([`polishedtuffstairs-red.log`](../../_shared/evidence/securitycraft/polishedtuffstairs-red.log)):
143 passed / 3 failed, EXIT 101 — pair map None vs the polished tuff stairs,
converted state bare id vs the expected four-property copy, and the oak
waterlogged copy.

The pair table gained the thirty-ninth pair (grew to 39 entries) — the same
single table the walls, cubes, oak stairs and oak slab ride;
`converted_properties` selects the existing stairs set (now four properties)
for both polished tuff stairs ids and for the corrected oak ids; the item was
bound in `Hooks::register` to the reinforced item part only (the cube, slab
and oak stairs precedent: conversion runs on the tool use, no block-scoped
part). 146 tests pass.

**Authorization note (why phase 61 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 61 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59 and 60 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the thirty-ninth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs; the oak stair
  set corrected to the same four (above).
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (polished tuff stairs template, hardness 1.5), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla polished tuff
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 61 — place
  `minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=polished-tuff-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.52 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.52)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset for forwarded
test/lint/build and set only for the scoped local check/fits lease
(`HORIZON_SDK_BASE` to the 11cd443 channel, from the port dir, fits against
the full pin), the launcher step and the offscreen e2e legs the port's
ladder requires, as in slices 49-51. Logs in `../_shared/evidence/securitycraft/`
(canonical e2e copies in `../_shared/evidence/securitycraft-e2e/` and
`repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 polished tuff stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (polishedtuffstairs-inventory.log) |
| Red | 143 passed / 3 failed, pair map, four-property copy and the corrected oak copy (above) |
| `cargo test --offline` | 146 passed, 0 failed (polishedtuffstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (polishedtuffstairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, bc974f84 both times (polishedtuffstairs-build1.log, build2.log) |
| check + fits (local lease, BUILD_LOCAL=1, HORIZON_SDK_BASE to the 11cd443 channel, from ports/securitycraft) | 0.2.52 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (polishedtuffstairs-check-fits-local.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (polishedtuffstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (polishedtuffstairs-check-recipe-types.log) |
| Launcher build | compiling securitycraft (1 of 1), native-11cd443-e2c106f4da0b built, EXIT 0 (polishedtuffstairs-launcher-build.log) |
| In-game PASS (phases 1-61) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-polishedtuffstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=polished-tuff-stairs | FAIL + EXIT:1 at phase 61 (securitycraft-e2e/e2e-11cd443-selftest-polishedtuffstairs.log, copy in repin-11cd443/) |

Phase 61 quoted from the default leg:

```
vanilla polished tuff stairs before: minecraft:polished_tuff_stairs / minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the polished tuff stairs conversion: playing
reinforcer on the vanilla polished tuff stairs: {"block":{"block":"securitycraft:reinforced_polished_tuff_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
polished tuff stairs after the reinforcer: securitycraft:reinforced_polished_tuff_stairs / securitycraft:reinforced_polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-polished-tuff-stairs: a placed vanilla minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_tuff_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 60
(polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every earlier
phase stay green in the same leg, including phase 25 (oak stairs, now copying
waterlogged=false, its placed value). `SELFTEST=polished-tuff-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to be
copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed ctl
block state, stated explicitly; the leg's pre-existing phase-18 disguise
screenshot assertion is unchanged and green in the same PASS leg. No
screenshot was taken for phase 61.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-61 PASS + EXIT:0; selftest failed
at its own phase-61 assertion, EXIT:1). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-28,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-29.log`, following slices 23-51, and no new stray
slot log appeared after the legs. The slot-wrapper captures are kept as
`polishedtuffstairs-e2e-{default,selftest}-slot.log` (written with braces in
the slice report). The canonical PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_polished_tuff_stairs block/item -> minecraft:polished_tuff_stairs conversion | tested — phase 61 in game at 11cd443, inverted by SELFTEST=polished-tuff-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 61, all four values read from parsed ctl block; unit tests a_polished_tuff_stairs_pair_converts_both_ways and converting_a_polished_tuff_stairs_copies_all_four_properties |
| oak stairs waterlogged now copied (the settled ruling applied to the earlier pair) | tested — unit test converting_copies_the_shared_blockstate_properties (true copied); phase 25 stays green in the same leg with its placed waterlogged=false |
| reverse conversion (reinforced polished tuff stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — polishedtuffstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 61 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-60 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab) green in the same leg | tested — phases 1-61 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 482 of the jar's 521 reinforced blockstates remain uncarried (39 carried), including the tuff-family remainder (reinforced_tuff_brick_slab, reinforced_tuff_brick_stairs, reinforced_tuff_bricks, reinforced_tuff_slab, reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.52, 251,812 B, SHA-256
`bc974f84233fcbdc5d1af10e567e93776a3773452042e99c69edc5a340ca6194`, 481
entries, no packed Cargo.lock. Supersedes 0.2.51 (`0b66b99a`, 248,349 B,
473 entries): the bytes differ by the version string and this pair's eight
new content entries plus its conversion rule, glue and the oak stairs
waterlogged correction.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_polished_tuff_stairs are not carried,
   exactly as for the other pairs: the crafting and stonecutting recipes from
   reinforced tuff cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla polished tuff hardness; the stable sound group used
   for every reinforced pair).
4. The oak stairs set is corrected by this slice (waterlogged copied), as
   recorded in the gate above: slice 16 dropped it following the jar
   blockstate's model-invariant variants. No in-game state changes for the
   oak pair's proven leg, which placed the default waterlogged=false.

### Changelog (0.2.52)

> The polished tuff stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a thirty-ninth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:polished_tuff_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED and implements SimpleWaterloggedBlock, settling the
> ruling the oak stair set had dropped; the oak set is corrected to the same
> four), and the block item bound to the reinforced item part. Phase 61
> converts a placed
> minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_polished_tuff_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=polished-tuff-stairs; phases 60, 59,
> 58, 57, 56, 55 and 54 and all earlier phases stay green in the same leg.
> Version 0.2.52.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the tuff brick slab pair (`reinforced_tuff_brick_slab` ->
`minecraft:tuff_brick_slab`), the next reinforced-block family member after
the polished tuff stairs, from the same gap line (the whole reinforced-block
family; 39 pairs carried of the jar's 521 reinforced blockstates, 482
remaining; the tuff-family remainder is reinforced_tuff_brick_slab,
reinforced_tuff_brick_stairs, reinforced_tuff_bricks, reinforced_tuff_slab,
reinforced_tuff_stairs). Tier deep, same conversion shape as the polished
tuff slab pair (copying type and waterlogged; the slab waterlogged ruling is
already settled by ReinforcedSlabBlock); no renderer, block entity or hook
kind expected.

Gate first: inventory the jar reinforced_tuff_brick_slab files (blockstate
with its type variants, slab and slab-top meshes, item model and loot with
sha256s, zero builtin/entity, leaf parents resolving to the already-carried
reinforced slab parents, the double variant's mesh, and the 26.3
minecraft:tuff_brick_slab schema and state count re-derived at that gate,
not assumed from this one). Stop with blocked(symbol) if a renderer is
needed.

In-game assertion that would prove it: place a
minecraft:tuff_brick_slab[type=top,waterlogged=true], convert with the
carried reinforcer after closing any menu, and assert
securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=true] from
parsed ctl block; a new SELFTEST=tuff-brick-slab must invert the waterlogged
copy and end EXIT:1. Phase 61 (polished tuff stairs), phase 60 (polished tuff
slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube),
phase 57 (polished tuff cube), phase 56 (command authorization), phase 55
(tuff cube), phase 54 (tuff wall) and the earlier pairs must stay green in
the same leg.

## Slice 53 — the tuff brick slab pair copying type and waterlogged — 0.2.53

**Slice.** The verbatim Next slice of slice 52: the tuff brick slab pair
(`reinforced_tuff_brick_slab` -> `minecraft:tuff_brick_slab`), the next
reinforced-block family member after the polished tuff stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the slab property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The slab's own id —
blockstate, slab and slab-top model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Tuff Brick Slab"
and the crafting/stonecutting recipes producing it from reinforced tuff bricks
and reinforced tuff — is `securitycraft:reinforced_tuff_brick_slab`. Its
blockstate has three variants keyed only on type (bottom naming the slab mesh,
top naming the slab-top mesh, double naming the reinforced tuff bricks cube
mesh). That is the id this slice carries and converts to and from
`minecraft:tuff_brick_slab`.

**Gate first — no renderer gap.**
[`tuffbrickslab-inventory.log`](../../_shared/evidence/securitycraft/tuffbrickslab-inventory.log):
the jar's blockstate, slab mesh, slab-top mesh, double mesh, item model and
loot table inventoried byte-for-byte (sha256s recorded: blockstate `4d16b65c`,
slab model `ab8c0fed`, slab-top model `1650cac0`, double cube mesh
`30d6c09a`, item model `76335307`, loot `5f61538f`); zero builtin/entity
(0 hits in 11 files scanned, including the parents and the corrected double
mesh); the leaf parents into the already-carried slab parents
(`reinforced_slab` and `reinforced_slab_top`, both byte-identical to the jar,
sha256 `fda4a0d7` and `08c4b85d`); the double variant names the
`reinforced_tuff_bricks` cube mesh, whose parent `reinforced_cube_all` is
already carried byte-identical — that one mesh file is carried with this slab
so the double variant resolves (the cube blockstate pair itself is not
carried by this slice and stays in the remaining list); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the polished
tuff slab) declares `minecraft:tuff_brick_slab` with schema type
(bottom/double/top) by waterlogged (false/true), 6 states; the artefact
ReinforcedSlabBlock class declares WATERLOGGED, SLAB_TYPE and
SimpleWaterloggedBlock (re-derived at this gate). Both properties are
therefore copied, exactly as the oak and polished tuff slab pairs do (the
slab waterlogged ruling settled in slice 52). No renderer, no missing parent
-> proceeded (no blocked symbol).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held thirty-nine pairs and the
slab set covered only the oak and polished tuff slabs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`tuffbrickslab-red.log`](../../_shared/evidence/securitycraft/tuffbrickslab-red.log)):
146 passed / 2 failed, EXIT 101 — pair map None vs the tuff brick slab, and
converted state bare id vs the expected type and waterlogged copy.

The pair table gained the fortieth pair (grew to 40 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing slab set for both tuff
brick slab ids; the item was bound in `Hooks::register` to the reinforced
item part only (the cube and slab precedent: conversion runs on the tool use,
no block-scoped part). 148 tests pass.

**Authorization note (why phase 62 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 62 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60 and 61 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the fortieth conversion pair in both directions,
  copying type and waterlogged for the slab.
- Carried content: the jar's three-variant blockstate, slab mesh, slab-top
  mesh, double cube mesh and item model byte-for-byte, a 26.3 item definition,
  block declaration (tuff brick slab template, hardness 1.5), single-item loot
  table (see deviation 2), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla tuff bricks
  texture through the carried reinforced slab parents, and the cube parent
  chain was already carried.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 62 — place
  `minecraft:tuff_brick_slab[type=top,waterlogged=true]` in phase 55's cell,
  close any menu, convert with the carried reinforcer (gameplay interact by
  the owner, no fixed face for the half-height top slab as in phases 27/60),
  assert the reinforced id with both properties copied from parsed ctl block;
  `SELFTEST=tuff-brick-slab` inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.53 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.53)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-52. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 11 files, parents reinforced_slab/reinforced_slab_top already carried byte-identical, double mesh reinforced_tuff_bricks carried with this slab (parent reinforced_cube_all carried), 26.3 tuff_brick_slab type by waterlogged, 6 states, ReinforcedSlabBlock declares WATERLOGGED (tuffbrickslab-inventory.log) |
| Red | 146 passed / 2 failed, pair map and both-property copy (above) |
| `cargo test --offline` | 148 passed, 0 failed (tuffbrickslab-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (tuffbrickslab-lint.log, copied to sdk-clippy.log; first lint run failed on one fmt line join in support.rs, fixed and re-run green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, a72fedc5 both times (tuffbrickslab-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.53 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (tuffbrickslab-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (tuffbrickslab-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (tuffbrickslab-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-d91a91a9a812 built, EXIT 0 (tuffbrickslab-launcher-build.log) |
| In-game PASS (phases 1-62) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-tuffbrickslab-default.log, copy in repin-11cd443/) |
| SELFTEST=tuff-brick-slab | FAIL + EXIT:1 at phase 62 (securitycraft-e2e/e2e-11cd443-selftest-tuffbrickslab.log, copy in repin-11cd443/) |

Phase 62 quoted from the default leg:

```
vanilla tuff brick slab before: minecraft:tuff_brick_slab / minecraft:tuff_brick_slab[type=top,waterlogged=true]
screen before the tuff brick slab conversion: playing
reinforcer on the vanilla tuff brick slab: {"block":{"block":"securitycraft:reinforced_tuff_brick_slab","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=true]"},"block_before":"minecraft:tuff_brick_slab[type=top,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
tuff brick slab after the reinforcer: securitycraft:reinforced_tuff_brick_slab / securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=true]
PASS-tuff-brick-slab: a placed vanilla minecraft:tuff_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_tuff_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 61
(polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled
tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff
cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54
(tuff wall) and every earlier phase stay green in the same leg.
`SELFTEST=tuff-brick-slab` inverts the waterlogged copy and fails exactly
there: expected waterlogged NOT to be copied, EXIT:1. No new screenshot leg
for this pair: the claim is parsed ctl block state, stated explicitly; the
leg's pre-existing phase-18 disguise screenshot assertion is unchanged and
green in the same PASS leg. No screenshot was taken for phase 62.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-62 PASS + EXIT:0; selftest failed
at its own phase-62 assertion, EXIT:1; the first default-leg invocation
exited 127 before any game ran on a relative script path and was retried
with the absolute path, no game verdict from that attempt). The duplicate
truncated capture `repin-11cd443/e2e-default-slot.log` (byte-identical to
captures 24-29, 83,144 B, sha256 40019c04) was again present before the legs;
it was renamed to `slot-default-capture-30.log`, following slices 23-52, and
no new stray slot log appeared after the legs. The slot-wrapper captures are
kept as `tuffbrickslab-e2e-{default,selftest}-slot.log`. The canonical
PASS/FAIL verdict logs are untouched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_tuff_brick_slab block/item -> minecraft:tuff_brick_slab conversion | tested — phase 62 in game at 11cd443, inverted by SELFTEST=tuff-brick-slab |
| type and waterlogged copied (non-default type=top, waterlogged=true) | tested — phase 62, both values read from parsed ctl block; unit tests a_tuff_brick_slab_pair_converts_both_ways and converting_a_tuff_brick_slab_copies_type_and_waterlogged |
| reverse conversion (reinforced tuff brick slab -> vanilla slab) | unit test (above) |
| carried jar meshes, parent chain, double mesh and 26.3 6-state schema | tested — tuffbrickslab-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 62 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-61 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs) green in the same leg | tested — phases 1-62 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 481 of the jar's 521 reinforced blockstates remain uncarried (40 carried), including the tuff-family remainder (reinforced_tuff_brick_stairs, reinforced_tuff_bricks, reinforced_tuff_slab, reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.53, 254,438 B, SHA-256
`a72fedc5df98da8d219d66589d9c1e7bfca3b0230e9e24b8156a861332f369dd`, 489
entries, no packed Cargo.lock. Supersedes 0.2.52 (`bc974f84`, 251,812 B,
481 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, slab and slab-top meshes, the double cube
mesh, item model, 26.3 item definition, block declaration and loot table)
plus its conversion rule and glue.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_tuff_brick_slab are not carried,
   exactly as for the other pairs: the crafting recipe from reinforced tuff
   bricks and the stonecutting recipes from reinforced polished tuff,
   reinforced tuff bricks and reinforced tuff cite it; the reinforcer supplies
   the converted blocks instead.
2. The double-slab set_count 2 loot function is not carried — the port
   carries the reinforced-family single-item loot table, as for the oak and
   polished tuff slab pairs; the jar loot is inventoried in the gate log.
3. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
4. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla tuff bricks hardness; the stable sound group used for
   every reinforced pair).
5. The reinforced_tuff_bricks cube mesh is carried with this slab (the double
   variant names it) although the cube pair's blockstate is not carried yet;
   only the mesh file travels, no cube block/item/loot is registered by this
   slice, and reinforced_tuff_bricks stays in the remaining count.

### Changelog (0.2.53)

> The tuff brick slab pair is carried and proven in game at pin 11cd443:
> the jar three-variant blockstate, slab and slab-top meshes, the double
> cube mesh and item model byte-for-byte (zero builtin/entity, parents into
> the already-carried reinforced slab parents), a fortieth conversion pair
> in the existing single pair table copying type and waterlogged (26.3
> minecraft:tuff_brick_slab declares type by waterlogged, six states, and
> the artefact slab class declares WATERLOGGED), and the block item bound to
> the reinforced item part. Phase 62 converts a placed
> minecraft:tuff_brick_slab[type=top,waterlogged=true] to
> securitycraft:reinforced_tuff_brick_slab with both properties copied,
> read from parsed ctl block via the owner's gameplay interact after closing
> any menu (the op-gated harness commands of phase 56 are not used and stay
> green), inverted by SELFTEST=tuff-brick-slab; phases 61, 60, 59, 58, 57, 56,
> 55 and 54 and all earlier phases stay green in the same leg. Version 0.2.53.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the tuff brick stairs pair (`reinforced_tuff_brick_stairs` ->
`minecraft:tuff_brick_stairs`), the next reinforced-block family member after
the tuff brick slab, from the same gap line (the whole reinforced-block
family; 40 pairs carried of the jar's 521 reinforced blockstates, 481
remaining; the tuff-family remainder is reinforced_tuff_brick_stairs,
reinforced_tuff_bricks, reinforced_tuff_slab, reinforced_tuff_stairs). Tier
deep, same conversion shape as the polished tuff stairs pair (copying facing,
half, shape and waterlogged; the stairs waterlogged ruling settled in slice
52); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_tuff_brick_stairs files (blockstate
with its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:tuff_brick_stairs schema and state count re-derived at that gate,
not assumed from this one). Stop with blocked(symbol) if a renderer is
needed.

In-game assertion that would prove it: place a
minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=tuff-brick-stairs must invert the
waterlogged copy and end EXIT:1. Phase 62 (tuff brick slab), phase 61
(polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled
tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff
cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54
(tuff wall) and the earlier pairs must stay green in the same leg.

## Slice 54 — the tuff brick stairs pair copying facing, half, shape and waterlogged — 0.2.54

**Slice.** The verbatim Next slice of slice 53: the tuff brick stairs pair
(`reinforced_tuff_brick_stairs` -> `minecraft:tuff_brick_stairs`), the next
reinforced-block family member after the tuff brick slab, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Tuff Brick Stairs"
and the crafting/stonecutting recipes producing it from reinforced tuff bricks,
reinforced polished tuff and reinforced tuff — is
`securitycraft:reinforced_tuff_brick_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:tuff_brick_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`tuffbrickstairs-inventory.log`](../../_shared/evidence/securitycraft/tuffbrickstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `180d1bf7`, straight model
`57350c38`, inner model `3120af09`, outer model `aa7211ec`, item model
`5c465040`, loot `f16935c4`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the polished
tuff stairs) declares `minecraft:tuff_brick_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states — the same schema as `minecraft:polished_tuff_stairs`.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak and polished tuff stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty pairs and the stairs
set covered only the oak and polished tuff stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`tuffbrickstairs-red.log`](../../_shared/evidence/securitycraft/tuffbrickstairs-red.log)):
148 passed / 2 failed, EXIT 101 — pair map None vs the tuff brick stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-first pair (grew to 41 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both tuff
brick stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the polished tuff stairs precedent: conversion runs on the
tool use, no block-scoped part). 150 tests pass.

**Authorization note (why phase 63 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 63 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61 and 62 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-first conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (tuff brick stairs template, hardness 1.5), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla tuff bricks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 63 — place
  `minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=tuff-brick-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.54 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.54)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-53. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 tuff_brick_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (tuffbrickstairs-inventory.log) |
| Red | 148 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 150 passed, 0 failed (tuffbrickstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (tuffbrickstairs-lint.log, copied to sdk-clippy.log; first lint run failed on one fmt line join in support.rs, fixed and re-run green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 7322efe4 both times (tuffbrickstairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.54 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (tuffbrickstairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (tuffbrickstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (tuffbrickstairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-8800bffc51f8 built, EXIT 0 (tuffbrickstairs-launcher-build.log) |
| In-game PASS (phases 1-63) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-tuffbrickstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=tuff-brick-stairs | FAIL + EXIT:1 at phase 63 (securitycraft-e2e/e2e-11cd443-selftest-tuffbrickstairs.log, copy in repin-11cd443/) |

Phase 63 quoted from the default leg:

```
vanilla tuff brick stairs before: minecraft:tuff_brick_stairs / minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the tuff brick stairs conversion: playing
reinforcer on the vanilla tuff brick stairs: {"block":{"block":"securitycraft:reinforced_tuff_brick_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
tuff brick stairs after the reinforcer: securitycraft:reinforced_tuff_brick_stairs / securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-tuff-brick-stairs: a placed vanilla minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_tuff_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 62
(tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff
slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube),
phase 57 (polished tuff cube), phase 56 (command authorization), phase 55
(tuff cube), phase 54 (tuff wall) and every earlier phase stay green in the
same leg. `SELFTEST=tuff-brick-stairs` inverts the waterlogged copy and fails
exactly there: expected waterlogged NOT to be copied, EXIT:1. No new
screenshot leg for this pair: the claim is parsed ctl block state, stated
explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 63.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-63 PASS + EXIT:0; selftest failed
at its own phase-63 assertion, EXIT:1). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-30,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-31.log` following slices 23-53, reappeared
byte-identical after the legs and was renamed again to
`slot-default-capture-32.log`. No canonical verdict log was touched. The
slot-wrapper captures are kept as `tuffbrickstairs-e2e-{default,selftest}-slot.log`.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_tuff_brick_stairs block/item -> minecraft:tuff_brick_stairs conversion | tested — phase 63 in game at 11cd443, inverted by SELFTEST=tuff-brick-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 63, all four values read from parsed ctl block; unit tests a_tuff_brick_stairs_pair_converts_both_ways and converting_a_tuff_brick_stairs_copies_all_four_properties |
| reverse conversion (reinforced tuff brick stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — tuffbrickstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 63 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-62 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab) green in the same leg | tested — phases 1-63 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 480 of the jar's 521 reinforced blockstates remain uncarried (41 carried), including the tuff-family remainder (reinforced_tuff_bricks, reinforced_tuff_slab, reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.54, 257,361 B, SHA-256
`7322efe4284cfda735a494970663ba0a17b38eaa025ad0756d06bce8f0a70fdf`, 497
entries, no packed Cargo.lock. Supersedes 0.2.53 (`a72fedc5`, 254,438 B,
489 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue. Note the `reinforced_tuff_bricks` cube mesh carried by slice
53 for the slab double variant stays in the package; the cube pair's
blockstate is still not carried (see Next slice).

### Deviations recorded by this slice

1. The jar recipes producing reinforced_tuff_brick_stairs are not carried,
   exactly as for the other pairs: the crafting recipe from reinforced tuff
   bricks and the stonecutting recipes from reinforced polished tuff,
   reinforced tuff bricks and reinforced tuff cite it; the reinforcer supplies
   the converted blocks instead. The jar loot table (single item,
   survives_explosion) is carried byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla tuff bricks hardness; the stable sound group used
   for every reinforced pair).

### Changelog (0.2.54)

> The tuff brick stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-first conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:tuff_brick_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 63 converts a placed
> minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_tuff_brick_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=tuff-brick-stairs; phases 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.54.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the tuff bricks cube pair (`reinforced_tuff_bricks` ->
`minecraft:tuff_bricks`), the next reinforced-block family member after the
tuff brick stairs, from the same gap line (the whole reinforced-block
family; 41 pairs carried of the jar's 521 reinforced blockstates, 480
remaining; the tuff-family remainder is reinforced_tuff_bricks,
reinforced_tuff_slab, reinforced_tuff_stairs). Tier deep, same conversion
shape as the propertyless tuff cube pair (phase 55, copying no properties);
no renderer, block entity or hook kind expected. Its cube mesh is already
carried byte-for-byte with the tuff brick slab (slice 53, for the double
variant), so this slice adds only the cube blockstate pair, block
declaration, loot, lang, creative-tab and pickaxe-tag entries, its PAIRS
entry and its item binding.

Gate first: inventory the jar reinforced_tuff_bricks files (blockstate, cube
mesh, item model and loot with sha256s, zero builtin/entity, leaf parent
resolving to the already-carried reinforced_cube_all/reinforced_block
parents, and the 26.3 minecraft:tuff_bricks schema re-derived at that gate).
Stop with blocked(symbol) if a renderer is needed.

In-game assertion that would prove it: place a minecraft:tuff_bricks,
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_tuff_bricks from parsed ctl block; a new
SELFTEST=tuff-bricks-cube must invert the conversion and end EXIT:1. Phase
63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff
stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks
cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase
56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and
the earlier pairs must stay green in the same leg.

## Slice 55 — the tuff bricks cube pair copying no properties — 0.2.55

**Slice.** The verbatim Next slice of slice 54: the tuff bricks cube pair
(`reinforced_tuff_bricks` -> `minecraft:tuff_bricks`), the next
reinforced-block family member after the tuff brick stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and no properties copied) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The cube's own id —
blockstate, cube model, item model and loot filenames, the loot entry name and
random_sequence, the lang line "Reinforced Tuff Bricks" and the crafting and
stonecutting recipes producing it from reinforced polished tuff and reinforced
tuff — is `securitycraft:reinforced_tuff_bricks`. Its blockstate is a single
unnamed variant naming the cube mesh. That is the id this slice carries and
converts to and from `minecraft:tuff_bricks`.

**Gate first — no renderer gap.**
[`tuffbrickscube-inventory.log`](../../_shared/evidence/securitycraft/tuffbrickscube-inventory.log):
the jar's blockstate, cube mesh, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `1e443abe`, cube model `30d6c09a`,
item model `7cfa8618`, loot `eb3edbb1`, jar sha256 `75ac9e73`); zero
builtin/entity (0 hits in 6 files scanned, including the parents); the cube
model was already carried byte-identical with the tuff brick slab (slice 53,
for the double variant), and its leaf parent resolves through the
already-carried `reinforced_cube_all` -> `reinforced_block` chain (both
byte-identical to the jar, sha256 `263a3bce` and `dae24b53`); the prepared
26.3 `model-states.json` (re-derived at this gate, not assumed from the tuff
cube) declares `minecraft:tuff_bricks` with an empty schema, 1 state. No
renderer, no missing parent -> proceeded (no blocked symbol). The same
inventory counts the jar's 521 reinforced blockstates: 41 carried before this
slice, 480 remaining before, **479 remaining after** (42 carried), including
the tuff-family remainder listed under Next slice.

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-one pairs. Forwarded
`cargo test --offline` `BUILD_LOCAL` unset
([`tuffbrickscube-red.log`](../../_shared/evidence/securitycraft/tuffbrickscube-red.log)):
150 passed / 2 failed, EXIT:101 — pair map None vs the tuff bricks cube in
both directions.

The pair table gained the forty-second pair (grew to 42 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` needs no new arm (the propertyless default empty
set covers this pair, exactly as the tuff cube pair of phase 55); the item was
bound in `Hooks::register` to the reinforced item part only (the cube
precedent: conversion runs on the tool use, no block-scoped part). 152 tests
pass.

**Authorization note (why phase 64 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 64 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62 and 63 use — not through the op-gated
reinforcer harness commands. Phase 56's level-0 guest refusal therefore cannot
block the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-second conversion pair in both directions,
  copying no properties for the cube.
- Carried content: the jar's single-variant blockstate and item model
  byte-for-byte (the cube mesh itself was already carried byte-for-byte with
  the tuff brick slab), a 26.3 item definition, block declaration (tuff bricks
  template, hardness 1.5), single-item loot table (see deviation 1), lang
  line, creative-tab and pickaxe-tag entries. No new texture and no new
  parent: the mesh uses the vanilla tuff bricks texture through the carried
  reinforced cube parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 64 — place `minecraft:tuff_bricks` in phase
  55's cell, close any menu, convert with the carried reinforcer (gameplay
  interact by the owner), assert the reinforced bare id from parsed ctl
  block; `SELFTEST=tuff-bricks-cube` inverts the conversion and ends EXIT:1.
- Version: bumped to 0.2.55 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.55)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-54. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/model/loot inventoried with sha256s, 0 builtin/entity in 6 files, cube mesh already carried byte-identical (slice 53), parents reinforced_cube_all/reinforced_block already carried byte-identical, 26.3 tuff_bricks empty schema, 1 state (tuffbrickscube-inventory.log) |
| Red | 150 passed / 2 failed, pair map both directions (above) |
| `cargo test --offline` | 152 passed, 0 failed (tuffbrickscube-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (tuffbrickscube-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, d0d2a41e both times (tuffbrickscube-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.55 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (tuffbrickscube-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (tuffbrickscube-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (tuffbrickscube-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-1767641d2bd4 built, EXIT 0 (tuffbrickscube-launcher-build.log) |
| In-game PASS (phases 1-64) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-tuffbrickscube-default.log, copy in repin-11cd443/) |
| SELFTEST=tuff-bricks-cube | FAIL + EXIT:1 at phase 64 (securitycraft-e2e/e2e-11cd443-selftest-tuffbrickscube.log, copy in repin-11cd443/) |

Phase 64 quoted from the default leg:

```
vanilla tuff bricks cube before: minecraft:tuff_bricks / minecraft:tuff_bricks
screen before the tuff bricks cube conversion: playing
reinforcer on the vanilla tuff bricks cube: {"block":{"block":"securitycraft:reinforced_tuff_bricks","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_tuff_bricks"},"block_before":"minecraft:tuff_bricks","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
tuff bricks cube after the reinforcer: securitycraft:reinforced_tuff_bricks / securitycraft:reinforced_tuff_bricks
PASS-tuff-bricks-cube: a placed vanilla minecraft:tuff_bricks converted to securitycraft:reinforced_tuff_bricks with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id is read from the parsed ctl block, and phase 63 (tuff brick
stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase
60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every earlier
phase stay green in the same leg. `SELFTEST=tuff-bricks-cube` inverts the
conversion and fails exactly there: expected the tuff bricks cube NOT to
convert, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18 disguise
screenshot assertion is unchanged and green in the same PASS leg. No
screenshot was taken for phase 64.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-64 PASS + EXIT:0; selftest failed
at its own phase-64 assertion, EXIT:1). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-32,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-33.log` following slices 23-54, and no new stray
slot log appeared after the legs. No canonical verdict log was touched. The
slot-wrapper captures are kept as `tuffbrickscube-e2e-{default,selftest}-slot.log`.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_tuff_bricks block/item -> minecraft:tuff_bricks conversion | tested — phase 64 in game at 11cd443, inverted by SELFTEST=tuff-bricks-cube |
| no properties copied (bare id, empty 26.3 schema, 1 state) | tested — phase 64, bare id read from parsed ctl block; unit tests a_reinforced_tuff_bricks_cube_converts_to_its_vanilla_counterpart and a_vanilla_tuff_bricks_converts_to_its_reinforced_counterpart |
| reverse conversion (reinforced tuff bricks -> vanilla tuff_bricks) | unit test (above) |
| carried jar meshes, parent chain and 26.3 1-state schema | tested — tuffbrickscube-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 64 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-63 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs) green in the same leg | tested — phases 1-64 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 479 of the jar's 521 reinforced blockstates remain uncarried (42 carried), including the tuff-family remainder (reinforced_tuff_slab, reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.55, 258,918 B, SHA-256
`d0d2a41e2d88c6019309dd627d35e56b23d75b232879d36e8957c66744bb76aa`, 502
entries, no packed Cargo.lock. Supersedes 0.2.54 (`7322efe4`, 257,361 B,
497 entries): the bytes differ by the version string and this pair's five
new content entries (blockstate, item model, 26.3 item definition, block
declaration and loot table) plus its conversion rule and glue. Note the
`reinforced_tuff_bricks` cube mesh carried by slice 53 for the slab double
variant was already in 0.2.54; this slice carries its blockstate pair.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_tuff_bricks are not carried,
   exactly as for the other pairs: the crafting recipe from reinforced
   polished tuff and the stonecutting recipes from reinforced polished tuff
   and reinforced tuff cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla tuff bricks hardness; the stable sound group used for
   every reinforced pair).

### Changelog (0.2.55)

> The tuff bricks cube pair is carried and proven in game at pin 11cd443:
> the jar single-variant blockstate and item model byte-for-byte (zero
> builtin/entity, cube mesh already carried with the tuff brick slab, parents
> into the already-carried reinforced cube parents), a forty-second
> conversion pair in the existing single pair table copying no properties
> (26.3 minecraft:tuff_bricks declares an empty schema, one state), and the
> block item bound to the reinforced item part. Phase 64 converts a placed
> minecraft:tuff_bricks to securitycraft:reinforced_tuff_bricks, read from
> parsed ctl block via the owner's gameplay interact after closing any menu
> (the op-gated harness commands of phase 56 are not used and stay green),
> inverted by SELFTEST=tuff-bricks-cube; phases 63, 62, 61, 60, 59, 58, 57,
> 56, 55 and 54 and all earlier phases stay green in the same leg. Version
> 0.2.55.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 56 — the tuff slab pair copying type and waterlogged — 0.2.56

**Slice.** The verbatim Next slice of slice 55: the tuff slab pair
(`reinforced_tuff_slab` -> `minecraft:tuff_slab`), the next
reinforced-block family member after the tuff bricks cube, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the slab property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The slab's own id —
blockstate, slab and slab-top model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Tuff Slab"
and the crafting/stonecutting recipes producing it from reinforced tuff
and reinforced polished tuff — is `securitycraft:reinforced_tuff_slab`. Its
blockstate has three variants keyed only on type (bottom naming the slab mesh,
top naming the slab-top mesh, double naming the reinforced tuff cube
mesh). That is the id this slice carries and converts to and from
`minecraft:tuff_slab`.

**Gate first — no renderer gap.**
[`tuffslab-inventory.log`](../../_shared/evidence/securitycraft/tuffslab-inventory.log):
the jar's blockstate, slab mesh, slab-top mesh, double mesh, item model and
loot table inventoried byte-for-byte (sha256s recorded: blockstate `21a66b58`,
slab model `9a152a60`, slab-top model `abb5c665`, double cube mesh
`0f3587f7`, item model `82812906`, loot `3a7b167d`, jar sha256 `75ac9e73`);
zero builtin/entity (0 hits in 10 files scanned, including the parents); the
leaf parents into the already-carried slab parents
(`reinforced_slab` and `reinforced_slab_top`, both byte-identical to the jar,
sha256 `fda4a0d7` and `08c4b85d`); the double variant names the
`reinforced_tuff` cube mesh, whose parent `reinforced_cube_all` ->
`reinforced_block` chain is already carried byte-identical (sha256s
`263a3bce` and `dae24b53`) — that mesh was carried with the tuff cube pair
(slice 47), so no new mesh or parent is needed for the double variant; the
prepared 26.3 `model-states.json` (re-derived at this gate, not assumed from
the tuff brick slab) declares `minecraft:tuff_slab` with schema type
(bottom/double/top) by waterlogged (false/true), 6 states; the artefact
ReinforcedSlabBlock class declares WATERLOGGED, SLAB_TYPE and
SimpleWaterloggedBlock (re-derived at this gate). Both properties are
therefore copied, exactly as the oak, polished tuff and tuff brick slab pairs
do (the slab waterlogged ruling settled in slices 51-53). No renderer, no
missing parent -> proceeded (no blocked symbol). The same inventory counts
the jar's 521 reinforced blockstates: 42 carried before this slice,
479 remaining before, **478 remaining after** (43 carried), including the
tuff-family remainder listed under Next slice.

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-two pairs and the
slab set covered only the oak, polished tuff and tuff brick slabs. Forwarded
`cargo test --offline` `BUILD_LOCAL` unset
([`tuffslab-red.log`](../../_shared/evidence/securitycraft/tuffslab-red.log)):
152 passed / 2 failed, EXIT 101 — pair map None vs the tuff slab, and
converted state bare id vs the expected type and waterlogged copy.

The pair table gained the forty-third pair (grew to 43 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing slab set for both tuff
slab ids; the item was bound in `Hooks::register` to the reinforced
item part only (the cube and slab precedent: conversion runs on the tool use,
no block-scoped part). 154 tests pass.

**Authorization note (why phase 65 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 65 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63 and 64 use — not through the op-gated
reinforcer harness commands. Phase 56's level-0 guest refusal therefore cannot
block the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-third conversion pair in both directions,
  copying type and waterlogged for the slab.
- Carried content: the jar's three-variant blockstate, slab mesh and slab-top
  mesh and item model byte-for-byte (the double cube mesh was already carried
  byte-for-byte with the tuff cube pair), a 26.3 item definition,
  block declaration (tuff slab template, hardness 1.5), single-item loot
  table (see deviation 2), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla tuff
  texture through the carried reinforced slab parents, and the cube parent
  chain was already carried.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 65 — place
  `minecraft:tuff_slab[type=top,waterlogged=true]` in phase 55's cell,
  close any menu, convert with the carried reinforcer (gameplay interact by
  the owner, no fixed face for the half-height top slab as in phases 27/60/62),
  assert the reinforced id with both properties copied from parsed ctl block;
  `SELFTEST=tuff-slab` inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.56 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.56)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-55. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_slab/reinforced_slab_top already carried byte-identical, double mesh reinforced_tuff already carried (parent reinforced_cube_all carried), 26.3 tuff_slab type by waterlogged, 6 states, ReinforcedSlabBlock declares WATERLOGGED (tuffslab-inventory.log) |
| Red | 152 passed / 2 failed, pair map and both-property copy (above) |
| `cargo test --offline` | 154 passed, 0 failed (tuffslab-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (tuffslab-lint.log, copied to sdk-clippy.log; first lint run failed on fmt joins in runtime.rs, fixed locally — the forwarded `cargo fmt` does not pull back — and re-run green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 071b24bd both times (tuffslab-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.56 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (tuffslab-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (tuffslab-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (tuffslab-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-265cb6c5dfd9 built, EXIT 0 (tuffslab-launcher-build.log) |
| In-game PASS (phases 1-65) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-tuffslab-default.log, copy in repin-11cd443/) |
| SELFTEST=tuff-slab | FAIL + EXIT:1 at phase 65 (securitycraft-e2e/e2e-11cd443-selftest-tuffslab.log, copy in repin-11cd443/) |

Phase 65 quoted from the default leg:

```
vanilla tuff slab before: minecraft:tuff_slab / minecraft:tuff_slab[type=top,waterlogged=true]
screen before the tuff slab conversion: playing
reinforcer on the vanilla tuff slab: {"block":{"block":"securitycraft:reinforced_tuff_slab","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_tuff_slab[type=top,waterlogged=true]"},"block_before":"minecraft:tuff_slab[type=top,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
tuff slab after the reinforcer: securitycraft:reinforced_tuff_slab / securitycraft:reinforced_tuff_slab[type=top,waterlogged=true]
PASS-tuff-slab: a placed vanilla minecraft:tuff_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_tuff_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 64
(tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab),
phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59
(chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished
tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54
(tuff wall) and every earlier phase stay green in the same leg.
`SELFTEST=tuff-slab` inverts the waterlogged copy and fails exactly
there: expected waterlogged NOT to be copied, EXIT:1. No new screenshot leg
for this pair: the claim is parsed ctl block state, stated explicitly; the
leg's pre-existing phase-18 disguise screenshot assertion is unchanged and
green in the same PASS leg. No screenshot was taken for phase 65.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-65 PASS + EXIT:0; selftest failed
at its own phase-65 assertion, EXIT:1). The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-33,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-34.log` following slices 23-55, and no new stray
slot log appeared after the legs. The slot-wrapper captures are kept as
`tuffslab-e2e-{default,selftest}-slot.log`. No canonical verdict log was
touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_tuff_slab block/item -> minecraft:tuff_slab conversion | tested — phase 65 in game at 11cd443, inverted by SELFTEST=tuff-slab |
| type and waterlogged copied (non-default type=top, waterlogged=true) | tested — phase 65, both values read from parsed ctl block; unit tests a_tuff_slab_pair_converts_both_ways and converting_a_tuff_slab_copies_type_and_waterlogged |
| reverse conversion (reinforced tuff slab -> vanilla slab) | unit test (above) |
| carried jar meshes, parent chain, double mesh and 26.3 6-state schema | tested — tuffslab-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 65 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-64 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube) green in the same leg | tested — phases 1-65 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 478 of the jar's 521 reinforced blockstates remain uncarried (43 carried), including the tuff-family remainder (reinforced_tuff_stairs) and the other wood, stone, glass and copper families |

Package. `securitycraft.hmod`, 0.2.56, 261,085 B, SHA-256
`071b24bdbd6a68ace18c4d747b97cbace263a3ec2332f1fd2585c9f75c426f93`, 509
entries, no packed Cargo.lock. Supersedes 0.2.55 (`d0d2a41e`, 258,918 B,
502 entries): the bytes differ by the version string and this pair's seven
new content entries (blockstate, slab and slab-top meshes, item model,
26.3 item definition, block declaration and loot table)
plus its conversion rule and glue. Note the `reinforced_tuff` cube mesh
carried by slice 47 for the tuff cube pair was already in 0.2.55; this slice
carries only the slab pair around it.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_tuff_slab are not carried,
   exactly as for the other pairs: the crafting recipe from reinforced tuff
   and the stonecutting recipes from reinforced polished tuff
   and reinforced tuff cite it; the reinforcer supplies
   the converted blocks instead.
2. The double-slab set_count 2 loot function is not carried — the port
   carries the reinforced-family single-item loot table, as for the oak,
   polished tuff and tuff brick slab pairs; the jar loot is inventoried in
   the gate log.
3. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
4. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla tuff hardness; the stable sound group used for
   every reinforced pair).

### Changelog (0.2.56)

> The tuff slab pair is carried and proven in game at pin 11cd443:
> the jar three-variant blockstate, slab and slab-top meshes and item model
> byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced slab parents, double mesh the already-carried reinforced tuff
> cube), a forty-third conversion pair in the existing single pair table
> copying type and waterlogged (26.3 minecraft:tuff_slab declares type by
> waterlogged, six states, and the artefact slab class declares
> WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 65 converts a placed minecraft:tuff_slab[type=top,waterlogged=true]
> to securitycraft:reinforced_tuff_slab with both properties copied,
> read from parsed ctl block via the owner's gameplay interact after closing
> any menu (the op-gated harness commands of phase 56 are not used and stay
> green), inverted by SELFTEST=tuff-slab; phases 64, 63, 62, 61, 60, 59, 58,
> 57, 56, 55 and 54 and all earlier phases stay green in the same leg.
> Version 0.2.56.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 57 — the tuff stairs pair copying facing, half, shape and waterlogged — 0.2.57

**Slice.** The verbatim Next slice of slice 56: the tuff stairs pair
(`reinforced_tuff_stairs` -> `minecraft:tuff_stairs`), the next
reinforced-block family member after the tuff slab, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Tuff Stairs"
and the crafting/stonecutting recipes producing it from reinforced tuff
and reinforced polished tuff — is
`securitycraft:reinforced_tuff_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:tuff_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`tuffstairs-inventory.log`](../../_shared/evidence/securitycraft/tuffstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `fd822976`, straight model
`0cbd91a4`, inner model `40f72b4d`, outer model `89f1b5b4`, item model
`d0960e06`, loot `b952129e`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the tuff
brick stairs) declares `minecraft:tuff_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff and tuff brick stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 43 carried before this
slice, 478 remaining before, **477 remaining after** (44 carried); the
tuff-family remainder is now exhausted.

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-three pairs and the stairs
set covered only the oak, polished tuff and tuff brick stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`tuffstairs-red.log`](../../_shared/evidence/securitycraft/tuffstairs-red.log)):
154 passed / 2 failed, EXIT 101 — pair map None vs the tuff stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-fourth pair (grew to 44 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both tuff
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the polished tuff stairs precedent: conversion runs on the
tool use, no block-scoped part). 156 tests pass.

**Authorization note (why phase 66 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 66 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64 and 65 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-fourth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (tuff stairs template, hardness 1.5), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla tuff
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 66 — place
  `minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=tuff-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.57 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.57)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-56. Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 tuff_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (tuffstairs-inventory.log) |
| Red | 154 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 156 passed, 0 failed (tuffstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (tuffstairs-lint.log, copied to sdk-clippy.log; first lint run failed on one fmt line join in runtime.rs, fixed and re-run green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 22d765b0 both times (tuffstairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.57 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (tuffstairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (tuffstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (tuffstairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-f6d83618171c built, EXIT 0 (tuffstairs-launcher-build.log) |
| In-game PASS (phases 1-66) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-tuffstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=tuff-stairs | FAIL + EXIT:1 at phase 66 (securitycraft-e2e/e2e-11cd443-selftest-tuffstairs.log, copy in repin-11cd443/) |

Phase 66 quoted from the default leg:

```
vanilla tuff stairs before: minecraft:tuff_stairs / minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the tuff stairs conversion: playing
reinforcer on the vanilla tuff stairs: {"block":{"block":"securitycraft:reinforced_tuff_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
tuff stairs after the reinforcer: securitycraft:reinforced_tuff_stairs / securitycraft:reinforced_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-tuff-stairs: a placed vanilla minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_tuff_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 65
(tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase
62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff
slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube),
phase 57 (polished tuff cube), phase 56 (command authorization), phase 55
(tuff cube), phase 54 (tuff wall) and every earlier phase stay green in the
same leg. `SELFTEST=tuff-stairs` inverts the waterlogged copy and fails
exactly there: expected waterlogged NOT to be copied, EXIT:1. No new
screenshot leg for this pair: the claim is parsed ctl block state, stated
explicitly; the leg's pre-existing phase-18 disguise screenshot assertion is
unchanged and green in the same PASS leg. No screenshot was taken for phase 66.

Recorded tidies (not gameplay results). Both legs reached their verdicts on
their first game attempts (default phases 1-66 PASS + EXIT:0; selftest failed
at its own phase-66 assertion, EXIT:1). One pre-game attempt at the default leg exited 127 on a wrong relative harness path (`tools/e2e.sh` from the campaign root) before any game launched; the re-run with `ports/securitycraft/tools/e2e.sh` is the recorded leg. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical to captures 24-34,
83,144 B, sha256 40019c04) was again present before the legs; it was renamed
to `slot-default-capture-35.log` following slices 23-56, and no new stray
slot log appeared after the legs. No canonical verdict log was touched. The
slot-wrapper captures are kept as `tuffstairs-e2e-{default,selftest}-slot.log`.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_tuff_stairs block/item -> minecraft:tuff_stairs conversion | tested — phase 66 in game at 11cd443, inverted by SELFTEST=tuff-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 66, all four values read from parsed ctl block; unit tests a_tuff_stairs_pair_converts_both_ways and converting_a_tuff_stairs_copies_all_four_properties |
| reverse conversion (reinforced tuff stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — tuffstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 66 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-65 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab) green in the same leg | tested — phases 1-66 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 477 of the jar's 521 reinforced blockstates remain uncarried (44 carried), the tuff family now exhausted, and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.57, 263,842 B, SHA-256
`22d765b0981e5818f2898a64ce956dd8276688de2c309dd9442c16876bb9974e`, 517
entries, no packed Cargo.lock. Supersedes 0.2.56 (`071b24bd`, 261,085 B,
509 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_tuff_stairs are not carried,
   exactly as for the other pairs: the crafting recipe from reinforced tuff
   and the stonecutting recipes from reinforced polished tuff
   and reinforced tuff cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla tuff hardness; the stable sound group used
   for every reinforced pair).

### Changelog (0.2.57)

> The tuff stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-fourth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:tuff_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 66 converts a placed
> minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_tuff_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=tuff-stairs; phases 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.57.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 58 — the acacia stairs pair copying facing, half, shape and waterlogged — 0.2.58

**Slice.** The verbatim Next slice of slice 57: the acacia stairs pair
(`reinforced_acacia_stairs` -> `minecraft:acacia_stairs`), the next
reinforced-block family member after the tuff stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Acacia Stairs"
and the crafting recipe producing it from reinforced acacia planks — is
`securitycraft:reinforced_acacia_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:acacia_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`acaciastairs-inventory.log`](../../_shared/evidence/securitycraft/acaciastairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `0796e345`, straight model
`5e8b5810`, inner model `dd0fb3b8`, outer model `34b2afcb`, item model
`8747748a`, loot `812fa0c5`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the tuff
stairs) declares `minecraft:acacia_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick and tuff stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 44 carried before this
slice, 477 remaining before, **476 remaining after** (45 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-four pairs and the stairs
set covered only the oak, polished tuff, tuff brick and tuff stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`acaciastairs-red.log`](../../_shared/evidence/securitycraft/acaciastairs-red.log)):
156 passed / 2 failed, EXIT 101 — pair map None vs the acacia stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-fifth pair (grew to 45 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both acacia
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the tuff stairs precedent: conversion runs on the
tool use, no block-scoped part). 158 tests pass.

**Authorization note (why phase 67 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 67 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65 and 66 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-fifth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (acacia stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla acacia planks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 67 — place
  `minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=acacia-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.58 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.58)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-57 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 acacia_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (acaciastairs-inventory.log) |
| Red | 156 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 158 passed, 0 failed (acaciastairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (acaciastairs-lint.log, copied to sdk-clippy.log; first lint run failed on one fmt arm join in runtime.rs, fixed and re-run green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 1e44a3b8 both times (acaciastairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.58 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (acaciastairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (acaciastairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (acaciastairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-1b7faab9c42b built, EXIT 0 (acaciastairs-launcher-build.log) |
| In-game PASS (phases 1-67) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-acaciastairs-default.log, copy in repin-11cd443/) |
| SELFTEST=acacia-stairs | FAIL + EXIT:1 at phase 67 (securitycraft-e2e/e2e-11cd443-selftest-acaciastairs.log, copy in repin-11cd443/) |

Phase 67 quoted from the default leg:

```
vanilla acacia stairs before: minecraft:acacia_stairs / minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the acacia stairs conversion: playing
reinforcer on the vanilla acacia stairs: {"block":{"block":"securitycraft:reinforced_acacia_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
acacia stairs after the reinforcer: securitycraft:reinforced_acacia_stairs / securitycraft:reinforced_acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-acacia-stairs: a placed vanilla minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_acacia_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 66
(tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63
(tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff
stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube),
phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56
(command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=acacia-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 67.

Recorded tidies (not gameplay results). Both e2e legs reached their verdicts
on their first game attempts (default phases 1-67 PASS + EXIT:0; selftest
failed at its own phase-67 assertion, EXIT:1). The launcher build shell call
hit the harness 120 s tool timeout and completed in the background with
EXIT:0 (`native-11cd443-1b7faab9c42b built`); that is a tooling timeout, not
a build or game failure. The duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48` to captures
24-35, 83,144 B) was again present in `securitycraft/repin-11cd443/` and
broke the `securitycraft` form of `check-e2e-logs.py --strict` (one log
without an EXIT line); it was renamed to `slot-default-capture-36.log`
(out of the `e2e*.log` glob), following slices 23-57, after which that form
is green (85 logs). No new stray capture appeared in
`securitycraft-e2e/repin-11cd443/` (that directory was empty before the legs
and remains without a capture log). The
slot-wrapper captures are kept as `acaciastairs-e2e-{default,selftest}-slot.log`.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_acacia_stairs block/item -> minecraft:acacia_stairs conversion | tested — phase 67 in game at 11cd443, inverted by SELFTEST=acacia-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 67, all four values read from parsed ctl block; unit tests an_acacia_stairs_pair_converts_both_ways and converting_an_acacia_stairs_copies_all_four_properties |
| reverse conversion (reinforced acacia stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — acaciastairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 67 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-66 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs) green in the same leg | tested — phases 1-67 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 476 of the jar's 521 reinforced blockstates remain uncarried (45 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.58, 266,732 B, SHA-256
`1e44a3b89f37a00c2f0899c417f157085d7c11e193a8dcc601777b2675e84da1`, 525
entries, no packed Cargo.lock. Supersedes 0.2.57 (`22d765b0`, 263,842 B,
517 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_acacia_stairs is not carried,
   exactly as for the other pairs: the crafting recipe from reinforced
   acacia planks cites it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla acacia stairs hardness; the stable sound group used
   for every reinforced pair).

### Changelog (0.2.58)

> The acacia stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-fifth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:acacia_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 67 converts a placed
> minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_acacia_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=acacia-stairs; phases 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.58.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the andesite stairs pair (`reinforced_andesite_stairs` ->
`minecraft:andesite_stairs`), the next reinforced-block family member after the
acacia stairs, from the same gap line (the whole reinforced-block family; 45
pairs carried of the jar's 521 reinforced blockstates, 476 remaining; the
remaining stairs are the next group, andesite first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_andesite_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:andesite_stairs schema and state count re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

In-game assertion that would prove it: place a
minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=andesite-stairs must invert the
waterlogged copy and end EXIT:1. Phase 67 (acacia stairs), phase 66 (tuff
stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 59 — the andesite stairs pair copying facing, half, shape and waterlogged — 0.2.59

**Slice.** The verbatim Next slice of slice 58: the andesite stairs pair
(`reinforced_andesite_stairs` -> `minecraft:andesite_stairs`), the next
reinforced-block family member after the acacia stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Andesite Stairs"
and the crafting and stonecutting recipes producing it from reinforced andesite
— is `securitycraft:reinforced_andesite_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:andesite_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`andesitestairs-inventory.log`](../../_shared/evidence/securitycraft/andesitestairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `1db0fc37`, straight model
`efec34bd`, inner model `7785bf1b`, outer model `9ef07659`, item model
`2b814648`, loot `c9a221e5`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the acacia
stairs) declares `minecraft:andesite_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff and acacia stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 45 carried before this
slice, 476 remaining before, **475 remaining after** (46 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-five pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff and acacia stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`andesitestairs-red.log`](../../_shared/evidence/securitycraft/andesitestairs-red.log)):
158 passed / 2 failed, EXIT 101 — pair map None vs the andesite stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-sixth pair (grew to 46 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both andesite
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the acacia stairs precedent: conversion runs on the
tool use, no block-scoped part). 160 tests pass.

**Authorization note (why phase 68 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 68 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66 and 67 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-sixth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (andesite stairs template, hardness 1.5), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla andesite
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 68 — place
  `minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=andesite-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.59 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.59)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-58 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 andesite_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (andesitestairs-inventory.log) |
| Red | 158 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 160 passed, 0 failed (andesitestairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings on the first lint run (andesitestairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, f5ba98db both times (andesitestairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.59 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (andesitestairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (andesitestairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (andesitestairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-1adf5aad2c17 built, EXIT 0 (andesitestairs-launcher-build.log) |
| In-game PASS (phases 1-68) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-andesitestairs-default.log, copy in repin-11cd443/) |
| SELFTEST=andesite-stairs | FAIL + EXIT:1 at phase 68 (securitycraft-e2e/e2e-11cd443-selftest-andesitestairs.log, copy in repin-11cd443/) |

Phase 68 quoted from the default leg:

```
vanilla andesite stairs before: minecraft:andesite_stairs / minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the andesite stairs conversion: playing
reinforcer on the vanilla andesite stairs: {"block":{"block":"securitycraft:reinforced_andesite_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
andesite stairs after the reinforcer: securitycraft:reinforced_andesite_stairs / securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-andesite-stairs: a placed vanilla minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_andesite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 67
(acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63
(tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff
stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube),
phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56
(command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=andesite-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 68.

Recorded tidies (not gameplay results). The first default-leg slot call used
the wrong script path (tools/e2e.sh, EXIT:127, no leg ran and no canonical log
was created); the retry with ports/securitycraft/tools/e2e.sh was the first
game attempt and passed (default phases 1-68 PASS + EXIT:0; selftest failed
at its own phase-68 assertion, EXIT:1). The launcher build blocked in-turn
with a long timeout and completed EXIT:0 (native-11cd443-1adf5aad2c17 built);
no harness tool timeout was hit this slice. The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48` to
`slot-default-capture-36.log`, 83,144 B, dated before this slice) was again
present in `securitycraft/repin-11cd443/` and broke the `securitycraft` form
of `check-e2e-logs.py --strict` (one log without an EXIT line); it was renamed
to `slot-default-capture-37.log` (out of the `e2e*.log` glob), following
slices 23-58, after which that form is green. No new stray capture appeared
in `securitycraft-e2e/repin-11cd443/` (that directory has no e2e logs). The
slot-wrapper captures are kept as `andesitestairs-e2e-{default,selftest}-slot.log`.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_andesite_stairs block/item -> minecraft:andesite_stairs conversion | tested — phase 68 in game at 11cd443, inverted by SELFTEST=andesite-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 68, all four values read from parsed ctl block; unit tests an_andesite_stairs_pair_converts_both_ways and converting_an_andesite_stairs_copies_all_four_properties |
| reverse conversion (reinforced andesite stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — andesitestairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 68 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-67 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs) green in the same leg | tested — phases 1-68 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 475 of the jar's 521 reinforced blockstates remain uncarried (46 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.59, 269,635 B, SHA-256
`f5ba98dbad5c7046c799291fe651e7ff9cc047436eb534fc61a3de6af111e78e`, 533
entries, no packed Cargo.lock. Supersedes 0.2.58 (`1e44a3b8`, 266,732 B,
525 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_andesite_stairs are not carried,
   exactly as for the other pairs: the crafting and stonecutting recipes from
   reinforced andesite cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla andesite stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.59)

> The andesite stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-sixth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:andesite_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 68 converts a placed
> minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_andesite_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=andesite-stairs; phases 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.59.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the bamboo mosaic stairs pair (`reinforced_bamboo_mosaic_stairs` ->
`minecraft:bamboo_mosaic_stairs`), the next reinforced-block family member after the
andesite stairs, from the same gap line (the whole reinforced-block family; 46
pairs carried of the jar's 521 reinforced blockstates, 475 remaining; the
remaining stairs are the next group, bamboo mosaic first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_bamboo_mosaic_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:bamboo_mosaic_stairs schema and state count re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=bamboo-mosaic-stairs must invert the
waterlogged copy and end EXIT:1 (phase 69). Phase 68 (andesite stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 60 — the bamboo mosaic stairs pair copying facing, half, shape and waterlogged — 0.2.60

**Slice.** The verbatim Next slice of slice 59: the bamboo mosaic stairs pair
(`reinforced_bamboo_mosaic_stairs` -> `minecraft:bamboo_mosaic_stairs`), the next
reinforced-block family member after the andesite stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Bamboo Mosaic Stairs"
and the crafting recipe producing it from reinforced bamboo mosaic
— is `securitycraft:reinforced_bamboo_mosaic_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:bamboo_mosaic_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`bamboomosaicstairs-inventory.log`](../../_shared/evidence/securitycraft/bamboomosaicstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `2a52712c`, straight model
`3ae7f490`, inner model `afc23e59`, outer model `26f6ed7b`, item model
`4c5d73d5`, loot `040b2465`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); texture
`minecraft:block/bamboo_mosaic`, no new texture or template; the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the andesite
stairs) declares `minecraft:bamboo_mosaic_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia and andesite stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 46 carried before this
slice, 475 remaining before, **474 remaining after** (47 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-six pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia and andesite stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`bamboomosaicstairs-red.log`](../../_shared/evidence/securitycraft/bamboomosaicstairs-red.log)):
160 passed / 2 failed, EXIT 101 — pair map None vs the bamboo mosaic stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-seventh pair (grew to 47 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both bamboo
mosaic stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the andesite stairs precedent: conversion runs on the
tool use, no block-scoped part). 162 tests pass.

**Authorization note (why phase 69 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 69 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67 and 68 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-seventh conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (bamboo mosaic stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla bamboo mosaic
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 69 — place
  `minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=bamboo-mosaic-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.60 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.60)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-59 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 bamboo_mosaic_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (bamboomosaicstairs-inventory.log) |
| Red | 160 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 162 passed, 0 failed (bamboomosaicstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (bamboomosaicstairs-lint.log, copied to sdk-clippy.log; first lint run failed on a rustfmt line wrap in the new match arm, fixed and re-run forwarded green) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, fa197649 both times (bamboomosaicstairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.60 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (bamboomosaicstairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (bamboomosaicstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (bamboomosaicstairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-3130ca243b83 built, EXIT 0 (bamboomosaicstairs-launcher-build.log; the first attempt hit another job's launcher lock — "A native build or cache cleanup is running", exit 10 — and the retry with an in-slot wait-for-lock loop built green) |
| In-game PASS (phases 1-69) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-bamboomosaicstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=bamboo-mosaic-stairs | FAIL + EXIT:1 at phase 69 (securitycraft-e2e/e2e-11cd443-selftest-bamboomosaicstairs.log, copy in repin-11cd443/) |

Phase 69 quoted from the default leg:

```
vanilla bamboo mosaic stairs before: minecraft:bamboo_mosaic_stairs / minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the bamboo mosaic stairs conversion: playing
reinforcer on the vanilla bamboo mosaic stairs: {"block":{"block":"securitycraft:reinforced_bamboo_mosaic_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
bamboo mosaic stairs after the reinforcer: securitycraft:reinforced_bamboo_mosaic_stairs / securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-bamboo-mosaic-stairs: a placed vanilla minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_bamboo_mosaic_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 68
(andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63
(tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff
stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube),
phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56
(command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=bamboo-mosaic-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 69.

Recorded tidies (not gameplay results). The launcher build's first attempt
hit another job's launcher lock (exit 10, above); the retry waited out the
lock inside the slot lease and built green — no game leg was attempted
against a stale or foreign binary. The SELFTEST leg's first slot call was
moved to the harness background by the tool timeout while queued behind
other slots; it was not duplicated and was awaited to its last EXIT line.
The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48` to
`slot-default-capture-36.log` and `-37.log`, 83,144 B, dated before this slice) was again
present in `securitycraft/repin-11cd443/` and broke the `securitycraft` form
of `check-e2e-logs.py --strict` (one log without an EXIT line); it was renamed
to `slot-default-capture-38.log` (out of the `e2e*.log` glob), following
slices 23-59, after which that form is green. The
slot-wrapper captures are kept as `bamboomosaicstairs-e2e-{default,selftest}-slot.log`.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_bamboo_mosaic_stairs block/item -> minecraft:bamboo_mosaic_stairs conversion | tested — phase 69 in game at 11cd443, inverted by SELFTEST=bamboo-mosaic-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 69, all four values read from parsed ctl block; unit tests a_bamboo_mosaic_stairs_pair_converts_both_ways and converting_a_bamboo_mosaic_stairs_copies_all_four_properties |
| reverse conversion (reinforced bamboo mosaic stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — bamboomosaicstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 69 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-68 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs) green in the same leg | tested — phases 1-69 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 474 of the jar's 521 reinforced blockstates remain uncarried (47 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.60, 272,705 B, SHA-256
`fa1976499e729996066e0659b788832f0a15c69fef6bef25bafecc9cf74c310d`, 541
entries, no packed Cargo.lock. Supersedes 0.2.59 (`f5ba98db`, 269,635 B,
533 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_bamboo_mosaic_stairs is not carried,
   exactly as for the other pairs: the crafting recipe from
   reinforced bamboo mosaic cites it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla bamboo mosaic stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.60)

> The bamboo mosaic stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-seventh conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:bamboo_mosaic_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 69 converts a placed
> minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_bamboo_mosaic_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=bamboo-mosaic-stairs; phases 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.60.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the bamboo stairs pair (`reinforced_bamboo_stairs` ->
`minecraft:bamboo_stairs`), the next reinforced-block family member after the
bamboo mosaic stairs, from the same gap line (the whole reinforced-block family; 47
pairs carried of the jar's 521 reinforced blockstates, 474 remaining; the
remaining stairs are the next group, bamboo first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_bamboo_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:bamboo_stairs schema and state count re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=bamboo-stairs must invert the
waterlogged copy and end EXIT:1 (phase 70). Phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 61 — the bamboo stairs pair copying facing, half, shape and waterlogged — 0.2.61

**Slice.** The verbatim Next slice of slice 60: the bamboo stairs pair
(`reinforced_bamboo_stairs` -> `minecraft:bamboo_stairs`), the next
reinforced-block family member after the bamboo mosaic stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Bamboo Stairs"
and the crafting recipe producing it from reinforced bamboo planks
— is `securitycraft:reinforced_bamboo_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:bamboo_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`bamboostairs-inventory.log`](../../_shared/evidence/securitycraft/bamboostairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `ca282d61`, straight model
`05d9430e`, inner model `e9f76ccc`, outer model `95122635`, item model
`5b6197ad`, loot `9960535d`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); texture
`minecraft:block/bamboo_planks`, no new texture or template; the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the bamboo mosaic
stairs) declares `minecraft:bamboo_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia, andesite and bamboo mosaic stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 47 carried before this
slice, 474 remaining before, **473 remaining after** (48 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-seven pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia, andesite and bamboo mosaic stairs. Forwarded `cargo test
--offline` `BUILD_LOCAL` unset
([`bamboostairs-red.log`](../../_shared/evidence/securitycraft/bamboostairs-red.log)):
162 passed / 2 failed, EXIT 101 — pair map None vs the bamboo stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-eighth pair (grew to 48 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both bamboo
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the bamboo mosaic stairs precedent: conversion runs on the
tool use, no block-scoped part). 164 tests pass.

**Authorization note (why phase 70 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 70 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68 and 69 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-eighth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (bamboo stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla bamboo planks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 70 — place
  `minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=bamboo-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.61 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.61)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-60 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 bamboo_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (bamboostairs-inventory.log) |
| Red | 162 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 164 passed, 0 failed (bamboostairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings on the first lint run (bamboostairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 38b40b4f both times (bamboostairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.61 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (bamboostairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (bamboostairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (bamboostairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-8eb7988e9f50 built, EXIT 0 (bamboostairs-launcher-build.log) |
| In-game PASS (phases 1-70) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-bamboostairs-default.log, copy in repin-11cd443/) |
| SELFTEST=bamboo-stairs | FAIL + EXIT:1 at phase 70 (securitycraft-e2e/e2e-11cd443-selftest-bamboostairs.log, copy in repin-11cd443/) |

Phase 70 quoted from the default leg:

```
vanilla bamboo stairs before: minecraft:bamboo_stairs / minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the bamboo stairs conversion: playing
reinforcer on the vanilla bamboo stairs: {"block":{"block":"securitycraft:reinforced_bamboo_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
bamboo stairs after the reinforcer: securitycraft:reinforced_bamboo_stairs / securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-bamboo-stairs: a placed vanilla minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_bamboo_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 69
(bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=bamboo-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 70.

Recorded tidies (not gameplay results). Both e2e legs reached their verdicts
on their first game attempts (default phases 1-70 PASS + EXIT:0; selftest failed
at its own phase-70 assertion, EXIT:1). The default leg's first slot call
exceeded the tool timeout while running and was moved to the harness
background; it was not duplicated, and this slice was completed only after
its last `EXIT:` line. The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48` to
`slot-default-capture-38.log`, 83,144 B, dated before this slice) was again
present in `securitycraft/repin-11cd443/` and broke the `securitycraft` form
of `check-e2e-logs.py --strict` (one log without an EXIT line); it was renamed
to `slot-default-capture-39.log` (out of the `e2e*.log` glob), following
slices 23-60, after which that form is green. The
slot-wrapper captures are kept as `bamboostairs-e2e-{default,selftest}-slot.log`.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_bamboo_stairs block/item -> minecraft:bamboo_stairs conversion | tested — phase 70 in game at 11cd443, inverted by SELFTEST=bamboo-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 70, all four values read from parsed ctl block; unit tests a_bamboo_stairs_pair_converts_both_ways and converting_a_bamboo_stairs_copies_all_four_properties |
| reverse conversion (reinforced bamboo stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — bamboostairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 70 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-69 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs, bamboo mosaic stairs) green in the same leg | tested — phases 1-70 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 473 of the jar's 521 reinforced blockstates remain uncarried (48 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.61, 275,509 B, SHA-256
`38b40b4fde32312009ecabdeadc6cc5134176048b62c48165b4e1d1f4d0ec13e`, 549
entries, no packed Cargo.lock. Supersedes 0.2.60 (`fa197649`, 272,705 B,
541 entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_bamboo_stairs is not carried,
   exactly as for the other pairs: the crafting recipe from
   reinforced bamboo planks cites it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla bamboo stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.61)

> The bamboo stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-eighth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:bamboo_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 70 converts a placed
> minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_bamboo_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=bamboo-stairs; phases 69, 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.61.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the birch stairs pair (`reinforced_birch_stairs` ->
`minecraft:birch_stairs`), the next reinforced-block family member after the
bamboo stairs, from the same gap line (the whole reinforced-block family; 48
pairs carried of the jar's 521 reinforced blockstates, 473 remaining; the
remaining stairs are the next group, birch first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_birch_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:birch_stairs schema and state count re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=birch-stairs must invert the
waterlogged copy and end EXIT:1 (phase 71). Phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 62 — the birch stairs pair copying facing, half, shape and waterlogged — 0.2.62

**Slice.** The verbatim Next slice of slice 61: the birch stairs pair
(`reinforced_birch_stairs` -> `minecraft:birch_stairs`), the next
reinforced-block family member after the bamboo stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Birch Stairs"
and the crafting recipe producing it from reinforced birch planks
— is `securitycraft:reinforced_birch_stairs`. Its blockstate has forty
variants keyed on facing, half and shape (straight to the stairs mesh, inner
shapes to the inner mesh, outer shapes to the outer mesh). That is the id this
slice carries and converts to and from `minecraft:birch_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`birchstairs-inventory.log`](../../_shared/evidence/securitycraft/birchstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `c2917cbe`, straight model
`c0539e56`, inner model `75ff93f9`, outer model `d629db4a`, item model
`2a7cb0a9`, loot `adfa6f29`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); texture
`minecraft:block/birch_planks`, no new texture or template; the prepared 26.3
`model-states.json` (re-derived at this gate, not assumed from the bamboo
stairs) declares `minecraft:birch_stairs` with schema facing
(east/north/south/west) by half (bottom/top) by shape
(inner_left/inner_right/outer_left/outer_right/straight) by waterlogged
(false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic
and bamboo stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 48 carried before this
slice, 473 remaining before, **472 remaining after** (49 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-eight pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic
and bamboo stairs. Forwarded `cargo test --offline` `BUILD_LOCAL` unset
([`birchstairs-red.log`](../../_shared/evidence/securitycraft/birchstairs-red.log)):
164 passed / 2 failed, cargo exit 101 — pair map None vs the birch stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the forty-ninth pair (grew to 49 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both birch
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the bamboo stairs precedent: conversion runs on the
tool use, no block-scoped part). 166 tests pass.

**Authorization note (why phase 71 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 71 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69 and 70 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the forty-ninth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (birch stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla birch planks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 71 — place
  `minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=birch-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.62 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.62)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-61 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 birch_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (birchstairs-inventory.log) |
| Red | 164 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 166 passed, 0 failed (birchstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | first lint run failed only on rustfmt wanting the birch arm on one line; applied that single-line form and re-ran exit 0, 0 warnings (birchstairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 0549f746 both times (birchstairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.62 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (birchstairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (birchstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (birchstairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-9483f853d95e built, EXIT 0 (birchstairs-launcher-build.log) |
| In-game PASS (phases 1-71) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-birchstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=birch-stairs | FAIL + EXIT:1 at phase 71 (securitycraft-e2e/e2e-11cd443-selftest-birchstairs.log, copy in repin-11cd443/) |

Phase 71 quoted from the default leg:

```
vanilla birch stairs before: minecraft:birch_stairs / minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the birch stairs conversion: playing
reinforcer on the vanilla birch stairs: {"block":{"block":"securitycraft:reinforced_birch_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
birch stairs after the reinforcer: securitycraft:reinforced_birch_stairs / securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-birch-stairs: a placed vanilla minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_birch_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 70
(bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=birch-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 71.

Recorded tidies (not gameplay results). The launcher build's first slot call
exceeded the 120 s tool timeout while running and was moved to the harness
background; it was not duplicated, and this slice was completed only after
its EXIT:0 line. Both e2e legs then completed in-turn (default phases 1-71
PASS + EXIT:0; selftest failed at its own phase-71 assertion, EXIT:1). The
slot-wrapper captures are kept as `birchstairs-e2e-{default,selftest}-slot.log`
and `birchstairs-launcher-build.log`. The stale duplicate truncated capture
`repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`
to `slot-default-capture-39.log`, 83,144 B, dated before this slice) was again
present and broke the `securitycraft` form of `check-e2e-logs.py --strict`;
it was renamed to `slot-default-capture-40.log` (out of the `e2e*.log` glob),
following slices 23-61, after which that form is green.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_birch_stairs block/item -> minecraft:birch_stairs conversion | tested — phase 71 in game at 11cd443, inverted by SELFTEST=birch-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 71, all four values read from parsed ctl block; unit tests a_birch_stairs_pair_converts_both_ways and converting_a_birch_stairs_copies_all_four_properties |
| reverse conversion (reinforced birch stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — birchstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 71 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-70 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs, bamboo mosaic stairs, bamboo stairs) green in the same leg | tested — phases 1-71 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 472 of the jar's 521 reinforced blockstates remain uncarried (49 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.62, 278,358 B, SHA-256
`0549f74661b92a0f7d30681f8663bc730f52629a410e6fff455edaad58336f28`, 557
entries, no packed Cargo.lock. Supersedes 0.2.61 (`38b40b4f`, 275,509 B, 549
entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_birch_stairs is not carried,
   exactly as for the other pairs: the crafting recipe from
   reinforced birch planks cites it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla birch stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.62)

> The birch stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a forty-ninth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:birch_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 71 converts a placed
> minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_birch_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=birch-stairs; phases 70, 69, 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.62.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the blackstone stairs pair (`reinforced_blackstone_stairs` ->
`minecraft:blackstone_stairs`), the next reinforced-block family member after the
birch stairs, from the same gap line (the whole reinforced-block family; 49
pairs carried of the jar's 521 reinforced blockstates, 472 remaining; the
remaining stairs are the next group, blackstone first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_blackstone_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:blackstone_stairs schema and state count
re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=blackstone-stairs must invert the
waterlogged copy and end EXIT:1 (phase 72). Phase 71 (birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 63 — the blackstone stairs pair copying facing, half, shape and waterlogged — 0.2.63

**Slice.** The verbatim Next slice of slice 62: the blackstone stairs pair
(`reinforced_blackstone_stairs` -> `minecraft:blackstone_stairs`), the next
reinforced-block family member after the birch stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Blackstone Stairs"
and the crafting and stonecutting recipes producing it from reinforced
blackstone — is `securitycraft:reinforced_blackstone_stairs`. Its blockstate
has forty variants keyed on facing, half and shape (straight to the stairs
mesh, inner shapes to the inner mesh, outer shapes to the outer mesh). That is
the id this slice carries and converts to and from `minecraft:blackstone_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`blackstonestairs-inventory.log`](../../_shared/evidence/securitycraft/blackstonestairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `69f99cac`, straight model
`615dadfe`, inner model `caa6055f`, outer model `a7bd06d9`, item model
`510b3ab2`, loot `68a94746`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); textures
`minecraft:block/blackstone_top` and `minecraft:block/blackstone`, no new
texture or template; the prepared 26.3 `model-states.json` (re-derived at this
gate, not assumed from the birch stairs) declares
`minecraft:blackstone_stairs` with schema facing (east/north/south/west) by
half (bottom/top) by shape (inner_left/inner_right/outer_left/outer_right/straight)
by waterlogged (false/true), 80 states.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo and birch stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 49 carried before this
slice, 472 remaining before, **471 remaining after** (50 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held forty-nine pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo and birch stairs. Forwarded `cargo test --offline` `BUILD_LOCAL` unset
([`blackstonestairs-red.log`](../../_shared/evidence/securitycraft/blackstonestairs-red.log)):
166 passed / 2 failed, cargo exit 101 — pair map None vs the blackstone stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the fiftieth pair (grew to 50 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both blackstone
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the birch stairs precedent: conversion runs on the
tool use, no block-scoped part). 168 tests pass.

**Authorization note (why phase 72 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 72 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70 and 71 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the fiftieth conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (blackstone stairs template, hardness 1.5), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla blackstone and
  blackstone_top textures through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 72 — place
  `minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=blackstone-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.63 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.63)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-62 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 blackstone_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (blackstonestairs-inventory.log) |
| Red | 166 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 168 passed, 0 failed (blackstonestairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | first lint run failed only on rustfmt wanting the blackstone const on one line; applied that single-line form and re-ran exit 0, 0 warnings (blackstonestairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 59f51f34 both times (blackstonestairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.63 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (blackstonestairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (blackstonestairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (blackstonestairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-6301e5202bf5 built, EXIT 0 (blackstonestairs-launcher-build.log) |
| In-game PASS (phases 1-72) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-blackstonestairs-default.log, copy in repin-11cd443/) |
| SELFTEST=blackstone-stairs | FAIL + EXIT:1 at phase 72 (securitycraft-e2e/e2e-11cd443-selftest-blackstonestairs.log, copy in repin-11cd443/) |

Phase 72 quoted from the default leg:

```
vanilla blackstone stairs before: minecraft:blackstone_stairs / minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the blackstone stairs conversion: playing
reinforcer on the vanilla blackstone stairs: {"block":{"block":"securitycraft:reinforced_blackstone_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
blackstone stairs after the reinforcer: securitycraft:reinforced_blackstone_stairs / securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-blackstone-stairs: a placed vanilla minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_blackstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 71
(birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=blackstone-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 72.

Recorded tidy (not a gameplay result). Both e2e legs completed in-turn this
slice (default phases 1-72 PASS + EXIT:0; selftest failed at its own phase-72
assertion, EXIT:1); no slot call timed out. The slot-wrapper captures are
kept as `blackstonestairs-e2e-{default,selftest}-slot.log`
and `blackstonestairs-launcher-build.log`. The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`
to `slot-default-capture-40.log`, 83,144 B, the same capture slices 23-62
recorded) was again present and broke the `securitycraft` form of
`check-e2e-logs.py --strict`; it was renamed to
`slot-default-capture-41.log` (out of the `e2e*.log` glob), following slices
23-62, after which that form is green.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_blackstone_stairs block/item -> minecraft:blackstone_stairs conversion | tested — phase 72 in game at 11cd443, inverted by SELFTEST=blackstone-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 72, all four values read from parsed ctl block; unit tests a_blackstone_stairs_pair_converts_both_ways and converting_a_blackstone_stairs_copies_all_four_properties |
| reverse conversion (reinforced blackstone stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — blackstonestairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 72 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-71 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs, bamboo mosaic stairs, bamboo stairs, birch stairs) green in the same leg | tested — phases 1-72 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 471 of the jar's 521 reinforced blockstates remain uncarried (50 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.63, 281,311 B, SHA-256
`59f51f342f90c43415241a7f4b1560852ba1f21616174da7a3612066bcacfa7e`, 565
entries, no packed Cargo.lock. Supersedes 0.2.62 (`0549f746`, 278,358 B, 557
entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_blackstone_stairs are not carried,
   exactly as for the other pairs: the crafting and stonecutting recipes from
   reinforced blackstone cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 1.5, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla blackstone stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.63)

> The blackstone stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a fiftieth conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:blackstone_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 72 converts a placed
> minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_blackstone_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=blackstone-stairs; phases 71, 70, 69, 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.63.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Slice 64 — the brick stairs pair copying facing, half, shape and waterlogged — 0.2.64

**Slice.** The verbatim Next slice of slice 63: the brick stairs pair
(`reinforced_brick_stairs` -> `minecraft:brick_stairs`), the next
reinforced-block family member after the blackstone stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Brick Stairs"
and the crafting and stonecutting recipes producing it from reinforced
bricks — is `securitycraft:reinforced_brick_stairs`. Its blockstate
has forty variants keyed on facing, half and shape (straight to the stairs
mesh, inner shapes to the inner mesh, outer shapes to the outer mesh). That is
the id this slice carries and converts to and from `minecraft:brick_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`brickstairs-inventory.log`](../../_shared/evidence/securitycraft/brickstairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `05d5ffa8`, straight model
`5c65c555`, inner model `15e1816d`, outer model `5946bf40`, item model
`1e37b958`, loot `a4dc58e5`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); textures
`minecraft:block/bricks` on bottom, side and top, no new
texture or template; the prepared 26.3 `model-states.json` (re-derived at this
gate, not assumed from the blackstone stairs) declares
`minecraft:brick_stairs` with schema facing (east/north/south/west) by
half (bottom/top) by shape (inner_left/inner_right/outer_left/outer_right/straight)
by waterlogged (false/true), 80 states, and the prepared gameplay facts give
vanilla brick stairs hardness 2.0.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo, birch and blackstone stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 50 carried before this
slice, 471 remaining before, **470 remaining after** (51 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held fifty pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo, birch and blackstone stairs. Forwarded `cargo test --offline` `BUILD_LOCAL` unset
([`brickstairs-red.log`](../../_shared/evidence/securitycraft/brickstairs-red.log)):
168 passed / 2 failed, cargo exit 101 — pair map None vs the brick stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the fifty-first pair (grew to 51 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both brick
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the blackstone stairs precedent: conversion runs on the
tool use, no block-scoped part). 170 tests pass.

**Authorization note (why phase 73 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 73 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71 and 72 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the fifty-first conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (brick stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla bricks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 73 — place
  `minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=brick-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.64 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.64)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-63 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 brick_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (brickstairs-inventory.log) |
| Red | 168 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 170 passed, 0 failed (brickstairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | first lint run failed only on rustfmt wanting the brick const on one line; applied that single-line form and re-ran exit 0, 0 warnings (brickstairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 6b56b9d2 both times (brickstairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.64 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (brickstairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (brickstairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (brickstairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-1b78f8fc6d70 built, EXIT 0 (brickstairs-launcher-build.log) |
| In-game PASS (phases 1-73) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-brickstairs-default.log, copy in repin-11cd443/) |
| SELFTEST=brick-stairs | FAIL + EXIT:1 at phase 73 (securitycraft-e2e/e2e-11cd443-selftest-brickstairs.log, copy in repin-11cd443/) |

Phase 73 quoted from the default leg:

```
vanilla brick stairs before: minecraft:brick_stairs / minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the brick stairs conversion: playing
reinforcer on the vanilla brick stairs: {"block":{"block":"securitycraft:reinforced_brick_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
brick stairs after the reinforcer: securitycraft:reinforced_brick_stairs / securitycraft:reinforced_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-brick-stairs: a placed vanilla minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 72
(blackstone stairs), phase 71 (birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=brick-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 73.

Recorded tidy (not a gameplay result). Both e2e legs completed this
slice (default PASS + EXIT:0; selftest FAIL + EXIT:1 at its own phase-73
assertion); the selftest slot call exceeded the tool timeout and
completed via the harness background notification, with no second copy
started (the slices 58-63 precedent). The slot-wrapper captures are
kept as `brickstairs-e2e-{default,selftest}-slot.log`
and `brickstairs-launcher-build.log`. The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`
to `slot-default-capture-40.log`, 83,144 B, the same capture slices 23-63
recorded) was again present and broke the `securitycraft` form of
`check-e2e-logs.py --strict`; it was renamed to
`slot-default-capture-42.log` (out of the `e2e*.log` glob), following slices
23-63, after which that form is green.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_brick_stairs block/item -> minecraft:brick_stairs conversion | tested — phase 73 in game at 11cd443, inverted by SELFTEST=brick-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 73, all four values read from parsed ctl block; unit tests a_brick_stairs_pair_converts_both_ways and converting_a_brick_stairs_copies_all_four_properties |
| reverse conversion (reinforced brick stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — brickstairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 73 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-72 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs, bamboo mosaic stairs, bamboo stairs, birch stairs, blackstone stairs) green in the same leg | tested — phases 1-73 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 470 of the jar's 521 reinforced blockstates remain uncarried (51 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.64, 284,105 B, SHA-256
`6b56b9d2e5b979d2e232bd842e61530d8f07bd1c575b9062641bc2cf9fa5f759`, 573
entries, no packed Cargo.lock. Supersedes 0.2.63 (`59f51f34`, 281,311 B, 565
entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipes producing reinforced_brick_stairs are not carried,
   exactly as for the other pairs: the crafting and stonecutting recipes from
   reinforced bricks cite it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla brick stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.64)

> The brick stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a fifty-first conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:brick_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 73 converts a placed
> minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_brick_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=brick-stairs; phases 72, 71, 70, 69, 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.64.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the cherry stairs pair (`reinforced_cherry_stairs` ->
`minecraft:cherry_stairs`), the next reinforced-block family member after the
brick stairs, from the same gap line (the whole reinforced-block family; 51
pairs carried of the jar's 521 reinforced blockstates, 470 remaining; the
remaining stairs are the next group, cherry first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_cherry_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:cherry_stairs schema and state count
re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=cherry-stairs must invert the
waterlogged copy and end EXIT:1 (phase 74). Phase 73 (brick stairs), phase 72 (blackstone stairs), phase 71 (birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.

## Slice 65 — the cherry stairs pair copying facing, half, shape and waterlogged — 0.2.65

**Slice.** The verbatim Next slice of slice 64: the cherry stairs pair
(`reinforced_cherry_stairs` -> `minecraft:cherry_stairs`), the next
reinforced-block family member after the brick stairs, gate-green at pin
`11cd4438f756aa5ed1fb90802dfde0cf7a9e38be` (mixins `e59da909` unchanged).
Class content, tier deep; the delivered shape is unchanged (one more conversion
pair in the existing single pair table, static jar meshes, the tool-gated item
conversion the earlier pairs use, and the stairs property set) — no new block
entity, renderer, hook kind or re-tiering.

**Id proved from the jar (no correction needed).** The stairs' own id —
blockstate, straight/inner/outer model, item model and loot filenames, the loot
entry name and random_sequence, the lang line "Reinforced Cherry Stairs"
and the crafting recipe producing it from reinforced cherry planks
(`data/securitycraft/recipe/reinforced_cherry_stairs.json`, shaped B/BB/BBB
from `securitycraft:reinforced_cherry_planks`) — is
`securitycraft:reinforced_cherry_stairs`. Its blockstate has forty variants
keyed on facing, half and shape (straight to the stairs mesh, inner shapes to
the inner mesh, outer shapes to the outer mesh). That is the id this slice
carries and converts to and from `minecraft:cherry_stairs`.

**Gate first — no renderer gap, and the waterlogged ruling settled.**
[`cherrystairs-inventory.log`](../../_shared/evidence/securitycraft/cherrystairs-inventory.log):
the jar's blockstate, three meshes, item model and loot table inventoried
byte-for-byte (sha256s recorded: blockstate `59fd150d`, straight model
`6f384bc3`, inner model `ccd81c2a`, outer model `cc96cfa4`, item model
`7166a96d`, loot `b425f2e7`, jar sha256 `75ac9e73`); zero builtin/entity (0 hits in 10 files scanned,
including the parents); the leaf parents into the already-carried reinforced
stair parents (`reinforced_stairs`, `reinforced_inner_stairs` and
`reinforced_outer_stairs`, all byte-identical to the jar, sha256 `b4afc200`,
`9bc1da66` and `a35175a7`, ending at vanilla `block/block`); textures
`minecraft:block/cherry_planks` on bottom, side and top, no new
texture or template; the prepared 26.3 `model-states.json` (re-derived at this
gate, not assumed from the brick stairs) declares
`minecraft:cherry_stairs` with schema facing (east/north/south/west) by
half (bottom/top) by shape (inner_left/inner_right/outer_left/outer_right/straight)
by waterlogged (false/true), 80 states, and the prepared gameplay facts give
vanilla cherry stairs hardness 2.0.

The ruling is already settled (slice 52): the jar blockstate's forty variants
omit waterlogged because the meshes do not vary by it, and the artefact class
`ReinforcedStairsBlock` declares its own `WATERLOGGED` alongside FACING, HALF
and SHAPE, implements `SimpleWaterloggedBlock`, and its constructor registers
the default state facing=north, half=bottom, shape=straight,
waterlogged=false (re-derived at this gate: the class names WATERLOGGED,
FACING, HALF, SHAPE and SimpleWaterloggedBlock). Upstream `convertTo*` copies
every source property the target declares, and the target declares
waterlogged — so facing, half, shape and waterlogged are all copied, exactly
as the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo, birch, blackstone and brick stairs pairs do. No renderer, no missing parent
-> proceeded (no blocked symbol, and not blocked on the ruling). The same
inventory counts the jar's 521 reinforced blockstates: 51 carried before this
slice, 470 remaining before, **469 remaining after** (52 carried).

**Red proof (TDD, before the rule existed).** Two tests were added to
`src/runtime.rs` while the pair table still held fifty-one pairs and the stairs
set covered only the oak, polished tuff, tuff brick, tuff, acacia, andesite, bamboo mosaic,
bamboo, birch, blackstone and brick stairs. Forwarded `cargo test --offline` `BUILD_LOCAL` unset
([`cherrystairs-red.log`](../../_shared/evidence/securitycraft/cherrystairs-red.log)):
170 passed / 2 failed, cargo exit 101 — pair map None vs the cherry stairs, and
converted state bare id vs the expected four-property copy.

The pair table gained the fifty-second pair (grew to 52 entries) — the same
single table the walls, cubes, oak stairs, oak slab and polished tuff pairs
ride; `converted_properties` selects the existing stairs set for both cherry
stairs ids; the item was bound in `Hooks::register` to the reinforced
item part only (the brick stairs precedent: conversion runs on the
tool use, no block-scoped part). 172 tests pass.

**Authorization note (why phase 74 is unaffected by 0.2.47).** The harness
calls the reinforcer in phase 74 as the owner (op) player through gameplay
interact with the carried reinforcer item selected — the same path phases
24, 25, 27, 55, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72 and 73 use — not through the op-gated reinforcer
harness commands. Phase 56's level-0 guest refusal therefore cannot block
the conversion, and it stays green in the same leg (owner op path answers
after the guest leaves).

### What the slice adds

- Pure rules (`runtime::converted_block`, `converted_properties`,
  `converted_state`): the fifty-second conversion pair in both directions,
  copying facing, half, shape and waterlogged for the stairs.
- Carried content: the jar's forty-variant blockstate, straight, inner and
  outer meshes and item model byte-for-byte, a 26.3 item definition, block
  declaration (cherry stairs template, hardness 2.0), single-item loot
  table (see deviation 1), lang line, creative-tab and pickaxe-tag entries.
  No new texture and no new parent: the meshes use the vanilla cherry planks
  texture through the carried reinforced stair parents.
- Glue: the new block item bound to the reinforced item part — nothing else;
  the tool parts already bound convert it.
- Harness: `tools/e2e.sh` phase 74 — place
  `minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]`
  in phase 55's cell, close any menu, convert with the carried reinforcer
  (gameplay interact by the owner), assert the reinforced id with all four
  properties copied from parsed ctl block; `SELFTEST=cherry-stairs`
  inverts the waterlogged copy and ends EXIT:1.
- Version: bumped to 0.2.65 (`horizon-mod.toml` and `Cargo.toml`).

### Verification (pin 11cd443, 0.2.65)

Every Rust step ran through `ports/tools/build-slot.sh` with
`CARGO_INCREMENTAL=0`; `BUILD_LOCAL` was left unset (forwarded) for
test/lint/build and for check/fits (forwarded check and fits both exit 0 at
this gate), and set only for the scoped local launcher step and the offscreen
e2e legs the port's ladder requires, as in slices 49-64 (launcher/channel
reason for the launcher step, offscreen-renderer reason for e2e). Logs in
`../_shared/evidence/securitycraft/` (canonical e2e copies in
`../_shared/evidence/securitycraft-e2e/` and `repin-11cd443/`).

| Check | Result |
|---|---|
| Inventory gate | jar blockstate/models/loot inventoried with sha256s, 0 builtin/entity in 10 files, parents reinforced_stairs/reinforced_inner_stairs/reinforced_outer_stairs already carried byte-identical, 26.3 cherry_stairs facing by half by shape by waterlogged, 80 states, ReinforcedStairsBlock declares its own WATERLOGGED (cherrystairs-inventory.log) |
| Red | 170 passed / 2 failed, pair map and four-property copy (above) |
| `cargo test --offline` | 172 passed, 0 failed (cherrystairs-test.log, copied to sdk-test.log) |
| `cargo fmt --check` + clippy -D warnings | exit 0, 0 warnings (cherrystairs-lint.log, copied to sdk-clippy.log) |
| `cargo horizon-mod build` twice + sha compare | byte-identical, 01ae219b both times (cherrystairs-build1.log, build2.log) |
| check + fits (forwarded lease, BUILD_LOCAL unset) | 0.2.65 native-mod format native-1/11cd443/e59da909 for 26.3, 11cd443 made for, CHECK_EXIT:0 FITS_EXIT:0 (cherrystairs-check-fits-forwarded.log) |
| verify-sdk-package | 1/1, package matches the tree, EXIT 0 (cherrystairs-verify-sdk-package.log, re-run after this notes edit, still 1/1) |
| check-recipe-types | securitycraft ok, EXIT 0 (cherrystairs-check-recipe-types.log) |
| Launcher build (local lease, BUILD_LOCAL=1) | compiling securitycraft (1 of 1), native-11cd443-d70d9bbb616c built, EXIT 0 (cherrystairs-launcher-build.log) |
| In-game PASS (phases 1-74) | PASS + EXIT:0 (securitycraft-e2e/e2e-11cd443-cherrystairs-default.log, copy in repin-11cd443/) |
| SELFTEST=cherry-stairs | FAIL + EXIT:1 at phase 74 (securitycraft-e2e/e2e-11cd443-selftest-cherrystairs.log, copy in repin-11cd443/) |

Phase 74 quoted from the default leg:

```
vanilla cherry stairs before: minecraft:cherry_stairs / minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
screen before the cherry stairs conversion: playing
reinforcer on the vanilla cherry stairs: {"block":{"block":"securitycraft:reinforced_cherry_stairs","loaded":true,"pos":[89,101,77],"state":"securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"},"block_before":"minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]","changed":true,"inventory_change":{},"ok":true,"screen":"container"}
cherry stairs after the reinforcer: securitycraft:reinforced_cherry_stairs / securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
PASS-cherry-stairs: a placed vanilla minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_cherry_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green
EXIT:0
```

The converted id and state are read from the parsed ctl block, and phase 73
(brick stairs), phase 72 (blackstone stairs), phase 71 (birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite stairs), phase 67 (acacia stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs), phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58 (chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command authorization), phase 55 (tuff cube), phase 54 (tuff wall) and every
earlier phase stay green in the same leg. `SELFTEST=cherry-stairs` inverts
the waterlogged copy and fails exactly there: expected waterlogged NOT to
be copied, EXIT:1. No new screenshot leg for this pair: the claim is parsed
ctl block state, stated explicitly; the leg's pre-existing phase-18
disguise screenshot assertion is unchanged and green in the same PASS leg.
No screenshot was taken for phase 74.

Recorded tidy (not a gameplay result). Both e2e legs completed this
slice in-turn (default PASS + EXIT:0; selftest FAIL + EXIT:1 at its own phase-74
assertion) with long timeouts to the last EXIT line; no background timeout
occurred this slice. The slot-wrapper captures are
kept as `cherrystairs-e2e-{default,selftest}-slot.log`
and `cherrystairs-launcher-build.log`. The stale duplicate truncated
capture `repin-11cd443/e2e-default-slot.log` (byte-identical by sha256
`40019c0469f0dbb0a0bba57e9e509cba0f6e92fdce7eab7dd5dd8e8713a6ec48`
to `slot-default-capture-40.log`, 83,144 B, the same capture slices 23-64
recorded) was again present and broke the `securitycraft` form of
`check-e2e-logs.py --strict`; it was renamed to
`slot-default-capture-43.log` (out of the `e2e*.log` glob), following slices
23-64, after which that form is green.
No canonical verdict log was touched.

### Coverage added by this slice

| Family | Status |
|---|---|
| securitycraft:reinforced_cherry_stairs block/item -> minecraft:cherry_stairs conversion | tested — phase 74 in game at 11cd443, inverted by SELFTEST=cherry-stairs |
| facing, half, shape and waterlogged copied (non-default east/top/inner_left/true) | tested — phase 74, all four values read from parsed ctl block; unit tests a_cherry_stairs_pair_converts_both_ways and converting_a_cherry_stairs_copies_all_four_properties |
| reverse conversion (reinforced cherry stairs -> vanilla stairs) | unit test (above) |
| carried jar meshes, parent chain and 26.3 80-state schema | tested — cherrystairs-inventory.log |
| op-gated reinforcer harness commands do not block the owner's gameplay conversion | tested — phase 56 guest refusal + owner reads, and phase 74 conversion via gameplay interact after closing any menu, green in the same leg |
| phases 54-73 (tuff wall, tuff cube, command authorization, polished tuff cube, chiseled tuff cube, chiseled tuff bricks cube, polished tuff slab, polished tuff stairs, tuff brick slab, tuff brick stairs, tuff bricks cube, tuff slab, tuff stairs, acacia stairs, andesite stairs, bamboo mosaic stairs, bamboo stairs, birch stairs, blackstone stairs, brick stairs) green in the same leg | tested — phases 1-74 green in the same leg at 11cd443 |
| remaining reinforced family | not ported — 469 of the jar's 521 reinforced blockstates remain uncarried (52 carried), and the other wood, stone, glass and copper families uncarried |

Package. `securitycraft.hmod`, 0.2.65, 286,984 B, SHA-256
`01ae219b2058f7ed762683e82a7322166021f0687c51397474fc25e51adfa579`, 581
entries, no packed Cargo.lock. Supersedes 0.2.64 (`6b56b9d2`, 284,105 B, 573
entries): the bytes differ by the version string and this pair's eight
new content entries (blockstate, straight/inner/outer meshes, item model,
26.3 item definition, block declaration and loot table) plus its conversion
rule and glue.

### Deviations recorded by this slice

1. The jar recipe producing reinforced_cherry_stairs is not carried,
   exactly as for the other pairs: the crafting recipe from reinforced
   cherry planks cites it; the reinforcer supplies the converted blocks
   instead. The jar loot table (single item, survives_explosion) is carried
   byte-for-byte.
2. The state rides the position-keyed stash, as in earlier slices: simple
   reinforced blocks have no block entity, so upstream save-set-load-back is
   approximated by a stash that is not saved.
3. Hardness 2.0, iron-block sounds: the port's reinforced-family convention
   (inherited vanilla cherry stairs hardness, from the prepared 26.3
   gameplay facts; the stable sound group used for every reinforced pair).

### Changelog (0.2.65)

> The cherry stairs pair is carried and proven in game at pin 11cd443:
> the jar forty-variant blockstate, straight, inner and outer meshes and item
> model byte-for-byte (zero builtin/entity, parents into the already-carried
> reinforced stair parents), a fifty-second conversion pair in the existing
> single pair table copying facing, half, shape and waterlogged (26.3
> minecraft:cherry_stairs declares facing by half by shape by
> waterlogged, eighty states, and the artefact ReinforcedStairsBlock declares
> its own WATERLOGGED), and the block item bound to the reinforced item part.
> Phase 74 converts a placed
> minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
> to securitycraft:reinforced_cherry_stairs with all four properties
> copied, read from parsed ctl block via the owner's gameplay interact after
> closing any menu (the op-gated harness commands of phase 56 are not used
> and stay green), inverted by SELFTEST=cherry-stairs; phases 73, 72, 71, 70, 69, 68, 67, 66, 65, 64, 63, 62, 61,
> 60, 59, 58, 57, 56, 55 and 54 and all earlier phases stay green in the same
> leg. Version 0.2.65.

Skills: superpowers/using-superpowers,writing-plans,test-driven-development,systematic-debugging,verification-before-completion; BeautifulRust/rust-best-practices

## Next slice

Family: the cobbled deepslate stairs pair (`reinforced_cobbled_deepslate_stairs` ->
`minecraft:cobbled_deepslate_stairs`), the next reinforced-block family member after the
cherry stairs, from the same gap line (the whole reinforced-block family; 52
pairs carried of the jar's 521 reinforced blockstates, 469 remaining; the
remaining stairs are the next group, cobbled deepslate first alphabetically among
those not yet carried).
Tier deep, same conversion shape as the stairs pairs (copying facing, half,
shape and waterlogged); no renderer, block entity or hook kind expected.

Gate first: inventory the jar reinforced_cobbled_deepslate_stairs files (blockstate with
its facing/half/shape variants, straight, inner and outer meshes, item
model and loot with sha256s, zero builtin/entity, leaf parents resolving to
the already-carried reinforced stair parents, and the 26.3
minecraft:cobbled_deepslate_stairs schema and state count
re-derived at that gate, not
assumed from this one, settling whether waterlogged is copied from the
artefact stairs class and the 26.3 schema there). Stop with
blocked(symbol) if a renderer is needed.

Forwarded-first tightening applies as in this slice: BUILD_LOCAL unset for
test/lint/build/check/fits first (keep forwarded unless a measured failure is logged);
scoped local BUILD_LOCAL=1 only for the launcher step and the offscreen e2e, with the
reason said.

In-game assertion that would prove it: place a
minecraft:cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true],
convert with the carried reinforcer after closing any menu, and assert
securitycraft:reinforced_cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]
from parsed ctl block; a new SELFTEST=cobbled-deepslate-stairs must invert the
waterlogged copy and end EXIT:1 (phase 75). Phase 74 (cherry stairs), phase 73 (brick stairs), phase 72 (blackstone stairs), phase 71 (birch stairs), phase 70 (bamboo stairs), phase 69 (bamboo mosaic stairs), phase 68 (andesite
stairs), phase 67 (acacia
stairs), phase 66 (tuff stairs), phase 65 (tuff slab), phase 64 (tuff bricks cube), phase 63 (tuff
brick stairs), phase 62 (tuff brick slab), phase 61 (polished tuff stairs),
phase 60 (polished tuff slab), phase 59 (chiseled tuff bricks cube), phase 58
(chiseled tuff cube), phase 57 (polished tuff cube), phase 56 (command
authorization), phase 55 (tuff cube), phase 54 (tuff wall) and the earlier
pairs must stay green in the same leg.
