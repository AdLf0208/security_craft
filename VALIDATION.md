# Validation

## Slice 23 — re-cut to `11cd443` + mossy cobblestone wall in-game leg (0.2.22)

| Check | Result |
|---|---|
| Red (launcher build at retired pin `0a875da`) | **EXIT 5** — pin refusal, no compile (`repin-11cd443/red-launcher-build-oldpin.log`) |
| `cargo test --offline` (remote-forwarded slot) | **87 passed**, 0 failed (`repin-11cd443/unit.log`) |
| `cargo fmt --check` + clippy `-D warnings` (remote) | exit 0, 0 warnings (`repin-11cd443/lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` (0.2.21 candidate, then 0.2.22) | byte-identical both times (`repin-11cd443/build{1,2}.log`, `build-0222-{1,2}.log`) |
| `cargo horizon-mod check` + `fits --build 11cd443…` | `0.2.22 (native-mod, format native-1/11cd443…/e59da909…, for 26.3)`, `11cd443 made for`, EXIT 0 (`repin-11cd443/check-fits-0222.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-11cd443-55170c846991 built`, EXIT 0 (`repin-11cd443/launcher-build-0222.log`) |
| In-game scenario (phases 1–31) | **PASS + `EXIT:0`**, phase 30 and phase 31 green (`securitycraft-e2e/e2e-11cd443-default2.log`) |
| `SELFTEST=mossy-wall` | **`EXIT:1`** at phase 31, "expected north NOT to be copied" (`securitycraft-e2e/e2e-11cd443-selftest-mossy-wall.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 87 tests, EXIT 0 (`repin-11cd443/verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 |

Delivered `securitycraft.hmod` **163,738 B**, SHA-256
`5fc2ba093c65df6a84507477706e741ea1e9cfe68a58761e35e66ed8c135b546`, **235 entries**, version
**0.2.22**, pin `11cd4438f756aa5ed1fb90802dfde0cf7a9e38be`. First default capture truncated at
phase 23 with no `EXIT:` line (all three captures); deleted and re-run unchanged as
`e2e-11cd443-default2.log` — see notes.md slice 23.

## Slice 22 — the six-property mossy cobblestone wall pair (HELD, no version)

| Check | Result |
|---|---|
| Inventory gate (7 jar blockstate/mesh/parent/item/loot files, `builtin/entity`, 26.3 schema, parents) | zero `builtin/entity`; parents resolve to the **already-carried** wall template chain; `mossy_cobblestone_wall` = `east`×`north`×`south`×`up`×`waterlogged`×`west`, 324 states, sides `low`/`none`/`tall` → no renderer (`mossy-wall-inventory.log`) |
| Red (`converted_block` with 9 pairs, `converted_properties` without the mossy wall) | **85 passed / 2 failed** — pair map + all six copied values (`mossy-wall-red.log`) |
| `cargo test --offline` | **87 passed**, 0 failed (`mossy-wall-test.log`, `sdk-test.log` regenerated on the final tree, `mossy-wall-final-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`mossy-wall-lint.log`, `sdk-clippy.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each, sha `9372442c…c889` (`mossy-wall-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.21 (native-mod, … for 26.3)`, EXIT 0 (`mossy-wall-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA in both, full 40-hex ids (`mossy-wall-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, SDK-only deps (R9), no lock, 87 tests (`mossy-wall-verify-sdk-package.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, EXIT 0 (`mossy-wall-check-recipe-types.log`) |
| Launcher build | **`EXIT:10`** — `error: The mod tools for the Nov 20 update were refused: missing SDK assets: runtime-x86_64-unknown-linux-gnu.tar.xz` (`mossy-wall-launcher-build.log`); no `Compiling securitycraft (1 of 1)`, no game built |
| In-game phase 31 / control / `SELFTEST=mossy-wall` / strict checker | **not run** — no game carrying the candidate could be built; no green gameplay result is claimed |

**Status: `blocked(in-game-green: launcher-sdk-assets)`.** Orchestrator-measured, campaign-wide:
the launcher's cached `runtime-x86_64-unknown-linux-gnu.tar.xz` is 155 bytes of saved HTTP error
body and no valid copy exists on disk; five other ports reproduced the identical failure. Offline
mode, `HORIZON_SDK_BASE` and SDK-cache repair do not help; the GitHub release API is 404. Per the
instruction, the fail-capable `tools/e2e.sh` phase 31 is written but the game half is not claimed.

**Re-check after the orchestrator's offline repair (2026-11-25, same session):** the repaired
`native/prebuilt/0a875da…-x86_64-unknown-linux-gnu-client/{runtime,api}` slices exist with valid
stamps (677 listed files each, zero missing/size-mismatched/extra), but `launcher-game.sh build
securitycraft` still prints `Getting the mod tools for the Nov 20 update: 0 of 102 MB` and
`error: The mod tools for the Nov 20 update were refused: missing SDK assets:
runtime-x86_64-unknown-linux-gnu.tar.xz` (`mossy-wall-launcher-build-final.log`, bounded lock-aware
retries). `HORIZON_LAUNCHER_DEVELOPER_OFFLINE=1`, `HORIZON_LAUNCHER_LINUX_TOOLS`,
`HORIZON_LAUNCHER_DEVELOPER_SDK`, a bare `native-build` without `--instance`, and reconstructing the
asset from the repaired slice were all refused the same way; the reconstruction probe was removed
so the shared cache is back to its repaired state. **No game carrying this candidate could be
built, so the in-game assertion remains unrun.**

The on-disk `securitycraft.hmod` is an **unverified candidate** carrying the mossy-wall work:
**163,670 B**, SHA-256 `9372442c82d640bc5c8c788889c3c316f7d18df24caea5c6e2283a4be9f6c889`,
**235 entries**, no packed `Cargo.lock`, version kept at **0.2.21**. It is **not** the bytes of the
previously held 0.2.21 package (160,201 B, `d5dec814…a306`) and **must not be submitted or recorded
as a published version**. No version was advanced; 0.2.21 remains delivered. `tools/e2e.sh` is not
packed, so the harness work does not change the candidate bytes.

## Slice 21 — the six-property cobblestone wall pair (0.2.21)

| Check | Result |
|---|---|
| Inventory gate (8 jar blockstate/mesh/parent/item/loot files, `builtin/entity`, 26.3 schema) | zero `builtin/entity`; parents resolve; `cobblestone_wall` = `east`×`north`×`south`×`up`×`waterlogged`×`west`, 324 states, sides `low`/`none`/`tall` → no renderer (`cobblestone-wall-inventory.log`) |
| Red (`converted_block` with 8 pairs, `converted_properties` without the wall) | **83 passed / 2 failed** — pair map + all six copied values (`cobblestone-wall-red.log`) |
| `cargo test --offline` | **85 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.21 tree, `cobblestone-wall-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`cobblestone-wall-lint.log`, `sdk-clippy.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`cobblestone-wall-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.21 (native-mod, … for 26.3)`, EXIT 0 (`cobblestone-wall-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA in both, full 40-hex ids (`cobblestone-wall-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, SDK-only deps (R9), no lock, 85 tests (`cobblestone-wall-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-59d1b8c052bb built` (`cobblestone-wall-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 30 phases incl. phase 30 (`securitycraft-e2e/e2e-oak-wall.log`) |
| Control (unmodified Nightly) | **`EXIT:1`** at phase 1, ids unknown (`e2e-control.log`) |
| Ids-unknown control | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (oak-wall) | **`EXIT:1`** at phase 30, "expected east NOT to be copied" (`e2e-selftest-oak-wall.log`) |
| Prior SELFTESTs (20 names, re-run on 0.2.21) | each `EXIT:1` at its own assertion (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=94 ok=94`, missing-exit 0, bad-exit 0, exit 0 (`cobblestone-wall-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`cobblestone-wall-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **160,201 B**, SHA-256
`d5dec8143cb7f97f234d20f447aecb0f2594e0844d4e7c6df32666fa6fdda306`, **226 entries**, version
**0.2.21**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.21 tree (85 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 30 proves the carried wall pair: a placed
`minecraft:cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]`
converts to `securitycraft:reinforced_cobblestone_wall` with all six values copied, read as the
canonical `east=low,north=low,south=low,up=true,waterlogged=false,west=none` from parsed
`ctl block`; `SELFTEST=oak-wall` inverts `east` and fails exactly there. The brief's
`low`/`mid`/`tall` spelling was corrected from the artefact (`low`/`none`/`tall`, 324 states),
and the rig leaves `west` open (`none`): a fully enclosed wall has no visible face for
`ctl interact` (measured). Harness-only fixes (clear the stone the non-tool control places on
the fence; a 3×3 air pocket above that rig; bounded retries of three flaky placement actions)
leave the package bytes unchanged; every failed attempt is kept as a flake log and none is
called green.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.20**,
validated on Linux with rustc 1.95.0 on 2026-11-25 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the SDK, launcher and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 20 — the reinforced oak fence pair (0.2.20)

| Check | Result |
|---|---|
| Inventory gate (9 jar blockstate/mesh/parent/item/loot files, `builtin/entity`, 26.3 schema) | zero `builtin/entity`; parents resolve; `oak_fence` = `east`×`north`×`south`×`waterlogged`×`west`, 32 states → no renderer (`oak-fence-inventory.log`) |
| Red (`converted_block` with 7 pairs, `converted_properties` without the fence) | **81 passed / 2 failed** — pair map + all five copied values (`oak-fence-red.log`) |
| `cargo test --offline` | **83 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.20 tree, `oak-fence-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`oak-fence-lint.log`, `sdk-clippy.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`oak-fence-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.20 (native-mod, … for 26.3)`, EXIT 0 (`oak-fence-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA in both (`oak-fence-check-fits.log`; short ids 404) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, SDK-only deps (R9), no lock, 83 tests (`oak-fence-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-7dc6693cee61 built` (`oak-fence-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 29 phases incl. phase 29 (`securitycraft-e2e/e2e-oak-fence.log`) |
| Control (unmodified Nightly) | **`EXIT:1`** at phase 1, ids unknown (`e2e-control.log`) |
| SELFTEST (oak-fence) | **`EXIT:1`** at phase 29, "expected east NOT to be copied" (`e2e-selftest-oak-fence.log`) |
| Prior SELFTESTs | unchanged green names in the same strict check; earlier phases green again in the PASS build |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=81 ok=81`, missing-exit 0, bad-exit 0, exit 0 (`oak-fence-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`oak-fence-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **154,881 B**, SHA-256
`661f64b6d38c73b68b5a37382589add3875b20895c347e0876ffc7f16c4e6149`, **213 entries**, version
**0.2.20**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.20 tree (83 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 29 proves the carried fence pair: a placed
`minecraft:oak_fence[east=true,north=false,south=true,west=false,waterlogged=false]` converts to
`securitycraft:reinforced_oak_fence` with all five values copied, read as the canonical
`east=true,north=false,south=true,waterlogged=false,west=false` from parsed `ctl block`; a stone
click leaves the same fence vanilla (`changed=false`), proving the block-scoped part answers only
for the held tool; `SELFTEST=oak-fence` inverts `east` and fails exactly there. Three harness-only
defects were found and fixed (hotbar `select` needs the item given; the off-platform vantage
needs its own floor and re-aiming; the support neighbours must be **solid**, because the engine's
`fence_connects_to` attaches to a solid face or a same-tag fence and the reinforced fence is not
in the fences tag). `tools/e2e.sh` is not packed, so the delivered bytes are unchanged; every
failed attempt is kept as a flake log and none is called green.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.19**,
validated on Linux with rustc 1.95.0 on 2026-11-25 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the SDK, launcher and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 19 — the four-property fence-gate pair (0.2.19)

| Check | Result |
|---|---|
| Inventory gate (11 jar blockstate/mesh/parent/item/loot files, `builtin/entity`, 26.3 schema) | zero `builtin/entity`; parents resolve; `oak_fence_gate` = `facing`×`in_wall`×`open`×`powered`, 32 states → no renderer (`oak-fence-gate-inventory.log`) |
| Red (`converted_block` with 6 pairs, `converted_properties` without the gate) | **79 passed / 2 failed** — pair map + all four copied values (`oak-fence-gate-red.log`) |
| `cargo test --offline` | **81 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.19 tree, `oak-fence-gate-final-test-run.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`oak-fence-gate-fix-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`oak-fence-gate-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.19 (native-mod, … for 26.3)`, EXIT 0 (`oak-fence-gate-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA in both (`oak-fence-gate-check-fits.log`; short ids 404) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, SDK-only deps (R9), no lock, 81 tests (`oak-fence-gate-verify-sdk-package.log`) |
| Launcher build | stale 0.2.18 tag moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-adf0a4e0a8fb built` (`oak-fence-gate-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 28 phases incl. phase 28 (`securitycraft-e2e/e2e-oak-fence-gate.log`) |
| Control (unmodified Nightly) | **`EXIT:1`** at phase 1, ids unknown (`e2e-control.log`) |
| SELFTEST (oak-fence-gate) | **`EXIT:1`** at phase 28, "expected powered NOT to be copied" (`e2e-selftest-oak-fence-gate.log`) |
| Prior SELFTESTs | unchanged green names in the same strict check; earlier phases green again in the PASS build |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=78 ok=78`, missing-exit 0, bad-exit 0, exit 0 (`oak-fence-gate-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`oak-fence-gate-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **150,447 B**, SHA-256
`90f7c4ce0cb270105fb953b32edfe68fe2af35926c16e445338fa3e4c422e6a7`, **202 entries**, version
**0.2.19**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.19 tree (81 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 28 proves the carried fence-gate pair: a placed
`minecraft:oak_fence_gate[facing=east,open=true,powered=false,in_wall=false]` converts to
`securitycraft:reinforced_oak_fence_gate` with all four values copied, read as the canonical
`facing=east,in_wall=false,open=true,powered=false` from parsed `ctl block`; `SELFTEST=oak-fence-gate`
inverts the `powered` copy and fails exactly there. The phase-25 mod-opened menu is closed before
the click and the gate is clicked with `ctl interact X Y Z` without a fixed face.

An engine gap was measured and worked around: the fence gate's own `useItemOn` consumes the right
click, so the reinforcer's `ItemPart::use_on` is never called (a temporary broadcast in the
handler printed nothing across four probe legs). The conversion is therefore dispatched by a
block-scoped `BlockPart::use_item_on` attached to both gate ids, gated on the held tool; all other
clicks keep vanilla behaviour. Probes: `oak-fence-gate-probe*.log`. Three pre-existing placement/
vantage flakes stopped earlier legs and are kept as `e2e-oak-fence-gate-flake{14,21,26}.log` —
none called green; the identical final leg passed unchanged.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.18**,
validated on Linux with rustc 1.95.0 on 2026-11-24/25 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the launcher build and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 18 — the passcode slab pair and the waterlogged ruling (0.2.18)

| Check | Result |
|---|---|
| `waterlogged` ruling (jar blockstate + class strings vs 26.3 prepared schema) | jar `reinforced_oak_slab.json` varies only `type` (3 variants); `ReinforcedSlabBlock.class` names `WATERLOGGED`/`SimpleWaterloggedBlock`/`SLAB_TYPE`; 26.3 `minecraft:oak_slab` = `type`×`waterlogged`, 6 states → **copy both** (`oak-slab-waterlogged-ruling.log`) |
| Inventory gate (6 jar slab meshes/parents, `builtin/entity`, 26.3 templates) | 6 files byte-for-byte from jar, zero `builtin/entity`, parents resolve, no renderer (`oak-slab-inventory.log`) |
| Red (`converted_block` with 5 pairs, `converted_properties` without the slab) | **77 passed / 2 failed** — pair map + both copied properties (`oak-slab-red.log`) |
| `cargo test --offline` | **79 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.18 tree, `oak-slab-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`oak-slab-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`oak-slab-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.18 (native-mod, … for 26.3)`, EXIT 0 (`oak-slab-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA (`oak-slab-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, SDK-only deps (R9), no lock, 79 tests (`oak-slab-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-f5eb1b0fc3b2 built` (`oak-slab-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 27 phases incl. phase 27 (`securitycraft-e2e/e2e-oak-slab.log`) |
| Control (unmodified Nightly) | **`EXIT:1`** at phase 1, ids unknown (`e2e-control.log`) |
| SELFTEST (oak-slab) | **`EXIT:1`** at phase 27, "expected waterlogged NOT to be copied" (`e2e-selftest-oak-slab.log`) |
| Prior SELFTESTs | unchanged green in the same PASS build (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=73 ok=73`, missing-exit 0, bad-exit 0, exit 0 (`oak-slab-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`oak-slab-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **143,709 B**, SHA-256
`22b26d372f40db1cd9127e8f46f2880f1755b76eec10268e5a94d60d3c56d1c9`, **189 entries**, version
**0.2.18**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.18 tree (79 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 27 proves the carried slab pair: a placed
`minecraft:oak_slab[type=top,waterlogged=true]` converts to
`securitycraft:reinforced_oak_slab` with both `type=top` and `waterlogged=true` copied, read from
parsed `ctl block`; `SELFTEST=oak-slab` inverts the copied `waterlogged` value and fails exactly
there. The phase-25 menu is closed before the click (the 0.2.17 harness defect). Three harness-only
robustness fixes were needed under five concurrent headless game legs (load 24): bounded retries of
the phase-24 and phase-17 placement **actions** (never their assertions), and a face-free
`ctl interact X Y Z` for the half-height slab, whose fixed `up`/`south` faces are occluded from the
teleported vantage. `tools/e2e.sh` is not packed, so the delivered bytes are unchanged; every failed
attempt is kept as a flake log and none is called green. `ctl messages` stays at **8**.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.17**,
validated on Linux with rustc 1.95.0 on 2026-11-24 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the launcher build and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 17 — the wider reinforced family: the oak log pair (0.2.17)

| Check | Result |
|---|---|
| Inventory gate (298 slab/log models/blockstates, jar `axis` vs 26.3 schema) | zero `builtin/entity`; `minecraft:oak_log` declares exactly `axis` (3 states), matching the jar; no renderer (`wider-reinforced-inventory.log`) |
| Red (`converted_block` without the pair, `converted_state` with only the stairs' properties) | **75 passed / 2 failed** — pair map and axis copy (`wider-reinforced-red.log`) |
| `cargo test --offline` | **77 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.17 tree, `wider-reinforced-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`wider-reinforced-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`wider-reinforced-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.17 (native-mod, … for 26.3)`, EXIT 0 (`wider-reinforced-check-fits.log`) |
| `fits --build 0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / `--build 0b14f8acfd97fa2c750e42795249dcc981178ca4` | `made for` / `fits`, EXIT 0, delivered SHA (`wider-reinforced-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, **77 tests**, SDK-only deps (R9), no lock (`wider-reinforced-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-75bb034ddd60 built` (`wider-reinforced-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 26 phases incl. phase 26 (`securitycraft-e2e/e2e-oak-log.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| SELFTEST (oak-log) | `EXIT:1` at phase 26, "expected the axis NOT to be copied" (`e2e-selftest-oak-log.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=58 ok=58`, exit 0 |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

The delivered package is `securitycraft.hmod` **140,262 B**, SHA-256
`45192a86be374d892b2a52159013b8d028e031e8bc4bfa5bd7c9c5f8549389d5`, **180 entries**, version
**0.2.17**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.17 tree (77 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 26 proves the carried oak-log pair: a placed
`minecraft:oak_log[axis=x]` converts to `securitycraft:reinforced_oak_log` with `axis=x` copied,
both values read from parsed `ctl block`; `SELFTEST=oak-log` inverts the copied-property assertion
and fails exactly there. The two-slot reinforcer menu and the one-shot tool rule from 0.2.16 stay
green in the same leg. A harness defect was found and fixed: phase 25's mod-opened
`BlockReinforcerMenu` was still open when phase 26 clicked, so `ctl interact` refused the click; an
explicit `ctl close` before that click fixed it. `tools/e2e.sh` is not packed, so the delivered
bytes are unchanged. Pre-existing placement flakes at phases 17/21/24 stopped several legs before
their own assertions; identical legs were retried unchanged and the failed logs are kept (none
called green). `ctl messages` stays at 8.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.16**,
validated on Linux with rustc 1.95.0 on 2026-11-24 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the launcher build and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 16 — the block reinforcer menu and the property-bearing stair pair (0.2.16)

| Check | Result |
|---|---|
| Inventory gate (65 stair models/blockstates, 26.3 template + property names) | zero `builtin/entity`; `oak_stairs` blockstate/models present; `facing`/`half`/`shape` confirmed; no renderer (`reinforcer-menu-inventory.log`) |
| Red (`converted_state`/`menu_result_count`/`menu_take` stubbed, stairs pair absent) | **71 passed / 4 failed** — pair map, property copy and both menu rules (`reinforcer-menu-red.log`) |
| `cargo test --offline` | **75 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.16 tree, `reinforcer-menu-final-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`reinforcer-menu-glue4-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`reinforcer-menu-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.16 (native-mod, … for 26.3)`, EXIT 0 (`reinforcer-menu-check-fits.log`) |
| `fits --build 0a875da…` / `--build 0b14f8a…` | `made for` / `fits`, EXIT 0, delivered SHA (`reinforcer-menu-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, **75 tests**, SDK-only deps (R9), no lock (`reinforcer-menu-verify-sdk-package.log`) |
| Launcher build | stale `native-0a875da-c1336d0214e2` moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-0aab17c0b9e3 built` (`reinforcer-menu-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 25 phases incl. phase 25 (`securitycraft-e2e/e2e-reinforcer-menu.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (reinforcer-menu) | `EXIT:1` at phase 25, "expected the properties NOT to be copied" (`e2e-selftest-reinforcer-menu.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=46 ok=46`, exit 0 (`reinforcer-menu-e2e-run4.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`slice16-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **136,765 B**, SHA-256
`3d0c8726a08ef08128c903a6431e1e6c725345f5fd1cbb41f434911357439b31`, **171 entries**, version
**0.2.16**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.16 tree (75 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 25 proves the carried `BlockReinforcerMenu` and the property-bearing pair: the lvl1
reinforcer's menu takes one `minecraft:oak_stairs` into its input, shows one
`securitycraft:reinforced_oak_stairs` in its result, and empties the input when the result is
taken (parsed `rmenu` reply); a placed
`minecraft:oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]` converts to
`securitycraft:reinforced_oak_stairs` with `facing`/`half`/`shape` copied (parsed `ctl block`).
`SELFTEST=reinforcer-menu` inverts the copied-property assertion and fails exactly there.
Two pre-existing flakes (phase 10 creative invulnerability, phase 21 no visible face) stopped
legs before phase 25; the identical legs were retried unchanged and the flake logs are kept
(`e2e-reinforcer-menu-flake10.log`, `e2e-reinforcer-menu-flake21.log`) — none called green.

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.15**,
validated on Linux with rustc 1.95.0 on 2026-11-24 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the launcher build and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**.
Evidence is under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 15 — the universal block modifier and the reinforced family (0.2.15)

| Check | Result |
|---|---|
| Inventory gate (1,905 jar models, tools + 3 cube pairs, 26.3 templates) | no `builtin/entity` in the carried tools/cubes; `stone`/`iron_block`/`oak_planks` models present; no renderer (`universal-inventory.log`) |
| Red (`converted_block`/`may_convert` stubbed) | **68 passed / 3 failed** — both conversion tables and the owner gate (`universal-red.log`) |
| `cargo test --offline` | **71 passed**, 0 failed (`sdk-test.log` regenerated on the final 0.2.15 tree, `universal-lint-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`universal-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`universal-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.15 (native-mod, … for 26.3)`, EXIT 0 (`universal-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, EXIT 0, delivered SHA (`universal-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, **71 tests**, SDK-only deps (R9), no lock (`universal-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-12c79161ab08 built` (`universal-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 24 phases incl. phase 24 (`securitycraft-e2e/e2e-universal.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (universal) | `EXIT:1` at phase 24, "expected the reinforced cube NOT to convert (minecraft:iron_block)" (`e2e-selftest-universal.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=42 ok=42`, exit 0 (`slice14-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`slice14-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **127,108 B**, SHA-256
`6a85007bead03709ab190021a5cca7f9db0b239d288f70f10131d31eb30c35bb`, **161 entries**, version
**0.2.15**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.15 tree (71 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 24 proves the carried remover/reinforcer: a placed `reinforced_iron_block` (owner + code set
through the harness) converts to `minecraft:iron_block` under the remover, the owner/code survive,
the reinforcer converts it back with the same state, and a plain vanilla `stone` under the same tool
stays `minecraft:stone`. Every assertion is a parsed `ctl block` / `ctl messages 8` value;
`SELFTEST=universal` inverts the conversion assertion and fails exactly there. Pre-existing phase-17
placement flakes and the phase-24 reach check stopped several legs before their own assertions; the
identical legs were retried until green and the flake logs are kept (none called green).

## Slice 14 — the full keypad door (0.2.14)

| Check | Result |
|---|---|
| Inventory gate (8 door models + item, jar props vs 26.3) | all `CLEAN`; `keypad_door` 32 variants = `iron_door`; no renderer (`slice13-keypad-door-full-inventory.log`) |
| Red (`door_halves`/`door_access`/`door_tick` stubbed) | **64 passed / 2 failed** — `Unchanged`/`Opened(60)` and `(2,false)`/`(1,false)` (`slice13-red.log`) |
| `cargo test --offline` | **67 passed**, 0 failed (`slice13-test.log`, `sdk-test.log` regenerated on the final 0.2.14 tree) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice13-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`slice13-build.log`, `slice13-build-cmp.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.14 (native-mod, … for 26.3)`, EXIT 0 (`slice13-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, EXIT 0, delivered SHA (`slice13-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 67 tests, SDK-only deps, no lock (`slice13-verify-sdk-package.log`) |
| Launcher build | stale native tag moved aside, `Compiling securitycraft (1 of 1)`, `native-0a875da-d7ae016d6da7 built` (`slice13-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 23 phases incl. phase 23 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (full door) | `EXIT:1` at phase 23, "expected the door OPEN after a wrong code" (`e2e-selftest-keypad-door-full.log`) |
| Prior SELFTESTs (14 legs) | `EXIT:1` at each own assertion, re-run against 0.2.14 (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=36 ok=36`, exit 0 (`slice13-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`slice13-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **113,206 B**, SHA-256
`fd39a05a0058ee0a3f11c6ba7c78f3523f16ccb333bd298e4092ce980cfb8a56`, **130 entries**, version
**0.2.14**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.14 tree (67 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 23 proves the carried `keypad_door`: a vanilla iron door opens on redstone with no code; a
wrong `copen` leaves both halves `open=false`; the owner's right code flips both to `open=true`;
and the scheduled 60-tick countdown closes both. `SELFTEST=keypad-door-full` inverts the
wrong-code assertion and fails exactly there. `ctl messages` stays at **8**; pre-existing
phase-14/17 placement flakes stopped several legs and the identical legs were retried unchanged
(flake logs kept, none called green).

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.13** (the keypad
trapdoor slice), validated on Linux with rustc 1.95.0 on 2026-11-24 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC`; the launcher build and game legs stayed local
(the e2e is `--offscreen`). `CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**. Evidence is
under `../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 13 — the keypad trapdoor (0.2.13)

| Check | Result |
|---|---|
| Inventory gate (37 door/trapdoor models, jar props vs 26.3) | all `CLEAN`; `keypad_door` 32/`keypad_trapdoor` 16 variants = vanilla; no renderer (`slice12-keypad-door-inventory.log`) |
| Red (`trapdoor_access`/`trapdoor_tick` stubbed) | **61 passed / 2 failed** — `Unchanged`/`Opened(60)` and `(0,false)`/`(1,false)` (`slice12-red.log`) |
| `cargo test --offline` | **64 passed**, 0 failed (`slice12-test.log`, `sdk-test.log` regenerated on the final 0.2.13 tree) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice12-lint.log`, `slice12-clippy.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`slice12-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.13 (native-mod, … for 26.3)`, EXIT 0 (`slice12-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, delivered SHA in both (`slice12-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 64 tests, SDK-only deps, no lock (`slice12-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-dc1e93ff95ab built` (`slice12-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 22 phases incl. phase 22 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| SELFTEST (keypad trapdoor / `keypad-door` alias) | `EXIT:1` at phase 22, "expected the trapdoor OPEN after a wrong code" (`e2e-selftest-keypad-trapdoor.log`, `e2e-selftest-keypad-door.log`) |
| Prior SELFTEST (`1`) | `EXIT:1` at phase 4, "expected the door OPEN after a wrong code" (`e2e-selftest.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=27 ok=27`, exit 0 (`slice12-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`slice12-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **106,065 B**, SHA-256
`5f8857c08e6ab2168f8932b63512b2a39b7d7fa78c24770e8e97fc497ad74814`, **115 entries**, version
**0.2.13**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.13 tree (64 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 22 proves the carried `keypad_trapdoor`: a vanilla iron trapdoor opens on redstone with no
code; a wrong `copen` leaves the passcode trapdoor's parsed block state `open=false`; the owner's
right code flips it to `open=true`; and its scheduled 60-tick countdown closes it again.
`SELFTEST=keypad-trapdoor` (and its `keypad-door` alias) invert the wrong-code assertion and fail
exactly there. `ctl messages` stays at **8**; pre-existing phase-14/17 placement flakes stopped
intermediate legs and the identical legs were retried unchanged (flake logs kept).

The package before this slice was the flat SDK package (mod API 0.2) at version **0.2.12** (the passcode
smoker slice), validated on Linux with rustc 1.95.0 on 2026-11-24 against Horizon
`0a875da91dbb0fdcb7ba8c42c11341aa229af51a` / horizon-mixins
`e59da9094f0c2fdda6c627fe9eff22dec6a906f0`. All Rust steps ran through **forwarded**
`ports/tools/build-slot.sh` leases on `AdLf-PC` (`build-slot: forwarding … to the remote runner`,
relative `--port ports/securitycraft`); the launcher build and game legs stayed local because the
remote box has no launcher, no prepared 26.3 resources and no renderer for this `--offscreen` e2e.
`CARGO_INCREMENTAL=0` throughout; **no `BUILD_LOCAL=1`**. Evidence is under
`../_shared/evidence/securitycraft/` and `../_shared/evidence/securitycraft-e2e/`.

## Slice 12 — the passcode smoker (0.2.12)

| Check | Result |
|---|---|
| Inventory gate (all 7 smoker models, 26.3 `facing`/`lit` names) | `CLEAN`; no renderer (`slice11-smoker-inventory.log`) |
| Red (`CookKind::recipe_type` stubbed) | 59 passed / 1 failed — the new assertion read `left: "minecraft:smelting"` / `right: "minecraft:smoking"` (`slice11-red.log`) |
| `cargo test --offline` | **61 passed**, 0 failed (`slice11-test-lint.log`, `sdk-test.log` regenerated for 0.2.12) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice11-test-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`slice11-build.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.12 (native-mod, … for 26.3)`, EXIT 0 (`slice11-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, delivered SHA in both (`slice11-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 61 tests, no lock (`slice11-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-75869b29741c built` (`slice11-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 21 phases incl. phase 21 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| `SELFTEST=smoker` | `EXIT:1` at phase 21 ("expected a wrong code to leave the smoker's contents unreadable") (`e2e-selftest-smoker.log`) |
| Prior SELFTESTs (`1`/harming/nonloot/owner/relaunch/allow/deny/smart/disguise/container/furnace) | `EXIT:1` at each own assertion (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=22 ok=22`, exit 0 (`slice11-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 (`slice11-check-recipe-types.log`) |

The delivered package is `securitycraft.hmod` **100,774 B**, SHA-256
`c71eefcf6df34528c2fedc5d9fd86fa15915b31339f0d3712a3a2274f11351d4`, **106 entries**, version
**0.2.12**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the manifest bump; `sdk-test.log` was regenerated on the
final 0.2.12 tree (61 tests) before the last `verify-sdk-package.py` run, which reports
`package matches the tree`.

Phase 21 proves the carried `keypad_smoker`: an unprotected vanilla smoker opens without a code;
a wrong `copen` leaves the passcode smoker closed with no slots; the right code opens its
three-slot block-backed menu; **raw iron + coal leaves the output empty** (the smoking table has
no iron recipe), while **beef + coal yields `minecraft:cooked_beef` ×1** with the input consumed
and `lit=true`; and the code and output survive a relaunch. `SELFTEST=smoker` inverts the
wrong-code assertion and fails exactly there. The brief's raw-iron assertion and 120-tick cook time
were overridden from the artefact (nine food-only smoking recipes, all `cookingtime: 200`, output ×1)
and recorded as deviations in `notes.md`.

## Slice 11 — the passcode furnace (0.2.11)

| Check | Result |
|---|---|
| Red (`furnace_access`/`furnace_tick` stubbed) | 57 passed / 2 failed, both new assertions (`slice10-red.log`) |
| `cargo test --offline` | **59 passed**, 0 failed (`slice10-test.log`, `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice10-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical, `rm -f Cargo.lock` before each (`slice10-build*.log`) |
| `cargo horizon-mod check securitycraft.hmod` | `0.2.11 (native-mod, … for 26.3)`, EXIT 0 (`slice10-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, delivered SHA in both (`slice10-check-fits.log`) |
| `verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 59 tests, no lock (`slice10-verify-sdk-package.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)` (`slice10-launcher-build.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 20 phases incl. phase 20 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, ids unknown (`e2e-ids-unknown.log`) |
| `SELFTEST=furnace` | `EXIT:1` at phase 20 (`e2e-selftest-furnace.log`) |
| Prior SELFTESTs (`1`, `harming`, `nonloot`, `owner`, `relaunch`, `allow`, `deny`, `smart`, `disguise`, `container`) | `EXIT:1` at each own assertion (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=17 ok=17`, exit 0 (`slice10-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

The delivered package is `securitycraft.hmod` **95,921 B**, SHA-256
`b3271e8884e04fc0a878eaf90a171bb7d49f8a6c34f36c94993448879a7e6f67`, **95 entries**, version
**0.2.11**, SDK-only dependency set (R9) and no packed `Cargo.lock`. The launcher build printed
`Compiling securitycraft (1 of 1)` after the stale 0.2.10 tag was moved aside. `sdk-test.log` was
regenerated on the final 0.2.11 tree (59 tests) before the last `verify-sdk-package.py` run, which
reports `package matches the tree`.

The furnace phase proves the carried `keypad_furnace`: an unprotected vanilla furnace opens without
a code; a wrong `copen` leaves the passcode furnace closed with no slots; the right code opens its
three-slot block-backed menu; raw iron and coal cook into one iron ingot with the input consumed
and `lit=true`; and the code and output survive a relaunch. `SELFTEST=furnace` inverts the
wrong-code assertion and fails exactly there.

## Slice 9 — the passcode barrel (0.2.10)

| Check | Result |
|---|---|
| Red (`container_access` stubbed) | 55 passed / 1 failed, `left: WrongCode right: Open` (`slice9-red.log`) |
| `cargo test --offline` | **57 passed**, 0 failed (`slice9-test.log`, `sdk-test.log`) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice9-fmt.log`, `slice9-clippy.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical (`slice9-build.log`), no `Cargo.lock` |
| `cargo horizon-mod check securitycraft.hmod` | exit 0, `0.2.10 (native-mod, … for 26.3)`, sha `2829d08f…41841` (`slice9-check-fits.log`) |
| `fits --build 0a875da` / `--build 0b14f8a` | `made for` / `fits`, same SHA (`slice9-check-fits.log`) |
| Launcher build | `Compiling securitycraft (1 of 1)`, `native-0a875da-fa8e073dbac3 built` (`slice9-launcher-build.log`) |
| `python3 ports/tools/verify-sdk-package.py securitycraft` | 1/1, `package matches the tree`, 57 tests, no lock (`slice9-verify-sdk-package.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | **PASS + `EXIT:0`**, all 19 phases incl. phase 19 (`securitycraft-e2e/e2e-launcher.log`) |
| Control (unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| `SELFTEST=container` | `EXIT:1`, "expected a wrong code to leave the barrel's contents unreadable" (`e2e-selftest-container.log`) |
| Prior SELFTESTs (`1`, `harming`, `nonloot`, `owner`, `relaunch`, `allow`, `deny`, `smart`, `disguise`) | `EXIT:1` at each own assertion (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=16 ok=16`, exit 0 (`slice9-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

The delivered package is `securitycraft.hmod` **83,579 B**, SHA-256
`2829d08f2d21a71db2e47381215d0d50f3fbdaba0c18ee29b632fa20e1d41841`, **78
entries**, version **0.2.10**, SDK-only dependency set (R9) and no packed
`Cargo.lock`. Phase 19 proves the carried `keypad_barrel`: the owner sets a code,
a wrong code leaves it closed with no container slots, the right code opens its
27-slot menu, eight ingots are read back in slot 300 and survive a relaunch, an
unknown id is refused, and an unprotected vanilla barrel opens with no code.
`SELFTEST=container` inverts the wrong-code assertion and fails exactly there.
The pure `container_access` rule and the in-tree SHA-256 are unchanged by the
other slices' assertions; deny-before-allow, the smart gate and the disguise
render stay green in the same PASS leg.

### Earlier verification (0.2.9 and previous)

| Check | Result |
|---|---|
| Red (the `disguise_tint` rule referenced before definition) | `cannot find function 'disguise_tint' in this scope`, `EXIT:101` (`slice8-red.log`) |
| `cargo test --offline` | **55 passed**, 0 failed (`slice8-lint.log`, `sdk-test.log` regenerated for 0.2.9) |
| `cargo fmt --check` + `cargo clippy --all-targets --offline -- -D warnings` | Pass, 0 warnings (`slice8-lint.log`) |
| Two `cargo horizon-mod build`s + `cmp` | byte-identical (`slice8-build.log`, `slice8-build2.log`), `rm -f Cargo.lock` before each |
| `cargo horizon-mod check securitycraft.hmod` | exit 0, `0.2.9 (native-mod, … for 26.3)`, sha `b9f614ef…0b88` (`slice8-check-fits.log`) |
| `cargo horizon-mod fits securitycraft.hmod --build 0a875da` | `0a875da  made for`, exit 0 (`slice8-check-fits.log`) |
| `cargo horizon-mod fits securitycraft.hmod --build 0b14f8a` | `0b14f8a  fits`, exit 0, same artifact SHA (`slice8-check-fits.log`) |
| Clean launcher build | stale 0.2.8 `native-*` tag moved aside first; `Compiling securitycraft (1 of 1)`, no registry crates, `native-0a875da-36c1a04c654d` (`slice8-launcher-build.log`) |
| `python3 ports/tools/verify-sdk-package.py securitycraft` | 1/1, incl. `package matches the tree`, SDK-only deps, no packed lock, 55 tests (`slice8-verify-sdk-package.log`) |
| In-game scenario (`tools/e2e.sh`, launcher-built game) | PASS + `EXIT:0`, all 18 phases incl. phase 18's screenshot pixel difference (`securitycraft-e2e/e2e-launcher.log`) |
| Control (full scenario, unmodified Nightly) | `EXIT:1` at phase 1 (`e2e-control.log`) |
| Ids-unknown control (`CONTROL=1`) | PASS + `EXIT:0`, both ids unknown (`e2e-ids-unknown.log`) |
| `SELFTEST=disguise` | `EXIT:1` at phase 18, "expected the disguised keypad NOT to be green-dominant" (`e2e-selftest-disguise.log`) |
| Prior SELFTESTs (`1`, `harming`, `nonloot`, `owner`, `relaunch`, `allow`, `deny`, `smart`) | `EXIT:1` at each own assertion (`e2e-selftest*.log`) |
| `check-e2e-logs.py securitycraft-e2e --strict` | `logs=15 ok=15`, exit 0 (`slice8-check-e2e-logs.log`) |
| `check-recipe-types.py securitycraft` | `securitycraft: ok`, exit 0 |

The delivered package is `securitycraft.hmod` **73,976 B**, SHA-256
`b9f614efd830c11a0e1b3416736ec841ea37855cb84cc7fa208b410b880`, **65 entries**, version
**0.2.9**. It declares no dependency but the SDK's `horizon-mod-api` (registry rule R9) and packs
no `Cargo.lock`. The keypad's salted SHA-256, the smart-module retry gate, the allowlist/denylist
rules and the deny-before-allow order remain this port's own code in `src/runtime.rs`, byte-identical
inside the package.

`tools/e2e.sh` launches a real game with `horizon-ctl` (offscreen renderer, creative, a scratch
world). Phase 18 proves the disguise module: its recipe is crafted in game (output id, count and an
emptied grid), the module is installed on a fresh keypad through the owner gate, and the **same**
keypad is photographed from one camera before and after. The plain face reads
`PIXEL 176 176 176`; the disguised face reads `PIXEL 6 11 2` (green-dominant by ratio and 509
darker in total). `SELFTEST=disguise` inverts the green-dominance assertion and fails exactly there.
All 17 prior phases and every prior inverted leg stay green in the same build.

One pre-existing e2e harness trap was diagnosed this slice: temporarily widening `info()` from
`ctl messages 8` to `ctl messages 30` consistently broke phase 2's second key sequence (the code was
never stored, `status=5`), so the change was reverted and the full leg then passed. The two render
diagnostics that shaped the implementation — `draw.cube`'s texel units and this engine build's
ignored `tint` argument, resolved by drawing a lime-concrete block by key through
`host.block_key(...)` + `draw.block(...)` — are recorded in `notes.md` with their frames.

The slice-level red/green record, the upstream rules as read, the coverage table and the remaining
gaps are in `notes.md`.
