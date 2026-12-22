#!/usr/bin/env bash
# STATUS (SDK migration, 2026-11-18): this is the retired `.hnmod` bundle's scenario, kept as the
# behaviour oracle. The port is now one flat SDK package (`securitycraft.hmod` at the port root,
# compiled into the game by the launcher), so the game this script drives must be a
# **launcher-built** one (`horizon-launcher native-build . --instance <instance>
# --trust-native-code`); `GAME=` points at it. The package carries the blocks, the code and the
# assets in one file, so the game is built against it and there is no `--dev-mod` leg. The
# `EMBEDDED=*` legs are retired with the embedded-content helper.
#
# In-game check for SecurityCraft slice 1: the keypad and the reinforced door.
#
# Upstream: a keypad stores a salted passcode; a player opens its screen,
# types the code and presses enter; a match cycles the keypad's POWERED state
# for `signalLength` ticks (60), and the reinforced door beside it opens on
# that redstone signal and closes when it ends. The port keeps the same shape:
# the code is a salted SHA-256 digest in the block entity, the screen is a drawn
# keypad whose keys arrive as menu buttons, and the door is the carried
# `minecraft:iron_door` template.
#
# Phases (Overworld, creative, a stone platform at y=100):
#  1. PLACE: the reinforced door item places both halves, the key panel places
#     the keypad; the door reads `open=false`.
#  2. SET: a fresh keypad opens in set mode; 1 2 3 4 + OK stores a code
#     (`code=set`, `mode=check`) and does not open anything.
#  3. WRONG: 9 9 9 9 + OK leaves the door closed (`status=1`, `powered=false`).
#  4. RIGHT: 1 2 3 4 + OK powers the keypad (`powered=true`) and the adjacent
#     reinforced door reads `open=true`.
#  5. CLOSE: after the signal length the keypad de-powers and the door closes.
#  6. UNLINKED (differential): a second keypad with the same code, no door
#     beside it, powers on the same right code, and the door stays closed.
#  7. NO CODE: a third, fresh keypad opens in set mode (`mode=set`) and OK with
#     nothing typed stores nothing (`code=none`, `status=4`).
#  8. WRONG BLOCK: an empty-hand click on the reinforced door opens no menu and
#     leaves it closed; so does a vanilla iron door (the control).
#  9. RECIPE: seven iron, paper and an arrow craft the harming module at a
#     crafting table; the grid is emptied (the ingredients are consumed).
# 10. OWNER + MODULE: the placer is the keypad's owner; the owner installs the
#     module; a wrong code takes two hearts and a right code none.
# 11. DROPS: breaking the keypad in survival with a pickaxe drops the module.
# 11b. LEVEL REMOVAL: `/setblock` (no loot hook, no player break) still leaves
#     the installed module in the world as a dropped item.
# 12. DIFFERENTIAL: a keypad without the module does not hurt a wrong code.
# 13. OWNER GATE: only the keypad's owner may set its first code. A single player cannot
#     become a stranger, so `/securitycraft owner <pos> stranger` (a harness command)
#     moves the owner: a stranger's click opens no set screen, a set screen that outlives
#     an owner change stores nothing, the owner's set works, and a stranger's
#     `/securitycraft code` is refused while the owner's code survives.
# 14. ALLOWLIST: craft the jar's allowlist module, install it on a coded keypad, set the
#     acting player with the harness command and click with nothing typed: the keypad
#     powers and the adjacent door opens without a code screen. Swapping the player for
#     a stranger makes the same click open a code screen and leave the door closed.
# 16. DENYLIST: craft the jar's denylist module (ink sac in the last row), install it on a
#     coded keypad with an adjacent door, and put the acting player on it: the click opens
#     nothing (`screen=playing`), the keypad stays unpowered and the door stays closed.
#     Swapping the list to stranger makes the identical click open the code screen, still
#     with no power and a closed door. `SELFTEST=deny` inverts the first assertion.
# 17. SMART: craft the jar's smart module (ender pearl in the last row) and install it on a
#     second coded keypad with a door. Five wrong codes followed by the right one must be
#     refused (`status=6`, unpowered, door closed) — upstream gates the cooldown on that
#     module. Phase 3b proves the same five wrong codes do NOT lock out a keypad without
#     any module. `SELFTEST=smart` inverts the phase 3b no-module assertion.
# 18. DISGUISE: craft the jar's disguise module (painting in the last row), install it on a
#     fresh keypad, and photograph the same keypad from one camera before and after with an
#     --offscreen screenshot. The disguised face must be green-dominant (the port's fixed tint)
#     while the plain one is not; `SELFTEST=disguise` inverts that and must exit 1.
# 15. RELAUNCH: the same world is quit and started again; the code stored before the
#     restart still opens the same keypad and a wrong code is still refused, so the
#     digest is recomputed from the saved salt rather than held in the session.
# 19. CONTAINER: the carried passcode barrel saves an owner and a code; a wrong code
#     leaves it closed with no container slots, the right code opens its 27 vanilla
#     slots, an unknown id is refused, eight deposited ingots survive a restart, and
#     an unprotected vanilla barrel opens without any code. `SELFTEST=container`
#     inverts the wrong-code assertion and must end EXIT:1.
#
#   tools/e2e.sh               # the scenario above
#   SELFTEST=1 tools/e2e.sh    # phase 4 expects the door CLOSED: must exit 1
#   SELFTEST=harming tools/e2e.sh  # phase 12 expects the missing damage: exit 1
#   SELFTEST=nonloot tools/e2e.sh  # phase 11b expects the module to have vanished: exit 1
#   SELFTEST=owner tools/e2e.sh    # phase 13b expects the stranger's code stored: exit 1
#   SELFTEST=relaunch tools/e2e.sh # phase 15 expects the stored digest lost: exit 1
#   SELFTEST=allow tools/e2e.sh    # phase 14 expects an allowed click not to power: exit 1
#   SELFTEST=deny tools/e2e.sh     # phase 16 expects a denied click to open a screen: exit 1
#   SELFTEST=smart tools/e2e.sh    # phase 3b expects a no-module cooldown: exit 1
#   SELFTEST=disguise tools/e2e.sh # phase 18 expects no green tint: exit 1
#   SELFTEST=container tools/e2e.sh # phase 19 expects a locked barrel's slots: exit 1
#   SELFTEST=furnace tools/e2e.sh  # phase 20 expects a wrong code to leave the furnace's slots: exit 1
#   SELFTEST=smoker tools/e2e.sh   # phase 21 expects a wrong code to leave the smoker's slots: exit 1
#   SELFTEST=keypad-trapdoor tools/e2e.sh  # phase 22 expects a wrong code to OPEN the trapdoor: exit 1
#   (SELFTEST=keypad-door is the same inverted assertion, named for the whole door family)
#   SELFTEST=keypad-door-full tools/e2e.sh # phase 23 expects a wrong code to OPEN the full door: exit 1
#   SELFTEST=universal tools/e2e.sh # phase 24 expects the reinforced cube NOT to convert: exit 1
#   SELFTEST=reinforcer-menu tools/e2e.sh # phase 25 expects the stair properties NOT to be copied: exit 1
#   SELFTEST=oak-log tools/e2e.sh # phase 26 expects the log axis NOT to be copied: exit 1
#   SELFTEST=oak-slab tools/e2e.sh # phase 27 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=oak-fence-gate tools/e2e.sh # phase 28 expects powered NOT to be copied: exit 1
#   SELFTEST=oak-fence tools/e2e.sh # phase 29 expects east NOT to be copied: exit 1
#   SELFTEST=oak-wall tools/e2e.sh   # phase 30 expects east NOT to be copied: exit 1
#   SELFTEST=mossy-wall tools/e2e.sh # phase 31 expects north NOT to be copied: exit 1
#   SELFTEST=mossy-stone-brick tools/e2e.sh # phase 32 expects north NOT to be copied: exit 1
#   SELFTEST=stone-brick-wall tools/e2e.sh # phase 33 expects north NOT to be copied: exit 1
#   SELFTEST=end-stone-brick-wall tools/e2e.sh # phase 34 expects north NOT to be copied: exit 1
#   SELFTEST=andesite-wall tools/e2e.sh # phase 35 expects north NOT to be copied: exit 1
#   SELFTEST=blackstone-wall tools/e2e.sh # phase 36 expects north NOT to be copied: exit 1
#   SELFTEST=brick-wall tools/e2e.sh # phase 37 expects north NOT to be copied: exit 1
#   SELFTEST=cobbled-deepslate-wall tools/e2e.sh # phase 38 expects north NOT to be copied: exit 1
#   SELFTEST=deepslate-brick-wall tools/e2e.sh # phase 39 expects north NOT to be copied: exit 1
#   SELFTEST=deepslate-tile-wall tools/e2e.sh # phase 40 expects north NOT to be copied: exit 1
#   SELFTEST=diorite-wall tools/e2e.sh # phase 41 expects north NOT to be copied: exit 1
#   SELFTEST=granite-wall tools/e2e.sh # phase 42 expects north NOT to be copied: exit 1
#   SELFTEST=mud-brick-wall tools/e2e.sh # phase 43 expects north NOT to be copied: exit 1
#   SELFTEST=nether-brick-wall tools/e2e.sh # phase 44 expects north NOT to be copied: exit 1
#   SELFTEST=polished-blackstone-brick-wall tools/e2e.sh # phase 45 expects north NOT to be copied: exit 1
#   SELFTEST=polished-blackstone-wall tools/e2e.sh # phase 46 expects north NOT to be copied: exit 1
#   SELFTEST=polished-deepslate-wall tools/e2e.sh # phase 47 expects north NOT to be copied: exit 1
#   SELFTEST=polished-tuff-wall tools/e2e.sh # phase 48 expects north NOT to be copied: exit 1
#   SELFTEST=prismarine-wall tools/e2e.sh # phase 49 expects north NOT to be copied: exit 1
#   SELFTEST=red-nether-brick-wall tools/e2e.sh # phase 50 expects north NOT to be copied: exit 1
#   SELFTEST=red-sandstone-wall tools/e2e.sh # phase 51 expects north NOT to be copied: exit 1
#   SELFTEST=sandstone-wall tools/e2e.sh # phase 52 expects north NOT to be copied: exit 1
#   SELFTEST=tuff-brick-wall tools/e2e.sh # phase 53 expects north NOT to be copied: exit 1
#   SELFTEST=tuff-wall tools/e2e.sh # phase 54 expects north NOT to be copied: exit 1
#   SELFTEST=tuff-cube tools/e2e.sh # phase 55 expects the tuff cube NOT to convert: exit 1
#   SELFTEST=commandauthz tools/e2e.sh # phase 56 expects a level-0 guest rinfo to be ANSWERED: exit 1
#   SELFTEST=polished-tuff-cube tools/e2e.sh # phase 57 expects the polished tuff cube NOT to convert: exit 1
#   SELFTEST=chiseled-tuff-cube tools/e2e.sh # phase 58 expects the chiseled tuff cube NOT to convert: exit 1
#   SELFTEST=chiseled-tuff-bricks-cube tools/e2e.sh # phase 59 expects the chiseled tuff bricks cube NOT to convert: exit 1
#   SELFTEST=polished-tuff-slab tools/e2e.sh # phase 60 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-tuff-stairs tools/e2e.sh # phase 61 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=tuff-brick-slab tools/e2e.sh # phase 62 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=tuff-brick-stairs tools/e2e.sh # phase 63 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=tuff-bricks-cube tools/e2e.sh # phase 64 expects the tuff bricks cube NOT to convert: exit 1
#   SELFTEST=tuff-stairs tools/e2e.sh # phase 66 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=acacia-stairs tools/e2e.sh # phase 67 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=acacia-slab tools/e2e.sh # phase 117 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=andesite-slab tools/e2e.sh # phase 118 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=bamboo-mosaic-slab tools/e2e.sh # phase 119 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=bamboo-slab tools/e2e.sh # phase 120 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=birch-slab tools/e2e.sh # phase 121 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=blackstone-slab tools/e2e.sh # phase 122 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=brick-slab tools/e2e.sh # phase 123 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cherry-slab tools/e2e.sh # phase 124 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cobbled-deepslate-slab tools/e2e.sh # phase 125 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cobblestone-slab tools/e2e.sh # phase 126 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=crimson-slab tools/e2e.sh # phase 127 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=crystal-quartz-slab tools/e2e.sh # phase 128 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cut-copper-slab tools/e2e.sh # phase 129 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cut-red-sandstone-slab tools/e2e.sh # phase 130 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cut-sandstone-slab tools/e2e.sh # phase 131 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=dark-oak-slab tools/e2e.sh # phase 132 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=dark-prismarine-slab tools/e2e.sh # phase 133 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=deepslate-brick-slab tools/e2e.sh # phase 134 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=deepslate-tile-slab tools/e2e.sh # phase 135 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=diorite-slab tools/e2e.sh # phase 136 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=end-stone-brick-slab tools/e2e.sh # phase 137 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=exposed-cut-copper-slab tools/e2e.sh # phase 138 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=granite-slab tools/e2e.sh # phase 139 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=jungle-slab tools/e2e.sh # phase 140 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=mangrove-slab tools/e2e.sh # phase 141 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=mossy-cobblestone-slab tools/e2e.sh # phase 142 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=mossy-stone-brick-slab tools/e2e.sh # phase 143 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=mud-brick-slab tools/e2e.sh # phase 144 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=nether-brick-slab tools/e2e.sh # phase 145 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=normal-stone-slab tools/e2e.sh # phase 146 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=oxidized-cut-copper-slab tools/e2e.sh # phase 147 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-andesite-slab tools/e2e.sh # phase 148 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-blackstone-slab tools/e2e.sh # phase 149 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-blackstone-brick-slab tools/e2e.sh # phase 150 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-deepslate-slab tools/e2e.sh # phase 151 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=polished-diorite-slab tools/e2e.sh # phase 152 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cherry-stairs tools/e2e.sh # phase 74 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=crimson-stairs tools/e2e.sh # phase 77 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=crystal-quartz-stairs tools/e2e.sh # phase 78 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=cut-copper-stairs tools/e2e.sh # phase 79 expects waterlogged NOT to be copied: exit 1
#   SELFTEST=dark-oak-stairs tools/e2e.sh # phase 80 expects waterlogged NOT to be copied: exit 1
#   CONTROL=1 tools/e2e.sh     # no package at all: the ids must be unknown
#   GAME=<an unmodified game> tools/e2e.sh   # the differential: the first phase fails
#
# Harness notes:
#  * the keypad screen has no visible slots, so the panel's origin comes from
#    `ctl ui`'s gui size: origin = ((w - 176) / 2, (h - 226) / 2);
#  * keys are hit-tested in `native_screen_click` and sent as menu buttons, so
#    `ctl click-at` at the key's centre is the whole input path;
#  * `/securitycraft info` is the harness readout (the task records it as such).
set -euo pipefail

CLONE=${CLONE:-$PWD}
PORT=${PORT:-$CLONE}
CTL=${CTL:-$PORT/target/horizon-cargo/fast/horizon-ctl}
GAME=${GAME:-$PORT/target/horizon-cargo/fast/horizon-client}
RES=${RES:-${HORIZON_RES:-/home/adlf/Desktop/horizon/.local/horizon-client/26.3}}
SOCK=${SOCK:-/tmp/opencode/securitycraft-e2e.sock}
GSOCK=${GSOCK:-/tmp/opencode/securitycraft-e2e-guest.sock}
SELFTEST=${SELFTEST:-0}
# CONTROL=1: prove the mod's ids are unknown on a game without the package.
CONTROL=${CONTROL:-0}
LOG=${LOG:-$CLONE/ports/_shared/evidence/securitycraft/e2e.log}

mkdir -p "$(dirname "$LOG")"
exec > >(tee "$LOG") 2>&1

[ -x "$CTL" ] || { echo "missing horizon-ctl: $CTL" >&2; exit 1; }
[ -x "$GAME" ] || { echo "missing horizon-client: $GAME" >&2; exit 1; }
[ -d "$RES/assets" ] || { echo "missing prepared resources: $RES" >&2; exit 1; }
[ -f "$PORT/securitycraft.hmod" ] || { echo "missing package: $PORT/securitycraft.hmod" >&2; exit 1; }
command -v jq >/dev/null || { echo "missing jq" >&2; exit 1; }

KEYPAD=securitycraft:keypad
DOOR=securitycraft:iron_door_reinforced

SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}"/securitycraft-home.XXXXXX)
# Screenshots of this leg land in the hosted runner's e2e-shots/ ($SHOT_DIR) so
# they travel the e2e-shots-<runid> artifact; a fallback run keeps them in the
# scratch dir it already deletes.
SHOT_DIR=${SHOT_DIR:-$SCRATCH/shots}
mkdir -p "$SHOT_DIR"
# `--game-dir` makes the game `set_current_dir` into its game folder before anything runs
# (`game.rs`), so the embedded-content helper's `.horizon-cache` lands here, not in $SCRATCH.
GAME_HOME=$SCRATCH/game
export HORIZON_HOME=$GAME_HOME
export HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data
export XDG_CONFIG_HOME=$SCRATCH/config
export HORIZON_NO_AUDIO=1
mkdir -p "$(dirname "$SOCK")"
rm -f "$SOCK"
cd "$SCRATCH"

ctl() { "$CTL" --socket "$SOCK" "$@"; }
gctl() { "$CTL" --socket "$GSOCK" "$@"; }
fail() { echo "FAIL: $*" >&2; exit 1; }
# An inverted (SELFTEST) assertion's failure carries the marker the hosted
# workflow greps for, so an unrelated flake is retried instead of accepted:
# SELFTEST=1 uses the generic comma marker, a family name the colon one.
fail_selftest() {
    if [ "$SELFTEST" = 1 ]; then
        echo "FAIL: $* (selftest, must fail)" >&2
    else
        echo "FAIL: $* (selftest: must fail)" >&2
    fi
    exit 1
}
say() { echo "== $* =="; }
block_name() { ctl block "$1" "$2" "$3" | jq -r '.block // "unknown"'; }
block_state() { ctl block "$1" "$2" "$3" | jq -r '.state // "unknown"'; }
door_open() { block_state "$1" "$2" "$3" | sed -n 's/.*open=\(true\|false\).*/\1/p'; }
# /securitycraft info prints one chat line; the reply is the parser's.
info() { ctl chat "/securitycraft info $1 $2 $3" >/dev/null; ctl wait 6 >/dev/null; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft keypad ' || true; }
field() { sed -n "s/.*[ ]$1=\([^ ]*\).*/\1/p" <<<"$2"; }
code_cmd() { ctl chat "/securitycraft code $1 $2 $3 $4" >/dev/null; ctl wait 4 >/dev/null; }
# A slot of the open menu by the item it holds (`ctl screen`'s own numbering).
inv_slot_of() { ctl screen | jq -r --arg i "$1" '[.slots[]? | select(.slot < 36 and .item == $i) | .slot] | first // ""'; }
# One item of ITEM from its inventory slot into the crafting grid CELL (a right
# click places one, the second left click puts the rest back).
grid_put_one() {
    local src
    src=$(inv_slot_of "$1")
    [ -n "$src" ] || fail "no $1 in the inventory for the recipe"
    ctl click-slot "$src" >/dev/null || fail "cannot pick up $1"
    ctl wait 2 >/dev/null
    ctl click-slot "$2" right >/dev/null || fail "cannot place $1 in grid cell $2"
    ctl wait 2 >/dev/null
    ctl click-slot "$src" >/dev/null || fail "cannot put the rest of $1 back"
    ctl wait 2 >/dev/null
}
health() { ctl state | jq -r '.player.health'; }
# Placement ACTIONS (never assertions) can be refused while a chunk finishes
# streaming in: the vantage has no visible face for that tick. Retry the action a
# bounded number of times; the caller still asserts the resulting block/state.
place_retry() { # place_retry ITEM X Y Z -> last reply on stdout, 0 when changed
    local item=$1 x=$2 y=$3 z=$4 attempt reply
    for attempt in 1 2 3 4 5; do
        ctl select "$item" >/dev/null || true
        reply=$(ctl place "$x" "$y" "$z" 2>&1 || true)
        if echo "$reply" | jq -e '.changed == true' >/dev/null 2>&1; then
            echo "$reply"
            return 0
        fi
        ctl wait 3 >/dev/null
    done
    echo "$reply"
    return 1
}

# The keypad panel's top-left in GUI pixels, from the open screen's size.
panel_origin() {
    local ui w h
    ui=$(ctl ui)
    w=$(jq -r '.gui_size[0] | floor' <<<"$ui")
    h=$(jq -r '.gui_size[1] | floor' <<<"$ui")
    OX=$(( (w - 176) / 2 ))
    OY=$(( (h - 226) / 2 ))
}

open_screen() { # open_screen X Y Z: stand south of the keypad, then click it
    ctl close >/dev/null 2>&1 || true
    ctl tp "$1.5" "$2" "$(( $3 + 2 )).5" >/dev/null
    ctl wait 6
    ctl command "clear" >/dev/null
    ctl wait 2
    ctl look 180 0
    ctl wait 2
    ctl look-at block "$1" "$2" "$3" south >/dev/null 2>&1 || true
    ctl interact "$1" "$2" "$3" south >/dev/null || fail "the keypad did not accept the right click"
    ctl wait 6
    [ "$(ctl screen | jq -r '.screen')" = "container" ] || fail "the keypad screen did not open: $(ctl screen | jq -r '.screen')"
    panel_origin
}

press() { # press COLUMN ROW (0-based key grid) -> clicks the key's centre
    local x=$(( OX + 52 + $1 * 26 + 10 )) y=$(( OY + 46 + $2 * 22 + 9 ))
    ctl click-at "$x" "$y" >/dev/null || fail "the key press at $x,$y did not send"
    ctl wait 2
}

press_digit() {
    local digit=$1 row col
    if [ "$digit" = 0 ]; then row=3; col=1; else row=$(( (digit - 1) / 3 )); col=$(( (digit - 1) % 3 )); fi
    press "$col" "$row"
}
press_backspace() { press 0 3; }
press_submit() { press 2 3; }
type_code() { local digit; for digit in $(echo "$1" | grep -o .); do press_digit "$digit"; done; }

# A right click on the keypad, reporting the screen it opened (or `playing` when the
# click was refused) without failing on a refusal.
click_keypad() { # X Y Z -> .screen
    ctl close >/dev/null 2>&1 || true
    ctl tp "$1.5" "$2" "$(( $3 + 2 )).5" >/dev/null
    ctl wait 6 >/dev/null
    ctl command "clear" >/dev/null
    ctl wait 2 >/dev/null
    ctl look 180 0 >/dev/null
    ctl wait 2 >/dev/null
    ctl look-at block "$1" "$2" "$3" south >/dev/null 2>&1 || true
    ctl interact "$1" "$2" "$3" south >/dev/null 2>&1 || fail "the keypad did not accept the right click"
    ctl wait 6 >/dev/null
    ctl screen | jq -r '.screen'
}

# `/securitycraft owner` is the harness's way to put a stranger in front of a keypad:
# a single player cannot become a second one.
owner_cmd() { ctl chat "/securitycraft owner $1 $2 $3 $4" >/dev/null; ctl wait 4; }

# `/securitycraft allow` sets the allowlist module's one player. A single-player harness
# cannot become a second player, so `self` and `stranger` are the two sides of the check.
allow_cmd() { ctl chat "/securitycraft allow $1 $2 $3 $4" >/dev/null; ctl wait 4; }

# `/securitycraft deny` sets the denylist module's one player, the counterpart of allow_cmd.
deny_cmd() { ctl chat "/securitycraft deny $1 $2 $3 $4" >/dev/null; ctl wait 4; }

cleanup() {
    local status=$?
    gctl quit >/dev/null 2>&1 || true
    ctl quit >/dev/null 2>&1 || true
    sleep 1
    rm -rf "$SCRATCH" || true
    echo "EXIT:$status"
}
trap cleanup EXIT

# The package is compiled into the game the launcher built; no `--dev-mod`.
launch() { # launch WORLD [GAME]
    rm -f "$SOCK"
    local game=${2:-$GAME}
    echo "  launch: $(basename "$game"), no --dev-mod: the package carries its content" >&2
    "$CTL" --socket "$SOCK" launch \
        --game "$game" --world "$1" --seed 20261105 --creative --offscreen --wait \
        --game-dir "$SCRATCH/game" --resources "$RES"
    ctl wait-ready 180
    if grep -q "content mods not loaded" "${SOCK}.log" 2>/dev/null; then
        grep "content mods not loaded" "${SOCK}.log" >&2
        fail "the content mod did not load"
    fi
}

# Fail-capability: with no content loaded the game must not know the mod's ids, so a PASS
# that resolved them cannot be vacuous.
ids_unknown() {
    local px pz reply block msgs
    say "control: the mod's item id is unknown"
    if reply=$(ctl give securitycraft:keypad_item 1 2>&1); then
        fail "the game gave an item from a package it did not load: $reply"
    fi
    echo "give: $reply"
    say "control: the module item id is unknown"
    if reply=$(ctl give securitycraft:harming_module 1 2>&1); then
        fail "the game gave the module from a package it did not load: $reply"
    fi
    echo "give module: $reply"
    px=$(ctl state | jq -r '.player.position[0]' | cut -d. -f1)
    pz=$(ctl state | jq -r '.player.position[2]' | cut -d. -f1)
    px=$((px + 2)); pz=$((pz + 2))
    say "control: the mod's block id is unknown to setblock"
    # A refused setblock still replies ok:true; the refusal is the chat line.
    reply=$(ctl command "setblock $px 100 $pz securitycraft:keypad" 2>&1) || true
    echo "setblock: $reply"
    grep -q "Unknown block type 'securitycraft:keypad'" <<<"$reply" \
        || fail "setblock accepted a block from a package that was not loaded: $reply"
    block=$(block_name "$px" 100 "$pz")
    echo "block at $px,100,$pz: $block"
    [ "$block" != securitycraft:keypad ] || fail "an unloaded package's keypad is in the world"
    say "control: /securitycraft does not exist"
    ctl chat "/securitycraft info $px 100 $pz" >/dev/null 2>&1 || true
    ctl wait 6 >/dev/null
    msgs=$(ctl messages 8 | jq -r '.chat[]' 2>/dev/null || true)
    if grep -q '^securitycraft keypad ' <<<"$msgs"; then
        fail "the harness command answered without the package"
    fi
    echo "chat: $(grep -i 'securitycraft' <<<"$msgs" | head -1 || echo 'no /securitycraft reply')"
}

say "launch (offscreen renderer, creative, the package compiled into the game)"
if [ "$CONTROL" = 1 ]; then
    say "control: no package is loaded"
    [ -x "${CONTROL_GAME:-}" ] || fail "CONTROL=1 needs CONTROL_GAME=<an unmodified client>"
    launch SecurityCraftE2E "$CONTROL_GAME"
    ids_unknown
    echo "PASS: without the package the game does not know securitycraft:keypad_item or securitycraft:keypad, setblock refuses the block, no keypad exists at the target and /securitycraft answers nothing"
    exit 0
fi
launch SecurityCraftE2E

say "an Overworld platform at y=100, away from the terrain"
PX=$(ctl state | jq -r '.player.position[0]' | cut -d. -f1)
PZ=$(ctl state | jq -r '.player.position[2]' | cut -d. -f1)
ctl command "fill $((PX-8)) 100 $((PZ-8)) $((PX+8)) 100 $((PZ+8)) minecraft:stone" >/dev/null
ctl command "fill $((PX-8)) 101 $((PZ-8)) $((PX+8)) 110 $((PZ+8)) minecraft:air" >/dev/null
ctl tp "$((PX+1)).5" 101 "$((PZ+3)).5" >/dev/null
ctl wait 20
ctl command "gamerule spawn_mobs false" >/dev/null
ctl command "gamerule spawn_monsters false" >/dev/null
ctl command "kill @e[type=!minecraft:player]" >/dev/null
ctl wait 20
ctl close >/dev/null 2>&1 || true
ctl look 180 0
ctl wait 6

DOOR_X=$PX; DOOR_Z=$PZ
KEY_X=$((PX+1)); KEY_Y=101; KEY_Z=$PZ

say "phase 1: the reinforced door item places both halves, the key panel places a keypad"
ctl give "$DOOR" 2 >/dev/null || fail "the game refused $DOOR: the package is not loaded"
ctl give securitycraft:keypad_item 3 >/dev/null || fail "the game refused securitycraft:keypad_item: the package is not loaded"
ctl wait 6
ctl select "$DOOR" >/dev/null
ctl place "$DOOR_X" 101 "$DOOR_Z" >/dev/null || fail "the reinforced door item did not place"
ctl wait 4
block_name "$DOOR_X" 101 "$DOOR_Z" | grep -qx "$DOOR" || fail "no door lower half at $DOOR_X,101,$DOOR_Z"
block_name "$DOOR_X" 102 "$DOOR_Z" | grep -qx "$DOOR" || fail "no door upper half at $DOOR_X,102,$DOOR_Z"
echo "door: $(block_state "$DOOR_X" 101 "$DOOR_Z")"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "the placed door is open"
ctl select securitycraft:keypad_item >/dev/null
ctl place "$KEY_X" "$KEY_Y" "$KEY_Z" >/dev/null || fail "the key panel did not place"
ctl wait 4
block_name "$KEY_X" "$KEY_Y" "$KEY_Z" | grep -qx "$KEYPAD" || fail "no keypad at $KEY_X,$KEY_Y,$KEY_Z"
echo "keypad: $(block_state "$KEY_X" "$KEY_Y" "$KEY_Z")"

say "phase 2: a fresh keypad opens in set mode; a three-digit code is refused, 1 2 3 4 + OK stores one"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 123
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after a three-digit set: $line"
[ "$(field status "$line")" = 5 ] || fail "a three-digit set was not refused: $line"
[ "$(field code "$line")" = none ] || fail "a three-digit code was stored: $line"
type_code 1234
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after set: $line"
[ "$(field code "$line")" = set ] || fail "the code was not stored: $line"
[ "$(field mode "$line")" = check ] || fail "the screen did not switch to check mode: $line"
[ "$(field powered "$line")" = false ] || fail "setting a code powered the keypad: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "setting a code opened the door"
ctl close >/dev/null 2>&1 || true
ctl wait 4

say "phase 3: a wrong code leaves the door closed"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 9999
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after wrong code: $line"
[ "$(field status "$line")" = 1 ] || fail "the wrong code was not refused: $line"
[ "$(field powered "$line")" = false ] || fail "the wrong code powered the keypad: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "the wrong code opened the door"
ctl close >/dev/null 2>&1 || true
ctl wait 4
if [ "$SELFTEST" = 1 ]; then
    # Fail-capability: the same assertion must fail when it is wrong.
    [ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = true ] \
        || fail_selftest "SELFTEST: expected the door OPEN after a wrong code"
fi

say "phase 3b: a closed screen starts empty, and five wrong codes do not lock out a keypad without the smart module"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 12
ctl close >/dev/null 2>&1 || true
ctl wait 4
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after reopening: $line"
[ -z "$(field entered "$line")" ] || fail "digits survived the screen close: $line"
# Phase 3 spent one wrong code; four more would be five. Upstream only starts a
# keypad cooldown when the smart module is installed, so the right code still opens.
for _ in 1 2 3 4; do
    type_code 9999
    press_submit
done
type_code 1234
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "right code after five wrong codes, with no module: $line"
if [ "$SELFTEST" = smart ]; then
    # Fail-capability: invert the no-module assertion — a cooldown must NOT apply.
    [ "$(field status "$line")" = 6 ] \
        || fail_selftest "SELFTEST: expected a no-module keypad to be rate-limited"
fi
[ "$(field status "$line")" = 3 ] || fail "the right code was rate-limited without the smart module: $line"
[ "$(field powered "$line")" = true ] || fail "the right code did not power the keypad: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = true ] || fail "the right code did not open the door"
ctl close >/dev/null 2>&1 || true
# The no-module keypad is powered for signalLength ticks; let it close before phase 4.
ctl wait 80

say "phase 4: the right code powers the keypad and opens the adjacent reinforced door"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 1234
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after right code: $line"
[ "$(field powered "$line")" = true ] || fail "the right code did not power the keypad: $line"
[ "$(field signal "$line")" -gt 0 ] || fail "the signal length was not started: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = true ] || fail "the powered keypad did not open the door beside it"
ctl close >/dev/null 2>&1 || true

say "phase 5: the signal ends and the door closes"
ctl wait 70
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "after the signal: $line"
[ "$(field powered "$line")" = false ] || fail "the keypad stayed powered: $line"
[ "$(field signal "$line")" = 0 ] || fail "the signal did not run out: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "the door stayed open after the signal ended"

say "phase 6 (differential): a keypad with the same code but no door powers on and opens nothing"
UNLINKED_X=$((PX+4)); UNLINKED_Z=$PZ
ctl close >/dev/null 2>&1 || true
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
ctl place "$UNLINKED_X" "$KEY_Y" "$UNLINKED_Z" >/dev/null || fail "the second keypad did not place"
ctl wait 4
block_name "$UNLINKED_X" "$KEY_Y" "$UNLINKED_Z" | grep -qx "$KEYPAD" || fail "no second keypad"
code_cmd "$UNLINKED_X" "$KEY_Y" "$UNLINKED_Z" 1234
open_screen "$UNLINKED_X" "$KEY_Y" "$UNLINKED_Z"
type_code 1234
press_submit
line=$(info "$UNLINKED_X" "$KEY_Y" "$UNLINKED_Z")
echo "unlinked keypad: $line"
[ "$(field powered "$line")" = true ] || fail "the unlinked keypad did not power on: $line"
[ "$(field door "$line")" = none ] || fail "the unlinked keypad found a door: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "the unlinked keypad opened the first door"
ctl close >/dev/null 2>&1 || true
ctl wait 70

say "phase 7: a keypad with no code opens in set mode and OK with nothing typed stores nothing"
FRESH_X=$((PX+4)); FRESH_Z=$((PZ+4))
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
ctl place "$FRESH_X" "$KEY_Y" "$FRESH_Z" >/dev/null || fail "the third keypad did not place"
ctl wait 4
open_screen "$FRESH_X" "$KEY_Y" "$FRESH_Z"
line=$(info "$FRESH_X" "$KEY_Y" "$FRESH_Z")
echo "fresh keypad: $line"
[ "$(field code "$line")" = none ] || fail "the fresh keypad has a code: $line"
[ "$(field mode "$line")" = set ] || fail "the fresh keypad did not open in set mode: $line"
press_submit
line=$(info "$FRESH_X" "$KEY_Y" "$FRESH_Z")
echo "after an empty submit: $line"
[ "$(field status "$line")" = 4 ] || fail "an empty submit was not refused: $line"
[ "$(field code "$line")" = none ] || fail "an empty submit stored a code: $line"
ctl close >/dev/null 2>&1 || true
ctl wait 4

say "phase 8 (control): the reinforced door does not open by hand"
ctl close >/dev/null 2>&1 || true
ctl tp "$((DOOR_X+1)).5" 101 "$((DOOR_Z+2)).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl wait 2
ctl look-at block "$DOOR_X" 101 "$DOOR_Z" south >/dev/null 2>&1 || true
ctl interact "$DOOR_X" 101 "$DOOR_Z" south >/dev/null 2>&1 || true
ctl wait 4
[ "$(ctl screen | jq -r '.screen')" = "playing" ] || fail "a hand click on the reinforced door opened a screen"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "a hand click opened the reinforced door"
ctl close >/dev/null 2>&1 || true

say "phase 9: the harming module's recipe crafts it from seven iron, paper and an arrow"
ctl close >/dev/null 2>&1 || true
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:crafting_table 1 >/dev/null
ctl give minecraft:iron_ingot 7 >/dev/null
ctl give minecraft:paper 1 >/dev/null
ctl give minecraft:arrow 1 >/dev/null
ctl wait 6
TABLE_X=$((PX-4)); TABLE_Z=$((PZ-4))
ctl tp "$(( TABLE_X + 1 )).5" 101 "$(( TABLE_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl select minecraft:crafting_table >/dev/null
ctl place "$TABLE_X" 101 "$TABLE_Z" >/dev/null || fail "the crafting table did not place"
ctl wait 4
block_name "$TABLE_X" 101 "$TABLE_Z" | grep -qx minecraft:crafting_table || fail "no crafting table at $TABLE_X,101,$TABLE_Z"
open_screen_table() {
    ctl close >/dev/null 2>&1 || true
    ctl tp "$(( $1 + 1 )).5" 101 "$(( $2 + 2 )).5" >/dev/null
    ctl wait 6
    ctl look 180 0
    ctl wait 2
    ctl look-at block "$1" 101 "$2" south >/dev/null 2>&1 || true
    ctl interact "$1" 101 "$2" south >/dev/null || fail "the crafting table did not take the right click"
    ctl wait 6
    # The crafting table reports `inventory` in this build; its grid is slots 100..108 and
    # the result 200 (the harness's slot numbering, as rftoolsstorage's e2e records).
    local screen grid
    screen=$(ctl screen | jq -r '.screen')
    grid=$(ctl screen | jq '[.slots[]? | select(.slot >= 100)] | length')
    [ "$grid" = 10 ] || fail "the crafting table grid did not open (screen=$screen, $grid grid slots)"
}
open_screen_table "$TABLE_X" "$TABLE_Z"
# The grid is 100..108 (row-major) and the result 200. Pattern: III / IPI / ISI.
for cell in 100 101 102 103 105 106 108; do grid_put_one minecraft:iron_ingot "$cell"; done
grid_put_one minecraft:paper 104
grid_put_one minecraft:arrow 107
ctl wait 4
result=$(ctl screen | jq -r '[.slots[]? | select(.slot == 200) | .item][0] // "empty"')
echo "recipe result: $result"
[ "$result" = securitycraft:harming_module ] || fail "the harming module recipe produced '$result'"
ctl click-slot 200 shift >/dev/null || fail "cannot take the crafted module"
ctl wait 4
left=$(ctl screen | jq -r '[.slots[]? | select(.slot >= 100 and .slot <= 108 and .item != null)] | length')
echo "grid slots still holding an item: $left"
[ "$left" = 0 ] || fail "the recipe did not consume its ingredients ($left grid slots filled)"
held=$(inv_slot_of securitycraft:harming_module)
echo "module in inventory slot: ${held:-none}"
[ -n "$held" ] || fail "the crafted module is not in the inventory"
ctl close >/dev/null 2>&1 || true
ctl wait 4

say "phase 10: the owner installs the module; a wrong code hurts, a right code does not"
MODULE_X=$((PX-4)); MODULE_Y=101; MODULE_Z=$((PZ+4))
ctl tp "$(( MODULE_X + 1 )).5" 101 "$(( MODULE_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
ctl place "$MODULE_X" "$MODULE_Y" "$MODULE_Z" >/dev/null || fail "the module keypad did not place"
ctl wait 4
line=$(info "$MODULE_X" "$MODULE_Y" "$MODULE_Z")
echo "fresh module keypad: $line"
[ "$(field owner "$line")" = set ] || fail "the placer did not become the keypad's owner: $line"
[ "$(field modules "$line")" = none ] || fail "a fresh keypad already has a module: $line"
code_cmd "$MODULE_X" "$MODULE_Y" "$MODULE_Z" 1234
ctl select securitycraft:harming_module >/dev/null
ctl tp "$(( MODULE_X + 1 )).5" 101 "$(( MODULE_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl look-at block "$MODULE_X" "$MODULE_Y" "$MODULE_Z" south >/dev/null 2>&1 || true
ctl interact "$MODULE_X" "$MODULE_Y" "$MODULE_Z" south >/dev/null || fail "the keypad did not take the module"
ctl wait 6
line=$(info "$MODULE_X" "$MODULE_Y" "$MODULE_Z")
echo "after installing the module: $line"
[ "$(field modules "$line")" = harming ] || fail "the harming module was not installed: $line"
[ "$(field code "$line")" = set ] || fail "installing the module lost the code: $line"
# Creative keeps the module (upstream's `!isCreative()` guard), so it is still carried.
carried=$(ctl inventory | jq -r '.counts["securitycraft:harming_module"] // 0')
echo "module still carried after a creative install: $carried"
[ "$carried" -ge 1 ] || fail "the creative install consumed the module"
# Survival so the damage is taken (a creative player is invulnerable to it).
ctl command "gamemode survival @s" >/dev/null
ctl wait 4
before=$(health)
open_screen "$MODULE_X" "$MODULE_Y" "$MODULE_Z"
type_code 9999
press_submit
# Read health before anything waits: full food regenerates a point every 10 ticks.
after=$(health)
line=$(info "$MODULE_X" "$MODULE_Y" "$MODULE_Z")
echo "wrong code with the harming module: $line health $before -> $after"
[ "$(field status "$line")" = 1 ] || fail "the wrong code was not refused: $line"
awk -v b="$before" -v a="$after" 'BEGIN { exit !(b - a >= 3.99) }' \
    || fail "the harming module did not take two hearts ($before -> $after)"
ctl close >/dev/null 2>&1 || true
ctl wait 4
before=$(health)
open_screen "$MODULE_X" "$MODULE_Y" "$MODULE_Z"
type_code 1234
press_submit
line=$(info "$MODULE_X" "$MODULE_Y" "$MODULE_Z")
after=$(health)
echo "right code with the harming module: $line health $before -> $after"
[ "$(field powered "$line")" = true ] || fail "the right code did not power the keypad: $line"
awk -v b="$before" -v a="$after" 'BEGIN { exit !(a >= b) }' \
    || fail "a right code was hurt ($before -> $after)"
ctl close >/dev/null 2>&1 || true
ctl command "gamemode creative @s" >/dev/null
ctl wait 4

say "phase 11: breaking the keypad drops the installed module"
# Survival with the right tool: a creative break drops nothing, and the keypad
# `requires_tool`, so a bare hand would drop nothing either.
ctl command "gamemode survival @s" >/dev/null
ctl give minecraft:diamond_pickaxe 1 >/dev/null
# `give` lands on the next tick; selecting before it arrives fails.
ctl wait 6
ctl select minecraft:diamond_pickaxe >/dev/null || fail "could not select the pickaxe for the break"
ctl wait 6
echo "breaking as $(ctl state | jq -r '.gamemode') with $(ctl inventory | jq -r '.held.item // "nothing"')"
broken=$(ctl break "$MODULE_X" "$MODULE_Y" "$MODULE_Z" --timeout 40) \
    || fail "the module keypad did not break: $broken"
echo "break: $(echo "$broken" | jq -c '{block, drops}')"
[ "$(echo "$broken" | jq -r '.block')" = "minecraft:air" ] || fail "the module keypad did not break"
# The module may be on the ground or already picked up; either way it survived.
module_kept=$(echo "$broken" | jq -r '((.drops["securitycraft:harming_module"] // 0) + (.picked_up["securitycraft:harming_module"] // 0))')
[ "$module_kept" -ge 1 ] || fail "the installed harming module did not drop (or land in the inventory)"

say "phase 11b: a level-side removal leaves the installed module in the world"
# `/setblock` replaces the block through `Level.setBlock`: `Block.dropResources`
# never runs, so neither the loot table nor `block_drops` fires, and no player
# broke it. The module is the block entity's own content, so the block entity's
# removal must drop it — otherwise the block and its module both vanish.
NL_X=$((PX+4)); NL_Y=101; NL_Z=$((PZ-4))
ctl command "gamemode creative @s" >/dev/null
# No module entity from the phase 11 break may be counted here.
ctl command "kill @e[type=minecraft:item]" >/dev/null
ctl give securitycraft:keypad_item 1 >/dev/null
ctl give securitycraft:harming_module 1 >/dev/null
ctl wait 6
ctl tp "$(( NL_X + 1 )).5" 101 "$(( NL_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl select securitycraft:keypad_item >/dev/null
ctl place "$NL_X" "$NL_Y" "$NL_Z" >/dev/null || fail "the level-removal keypad did not place"
ctl wait 4
code_cmd "$NL_X" "$NL_Y" "$NL_Z" 1234
ctl select securitycraft:harming_module >/dev/null
ctl tp "$(( NL_X + 1 )).5" 101 "$(( NL_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl look-at block "$NL_X" "$NL_Y" "$NL_Z" south >/dev/null 2>&1 || true
ctl interact "$NL_X" "$NL_Y" "$NL_Z" south >/dev/null || fail "the keypad did not take the module"
ctl wait 6
line=$(info "$NL_X" "$NL_Y" "$NL_Z")
echo "keypad before the level-side removal: $line"
[ "$(field modules "$line")" = harming ] || fail "the module was not installed before the removal: $line"
# The level removes it: no loot roll, no player break.
ctl command "setblock $NL_X $NL_Y $NL_Z minecraft:air" >/dev/null
ctl wait 6
echo "after setblock: $(block_name "$NL_X" "$NL_Y" "$NL_Z")"
[ "$(block_name "$NL_X" "$NL_Y" "$NL_Z")" = minecraft:air ] || fail "setblock did not remove the keypad"
items=$(ctl entities 8 minecraft:item | jq -c '[.entities[] | {item: .item.item, count: .item.count, pos: .pos}]')
echo "items near the removed keypad: $items"
count=$(jq '[.[] | select(.item == "securitycraft:harming_module")] | length' <<<"$items")
# The drop is spawned on the level tick after the removal, and the entity list
# can lag that tick: re-read in a bounded window (2 ticks x 10) instead of
# failing on the first read. A module that never spawns still fails below.
tries=0
while [ "$count" -eq 0 ] && [ "$tries" -lt 10 ]; do
    ctl wait 2
    items=$(ctl entities 8 minecraft:item | jq -c '[.entities[] | {item: .item.item, count: .item.count, pos: .pos}]')
    count=$(jq '[.[] | select(.item == "securitycraft:harming_module")] | length' <<<"$items")
    tries=$((tries + 1))
done
[ "$tries" -eq 0 ] || echo "items near the removed keypad after the bounded wait (${tries}x2 ticks): $items"
if [ "$SELFTEST" = nonloot ]; then
    # Fail-capability: invert the assertion — the module must NOT survive.
    [ "$count" -eq 0 ] || fail_selftest "SELFTEST: expected the module to vanish with a level-side removal"
fi
[ "$count" -ge 1 ] || fail "the installed module vanished with a level-side removal (no item entity)"

say "phase 12 (differential): a keypad without the module does not hurt a wrong code"
DIFF_X=$((PX-4)); DIFF_Y=101; DIFF_Z=$PZ
ctl tp "$(( DIFF_X + 1 )).5" 101 "$(( DIFF_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
ctl place "$DIFF_X" "$DIFF_Y" "$DIFF_Z" >/dev/null || fail "the differential keypad did not place"
ctl wait 4
code_cmd "$DIFF_X" "$DIFF_Y" "$DIFF_Z" 1234
ctl command "gamemode survival @s" >/dev/null
ctl wait 4
before=$(health)
open_screen "$DIFF_X" "$DIFF_Y" "$DIFF_Z"
type_code 9999
press_submit
after=$(health)
line=$(info "$DIFF_X" "$DIFF_Y" "$DIFF_Z")
echo "wrong code without the module: $line health $before -> $after"
[ "$(field modules "$line")" = none ] || fail "the differential keypad has a module: $line"
[ "$(field status "$line")" = 1 ] || fail "the wrong code was not refused: $line"
awk -v b="$before" -v a="$after" 'BEGIN { exit !(a >= b) }' \
    || fail "a keypad without the harming module hurt the player ($before -> $after)"
if [ "$SELFTEST" = harming ]; then
    # Fail-capability: the differential expects the damage that must NOT happen.
    awk -v b="$before" -v a="$after" 'BEGIN { exit !(b - a >= 3.99) }' \
        || fail_selftest "SELFTEST: expected a keypad without the module to hurt the player"
fi
ctl close >/dev/null 2>&1 || true
ctl command "gamemode creative @s" >/dev/null
ctl wait 4

say "phase 13: only the owner may set a keypad's first code"
# A single-player harness cannot drive a second player, so `/securitycraft owner …
# stranger` is the counterfactual: it puts an owner who is not the acting player in
# front of the keypad (upstream's owner is the only gate on `verifyPasscodeSet`).
OWN_X=$((PX-4)); OWN_Y=101; OWN_Z=$((PZ+4))
ctl command "gamemode creative @s" >/dev/null
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 6
ctl tp "$(( OWN_X + 1 )).5" 101 "$(( OWN_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl select securitycraft:keypad_item >/dev/null
ctl place "$OWN_X" "$OWN_Y" "$OWN_Z" >/dev/null || fail "the owner keypad did not place"
ctl wait 4
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "owner keypad: $line"
[ "$(field owner "$line")" = set ] || fail "the placer did not become the owner: $line"
[ "$(field code "$line")" = none ] || fail "the owner keypad has a code: $line"
# (a) the set screen does not open for a stranger.
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" stranger
screen=$(click_keypad "$OWN_X" "$OWN_Y" "$OWN_Z")
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "a stranger's right click opened '$screen': $line"
[ "$screen" = playing ] || fail "a stranger opened the keypad's set screen ($screen)"
[ "$(field status "$line")" = 7 ] || fail "the stranger's click was not refused: $line"
[ "$(field code "$line")" = none ] || fail "a stranger's click stored a code: $line"
# (b) a set screen that outlives the ownership change stores nothing either.
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" self
open_screen "$OWN_X" "$OWN_Y" "$OWN_Z"
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "the owner's set screen: $line"
[ "$(field mode "$line")" = set ] || fail "the owner did not get the set screen: $line"
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" stranger
type_code 1234
press_submit
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "after a stranger's set submit: $line"
[ "$(field status "$line")" = 1 ] || fail "the stranger's set was not refused: $line"
[ "$(field code "$line")" = none ] || fail "a stranger stored the keypad's code: $line"
if [ "$SELFTEST" = owner ]; then
    # Fail-capability: invert the assertion — the stranger's code must be stored.
    [ "$(field code "$line")" = set ] || fail_selftest "SELFTEST: expected a stranger's code to be stored"
fi
ctl close >/dev/null 2>&1 || true
ctl wait 4
# (c) the owner sets it: the same digits now store the code.
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" self
open_screen "$OWN_X" "$OWN_Y" "$OWN_Z"
type_code 1234
press_submit
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "after the owner's set submit: $line"
[ "$(field code "$line")" = set ] || fail "the owner could not set the code: $line"
[ "$(field mode "$line")" = check ] || fail "the set did not switch to check mode: $line"
# (d) the harness control obeys the same rule: a stranger's `/securitycraft code` is refused,
# and the owner's code survives untouched.
ctl close >/dev/null 2>&1 || true
ctl wait 4
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" stranger
ctl chat "/securitycraft code $OWN_X $OWN_Y $OWN_Z 5678" >/dev/null
ctl wait 4
reply=$(ctl messages 4 | jq -r '.chat[]' | grep -m1 "Only the keypad's owner" || true)
echo "a stranger's code command answered: ${reply:-nothing}"
[ -n "$reply" ] || fail "a stranger's /securitycraft code was not refused with a reason"
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "after a stranger's code command: $line"
[ "$(field code "$line")" = set ] || fail "a stranger's /securitycraft code replaced the owner's code: $line"
open_screen "$OWN_X" "$OWN_Y" "$OWN_Z"
type_code 1234
press_submit
line=$(info "$OWN_X" "$OWN_Y" "$OWN_Z")
echo "the owner's code after the refused set: $line"
[ "$(field powered "$line")" = true ] || fail "the owner's code no longer opens the keypad: $line"
ctl close >/dev/null 2>&1 || true
owner_cmd "$OWN_X" "$OWN_Y" "$OWN_Z" self
ctl close >/dev/null 2>&1 || true
ctl command "gamemode creative @s" >/dev/null
ctl wait 4

say "phase 14: the allowlist module opens a coded keypad for a listed player without a code"
# Upstream's `KeypadBlock.useWithoutItem` checks the allowlist after `verifyPasscodeSet`:
# a listed player is activated (no code screen), while everyone else gets the code screen.
# The module is carried from the jar (whitelist_module: III/IPI/ISI, iron + two paper),
# the player list is set by the harness command (upstream's customize screen cannot be
# driven headlessly), and both the activation and its refusal are read back in game.
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:crafting_table 1 >/dev/null
ctl give minecraft:iron_ingot 7 >/dev/null
ctl give minecraft:paper 2 >/dev/null
ctl wait 6
ATABLE_X=$((PX-6)); ATABLE_Z=$((PZ+6))
ctl tp "$(( ATABLE_X + 1 )).5" 101 "$(( ATABLE_Z + 2 )).5" >/dev/null
ctl wait 6
ctl look 180 0
ctl select minecraft:crafting_table >/dev/null
ctl place "$ATABLE_X" 101 "$ATABLE_Z" >/dev/null || fail "the allowlist crafting table did not place"
ctl wait 4
open_screen_table "$ATABLE_X" "$ATABLE_Z"
for cell in 100 101 102 103 105 106 108; do grid_put_one minecraft:iron_ingot "$cell"; done
grid_put_one minecraft:paper 104
grid_put_one minecraft:paper 107
ctl wait 4
result=$(ctl screen | jq -r '[.slots[]? | select(.slot == 200) | .item][0] // "empty"')
echo "allowlist recipe result: $result"
[ "$result" = securitycraft:allowlist_module ] || fail "the allowlist module recipe produced '$result'"
ctl click-slot 200 shift >/dev/null || fail "cannot take the crafted allowlist module"
ctl wait 4
left=$(ctl screen | jq -r '[.slots[]? | select(.slot >= 100 and .slot <= 108 and .item != null)] | length')
echo "allowlist grid slots still holding an item: $left"
[ "$left" = 0 ] || fail "the allowlist recipe did not consume its ingredients ($left grid slots filled)"
held=$(inv_slot_of securitycraft:allowlist_module)
echo "allowlist module in inventory slot: ${held:-none}"
[ -n "$held" ] || fail "the crafted allowlist module is not in the inventory"
ctl close >/dev/null 2>&1 || true
ctl wait 4

ALLOW_DOOR_X=$((PX-1)); ALLOW_DOOR_Z=$((PZ+4))
ALLOW_KEY_X=$((PX-2)); ALLOW_KEY_Y=101; ALLOW_KEY_Z=$((PZ+4))
ctl give "$DOOR" 1 >/dev/null
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 6
ctl tp "$(( ALLOW_DOOR_X + 1 )).5" 101 "$(( ALLOW_DOOR_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl select "$DOOR" >/dev/null
ctl place "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z" >/dev/null || fail "the allowlist door did not place"
ctl wait 4
block_name "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z" | grep -qx "$DOOR" || fail "no allowlist door at $ALLOW_DOOR_X,101,$ALLOW_DOOR_Z"
[ "$(door_open "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z")" = false ] || fail "the allowlist door started open"
ctl tp "$(( ALLOW_KEY_X + 1 )).5" 101 "$(( ALLOW_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
allow_place_reply=$(place_retry securitycraft:keypad_item "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" || true)
echo "allowlist keypad place target=$ALLOW_KEY_X,$ALLOW_KEY_Y,$ALLOW_KEY_Z player=$(ctl state | jq -c '.player.position') held=$(ctl inventory | jq -c '[.slots[]? | select(.item == "securitycraft:keypad_item") | .slot]') reply=$allow_place_reply"
echo "$allow_place_reply" | jq -e '.changed == true' >/dev/null || fail "the allowlist keypad did not place ($allow_place_reply)"
ctl wait 4
block_name "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" | grep -qx "$KEYPAD" || fail "no allowlist keypad"
code_cmd "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" 1234
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "coded allowlist keypad: $line"
[ "$(field code "$line")" = set ] || fail "the allowlist keypad has no code: $line"
[ "$(field modules "$line")" = none ] || fail "the allowlist keypad already has a module: $line"

ctl select securitycraft:allowlist_module >/dev/null
ctl tp "$(( ALLOW_KEY_X + 1 )).5" 101 "$(( ALLOW_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl look-at block "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" south >/dev/null 2>&1 || true
ctl interact "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" south >/dev/null || fail "the keypad did not take the allowlist module"
ctl wait 6
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "after installing the allowlist module: $line"
[ "$(field modules "$line")" = allowlist ] || fail "the allowlist module was not installed: $line"
[ "$(field code "$line")" = set ] || fail "installing the allowlist module lost the code: $line"
[ "$(field allow "$line")" = 0 ] || fail "a fresh allowlist module already has players: $line"

allow_cmd "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" self
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "after adding the acting player: $line"
[ "$(field allow "$line")" = 1 ] || fail "the acting player was not added to the allowlist: $line"
# The click must activate directly: no code screen is opened and nothing is typed.
ctl close >/dev/null 2>&1 || true
ctl tp "$(( ALLOW_KEY_X + 1 )).5" 101 "$(( ALLOW_KEY_Z + 2 )).5" >/dev/null
ctl wait 6
ctl command "clear" >/dev/null
ctl wait 2
ctl look 180 0
ctl look-at block "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" south >/dev/null 2>&1 || true
ctl interact "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" south >/dev/null || fail "the keypad did not accept the allowed click"
ctl wait 6
screen=$(ctl screen | jq -r '.screen')
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "allowed click with nothing typed: screen=$screen $line"
[ "$screen" = playing ] || fail "the allowed click opened a code screen: $screen"
[ "$(field powered "$line")" = true ] || fail "the allowed click did not power the keypad: $line"
[ "$(field signal "$line")" -gt 0 ] || fail "the allowed click did not start a signal: $line"
[ "$(door_open "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z")" = true ] || fail "the allowed click did not open the door beside it"
if [ "$SELFTEST" = allow ]; then
    # Fail-capability: invert the branch — an allowed click must NOT power the keypad.
    [ "$(field powered "$line")" = false ] \
        || fail_selftest "SELFTEST: expected an allowed click not to power the keypad"
fi

# The differential: swap the acting player for a stranger. The same click now
# reaches the ordinary code screen and leaves the door closed.
ctl wait 70
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "after the allowlist signal: $line"
[ "$(field powered "$line")" = false ] || fail "the allowlist keypad stayed powered: $line"
[ "$(door_open "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z")" = false ] || fail "the allowlist door stayed open"
allow_cmd "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z" stranger
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "after adding a stranger: $line"
[ "$(field allow "$line")" = 1 ] || fail "the allowlist did not swap to the stranger: $line"
screen=$(click_keypad "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
line=$(info "$ALLOW_KEY_X" "$ALLOW_KEY_Y" "$ALLOW_KEY_Z")
echo "non-listed click: screen=$screen $line"
[ "$screen" = container ] || fail "a non-listed player did not get the code screen: $screen"
[ "$(field powered "$line")" = false ] || fail "a non-listed click powered the keypad: $line"
[ "$(door_open "$ALLOW_DOOR_X" 101 "$ALLOW_DOOR_Z")" = false ] || fail "a non-listed click opened the door"
ctl close >/dev/null 2>&1 || true

say "phase 16: the denylist module refuses a listed player before the allowlist branch is reached"
# Upstream's `KeypadBlock.useWithoutItem` checks `isDenied` before `isAllowed`: a denied
# click gets a message and no interaction at all, so no screen opens and nothing powers.
# The module is the jar's `blacklist_module` (III/IPI/ISI, iron + paper + ink sac), carried
# under `securitycraft:denylist_module` as in 0.2.6's allowlist rename.
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 7 >/dev/null
ctl give minecraft:paper 1 >/dev/null
ctl give minecraft:ink_sac 1 >/dev/null
ctl wait 6
# Reuse the allowlist phase's crafting table (it is still standing at ATABLE_X/Z).
open_screen_table "$ATABLE_X" "$ATABLE_Z"
for cell in 100 101 102 103 105 106 108; do grid_put_one minecraft:iron_ingot "$cell"; done
grid_put_one minecraft:paper 104
grid_put_one minecraft:ink_sac 107
ctl wait 4
result=$(ctl screen | jq -r '[.slots[]? | select(.slot == 200) | .item][0] // "empty"')
echo "denylist recipe result: $result"
[ "$result" = securitycraft:denylist_module ] || fail "the denylist module recipe produced '$result'"
ctl click-slot 200 shift >/dev/null || fail "cannot take the crafted denylist module"
ctl wait 4
left=$(ctl screen | jq -r '[.slots[]? | select(.slot >= 100 and .slot <= 108 and .item != null)] | length')
echo "denylist grid slots still holding an item: $left"
[ "$left" = 0 ] || fail "the denylist recipe did not consume its ingredients ($left grid slots filled)"
held=$(inv_slot_of securitycraft:denylist_module)
echo "denylist module in inventory slot: ${held:-none}"
[ -n "$held" ] || fail "the crafted denylist module is not in the inventory"
ctl close >/dev/null 2>&1 || true
ctl wait 4

DENY_DOOR_X=$((PX+2)); DENY_DOOR_Z=$((PZ+6))
DENY_KEY_X=$((PX+3)); DENY_KEY_Y=101; DENY_KEY_Z=$((PZ+6))
ctl give "$DOOR" 1 >/dev/null
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 6
ctl tp "$(( DENY_DOOR_X + 1 )).5" 101 "$(( DENY_DOOR_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl select "$DOOR" >/dev/null
ctl place "$DENY_DOOR_X" 101 "$DENY_DOOR_Z" >/dev/null || fail "the denylist door did not place"
ctl wait 4
block_name "$DENY_DOOR_X" 101 "$DENY_DOOR_Z" | grep -qx "$DOOR" || fail "no denylist door"
[ "$(door_open "$DENY_DOOR_X" 101 "$DENY_DOOR_Z")" = false ] || fail "the denylist door started open"
ctl tp "$(( DENY_KEY_X + 1 )).5" 101 "$(( DENY_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
ctl place "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" >/dev/null || fail "the denylist keypad did not place"
ctl wait 4
block_name "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" | grep -qx "$KEYPAD" || fail "no denylist keypad"
code_cmd "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" 1234
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "coded denylist keypad: $line"
[ "$(field code "$line")" = set ] || fail "the denylist keypad has no code: $line"
[ "$(field modules "$line")" = none ] || fail "the denylist keypad already has a module: $line"

ctl select securitycraft:denylist_module >/dev/null
ctl tp "$(( DENY_KEY_X + 1 )).5" 101 "$(( DENY_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl look-at block "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" south >/dev/null 2>&1 || true
ctl interact "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" south >/dev/null || fail "the keypad did not take the denylist module"
ctl wait 6
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "after installing the denylist module: $line"
[ "$(field modules "$line")" = denylist ] || fail "the denylist module was not installed: $line"
[ "$(field code "$line")" = set ] || fail "installing the denylist module lost the code: $line"
[ "$(field deny "$line")" = 0 ] || fail "a fresh denylist module already has players: $line"

deny_cmd "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" self
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "after adding the acting player to the denylist: $line"
[ "$(field deny "$line")" = 1 ] || fail "the acting player was not added to the denylist: $line"
screen=$(click_keypad "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "denied click: screen=$screen $line"
if [ "$SELFTEST" = deny ]; then
    # Fail-capability: invert the "a denied click opens nothing" assertion.
    [ "$screen" = container ] || fail_selftest "SELFTEST: expected the denied click to open a screen"
fi
[ "$screen" = playing ] || fail "a denied click opened a screen: $screen"
[ "$(field status "$line")" = 8 ] || fail "the denied click did not set the deny status: $line"
[ "$(field powered "$line")" = false ] || fail "a denied click powered the keypad: $line"
[ "$(door_open "$DENY_DOOR_X" 101 "$DENY_DOOR_Z")" = false ] || fail "a denied click opened the door"

# Counterfactual: swap the list to a stranger. The identical click now reaches the
# ordinary code screen, still with no power and a closed door.
deny_cmd "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z" stranger
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "after swapping the denylist to a stranger: $line"
[ "$(field deny "$line")" = 1 ] || fail "the denylist did not swap to the stranger: $line"
screen=$(click_keypad "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
line=$(info "$DENY_KEY_X" "$DENY_KEY_Y" "$DENY_KEY_Z")
echo "non-denied click: screen=$screen $line"
[ "$screen" = container ] || fail "a non-denied player did not get the code screen: $screen"
[ "$(field powered "$line")" = false ] || fail "a non-denied click powered the keypad: $line"
[ "$(door_open "$DENY_DOOR_X" 101 "$DENY_DOOR_Z")" = false ] || fail "a non-denied click opened the door"
ctl close >/dev/null 2>&1 || true

say "phase 17: the smart module applies the retry cooldown that phase 3b showed is absent without it"
# Upstream's `IPasscodeProtected.onIncorrectPasscodeEntered` calls `startCooldown()`
# only when `isModuleEnabled(ModuleType.SMART)`; `CheckPasscode.handle` refuses a
# verification while that cooldown holds. The jar's smart_module recipe is
# III/IPI/ISI with an ender pearl (the pack's `c:ender_pearls` resolves to it).
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 7 >/dev/null
ctl give minecraft:paper 1 >/dev/null
ctl give minecraft:ender_pearl 1 >/dev/null
ctl wait 6
open_screen_table "$ATABLE_X" "$ATABLE_Z"
for cell in 100 101 102 103 105 106 108; do grid_put_one minecraft:iron_ingot "$cell"; done
grid_put_one minecraft:paper 104
grid_put_one minecraft:ender_pearl 107
ctl wait 4
result=$(ctl screen | jq -r '[.slots[]? | select(.slot == 200) | .item][0] // "empty"')
echo "smart recipe result: $result"
[ "$result" = securitycraft:smart_module ] || fail "the smart module recipe produced '$result'"
ctl click-slot 200 shift >/dev/null || fail "cannot take the crafted smart module"
ctl wait 4
left=$(ctl screen | jq -r '[.slots[]? | select(.slot >= 100 and .slot <= 108 and .item != null)] | length')
echo "smart grid slots still holding an item: $left"
[ "$left" = 0 ] || fail "the smart recipe did not consume its ingredients ($left grid slots filled)"
held=$(inv_slot_of securitycraft:smart_module)
echo "smart module in inventory slot: ${held:-none}"
[ -n "$held" ] || fail "the crafted smart module is not in the inventory"
ctl close >/dev/null 2>&1 || true
ctl wait 4

SMART_DOOR_X=$((PX-1)); SMART_DOOR_Z=$((PZ-2))
SMART_KEY_X=$((PX-2)); SMART_KEY_Y=101; SMART_KEY_Z=$((PZ-2))
ctl give "$DOOR" 1 >/dev/null
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 6
ctl tp "$(( SMART_DOOR_X + 1 )).5" 101 "$(( SMART_DOOR_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl select "$DOOR" >/dev/null
ctl place "$SMART_DOOR_X" 101 "$SMART_DOOR_Z" >/dev/null || fail "the smart keypad's door did not place"
ctl wait 4
block_name "$SMART_DOOR_X" 101 "$SMART_DOOR_Z" | grep -qx "$DOOR" || fail "no smart door"
[ "$(door_open "$SMART_DOOR_X" 101 "$SMART_DOOR_Z")" = false ] || fail "the smart door started open"
ctl tp "$(( SMART_KEY_X + 1 )).5" 101 "$(( SMART_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl select securitycraft:keypad_item >/dev/null
echo "smart placement: target=$(block_name "$SMART_KEY_X" 101 "$SMART_KEY_Z") counts=$(ctl inventory | jq -c '.counts')"
# Feet-level vantage under a heavy multi-game load intermittently finds no face;
# retry the PLACEMENT ACTION only, re-aiming at the exposed top face.
reply=$(ctl place "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" 2>&1 || true)
attempt=1
while ! echo "$reply" | jq -e '.changed == true' >/dev/null 2>&1 && [ "$attempt" -lt 3 ]; do
    attempt=$((attempt+1))
    ctl wait 2
    ctl tp "$((SMART_KEY_X+1)).5" "$((SMART_KEY_Y+1))" "$((SMART_KEY_Z+1)).5" >/dev/null
    ctl look-at block "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" up >/dev/null 2>&1 || true
    ctl select securitycraft:keypad_item >/dev/null
    reply=$(ctl place "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" 2>&1 || true)
done
echo "smart place reply (attempt $attempt): $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the smart keypad did not place"
ctl wait 4
block_name "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" | grep -qx "$KEYPAD" || fail "no smart keypad"
code_cmd "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" 1234
line=$(info "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z")
echo "coded smart keypad: $line"
[ "$(field code "$line")" = set ] || fail "the smart keypad has no code: $line"
[ "$(field modules "$line")" = none ] || fail "the smart keypad already has a module: $line"

ctl select securitycraft:smart_module >/dev/null
ctl tp "$(( SMART_KEY_X + 1 )).5" 101 "$(( SMART_KEY_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0
ctl look-at block "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" south >/dev/null 2>&1 || true
ctl interact "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z" south >/dev/null || fail "the keypad did not take the smart module"
ctl wait 6
line=$(info "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z")
echo "after installing the smart module: $line"
[ "$(field modules "$line")" = smart ] || fail "the smart module was not installed: $line"
[ "$(field code "$line")" = set ] || fail "installing the smart module lost the code: $line"

open_screen "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z"
for _ in 1 2 3 4 5; do
    type_code 9999
    press_submit
done
type_code 1234
press_submit
line=$(info "$SMART_KEY_X" "$SMART_KEY_Y" "$SMART_KEY_Z")
echo "right code with the smart module: $line"
[ "$(field status "$line")" = 6 ] || fail "the smart module did not rate-limit the right code: $line"
[ "$(field powered "$line")" = false ] || fail "a locked-out attempt powered the smart keypad: $line"
[ "$(door_open "$SMART_DOOR_X" 101 "$SMART_DOOR_Z")" = false ] || fail "a locked-out attempt opened the smart door"
ctl close >/dev/null 2>&1 || true

say "phase 18: the disguise module tints the keypad (an --offscreen screenshot pixel difference)"
# Upstream's DisguiseModuleScreen stores a chosen block state on the module and the keypad's
# block-entity renderer draws that state. The pin stamps no module screen, so this port fixes
# one tinted appearance (runtime::DISGUISE_TINT) and proves it with a parsed pixel: the module
# is crafted from the jar's recipe, installed through the same owner gate, and the very same
# keypad is photographed before and after from one camera position. SELFTEST=disguise inverts
# the green-dominance assertion and must end at EXIT:1.
shot_rgb() { # X Y Z PATH -> echoes the helper's PIXEL line
    local bx=$1 by=$2 bz=$3 out=$4
    ctl close >/dev/null 2>&1 || true
    ctl tp "$bx.5" "$by" "$(( bz + 2 )).5" >/dev/null
    ctl wait 6 >/dev/null
    ctl look 180 0 >/dev/null
    ctl wait 2 >/dev/null
    ctl look-at block "$bx" "$by" "$bz" south >/dev/null 2>&1 || true
    ctl wait 6 >/dev/null
    ctl screenshot "$out" >/dev/null || fail "screenshot failed: $out"
    ctl wait 2 >/dev/null
    mkdir -p "$CLONE/ports/_shared/evidence/securitycraft-e2e" 2>/dev/null || true
    cp "$out" "$CLONE/ports/_shared/evidence/securitycraft-e2e/disguise-$(basename "$out")" 2>/dev/null || true
    python3 "$PORT/tools/pixel.py" "$out" | tee /dev/stderr
}

ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:iron_ingot 7 >/dev/null
ctl give minecraft:paper 1 >/dev/null
ctl give minecraft:painting 1 >/dev/null
ctl wait 6
open_screen_table "$ATABLE_X" "$ATABLE_Z"
for cell in 100 101 102 103 105 106 108; do grid_put_one minecraft:iron_ingot "$cell"; done
grid_put_one minecraft:paper 104
grid_put_one minecraft:painting 107
ctl wait 4
result=$(ctl screen | jq -r '[.slots[]? | select(.slot == 200) | .item][0] // "empty"')
echo "disguise recipe result: $result"
[ "$result" = securitycraft:disguise_module ] || fail "the disguise module recipe produced '$result'"
ctl click-slot 200 shift >/dev/null || fail "cannot take the crafted disguise module"
ctl wait 4
left=$(ctl screen | jq -r '[.slots[]? | select(.slot >= 100 and .slot <= 108 and .item != null)] | length')
echo "disguise grid slots still holding an item: $left"
[ "$left" = 0 ] || fail "the disguise recipe did not consume its ingredients ($left grid slots filled)"
ctl close >/dev/null 2>&1 || true
ctl wait 4

DIS_X=$((PX+4)); DIS_Y=101; DIS_Z=$((PZ-4))
ctl give securitycraft:keypad_item 1 >/dev/null
ctl wait 6
ctl select securitycraft:keypad_item >/dev/null
ctl tp "$(( DIS_X + 1 )).5" 101 "$(( DIS_Z + 2 )).5" >/dev/null
ctl wait 4
ctl place "$DIS_X" "$DIS_Y" "$DIS_Z" >/dev/null || fail "the disguise keypad did not place"
ctl wait 4
block_name "$DIS_X" "$DIS_Y" "$DIS_Z" | grep -qx "$KEYPAD" || fail "no disguise keypad"
line=$(info "$DIS_X" "$DIS_Y" "$DIS_Z")
[ "$(field modules "$line")" = none ] || fail "the fresh keypad already has a module: $line"

plain=$(shot_rgb "$DIS_X" "$DIS_Y" "$DIS_Z" "$SCRATCH/plain.png")
echo "plain keypad pixel: $plain"

ctl select securitycraft:disguise_module >/dev/null
ctl tp "$(( DIS_X + 1 )).5" 101 "$(( DIS_Z + 2 )).5" >/dev/null
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2
ctl look-at block "$DIS_X" "$DIS_Y" "$DIS_Z" south >/dev/null 2>&1 || true
ctl interact "$DIS_X" "$DIS_Y" "$DIS_Z" south >/dev/null || fail "the keypad did not take the disguise module"
ctl wait 6
line=$(info "$DIS_X" "$DIS_Y" "$DIS_Z")
echo "after installing the disguise module: $line"
[ "$(field modules "$line")" = disguise ] || fail "the disguise module was not installed: $line"

disguised=$(shot_rgb "$DIS_X" "$DIS_Y" "$DIS_Z" "$SCRATCH/disguised.png")
echo "disguised keypad pixel: $disguised"

read -r _ pr pg pb _ <<<"$plain"
read -r _ dr dg db _ <<<"$disguised"
echo "parsed RGB: plain=($pr,$pg,$pb) disguised=($dr,$dg,$db)"
# The disguise block is lime concrete (the port's fixed green appearance, runtime::DISGUISE_TINT).
# Block-entity models draw unlit at this pin, so the green is dark: assert green *dominance*
# by ratio, plus a clear brightness change from the plain keypad's own light texture.
green_disguised=$(( dg * 2 > dr * 3 && dg * 2 > db * 3 ? 1 : 0 ))
green_plain=$(( pg * 2 > pr * 3 && pg * 2 > pb * 3 ? 1 : 0 ))
sum_plain=$(( pr + pg + pb )); sum_disguised=$(( dr + dg + db ))
echo "green-dominant: plain=$green_plain disguised=$green_disguised sum: plain=$sum_plain disguised=$sum_disguised"
if [ "$SELFTEST" = disguise ]; then
    [ "$green_disguised" = 0 ] || fail_selftest "SELFTEST: expected the disguised keypad NOT to be green-dominant"
else
    [ "$green_disguised" = 1 ] && [ "$green_plain" = 0 ] \
        || fail "the disguise module did not make the keypad green-dominant"
    [ $(( sum_plain - sum_disguised )) -gt 100 ] \
        || fail "the plain and disguised keypads rendered the same brightness"
fi
ctl close >/dev/null 2>&1 || true

say "phase 15: a code set before a restart still opens the same keypad after it"
# The digest is salted SHA-256 over data the keypad saved, so a restart re-reads the
# same salt and the same digest from the block entity and must recompute a match. A
# digest that only worked in the session that stored it would pass every phase above
# and fail here.
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "keypad before the relaunch: $line"
[ "$(field code "$line")" = set ] || fail "the keypad lost its code before the relaunch: $line"
ctl close >/dev/null 2>&1 || true
ctl quit >/dev/null 2>&1 || true
sleep 5
launch SecurityCraftE2E
ctl wait 20 >/dev/null
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "keypad after the relaunch: $line"
if [ "$SELFTEST" = relaunch ]; then
    # Fail-capability: invert the assertion — the restart must lose the stored digest.
    [ "$(field code "$line")" = none ] || fail_selftest "SELFTEST: expected the relaunch to lose the stored digest"
fi
[ "$(field code "$line")" = set ] || fail "the relaunch lost the stored digest: $line"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 9999
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "a wrong code after the relaunch: $line"
[ "$(field status "$line")" = 1 ] || fail "a wrong code after the relaunch was not refused: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = false ] || fail "a wrong code after the relaunch opened the door"
open_screen "$KEY_X" "$KEY_Y" "$KEY_Z"
type_code 1234
press_submit
line=$(info "$KEY_X" "$KEY_Y" "$KEY_Z")
echo "the right code after the relaunch: $line"
[ "$(field powered "$line")" = true ] || fail "the code set before the relaunch no longer opens the keypad: $line"
[ "$(door_open "$DOOR_X" 101 "$DOOR_Z")" = true ] || fail "the keypad's signal after the relaunch did not open the door"
ctl close >/dev/null 2>&1 || true

say "phase 19: the passcode barrel keeps a saved code and opens its 27 slots only with it"
# The jar's keypad_barrel is carried as a minecraft:barrel, so its container is the
# vanilla 9x3 menu the pin already stamps (no new menu surface). The code check is a
# harness command — a headless harness cannot type into a second drawn screen — and
# the gate is the same owner + salted-digest rule the keypad uses.
# Place beside the player's *current* position: a `ctl tp` after the phase-15
# relaunch can be acknowledged without moving the player, and `ctl place` needs
# a solid neighbour within reach.
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
BX=$((CURX-2)); BY=101; BZ=$CURZ
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give securitycraft:keypad_barrel 1 >/dev/null || fail "the game refused securitycraft:keypad_barrel: the package is not loaded"
ctl give minecraft:barrel 1 >/dev/null || fail "the game refused a vanilla barrel"
ctl give minecraft:iron_ingot 8 >/dev/null
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl wait 2 >/dev/null
echo "barrel target $BX,$BY,$BZ; player: $(ctl state | jq -c '.player.position')"

# Differential first, on the same position: an unprotected vanilla barrel opens
# without any code. It is removed before the passcode barrel is placed so it
# cannot stand between the player and the barrel's clickable face.
ctl select minecraft:barrel >/dev/null
reply=$(ctl place "$BX" "$BY" "$BZ" 2>&1)
echo "vanilla barrel place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the vanilla barrel did not place ($reply)"
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$BX" "$BY" "$BZ" >/dev/null 2>&1 || true
ctl interact "$BX" "$BY" "$BZ" >/dev/null || fail "the vanilla barrel did not open"
ctl wait 6
vanilla_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unprotected vanilla barrel container slots: $vanilla_slots"
[ "$vanilla_slots" = 27 ] || fail "the vanilla barrel showed $vanilla_slots slots, expected 27"
ctl close >/dev/null 2>&1 || true
ctl wait 4
ctl command "setblock $BX $BY $BZ minecraft:air" >/dev/null
ctl wait 4

ctl select securitycraft:keypad_barrel >/dev/null
reply=$(ctl place "$BX" "$BY" "$BZ" 2>&1)
echo "passcode barrel place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the passcode barrel did not place ($reply)"
ctl wait 4
echo "block after place: $(block_name "$BX" "$BY" "$BZ") / state $(block_state "$BX" "$BY" "$BZ")"
block_name "$BX" "$BY" "$BZ" | grep -qx securitycraft:keypad_barrel || fail "no passcode barrel at $BX,$BY,$BZ"

cinfo() { ctl chat "/securitycraft cinfo $1 $2 $3" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft barrel ' || true; }
container_cmd() { ctl chat "/securitycraft $1 $BX $BY $BZ $2" 2>&1; ctl wait 4; }

# Only the owner may set the first code; the readout reports the saved gate.
reply=$(container_cmd cset 4321); echo "code set reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(cinfo "$BX" "$BY" "$BZ"); echo "coded barrel: $line"
[ "$(field code "$line")" = set ] || fail "the barrel did not save its code: $line"
[ "$(field open "$line")" = 0 ] || fail "a fresh coded barrel is already open: $line"
[ "$(field owner "$line")" = set ] || fail "the barrel's placer is not its owner: $line"
reply=$(container_cmd cset 9999); echo "a second set: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
# An empty hand makes the block's own use (`use_without_item`) open its container.
ctl command "clear @s" >/dev/null
ctl wait 2

# A wrong code writes no open permission: the right click ends before the menu opens.
reply=$(container_cmd copen 9999); echo "wrong code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(cinfo "$BX" "$BY" "$BZ"); echo "after a wrong code: $line"
[ "$(field open "$line")" = 0 ] || fail "a wrong code left the barrel open: $line"
ctl tp "$((BX+1)).5" "$BY" "$((BZ+2)).5" >/dev/null
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2
ctl look-at block "$BX" "$BY" "$BZ" >/dev/null 2>&1 || true
ctl interact "$BX" "$BY" "$BZ" >/dev/null 2>&1 || true
ctl wait 6
locked_screen=$(ctl screen | jq -r '.screen // "unknown"')
locked_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "wrong-code click: screen=$locked_screen container slots=$locked_slots"
if [ "$SELFTEST" = container ]; then
    [ "$locked_slots" -gt 0 ] || fail_selftest "SELFTEST: expected a wrong code to leave the barrel's contents unreadable"
fi
[ "$locked_screen" = playing ] || fail "a wrong code opened the barrel menu (screen=$locked_screen)"
[ "$locked_slots" = 0 ] || fail "a wrong code exposed the barrel's $locked_slots container slots"
ctl close >/dev/null 2>&1 || true

# The right code grants a one-shot open; the container's saved slots can be read.
reply=$(container_cmd copen 4321); echo "right code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(cinfo "$BX" "$BY" "$BZ"); echo "after the right code: $line"
[ "$(field open "$line")" = 1 ] || fail "the right code did not grant an open: $line"
# The grant is spent by the right-click that opens the block's own 27-slot menu;
# that menu is backed by the barrel's saved item slots, so a deposit persists.
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$BX" "$BY" "$BZ" >/dev/null 2>&1 || true
reply=$(ctl interact "$BX" "$BY" "$BZ" 2>&1 || true)
echo "unlocked interact: player=$(ctl state | jq -c '.player.position') reply=$reply"
echo "$reply" | jq -e '.ok == true' >/dev/null || fail "the unlocked barrel did not open ($reply)"
ctl wait 6
echo "unlocked screen: $(ctl screen | jq -r '.screen // "unknown"')"
slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unlocked barrel container slots: $slots"
[ "$slots" = 27 ] || fail "the unlocked barrel showed $slots slots, expected 27"
line=$(cinfo "$BX" "$BY" "$BZ"); echo "while open: $line"
[ "$(field open "$line")" = 1 ] || fail "the barrel lost its open permission before the menu closed: $line"
# Deposit through the barrel's own container slot (the game writes the block
# entity's saved `Items`), then read it back through the open menu.
ctl command "item replace block $BX $BY $BZ container.0 with minecraft:iron_ingot 8" >/dev/null
ctl wait 4
stored=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .item][0] // "empty"')
count=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .count][0] // 0')
echo "saved barrel slot 300: $stored x$count"
[ "$stored" = minecraft:iron_ingot ] && [ "$count" = 8 ] \
    || fail "the barrel did not save 8 iron ingots ($stored x$count)"
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(cinfo "$BX" "$BY" "$BZ"); echo "after closing: $line"
[ "$(field open "$line")" = 0 ] || fail "the one-shot open permission was not spent at close: $line"

# An unknown id is refused, as a parsed error rather than the absence of one.
unknown=$(ctl give securitycraft:no_such_block 1 2>&1 || true)
echo "unknown id reply: $unknown"
echo "$unknown" | jq -e '.error' >/dev/null || fail "an unknown id was accepted: $unknown"

# Saved contents survive a restart: the code is re-entered and the item is still there.
ctl quit >/dev/null 2>&1 || true
sleep 5
launch SecurityCraftE2E
ctl wait 20 >/dev/null
line=$(cinfo "$BX" "$BY" "$BZ"); echo "barrel after the relaunch: $line"
[ "$(field code "$line")" = set ] || fail "the relaunch lost the barrel's code: $line"
container_cmd copen 4321 >/dev/null
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$BX" "$BY" "$BZ" >/dev/null 2>&1 || true
ctl interact "$BX" "$BY" "$BZ" >/dev/null || fail "the relaunched barrel did not open"
ctl wait 6
echo "relaunched screen: $(ctl screen | jq -r '.screen // "unknown"')"
reloaded=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .item][0] // "empty"')
reloaded_count=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .count][0] // 0')
echo "barrel slot 300 after the relaunch: $reloaded x$reloaded_count"
[ "$reloaded" = minecraft:iron_ingot ] && [ "$reloaded_count" = 8 ] \
    || fail "the barrel lost its saved contents across the relaunch ($reloaded x$reloaded_count)"
ctl close >/dev/null 2>&1 || true

say "phase 20: the passcode furnace cooks an input to the smelting output only with its code"
# The jar's keypad_furnace is carried as a minecraft:furnace template: a three-slot
# input/fuel/output container with the matched smelting recipe cooked on its tick. Its
# `open` blockstate property is trimmed (26.3's furnace has only facing/lit), and the
# code check is the harness command, as for the barrel. The vanilla furnace is the
# no-code differential. Place beside the player's current position after the relaunch.
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
FX=$((CURX+2)); FY=101; FZ=$CURZ
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give securitycraft:keypad_furnace 1 >/dev/null || fail "the game refused securitycraft:keypad_furnace: the package is not loaded"
ctl give minecraft:furnace 1 >/dev/null || fail "the game refused a vanilla furnace"
ctl give minecraft:raw_iron 1 >/dev/null
ctl give minecraft:coal 1 >/dev/null
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl wait 2 >/dev/null
echo "furnace target $FX,$FY,$FZ; player: $(ctl state | jq -c '.player.position')"

# Differential first: an unprotected vanilla furnace opens with no code and shows its
# three container slots. Removed before the passcode furnace so it cannot block a click.
ctl select minecraft:furnace >/dev/null
reply=$(ctl place "$FX" "$FY" "$FZ" 2>&1)
echo "vanilla furnace place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the vanilla furnace did not place ($reply)"
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$FX" "$FY" "$FZ" >/dev/null 2>&1 || true
ctl interact "$FX" "$FY" "$FZ" >/dev/null || fail "the vanilla furnace did not open"
ctl wait 6
vanilla_fslots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unprotected vanilla furnace container slots: $vanilla_fslots"
[ "$vanilla_fslots" = 3 ] || fail "the vanilla furnace showed $vanilla_fslots slots, expected 3"
ctl close >/dev/null 2>&1 || true
ctl wait 4
ctl command "setblock $FX $FY $FZ minecraft:air" >/dev/null
ctl wait 4

ctl select securitycraft:keypad_furnace >/dev/null
reply=$(ctl place "$FX" "$FY" "$FZ" 2>&1)
echo "passcode furnace place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the passcode furnace did not place ($reply)"
ctl wait 4
echo "block after place: $(block_name "$FX" "$FY" "$FZ") / state $(block_state "$FX" "$FY" "$FZ")"
block_name "$FX" "$FY" "$FZ" | grep -qx securitycraft:keypad_furnace || fail "no passcode furnace at $FX,$FY,$FZ"

furnace_cmd() { ctl chat "/securitycraft $1 $FX $FY $FZ $2" 2>&1; ctl wait 4; }
finfo() { ctl chat "/securitycraft cinfo $1 $2 $3" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft furnace ' || true; }

reply=$(furnace_cmd cset 5678); echo "furnace code set reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(finfo "$FX" "$FY" "$FZ"); echo "coded furnace: $line"
[ "$(field code "$line")" = set ] || fail "the furnace did not save its code: $line"
[ "$(field open "$line")" = 0 ] || fail "a fresh coded furnace is already open: $line"
[ "$(field owner "$line")" = set ] || fail "the furnace's placer is not its owner: $line"
ctl command "clear @s" >/dev/null
ctl wait 2

# A wrong code writes no open permission: no menu, no slots.
reply=$(furnace_cmd copen 9999); echo "wrong furnace code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(finfo "$FX" "$FY" "$FZ"); echo "after a wrong furnace code: $line"
[ "$(field open "$line")" = 0 ] || fail "a wrong code left the furnace open: $line"
ctl tp "$((FX+1)).5" "$FY" "$((FZ+2)).5" >/dev/null
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2
ctl look-at block "$FX" "$FY" "$FZ" >/dev/null 2>&1 || true
ctl interact "$FX" "$FY" "$FZ" >/dev/null 2>&1 || true
ctl wait 6
furnace_locked_screen=$(ctl screen | jq -r '.screen // "unknown"')
furnace_locked_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "wrong-code furnace click: screen=$furnace_locked_screen container slots=$furnace_locked_slots"
if [ "$SELFTEST" = furnace ]; then
    [ "$furnace_locked_slots" -gt 0 ] || fail_selftest "SELFTEST: expected a wrong code to leave the furnace's contents unreadable"
fi
[ "$furnace_locked_screen" = playing ] || fail "a wrong code opened the furnace menu (screen=$furnace_locked_screen)"
[ "$furnace_locked_slots" = 0 ] || fail "a wrong code exposed the furnace's $furnace_locked_slots container slots"
ctl close >/dev/null 2>&1 || true

# The right code grants the one-shot open; the block-backed menu shows three slots.
reply=$(furnace_cmd copen 5678); echo "right furnace code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(finfo "$FX" "$FY" "$FZ"); echo "after the right furnace code: $line"
[ "$(field open "$line")" = 1 ] || fail "the right code did not grant the furnace open: $line"
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$FX" "$FY" "$FZ" >/dev/null 2>&1 || true
reply=$(ctl interact "$FX" "$FY" "$FZ" 2>&1 || true)
echo "furnace unlocked interact: player=$(ctl state | jq -c '.player.position') reply=$reply"
echo "$reply" | jq -e '.ok == true' >/dev/null || fail "the unlocked furnace did not open ($reply)"
ctl wait 6
furnace_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unlocked furnace container slots: $furnace_slots"
[ "$furnace_slots" = 3 ] || fail "the unlocked furnace showed $furnace_slots slots, expected 3"

# Feed raw iron and coal through the block's own container slots, then let the matched
# smelting recipe cook: the output slot holds the artefact's cooked output (iron ingot).
ctl command "item replace block $FX $FY $FZ container.0 with minecraft:raw_iron 1" >/dev/null
ctl command "item replace block $FX $FY $FZ container.1 with minecraft:coal 1" >/dev/null
ctl wait 260
furnace_out=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .item][0] // "empty"')
furnace_out_count=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .count][0] // 0')
echo "furnace output slot 302: $furnace_out x$furnace_out_count"
[ "$furnace_out" = minecraft:iron_ingot ] && [ "$furnace_out_count" = 1 ] \
    || fail "the furnace did not cook raw iron into one iron ingot ($furnace_out x$furnace_out_count)"
furnace_state=$(block_state "$FX" "$FY" "$FZ")
echo "furnace state while burning: $furnace_state"
echo "$furnace_state" | grep -q 'lit=true' || fail "the furnace did not light while burning ($furnace_state)"
furnace_input=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .item][0] // "empty"')
echo "furnace input slot 300 after the cook: $furnace_input"
[ "$furnace_input" = empty ] || fail "the cooked input was not consumed ($furnace_input)"
line=$(finfo "$FX" "$FY" "$FZ"); echo "furnace while open: $line"
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(finfo "$FX" "$FY" "$FZ"); echo "furnace after closing: $line"
[ "$(field open "$line")" = 0 ] || fail "the furnace's one-shot open was not spent at close: $line"

# A code and the cooked output survive a quit-and-relaunch.
ctl quit >/dev/null 2>&1 || true
sleep 5
launch SecurityCraftE2E
ctl wait 20 >/dev/null
line=$(finfo "$FX" "$FY" "$FZ"); echo "furnace after the relaunch: $line"
[ "$(field code "$line")" = set ] || fail "the relaunch lost the furnace's code: $line"
furnace_cmd copen 5678 >/dev/null
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$FX" "$FY" "$FZ" >/dev/null 2>&1 || true
ctl interact "$FX" "$FY" "$FZ" >/dev/null || fail "the relaunched furnace did not open"
ctl wait 6
reloaded_furnace=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .item][0] // "empty"')
echo "furnace output slot 302 after the relaunch: $reloaded_furnace"
[ "$reloaded_furnace" = minecraft:iron_ingot ] \
    || fail "the furnace lost its cooked output across the relaunch ($reloaded_furnace)"
ctl close >/dev/null 2>&1 || true

say "phase 21: the passcode smoker cooks only its smoking-table recipes, gated by its code"
# The jar's keypad_smoker is carried as a minecraft:smoker template: the same three-slot
# container as the furnace but matched against `minecraft:smoking`, not smelting. Its blockstate
# is trimmed to 26.3's facing/lit; the open lid art is carried but unreferenced. The game's
# smoking table has no raw-iron recipe (only food, cookingtime 200 here, output x1), so the
# input/output are read from the artefact, not guessed from the furnace phase. The vanilla
# smoker is the no-code differential and raw iron in the smoker is the recipe-kind differential.
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
SX=$((CURX+2)); SY=101; SZ=$((CURZ+2))
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give securitycraft:keypad_smoker 1 >/dev/null || fail "the game refused securitycraft:keypad_smoker: the package is not loaded"
ctl give minecraft:smoker 1 >/dev/null || fail "the game refused a vanilla smoker"
ctl give minecraft:beef 1 >/dev/null
ctl give minecraft:raw_iron 1 >/dev/null
ctl give minecraft:coal 2 >/dev/null
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl wait 2 >/dev/null
echo "smoker target $SX,$SY,$SZ; player: $(ctl state | jq -c '.player.position')"
# Earlier phases left blocks around the spawn; clear just this one test spot so the
# differential is a clean air block (a level-side removal, not a mod behaviour).
ctl command "setblock $SX $SY $SZ minecraft:air" >/dev/null
ctl wait 4
echo "smoker spot before place: $(block_name "$SX" "$SY" "$SZ")"

# Differential first: an unprotected vanilla smoker opens with no code and shows three slots.
ctl select minecraft:smoker >/dev/null
reply=$(place_retry minecraft:smoker "$SX" "$SY" "$SZ" || true)
echo "vanilla smoker place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the vanilla smoker did not place ($reply)"
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$SX" "$SY" "$SZ" >/dev/null 2>&1 || true
ctl interact "$SX" "$SY" "$SZ" >/dev/null || fail "the vanilla smoker did not open"
ctl wait 6
vanilla_s_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unprotected vanilla smoker container slots: $vanilla_s_slots"
[ "$vanilla_s_slots" = 3 ] || fail "the vanilla smoker showed $vanilla_s_slots slots, expected 3"
ctl close >/dev/null 2>&1 || true
ctl wait 4
ctl command "setblock $SX $SY $SZ minecraft:air" >/dev/null
ctl wait 4

ctl select securitycraft:keypad_smoker >/dev/null
reply=$(place_retry securitycraft:keypad_smoker "$SX" "$SY" "$SZ" || true)
echo "passcode smoker place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the passcode smoker did not place ($reply)"
ctl wait 4
echo "block after place: $(block_name "$SX" "$SY" "$SZ") / state $(block_state "$SX" "$SY" "$SZ")"
block_name "$SX" "$SY" "$SZ" | grep -qx securitycraft:keypad_smoker || fail "no passcode smoker at $SX,$SY,$SZ"

smoker_cmd() { ctl chat "/securitycraft $1 $SX $SY $SZ $2" 2>&1; ctl wait 4; }
sinfo() { ctl chat "/securitycraft cinfo $1 $2 $3" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft smoker ' || true; }

reply=$(smoker_cmd cset 5679); echo "smoker code set reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(sinfo "$SX" "$SY" "$SZ"); echo "coded smoker: $line"
[ "$(field code "$line")" = set ] || fail "the smoker did not save its code: $line"
[ "$(field open "$line")" = 0 ] || fail "a fresh coded smoker is already open: $line"
[ "$(field owner "$line")" = set ] || fail "the smoker's placer is not its owner: $line"
ctl command "clear @s" >/dev/null
ctl wait 2

# A wrong code writes no open permission: no menu, no slots.
reply=$(smoker_cmd copen 9999); echo "wrong smoker code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(sinfo "$SX" "$SY" "$SZ"); echo "after a wrong smoker code: $line"
[ "$(field open "$line")" = 0 ] || fail "a wrong code left the smoker open: $line"
ctl tp "$((SX+1)).5" "$SY" "$((SZ+2)).5" >/dev/null
ctl wait 4
ctl look 180 0 >/dev/null
ctl wait 2
ctl look-at block "$SX" "$SY" "$SZ" >/dev/null 2>&1 || true
ctl interact "$SX" "$SY" "$SZ" >/dev/null 2>&1 || true
ctl wait 6
smoker_locked_screen=$(ctl screen | jq -r '.screen // "unknown"')
smoker_locked_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "wrong-code smoker click: screen=$smoker_locked_screen container slots=$smoker_locked_slots"
if [ "$SELFTEST" = smoker ]; then
    [ "$smoker_locked_slots" -gt 0 ] || fail_selftest "SELFTEST: expected a wrong code to leave the smoker's contents unreadable"
fi
[ "$smoker_locked_screen" = playing ] || fail "a wrong code opened the smoker menu (screen=$smoker_locked_screen)"
[ "$smoker_locked_slots" = 0 ] || fail "a wrong code exposed the smoker's $smoker_locked_slots container slots"
ctl close >/dev/null 2>&1 || true

# The right code grants the one-shot open; the block-backed menu shows three slots.
reply=$(smoker_cmd copen 5679); echo "right smoker code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(sinfo "$SX" "$SY" "$SZ"); echo "after the right smoker code: $line"
[ "$(field open "$line")" = 1 ] || fail "the right code did not grant the smoker open: $line"
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$SX" "$SY" "$SZ" >/dev/null 2>&1 || true
reply=$(ctl interact "$SX" "$SY" "$SZ" 2>&1 || true)
echo "smoker unlocked interact: player=$(ctl state | jq -c '.player.position') reply=$reply"
echo "$reply" | jq -e '.ok == true' >/dev/null || fail "the unlocked smoker did not open ($reply)"
ctl wait 6
smoker_slots=$(ctl screen | jq '[.slots[]? | select(.slot >= 300)] | length')
echo "unlocked smoker container slots: $smoker_slots"
[ "$smoker_slots" = 3 ] || fail "the unlocked smoker showed $smoker_slots slots, expected 3"

# Recipe-kind differential: raw iron + coal does NOT cook in a smoker (the smoking table has
# no iron recipe), so the output stays empty. This is what fails if the smoker used smelting.
ctl command "item replace block $SX $SY $SZ container.0 with minecraft:raw_iron 1" >/dev/null
ctl command "item replace block $SX $SY $SZ container.1 with minecraft:coal 1" >/dev/null
ctl wait 80
smoker_no_iron=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .item][0] // "empty"')
echo "smoker output after raw iron + coal: $smoker_no_iron"
[ "$smoker_no_iron" = empty ] || fail "the smoker cooked raw iron ($smoker_no_iron): it used the smelting table"

# The artefact's smoking recipe for beef cooks one cooked_beef in 200 ticks; coal stays lit.
ctl command "item replace block $SX $SY $SZ container.0 with minecraft:beef 1" >/dev/null
ctl wait 260
smoker_out=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .item][0] // "empty"')
smoker_out_count=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .count][0] // 0')
echo "smoker output slot 302: $smoker_out x$smoker_out_count"
[ "$smoker_out" = minecraft:cooked_beef ] && [ "$smoker_out_count" = 1 ] \
    || fail "the smoker did not smoke beef into one cooked beef ($smoker_out x$smoker_out_count)"
smoker_state=$(block_state "$SX" "$SY" "$SZ")
echo "smoker state while burning: $smoker_state"
echo "$smoker_state" | grep -q 'lit=true' || fail "the smoker did not light while burning ($smoker_state)"
smoker_input=$(ctl screen | jq -r '[.slots[]? | select(.slot == 300) | .item][0] // "empty"')
echo "smoker input slot 300 after the cook: $smoker_input"
[ "$smoker_input" = empty ] || fail "the cooked input was not consumed ($smoker_input)"
line=$(sinfo "$SX" "$SY" "$SZ"); echo "smoker while open: $line"
ctl close >/dev/null 2>&1 || true
ctl wait 4
line=$(sinfo "$SX" "$SY" "$SZ"); echo "smoker after closing: $line"
[ "$(field open "$line")" = 0 ] || fail "the smoker's one-shot open was not spent at close: $line"

# A code and the cooked output survive a quit-and-relaunch.
ctl quit >/dev/null 2>&1 || true
sleep 5
launch SecurityCraftE2E
ctl wait 20 >/dev/null
line=$(sinfo "$SX" "$SY" "$SZ"); echo "smoker after the relaunch: $line"
[ "$(field code "$line")" = set ] || fail "the relaunch lost the smoker's code: $line"
smoker_cmd copen 5679 >/dev/null
ctl look 180 0 >/dev/null
ctl wait 2 >/dev/null
ctl look-at block "$SX" "$SY" "$SZ" >/dev/null 2>&1 || true
ctl interact "$SX" "$SY" "$SZ" >/dev/null || fail "the relaunched smoker did not open"
ctl wait 6
reloaded_smoker=$(ctl screen | jq -r '[.slots[]? | select(.slot == 302) | .item][0] // "empty"')
echo "smoker output slot 302 after the relaunch: $reloaded_smoker"
[ "$reloaded_smoker" = minecraft:cooked_beef ] \
    || fail "the smoker lost its cooked output across the relaunch ($reloaded_smoker)"
ctl close >/dev/null 2>&1 || true

say "phase 22: the passcode trapdoor opens only for its owner's code and closes on its tick"
# The jar's keypad_trapdoor is carried as a minecraft:iron_trapdoor template: the artefact's
# 16 facing/half/open variants, three static block models and its texture. Upstream's
# KeypadTrapDoorBlock.useWithoutItem gates on the saved owner/code, `activate` cycles OPEN and
# schedules the off tick after signalLength (60), and `tick` clears it. A vanilla iron
# trapdoor beside it opens on redstone with no code at all — the differential. The block's
# state is parsed from `ctl block`, never inferred from a command's answer.
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
TRAPX=$((CURX+2)); TRAPY=101; TRAPZ=$((CURZ+1))
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:iron_trapdoor 1 >/dev/null || fail "the game refused a vanilla iron trapdoor"
ctl give securitycraft:keypad_trapdoor 1 >/dev/null || fail "the game refused securitycraft:keypad_trapdoor: the package is not loaded"
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl wait 2 >/dev/null
# The earlier phases' platform does not reach every candidate spot, and a
# trapdoor needs a solid face to be placed against. Give this rig its own floor.
ctl command "setblock $TRAPX $((TRAPY-1)) $TRAPZ minecraft:stone" >/dev/null
ctl command "setblock $TRAPX $TRAPY $TRAPZ minecraft:air" >/dev/null
ctl wait 4
echo "trapdoor rig floor: $(block_name "$TRAPX" "$((TRAPY-1))" "$TRAPZ")"

# Differential: a vanilla iron trapdoor opens on a redstone signal with no code.
ctl select minecraft:iron_trapdoor >/dev/null
reply=$(ctl place "$TRAPX" "$TRAPY" "$TRAPZ" 2>&1 || true)
echo "vanilla trapdoor place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the vanilla iron trapdoor did not place ($reply)"
ctl wait 4
echo "vanilla iron trapdoor before redstone: $(block_state "$TRAPX" "$TRAPY" "$TRAPZ")"
ctl command "setblock $TRAPX $((TRAPY-1)) $TRAPZ minecraft:redstone_block" >/dev/null
ctl wait 10
vanilla_trap_state=$(block_state "$TRAPX" "$TRAPY" "$TRAPZ")
echo "vanilla iron trapdoor on redstone: $vanilla_trap_state"
echo "$vanilla_trap_state" | grep -q 'open=true' \
    || fail "a vanilla iron trapdoor did not open on redstone ($vanilla_trap_state)"
ctl command "setblock $TRAPX $((TRAPY-1)) $TRAPZ minecraft:air" >/dev/null
ctl command "setblock $TRAPX $TRAPY $TRAPZ minecraft:air" >/dev/null
# The redstone block replaced the floor; put the solid face back for the
# passcode trapdoor's placement (the block entity belongs to that placement).
ctl command "setblock $TRAPX $((TRAPY-1)) $TRAPZ minecraft:stone" >/dev/null
ctl wait 4

ctl select securitycraft:keypad_trapdoor >/dev/null
reply=$(ctl place "$TRAPX" "$TRAPY" "$TRAPZ" 2>&1 || true)
echo "passcode trapdoor place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the passcode trapdoor did not place ($reply)"
ctl wait 4
block_name "$TRAPX" "$TRAPY" "$TRAPZ" | grep -qx securitycraft:keypad_trapdoor \
    || fail "no passcode trapdoor at $TRAPX,$TRAPY,$TRAPZ"
echo "trapdoor after place: $(block_state "$TRAPX" "$TRAPY" "$TRAPZ")"

tcmd() { ctl chat "/securitycraft $1 $TRAPX $TRAPY $TRAPZ $2" 2>&1; ctl wait 4; }
tinfo() { ctl chat "/securitycraft cinfo $TRAPX $TRAPY $TRAPZ" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft trapdoor ' || true; }
reply=$(tcmd cset 2468); echo "trapdoor code set reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(tinfo); echo "coded trapdoor: $line"
[ "$(field code "$line")" = set ] || fail "the trapdoor did not save its code: $line"
[ "$(field open "$line")" = false ] || fail "a fresh coded trapdoor is already open: $line"
[ "$(field owner "$line")" = set ] || fail "the trapdoor's placer is not its owner: $line"

reply=$(tcmd copen 9999); echo "wrong trapdoor code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
wrong_trap_state=$(block_state "$TRAPX" "$TRAPY" "$TRAPZ")
echo "trapdoor state after a wrong code: $wrong_trap_state"
if [ "$SELFTEST" = keypad-door ] || [ "$SELFTEST" = keypad-trapdoor ]; then
    echo "$wrong_trap_state" | grep -q 'open=true' \
        || fail_selftest "SELFTEST: expected the trapdoor OPEN after a wrong code"
fi
echo "$wrong_trap_state" | grep -q 'open=false' \
    || fail "a wrong code opened the trapdoor ($wrong_trap_state)"

reply=$(tcmd copen 2468); echo "right trapdoor code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
right_trap_state=$(block_state "$TRAPX" "$TRAPY" "$TRAPZ")
echo "trapdoor state after the right code: $right_trap_state"
echo "$right_trap_state" | grep -q 'open=true' \
    || fail "the right code did not open the trapdoor ($right_trap_state)"
line=$(tinfo); echo "trapdoor after the right code: $line"
[ "$(field open "$line")" = true ] || fail "the readout did not follow the block state: $line"
ctl wait 90
closed_trap_state=$(block_state "$TRAPX" "$TRAPY" "$TRAPZ")
echo "trapdoor state after its signal: $closed_trap_state"
echo "$closed_trap_state" | grep -q 'open=false' \
    || fail "the trapdoor did not close when its signal ran out ($closed_trap_state)"
ctl close >/dev/null 2>&1 || true

echo "PASS-trapdoor: the passcode trapdoor saved its owner and code, a wrong code left its block state open=false, the owner's right code flipped it to open=true, and its scheduled tick closed it again; a vanilla iron trapdoor beside it opened on redstone with no code"

say "phase 23: the passcode door opens both halves only for its owner's code and closes on its tick"
# The jar's keypad_door is carried as a minecraft:iron_door template: its 32
# facing/half/hinge/open variants and eight static models match 26.3 exactly. Upstream's
# KeypadDoorBlock gates on the saved owner/code, `activate` cycles OPEN on both halves and
# schedules the off tick after signalLength (60). A vanilla iron door opens on redstone
# with no code at all — the differential. Both halves are read back with `ctl block`.
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
DOORX=$((CURX+2)); DOORY=101; DOORZ=$((CURZ+2))
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give minecraft:iron_door 1 >/dev/null || fail "the game refused a vanilla iron door"
ctl give securitycraft:keypad_door 1 >/dev/null || fail "the game refused securitycraft:keypad_door: the package is not loaded"
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl wait 2 >/dev/null
for y in "$DOORY" "$((DOORY+1))"; do ctl command "setblock $DOORX $y $DOORZ minecraft:air" >/dev/null; done
ctl command "setblock $DOORX $((DOORY-1)) $DOORZ minecraft:stone" >/dev/null
ctl wait 4

# Differential: a vanilla iron door opens on a redstone signal with no code.
ctl select minecraft:iron_door >/dev/null
reply=$(ctl place "$DOORX" "$DOORY" "$DOORZ" 2>&1 || true)
echo "vanilla iron door place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the vanilla iron door did not place ($reply)"
ctl wait 4
ctl command "setblock $DOORX $((DOORY-1)) $DOORZ minecraft:redstone_block" >/dev/null
ctl wait 10
vanilla_door_state=$(block_state "$DOORX" "$DOORY" "$DOORZ")
echo "vanilla iron door on redstone: $vanilla_door_state"
[ "$(door_open "$DOORX" "$DOORY" "$DOORZ")" = true ] \
    || fail "a vanilla iron door did not open on redstone ($vanilla_door_state)"
ctl command "setblock $DOORX $((DOORY-1)) $DOORZ minecraft:air" >/dev/null
for y in "$DOORY" "$((DOORY+1))"; do ctl command "setblock $DOORX $y $DOORZ minecraft:air" >/dev/null; done
ctl command "setblock $DOORX $((DOORY-1)) $DOORZ minecraft:stone" >/dev/null
ctl wait 4

ctl select securitycraft:keypad_door >/dev/null
reply=$(ctl place "$DOORX" "$DOORY" "$DOORZ" 2>&1 || true)
echo "passcode door place reply: $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the passcode door did not place ($reply)"
ctl wait 4
block_name "$DOORX" "$DOORY" "$DOORZ" | grep -qx securitycraft:keypad_door \
    || fail "no passcode door lower half at $DOORX,$DOORY,$DOORZ"
block_name "$DOORX" "$((DOORY+1))" "$DOORZ" | grep -qx securitycraft:keypad_door \
    || fail "no passcode door upper half at $DOORX,$((DOORY+1)),$DOORZ"
echo "door after place: lower=$(block_state "$DOORX" "$DOORY" "$DOORZ") upper=$(block_state "$DOORX" "$((DOORY+1))" "$DOORZ")"

dcmd() { ctl chat "/securitycraft $1 $DOORX $DOORY $DOORZ $2" 2>&1; ctl wait 4; }
dinfo() { ctl chat "/securitycraft cinfo $DOORX $DOORY $DOORZ" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft door ' || true; }
reply=$(dcmd cset 1357); echo "door code set reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
line=$(dinfo); echo "coded door: $line"
[ "$(field code "$line")" = set ] || fail "the door did not save its code: $line"
[ "$(field owner "$line")" = set ] || fail "the door's placer is not its owner: $line"
[ "$(field open "$line")" = false ] || fail "a fresh coded door is already open: $line"

reply=$(dcmd copen 9999); echo "wrong door code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
wrong_lower=$(door_open "$DOORX" "$DOORY" "$DOORZ")
wrong_upper=$(door_open "$DOORX" "$((DOORY+1))" "$DOORZ")
echo "door halves after a wrong code: lower=$wrong_lower upper=$wrong_upper"
if [ "$SELFTEST" = keypad-door-full ]; then
    [ "$wrong_lower" = true ] || fail_selftest "SELFTEST: expected the door OPEN after a wrong code"
fi
[ "$wrong_lower" = false ] && [ "$wrong_upper" = false ] \
    || fail "a wrong code opened the door ($wrong_lower/$wrong_upper)"

reply=$(dcmd copen 1357); echo "right door code reply: $(echo "$reply" | jq -r '.chat[0] // .error // .' 2>/dev/null)"
right_lower=$(door_open "$DOORX" "$DOORY" "$DOORZ")
right_upper=$(door_open "$DOORX" "$((DOORY+1))" "$DOORZ")
echo "door halves after the right code: lower=$right_lower upper=$right_upper"
[ "$right_lower" = true ] && [ "$right_upper" = true ] \
    || fail "the right code did not open both halves ($right_lower/$right_upper)"
line=$(dinfo); echo "door after the right code: $line"
[ "$(field open "$line")" = true ] || fail "the readout did not follow the block state: $line"
ctl wait 90
closed_lower=$(door_open "$DOORX" "$DOORY" "$DOORZ")
closed_upper=$(door_open "$DOORX" "$((DOORY+1))" "$DOORZ")
echo "door halves after its signal: lower=$closed_lower upper=$closed_upper"
[ "$closed_lower" = false ] && [ "$closed_upper" = false ] \
    || fail "the door did not close when its signal ran out ($closed_lower/$closed_upper)"
ctl close >/dev/null 2>&1 || true

# 24. UNIVERSAL BLOCK MODIFIER: the carried remover converts a placed reinforced
# cube to its vanilla counterpart, the reinforcer converts it back, and the owner/code
# state rides both swaps. A plain vanilla block under the same tool is unchanged — the
# differential. SELFTEST=universal inverts the conversion assertion and ends EXIT:1.
rinfo() { ctl chat "/securitycraft rinfo $1 $2 $3" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft reinforced ' || true; }
say "phase 24: the universal block modifier converts a reinforced cube to/from vanilla, carrying owner/code"
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
UNI_X=$((CURX+6)); UNI_Y=101; UNI_Z=$((CURZ+6))
VAN_X=$((CURX+6)); VAN_Z=$((CURZ+5))
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give securitycraft:universal_block_remover 1 >/dev/null || fail "the game refused the universal block remover: the package is not loaded"
ctl give securitycraft:universal_block_reinforcer_lvl1 1 >/dev/null || fail "the game refused the universal block reinforcer: the package is not loaded"
ctl give securitycraft:reinforced_iron_block 1 >/dev/null || fail "the game refused securitycraft:reinforced_iron_block: the package is not loaded"
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl command "setblock $UNI_X $UNI_Y $UNI_Z minecraft:air" >/dev/null
ctl command "setblock $VAN_X $UNI_Y $VAN_Z minecraft:air" >/dev/null
ctl command "setblock $UNI_X $((UNI_Y-1)) $UNI_Z minecraft:stone" >/dev/null
ctl command "setblock $VAN_X $((UNI_Y-1)) $VAN_Z minecraft:stone" >/dev/null
# Ground under the vantage: without it the player free-falls from the tp below
# the cube's reach (runs 50774926249 / 50785572742) before the remover interact,
# and the phase fails on distance, not on the remover.
ctl command "setblock $((UNI_X+1)) $((UNI_Y-1)) $((UNI_Z+1)) minecraft:stone" >/dev/null
ctl tp "$((UNI_X+1)).5" "$UNI_Y" "$((UNI_Z+1)).5" >/dev/null
ctl wait 6
ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
ctl select securitycraft:reinforced_iron_block >/dev/null
# The headless game's face ray intermittently finds no solid neighbour under a
# heavy multi-game load (documented phase-24 flake). Retry the PLACEMENT ACTION
# only — never the assertion — up to three times; `ctl place` is idempotent on
# failure and a successful place is verified by the block-name check below.
reply=$(ctl place "$UNI_X" "$UNI_Y" "$UNI_Z" 2>&1 || true)
attempt=1
while ! echo "$reply" | jq -e '.changed == true' >/dev/null 2>&1 && [ "$attempt" -lt 3 ]; do
    attempt=$((attempt+1))
    ctl wait 2
    ctl tp "$((UNI_X+1)).5" "$UNI_Y" "$((UNI_Z+1)).5" >/dev/null
    ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
    ctl select securitycraft:reinforced_iron_block >/dev/null
    reply=$(ctl place "$UNI_X" "$UNI_Y" "$UNI_Z" 2>&1 || true)
done
echo "reinforced cube place reply (attempt $attempt): $reply"
echo "$reply" | jq -e '.changed == true' >/dev/null || fail "the reinforced cube did not place ($reply)"
ctl wait 4
echo "cube before: $(block_name "$UNI_X" "$UNI_Y" "$UNI_Z")"
[ "$(block_name "$UNI_X" "$UNI_Y" "$UNI_Z")" = securitycraft:reinforced_iron_block ] \
    || fail "no reinforced cube at $UNI_X,$UNI_Y,$UNI_Z"
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "cube info: $line"
[ "$(field owner "$line")" = set ] || fail "the cube's placer is not its owner: $line"
ctl chat "/securitycraft rset $UNI_X $UNI_Y $UNI_Z 2468" >/dev/null; ctl wait 4
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "coded cube: $line"
[ "$(field code "$line")" = set ] || fail "the cube did not save its code: $line"
ctl select securitycraft:universal_block_remover >/dev/null
ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
ctl tp "$((UNI_X+1)).5" "$UNI_Y" "$((UNI_Z+1)).5" >/dev/null
ctl wait 6
echo "player before the remover: $(ctl state | jq -c '.player.position')"
ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
reply=$(ctl interact "$UNI_X" "$UNI_Y" "$UNI_Z" south 2>&1 || true)
echo "remover interact reply: $reply"
ctl wait 6
converted=$(block_name "$UNI_X" "$UNI_Y" "$UNI_Z")
echo "cube after the remover: $converted"
if [ "$SELFTEST" = universal ]; then
    [ "$converted" = securitycraft:reinforced_iron_block ] \
        || fail_selftest "SELFTEST: expected the reinforced cube NOT to convert ($converted)"
fi
[ "$converted" = minecraft:iron_block ] \
    || fail "the remover did not convert the cube to vanilla ($converted)"
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "vanilla counterpart info: $line"
[ "$(field owner "$line")" = set ] && [ "$(field code "$line")" = set ] \
    || fail "the owner/code did not survive the conversion: $line"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
ctl tp "$((UNI_X+1)).5" "$UNI_Y" "$((UNI_Z+1)).5" >/dev/null
ctl wait 6
ctl look-at block "$UNI_X" "$UNI_Y" "$UNI_Z" south >/dev/null 2>&1 || true
reply=$(ctl interact "$UNI_X" "$UNI_Y" "$UNI_Z" south 2>&1 || true)
echo "reinforcer interact reply: $reply"
ctl wait 6
restored=$(block_name "$UNI_X" "$UNI_Y" "$UNI_Z")
echo "cube after the reinforcer: $restored"
[ "$restored" = securitycraft:reinforced_iron_block ] \
    || fail "the reinforcer did not restore the reinforced cube ($restored)"
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "restored cube info: $line"
[ "$(field owner "$line")" = set ] && [ "$(field code "$line")" = set ] \
    || fail "the owner/code did not survive the reverse conversion: $line"
ctl command "setblock $VAN_X $UNI_Y $VAN_Z minecraft:stone" >/dev/null
ctl wait 4
ctl select securitycraft:universal_block_remover >/dev/null
ctl look-at block "$VAN_X" "$UNI_Y" "$VAN_Z" south >/dev/null 2>&1 || true
ctl interact "$VAN_X" "$UNI_Y" "$VAN_Z" south >/dev/null || true
ctl wait 4
van=$(block_name "$VAN_X" "$UNI_Y" "$VAN_Z")
echo "vanilla stone under the remover: $van"
[ "$van" = minecraft:stone ] || fail "the remover changed a plain vanilla block ($van)"

# 25. BLOCKREINFORCER MENU + PROPERTY-BEARING PAIR: the lvl1 reinforcer's menu
# consumes a reinforced block from its input slot and shows the converted block in its
# result slot; taking the result shrinks the input. A placed vanilla oak_stairs with
# non-default facing/half/shape converts to reinforced_oak_stairs with those properties
# copied, as IReinforcedBlock.convertTo* does. SELFTEST=reinforcer-menu inverts the
# copied-property assertion and ends EXIT:1.
rmenu_line() { ctl chat "/securitycraft rmenu" >/dev/null; ctl wait 4; ctl messages 8 | jq -r '.chat[]' | grep -m1 '^securitycraft reinforcer ' || true; }
menu_slot() { ctl screen | jq -r --arg s "$1" '[.slots[]? | select(.slot == ($s | tonumber)) | .item][0] // "empty"'; }
menu_count() { ctl screen | jq -r --arg s "$1" '[.slots[]? | select(.slot == ($s | tonumber)) | .count][0] // 0'; }

say "phase 25: the block reinforcer menu consumes its input and the stairs pair copies facing/half/shape"
ctl command "gamemode creative @s" >/dev/null
ctl command "clear @s" >/dev/null
ctl wait 2
ctl give securitycraft:universal_block_reinforcer_lvl1 1 >/dev/null || fail "the game refused the lvl1 reinforcer: the package is not loaded"
ctl give minecraft:oak_stairs 1 >/dev/null || fail "the game refused the vanilla stairs: the package is not loaded"
ctl wait 6
ctl close >/dev/null 2>&1 || true
ctl chat "/securitycraft ropen" >/dev/null || fail "the reinforcer menu could not be opened"
ctl wait 6
[ "$(ctl screen | jq -r '.screen')" = container ] || fail "the reinforcer menu did not open: $(ctl screen | jq -r '.screen')"
echo "menu title: $(ctl screen | jq -r '.title[0].text // "?"')"
[ "$(ctl screen | jq -r '.title[0].text // "?"')" = "Block Reinforcer" ] || fail "the wrong menu opened"
ctl chat "/securitycraft rput 1" >/dev/null || fail "cannot put the vanilla stairs into the menu input"
ctl wait 6
line=$(rmenu_line); echo "rmenu after the input: $line"
echo "menu screen diagnostic: input=$(menu_slot 300)x$(menu_count 300) result=$(menu_slot 301)x$(menu_count 301)"
[ "$(field input "$line")" = "minecraft:oak_stairsx1" ] \
    || fail "the menu input does not hold one vanilla stairs: $line"
[ "$(field result "$line")" = "securitycraft:reinforced_oak_stairsx1" ] \
    || fail "the result slot is not one reinforced counterpart: $line"
ctl chat "/securitycraft rtake" >/dev/null || fail "cannot take the menu result"
ctl wait 6
line=$(rmenu_line); echo "rmenu after taking: $line"
echo "menu screen diagnostic: input=$(menu_slot 300)x$(menu_count 300) result=$(menu_slot 301)x$(menu_count 301)"
[ "$(field input "$line")" = empty ] || fail "taking the result did not consume the input: $line"
[ "$(field result "$line")" = empty ] || fail "the result slot was not cleared: $line"
ctl close >/dev/null 2>&1 || true
ctl wait 4

STAIR_X=$((CURX+7)); STAIR_Y=101; STAIR_Z=$((CURZ+7))
ctl command "setblock $STAIR_X $((STAIR_Y-1)) $STAIR_Z minecraft:stone" >/dev/null
ctl command "setblock $STAIR_X $STAIR_Y $STAIR_Z minecraft:oak_stairs[facing=east,half=top,shape=inner_left]" >/dev/null
ctl wait 4
echo "vanilla stairs before: $(block_name "$STAIR_X" "$STAIR_Y" "$STAIR_Z") / $(block_state "$STAIR_X" "$STAIR_Y" "$STAIR_Z")"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl tp "$((STAIR_X+1)).5" "$STAIR_Y" "$((STAIR_Z+1)).5" >/dev/null
ctl wait 6
ctl look-at block "$STAIR_X" "$STAIR_Y" "$STAIR_Z" south >/dev/null 2>&1 || true
reply=$(ctl interact "$STAIR_X" "$STAIR_Y" "$STAIR_Z" south 2>&1 || true)
echo "reinforcer on the vanilla stairs: $reply"
ctl wait 6
converted_id=$(block_name "$STAIR_X" "$STAIR_Y" "$STAIR_Z")
converted_state=$(block_state "$STAIR_X" "$STAIR_Y" "$STAIR_Z")
echo "stairs after the reinforcer: $converted_id / $converted_state"
if [ "$SELFTEST" = reinforcer-menu ]; then
    [ "$converted_state" = "minecraft:oak_stairs[facing=east,half=top,shape=inner_left]" ] \
        || fail_selftest "SELFTEST: expected the properties NOT to be copied ($converted_state)"
fi
[ "$converted_id" = securitycraft:reinforced_oak_stairs ] \
    || fail "the stairs did not convert to the reinforced counterpart ($converted_id)"
case "$converted_state" in
    *"facing=east"*"half=top"*"shape=inner_left"*) : ;;
    *) fail "the copied state lost facing/half/shape ($converted_state)" ;;
esac

echo "PASS-reinforcer-menu: the lvl1 reinforcer's menu consumed one vanilla oak stairs from its input, showed one securitycraft:reinforced_oak_stairs in its result, and emptied the input when the result was taken; a placed vanilla oak_stairs[facing=east,half=top,shape=inner_left] converted to securitycraft:reinforced_oak_stairs with facing=east, half=top and shape=inner_left copied"

# 26. WIDER REINFORCED FAMILY: the oak-log pair copies its one property, axis.
# A rotated vanilla oak_log[axis=x] (axis=y is the default) converts to
# reinforced_oak_log keeping axis=x, as IReinforcedBlock.convertTo* does.
# SELFTEST=oak-log inverts the copied-property assertion and ends EXIT:1.
say "phase 26: the wider reinforced family copies axis for the oak log pair"
LOG_X=$((CURX+8)); LOG_Y=101; LOG_Z=$((CURZ+7))
ctl command "setblock $LOG_X $((LOG_Y-1)) $LOG_Z minecraft:stone" >/dev/null
ctl command "setblock $LOG_X $LOG_Y $LOG_Z minecraft:oak_log[axis=x]" >/dev/null
ctl wait 4
echo "vanilla log before: $(block_name "$LOG_X" "$LOG_Y" "$LOG_Z") / $(block_state "$LOG_X" "$LOG_Y" "$LOG_Z")"
[ "$(block_name "$LOG_X" "$LOG_Y" "$LOG_Z")" = minecraft:oak_log ] \
    || fail "the game refused the rotated vanilla log: $(block_state "$LOG_X" "$LOG_Y" "$LOG_Z")"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl tp "$((LOG_X+1)).5" "$LOG_Y" "$((LOG_Z+1)).5" >/dev/null
ctl wait 6
ctl look-at block "$LOG_X" "$LOG_Y" "$LOG_Z" south >/dev/null 2>&1 || true
# Phase 25's mod-opened BlockReinforcerMenu can still be the open container here;
# ctl interact refuses a click while any container screen is open. Close it first.
ctl close >/dev/null 2>&1 || true
ctl wait 4
echo "screen before the log conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$LOG_X" "$LOG_Y" "$LOG_Z" south 2>&1 || true)
echo "reinforcer on the vanilla log: $reply"
ctl wait 6
converted_log_id=$(block_name "$LOG_X" "$LOG_Y" "$LOG_Z")
converted_log_state=$(block_state "$LOG_X" "$LOG_Y" "$LOG_Z")
echo "log after the reinforcer: $converted_log_id / $converted_log_state"
if [ "$SELFTEST" = oak-log ]; then
    [ "$converted_log_state" = "minecraft:oak_log[axis=x]" ] \
        || fail_selftest "SELFTEST: expected the axis NOT to be copied ($converted_log_state)"
fi
[ "$converted_log_id" = securitycraft:reinforced_oak_log ] \
    || fail "the log did not convert to the reinforced counterpart ($converted_log_id)"
[ "$converted_log_state" = "securitycraft:reinforced_oak_log[axis=x]" ] \
    || fail "the copied state lost axis=x ($converted_log_state)"

echo "PASS-oak-log: a placed vanilla oak_log[axis=x] converted to securitycraft:reinforced_oak_log with axis=x copied (both read from parsed ctl block), while the reinforced oak stairs and the three cube pairs from the earlier phases stayed green"

# 27. THE PASSCODE SLAB PAIR: convertTo* copies both properties the artefact's
# ReinforcedSlabBlock declares (TYPE and WATERLOGGED, its class implements
# SimpleWaterloggedBlock) and 26.3's minecraft:oak_slab declares the same two.
# A placed oak_slab[type=top,waterlogged=true] converts to reinforced_oak_slab
# keeping both values. SELFTEST=oak-slab inverts the waterlogged copy and ends
# EXIT:1. The phase-25/26 mod-opened menu must be closed before this click.
say "phase 27: the passcode slab pair copies type and waterlogged"
SLAB_X=$((CURX+9)); SLAB_Y=101; SLAB_Z=$((CURZ+8))
ctl command "setblock $SLAB_X $((SLAB_Y-1)) $SLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $SLAB_X $SLAB_Y $SLAB_Z minecraft:oak_slab[type=top,waterlogged=true]" >/dev/null
ctl wait 4
echo "vanilla slab before: $(block_name "$SLAB_X" "$SLAB_Y" "$SLAB_Z") / $(block_state "$SLAB_X" "$SLAB_Y" "$SLAB_Z")"
[ "$(block_name "$SLAB_X" "$SLAB_Y" "$SLAB_Z")" = minecraft:oak_slab ] \
    || fail "the game refused the water-filled top slab: $(block_state "$SLAB_X" "$SLAB_Y" "$SLAB_Z")"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
# Stand one block above the slab: at feet level the platform under it occludes
# every face of the half-height slab, so the click ray hits the platform first.
ctl tp "$((SLAB_X+1)).5" "$((SLAB_Y+1))" "$((SLAB_Z+1)).5" >/dev/null
ctl wait 3
# A type=top slab occupies the upper half of its block; its south face sits on
# the support block's boundary and is intermittently occluded. Click the fully
# exposed TOP face instead.
ctl look-at block "$SLAB_X" "$SLAB_Y" "$SLAB_Z" up >/dev/null 2>&1 || true
# A mod-opened BlockReinforcerMenu from an earlier phase can still be the open
# container here; ctl interact refuses a click while any container screen is open.
ctl close >/dev/null 2>&1 || true
ctl wait 4
echo "screen before the slab conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$SLAB_X" "$SLAB_Y" "$SLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla slab: $reply"
ctl wait 6
converted_slab_id=$(block_name "$SLAB_X" "$SLAB_Y" "$SLAB_Z")
converted_slab_state=$(block_state "$SLAB_X" "$SLAB_Y" "$SLAB_Z")
echo "slab after the reinforcer: $converted_slab_id / $converted_slab_state"
if [ "$SELFTEST" = oak-slab ]; then
    [ "$converted_slab_state" = "securitycraft:reinforced_oak_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_slab_state)"
fi
[ "$converted_slab_id" = securitycraft:reinforced_oak_slab ] \
    || fail "the slab did not convert to the reinforced counterpart ($converted_slab_id)"
[ "$converted_slab_state" = "securitycraft:reinforced_oak_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_slab_state)"

echo "PASS-oak-slab: a placed vanilla oak_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_oak_slab with type=top and waterlogged=true both copied (read from parsed ctl block), while the log pair, the stair pair and the three cube pairs from the earlier phases stayed green"

# 28. THE FOUR-PROPERTY FENCE-GATE PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_oak_fence_gate blockstate varies
# facing/in_wall/open (powered is wildcarded), and 26.3's minecraft:oak_fence_gate
# declares all four (32 states), so all four are copied. SELFTEST=oak-fence-gate
# inverts the powered copy and ends EXIT:1. The mod-opened reinforcer menu must be
# closed before the click, and the gate is clicked with no fixed face (the same
# narrow-hitbox lesson as the half-height slab).
say "phase 28: the four-property fence-gate pair copies facing, in_wall, open and powered"
GATE_X=$((CURX+10)); GATE_Y=101; GATE_Z=$((CURZ+8))
ctl command "setblock $GATE_X $((GATE_Y-1)) $GATE_Z minecraft:stone" >/dev/null
ctl command "setblock $GATE_X $GATE_Y $GATE_Z minecraft:oak_fence_gate[facing=east,open=true,powered=false,in_wall=false]" >/dev/null
ctl wait 4
echo "vanilla fence gate before: $(block_name "$GATE_X" "$GATE_Y" "$GATE_Z") / $(block_state "$GATE_X" "$GATE_Y" "$GATE_Z")"
[ "$(block_name "$GATE_X" "$GATE_Y" "$GATE_Z")" = minecraft:oak_fence_gate ] \
    || fail "the game refused the vanilla fence gate: $(block_state "$GATE_X" "$GATE_Y" "$GATE_Z")"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl tp "$((GATE_X+1)).5" "$((GATE_Y+1))" "$((GATE_Z+1)).5" >/dev/null
ctl wait 3
# An earlier phase's mod-opened BlockReinforcerMenu refuses ctl interact while open.
ctl close >/dev/null 2>&1 || true
ctl wait 4
echo "screen before the fence-gate conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$GATE_X" "$GATE_Y" "$GATE_Z" 2>&1 || true)
echo "reinforcer on the vanilla fence gate: $reply"
ctl wait 6
converted_gate_id=$(block_name "$GATE_X" "$GATE_Y" "$GATE_Z")
converted_gate_state=$(block_state "$GATE_X" "$GATE_Y" "$GATE_Z")
echo "fence gate after the reinforcer: $converted_gate_id / $converted_gate_state"
if [ "$SELFTEST" = oak-fence-gate ]; then
    [ "$converted_gate_state" = "securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=true]" ] \
        || fail_selftest "SELFTEST: expected powered NOT to be copied ($converted_gate_state)"
fi
[ "$converted_gate_id" = securitycraft:reinforced_oak_fence_gate ] \
    || fail "the fence gate did not convert to the reinforced counterpart ($converted_gate_id)"
[ "$converted_gate_state" = "securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]" ] \
    || fail "the copied state lost one of facing/in_wall/open/powered ($converted_gate_state)"

echo "PASS-oak-fence-gate: a placed vanilla oak_fence_gate[facing=east,open=true,powered=false,in_wall=false] converted to securitycraft:reinforced_oak_fence_gate with all four properties copied, read as the canonical facing=east,in_wall=false,open=true,powered=false from parsed ctl block, while the slab, log, stair and cube pairs from the earlier phases stayed green"

# 29. THE FIVE-PROPERTY FENCE PAIR: the jar's reinforced_oak_fence blockstate is
# a five-way multipart over east/north/south/west (waterlogged is wildcarded),
# while 26.3's minecraft:oak_fence declares all five (32 states), so all five are
# copied. A fence, like a fence gate, consumes its own right click before the
# tool's use_on, so the conversion is dispatched by a block-scoped use_item_on
# answering only for the two universal tools: a stone click must leave the
# vanilla fence alone. SELFTEST=oak-fence inverts the copied east flag.
say "phase 29: the five-property fence pair copies east, north, south, waterlogged and west"
FENCE_X=$((CURX+12)); FENCE_Y=101; FENCE_Z=$((CURZ+10))
ctl command "setblock $FENCE_X $((FENCE_Y-1)) $FENCE_Z minecraft:stone" >/dev/null
# Supporting posts east and south keep the two true flags from being recomputed
# when the game updates the plug-in neighbours.
# Solid neighbours at the same height: the engine's fence_connects_to attaches
# to a solid face (a fence post is not solid, and the reinforced fence is not in
# the fences tag), so stone keeps east/south true on both sides of the swap.
ctl command "setblock $((FENCE_X+1)) $((FENCE_Y-1)) $FENCE_Z minecraft:stone" >/dev/null
ctl command "setblock $((FENCE_X+1)) $FENCE_Y $FENCE_Z minecraft:stone" >/dev/null
ctl command "setblock $FENCE_X $((FENCE_Y-1)) $((FENCE_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $FENCE_X $FENCE_Y $((FENCE_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $FENCE_X $FENCE_Y $FENCE_Z minecraft:oak_fence[east=true,north=false,south=true,west=false,waterlogged=false]" >/dev/null
# The rig sits outside the flattened platform: terrain stone around the fence
# occludes the click ("no face is visible"). Clear the 3x3 cell above it.
for DX in -1 0 1; do for DZ in -1 0 1; do
    ctl command "setblock $((FENCE_X+DX)) $((FENCE_Y+1)) $((FENCE_Z+DZ)) minecraft:air" >/dev/null
done; done
echo "above the fence: $(block_name "$FENCE_X" "$((FENCE_Y+1))" "$FENCE_Z") / $(block_name "$((FENCE_X+1))" "$((FENCE_Y+1))" "$FENCE_Z")"
# This rig sits outside the main platform. Give the north-west vantage its own
# floor: without one the player falls out of reach while the control is read.
ctl command "setblock $((FENCE_X-1)) $((FENCE_Y-1)) $((FENCE_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $((FENCE_X-1)) $((FENCE_Y-1)) $FENCE_Z minecraft:stone" >/dev/null
ctl command "setblock $FENCE_X $((FENCE_Y-1)) $((FENCE_Z-1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla fence before: $(block_name "$FENCE_X" "$FENCE_Y" "$FENCE_Z") / $(block_state "$FENCE_X" "$FENCE_Y" "$FENCE_Z")"
[ "$(block_name "$FENCE_X" "$FENCE_Y" "$FENCE_Z")" = minecraft:oak_fence ] \
    || fail "the game refused the vanilla fence: $(block_state "$FENCE_X" "$FENCE_Y" "$FENCE_Z")"
# North-west vantage: the east/south support posts would occlude the thin fence
# from the opposite diagonal (measured: 'no face is visible').
ctl tp "$((FENCE_X-1)).5" "$((FENCE_Y+1))" "$((FENCE_Z-1)).5" >/dev/null
ctl wait 3
ctl close >/dev/null 2>&1 || true
ctl wait 4
# Control for the block-scoped part: a non-tool click keeps vanilla behaviour.
# `ctl select ITEM` selects the hotbar slot holding ITEM, so the stone must be given first.
ctl give minecraft:stone 1 >/dev/null
ctl wait 2
ctl select minecraft:stone >/dev/null || fail "could not select the stone for the non-tool control"
empty_reply=$(ctl interact "$FENCE_X" "$FENCE_Y" "$FENCE_Z" 2>&1 || true)
echo "stone on the vanilla fence: $empty_reply"
ctl wait 4
[ "$(block_name "$FENCE_X" "$FENCE_Y" "$FENCE_Z")" = minecraft:oak_fence ] \
    || fail "a non-tool click converted the fence: $(block_state "$FENCE_X" "$FENCE_Y" "$FENCE_Z")"
# The stone held for the control can land on the fence's upper face even when the
# fence itself is unchanged; that stone then occludes the reinforcer's raycast.
ctl command "setblock $FENCE_X $((FENCE_Y+1)) $FENCE_Z minecraft:air" >/dev/null
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
# Re-aim after the control; a failed interact must not leave the vantage stale.
ctl tp "$((FENCE_X-1)).5" "$((FENCE_Y+1))" "$((FENCE_Z-1)).5" >/dev/null
ctl wait 3
echo "screen before the fence conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$FENCE_X" "$FENCE_Y" "$FENCE_Z" 2>&1 || true)
echo "reinforcer on the vanilla fence: $reply"
ctl wait 6
converted_fence_id=$(block_name "$FENCE_X" "$FENCE_Y" "$FENCE_Z")
converted_fence_state=$(block_state "$FENCE_X" "$FENCE_Y" "$FENCE_Z")
echo "fence after the reinforcer: $converted_fence_id / $converted_fence_state"
if [ "$SELFTEST" = oak-fence ]; then
    [ "$converted_fence_state" = "securitycraft:reinforced_oak_fence[east=false,north=false,south=true,waterlogged=false,west=false]" ] \
        || fail_selftest "SELFTEST: expected east NOT to be copied ($converted_fence_state)"
fi
[ "$converted_fence_id" = securitycraft:reinforced_oak_fence ] \
    || fail "the fence did not convert to the reinforced counterpart ($converted_fence_id)"
[ "$converted_fence_state" = "securitycraft:reinforced_oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]" ] \
    || fail "the copied state lost one of east/north/south/waterlogged/west ($converted_fence_state)"

echo "PASS-oak-fence: a placed vanilla oak_fence[east=true,north=false,south=true,west=false,waterlogged=false] converted to securitycraft:reinforced_oak_fence with all five properties copied (read from parsed ctl block), a stone click left the same fence vanilla, and the gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 30. THE SIX-PROPERTY COBBLESTONE WALL PAIR: the jar's blockstate is a nine-way
# multipart over `up` and the four sides' low/tall values, while 26.3's wall
# declares six properties (324 states): east/north/south/west are three-valued
# (`low`/`none`/`tall`), plus `up` and `waterlogged`. All six are copied. As with
# the fence, the engine recomputes connections from the neighbours on the swap,
# so solid same-height neighbours keep three sides `low` and the block above
# makes `up=true`; the west side stays open (`none`) so the wall has a clickable
# face. SELFTEST=oak-wall inverts `east`.
say "phase 30: the six-property wall pair copies east, north, south, up, waterlogged and west"
WALL_X=$((CURX+20)); WALL_Y=101; WALL_Z=$((CURZ+20))
# Solid same-height neighbours east/north/south keep those three sides `low` on
# the swap; the block above makes `up=true`. The WEST side is deliberately left
# open: with solid neighbours on all four sides and a block above, the wall has
# no exposed face and `ctl interact` refuses ("no face is visible"). An open
# side recomputes to `none`, which is one of the three copied values, so all six
# properties are still asserted (recorded as a deviation in notes.md).
ctl command "setblock $((WALL_X+1)) $WALL_Y $WALL_Z minecraft:stone" >/dev/null
ctl command "setblock $WALL_X $WALL_Y $((WALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $WALL_X $WALL_Y $((WALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $WALL_X $((WALL_Y+1)) $WALL_Z minecraft:stone" >/dev/null
ctl command "setblock $WALL_X $WALL_Y $WALL_Z minecraft:cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
# A floor under the west vantage keeps the player in reach (the fence rig's lesson).
ctl command "setblock $((WALL_X-2)) $((WALL_Y-1)) $WALL_Z minecraft:stone" >/dev/null
# Floor two blocks under the teleport spot (south-west diagonal of the wall,
# so no wall connection changes; stops the fall at wall-face eye height):
# without it the player keeps falling between the tp and the interact under
# load and the reach check flakes (slice-25 flake).
ctl command "setblock $((WALL_X-1)) $((WALL_Y-2)) $((WALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla wall before: $(block_name "$WALL_X" "$WALL_Y" "$WALL_Z") / $(block_state "$WALL_X" "$WALL_Y" "$WALL_Z")"
[ "$(block_name "$WALL_X" "$WALL_Y" "$WALL_Z")" = minecraft:cobblestone_wall ] \
    || fail "the game refused the vanilla wall: $(block_state "$WALL_X" "$WALL_Y" "$WALL_Z")"
ctl tp "$((WALL_X-1)).5" "$((WALL_Y+1))" "$((WALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$WALL_X" "$WALL_Y" "$WALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$WALL_X" "$WALL_Y" "$WALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla wall: $reply"
ctl wait 6
converted_wall_id=$(block_name "$WALL_X" "$WALL_Y" "$WALL_Z")
converted_wall_state=$(block_state "$WALL_X" "$WALL_Y" "$WALL_Z")
echo "wall after the reinforcer: $converted_wall_id / $converted_wall_state"
if [ "$SELFTEST" = oak-wall ]; then
    [ "$converted_wall_state" = "securitycraft:reinforced_cobblestone_wall[east=none,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected east NOT to be copied ($converted_wall_state)"
fi
[ "$converted_wall_id" = securitycraft:reinforced_cobblestone_wall ] \
    || fail "the wall did not convert to the reinforced counterpart ($converted_wall_id)"
[ "$converted_wall_state" = "securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_wall_state)"

echo "PASS-oak-wall: a placed vanilla cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_cobblestone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 31. THE SIX-PROPERTY MOSSY COBBLESTONE WALL PAIR: the jar's blockstate is the
# same nine-way multipart over `up` and the four sides' low/tall values, and its
# four leaf meshes parent to the already-carried wall template chain. 26.3's
# mossy wall declares the same six properties (324 states): east/north/south/
# west are three-valued (`low`/`none`/`tall`), plus `up` and `waterlogged`. All
# six are copied. The rig mirrors phase 30's solid same-height neighbours with
# the west side open for a clickable face. SELFTEST=mossy-wall inverts `north`.
say "phase 31: the six-property mossy wall pair copies east, north, south, up, waterlogged and west"
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
MWALL_X=$((CURX+24)); MWALL_Y=101; MWALL_Z=$((CURZ+24))
ctl command "setblock $((MWALL_X+1)) $MWALL_Y $MWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $MWALL_X $MWALL_Y $((MWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $MWALL_X $MWALL_Y $((MWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $MWALL_X $((MWALL_Y+1)) $MWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $MWALL_X $MWALL_Y $MWALL_Z minecraft:mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((MWALL_X-2)) $((MWALL_Y-1)) $MWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((MWALL_X-1)) $((MWALL_Y-2)) $((MWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy wall before: $(block_name "$MWALL_X" "$MWALL_Y" "$MWALL_Z") / $(block_state "$MWALL_X" "$MWALL_Y" "$MWALL_Z")"
[ "$(block_name "$MWALL_X" "$MWALL_Y" "$MWALL_Z")" = minecraft:mossy_cobblestone_wall ] \
    || fail "the game refused the vanilla mossy wall: $(block_state "$MWALL_X" "$MWALL_Y" "$MWALL_Z")"
ctl tp "$((MWALL_X-1)).5" "$((MWALL_Y+1))" "$((MWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MWALL_X" "$MWALL_Y" "$MWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$MWALL_X" "$MWALL_Y" "$MWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla mossy wall: $reply"
ctl wait 6
converted_mossy_wall_id=$(block_name "$MWALL_X" "$MWALL_Y" "$MWALL_Z")
converted_mossy_wall_state=$(block_state "$MWALL_X" "$MWALL_Y" "$MWALL_Z")
echo "mossy wall after the reinforcer: $converted_mossy_wall_id / $converted_mossy_wall_state"
if [ "$SELFTEST" = mossy-wall ]; then
    [ "$converted_mossy_wall_state" = "securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_mossy_wall_state)"
fi
[ "$converted_mossy_wall_id" = securitycraft:reinforced_mossy_cobblestone_wall ] \
    || fail "the mossy wall did not convert to the reinforced counterpart ($converted_mossy_wall_id)"
[ "$converted_mossy_wall_state" = "securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_mossy_wall_state)"

echo "PASS-mossy-wall: a placed vanilla mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mossy_cobblestone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 32. THE SIX-PROPERTY MOSSY STONE-BRICK WALL PAIR: the jar's blockstate is the
# same nine-way multipart over `up` and the four sides' low/tall values, and its
# four leaf meshes parent to the already-carried wall template chain. 26.3's
# mossy stone-brick wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus
# `up` and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=mossy-stone-brick inverts `north`.
say "phase 32: the six-property mossy stone-brick wall pair copies east, north, south, up, waterlogged and west"
CURX=$(ctl state | jq -r '.player.position[0] | floor')
CURZ=$(ctl state | jq -r '.player.position[2] | floor')
SWALL_X=$((CURX+24)); SWALL_Y=101; SWALL_Z=$((CURZ+24))
ctl command "setblock $((SWALL_X+1)) $SWALL_Y $SWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $SWALL_X $SWALL_Y $((SWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $SWALL_X $SWALL_Y $((SWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $SWALL_X $((SWALL_Y+1)) $SWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $SWALL_X $SWALL_Y $SWALL_Z minecraft:mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((SWALL_X-2)) $((SWALL_Y-1)) $SWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((SWALL_X-1)) $((SWALL_Y-2)) $((SWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy stone-brick wall before: $(block_name "$SWALL_X" "$SWALL_Y" "$SWALL_Z") / $(block_state "$SWALL_X" "$SWALL_Y" "$SWALL_Z")"
[ "$(block_name "$SWALL_X" "$SWALL_Y" "$SWALL_Z")" = minecraft:mossy_stone_brick_wall ] \
    || fail "the game refused the vanilla mossy stone-brick wall: $(block_state "$SWALL_X" "$SWALL_Y" "$SWALL_Z")"
ctl tp "$((SWALL_X-1)).5" "$((SWALL_Y+1))" "$((SWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$SWALL_X" "$SWALL_Y" "$SWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy stone-brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$SWALL_X" "$SWALL_Y" "$SWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla mossy stone-brick wall: $reply"
ctl wait 6
converted_stone_brick_wall_id=$(block_name "$SWALL_X" "$SWALL_Y" "$SWALL_Z")
converted_stone_brick_wall_state=$(block_state "$SWALL_X" "$SWALL_Y" "$SWALL_Z")
echo "mossy stone-brick wall after the reinforcer: $converted_stone_brick_wall_id / $converted_stone_brick_wall_state"
if [ "$SELFTEST" = mossy-stone-brick ]; then
    [ "$converted_stone_brick_wall_state" = "securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_stone_brick_wall_state)"
fi
[ "$converted_stone_brick_wall_id" = securitycraft:reinforced_mossy_stone_brick_wall ] \
    || fail "the mossy stone-brick wall did not convert to the reinforced counterpart ($converted_stone_brick_wall_id)"
[ "$converted_stone_brick_wall_state" = "securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_stone_brick_wall_state)"

echo "PASS-mossy-stone-brick-wall: a placed vanilla mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mossy_stone_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 33. THE SIX-PROPERTY STONE-BRICK WALL PAIR: the un-mossy sibling of phase 32.
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the already-carried
# wall template chain (texture `minecraft:block/stone_bricks`). 26.3's
# stone-brick wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus
# `up` and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=stone-brick-wall inverts `north`.
say "phase 33: the six-property stone-brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 32's cell: recomputing +24 from the player's phase-32 vantage
# drifted to (112,101,102), where the tp/interact missed by 34 blocks in the
# first leg (kept as e2e-11cd443-stone-brick-wall-flake33.log) — a harness
# placement flake, not a conversion result. The same solid-neighbour rig is
# re-set below, so reusing the proven cell changes only the coordinates.
BWALL_X=$SWALL_X; BWALL_Y=$SWALL_Y; BWALL_Z=$SWALL_Z
ctl command "setblock $((BWALL_X+1)) $BWALL_Y $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $((BWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $((BWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $((BWALL_Y+1)) $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $BWALL_Z minecraft:stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((BWALL_X-2)) $((BWALL_Y-1)) $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((BWALL_X-1)) $((BWALL_Y-2)) $((BWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla stone-brick wall before: $(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z") / $(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")"
[ "$(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z")" = minecraft:stone_brick_wall ] \
    || fail "the game refused the vanilla stone-brick wall: $(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")"
ctl tp "$((BWALL_X-1)).5" "$((BWALL_Y+1))" "$((BWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BWALL_X" "$BWALL_Y" "$BWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the stone-brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$BWALL_X" "$BWALL_Y" "$BWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla stone-brick wall: $reply"
ctl wait 6
converted_brick_wall_id=$(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z")
converted_brick_wall_state=$(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")
echo "stone-brick wall after the reinforcer: $converted_brick_wall_id / $converted_brick_wall_state"
if [ "$SELFTEST" = stone-brick-wall ]; then
    [ "$converted_brick_wall_state" = "securitycraft:reinforced_stone_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_brick_wall_state)"
fi
[ "$converted_brick_wall_id" = securitycraft:reinforced_stone_brick_wall ] \
    || fail "the stone-brick wall did not convert to the reinforced counterpart ($converted_brick_wall_id)"
[ "$converted_brick_wall_state" = "securitycraft:reinforced_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_brick_wall_state)"

echo "PASS-stone-brick-wall: a placed vanilla stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_stone_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 34. THE SIX-PROPERTY END STONE-BRICK WALL PAIR: the end sibling of phase 33.
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the already-carried
# wall template chain (texture `minecraft:block/end_stone_bricks`). 26.3's
# end stone-brick wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus
# `up` and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=end-stone-brick-wall inverts `north`.
say "phase 34: the six-property end stone-brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 33's proven cell (see the phase-33 flake note): recomputing from
# the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
EWALL_X=$BWALL_X; EWALL_Y=$BWALL_Y; EWALL_Z=$BWALL_Z
ctl command "setblock $((EWALL_X+1)) $EWALL_Y $EWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $EWALL_X $EWALL_Y $((EWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $EWALL_X $EWALL_Y $((EWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $EWALL_X $((EWALL_Y+1)) $EWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $EWALL_X $EWALL_Y $EWALL_Z minecraft:end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((EWALL_X-2)) $((EWALL_Y-1)) $EWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((EWALL_X-1)) $((EWALL_Y-2)) $((EWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla end stone-brick wall before: $(block_name "$EWALL_X" "$EWALL_Y" "$EWALL_Z") / $(block_state "$EWALL_X" "$EWALL_Y" "$EWALL_Z")"
[ "$(block_name "$EWALL_X" "$EWALL_Y" "$EWALL_Z")" = minecraft:end_stone_brick_wall ] \
    || fail "the game refused the vanilla end stone-brick wall: $(block_state "$EWALL_X" "$EWALL_Y" "$EWALL_Z")"
ctl tp "$((EWALL_X-1)).5" "$((EWALL_Y+1))" "$((EWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$EWALL_X" "$EWALL_Y" "$EWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the end stone-brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$EWALL_X" "$EWALL_Y" "$EWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla end stone-brick wall: $reply"
ctl wait 6
converted_end_wall_id=$(block_name "$EWALL_X" "$EWALL_Y" "$EWALL_Z")
converted_end_wall_state=$(block_state "$EWALL_X" "$EWALL_Y" "$EWALL_Z")
echo "end stone-brick wall after the reinforcer: $converted_end_wall_id / $converted_end_wall_state"
if [ "$SELFTEST" = end-stone-brick-wall ]; then
    [ "$converted_end_wall_state" = "securitycraft:reinforced_end_stone_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_end_wall_state)"
fi
[ "$converted_end_wall_id" = securitycraft:reinforced_end_stone_brick_wall ] \
    || fail "the end stone-brick wall did not convert to the reinforced counterpart ($converted_end_wall_id)"
[ "$converted_end_wall_state" = "securitycraft:reinforced_end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_end_wall_state)"

echo "PASS-end-stone-brick-wall: a placed vanilla end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_end_stone_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 35. THE SIX-PROPERTY ANDESITE WALL PAIR: the first remaining jar wall after
# phase 34. The jar's blockstate is the same nine-way multipart over `up` and
# the four sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/andesite`).
# 26.3's andesite wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus
# `up` and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=andesite-wall inverts `north`.
say "phase 35: the six-property andesite wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 34's proven cell (see the phase-33 flake note): recomputing from
# the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
AWALL_X=$EWALL_X; AWALL_Y=$EWALL_Y; AWALL_Z=$EWALL_Z
ctl command "setblock $((AWALL_X+1)) $AWALL_Y $AWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $AWALL_X $AWALL_Y $((AWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $AWALL_X $AWALL_Y $((AWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $AWALL_X $((AWALL_Y+1)) $AWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $AWALL_X $AWALL_Y $AWALL_Z minecraft:andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((AWALL_X-2)) $((AWALL_Y-1)) $AWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((AWALL_X-1)) $((AWALL_Y-2)) $((AWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla andesite wall before: $(block_name "$AWALL_X" "$AWALL_Y" "$AWALL_Z") / $(block_state "$AWALL_X" "$AWALL_Y" "$AWALL_Z")"
[ "$(block_name "$AWALL_X" "$AWALL_Y" "$AWALL_Z")" = minecraft:andesite_wall ] \
    || fail "the game refused the vanilla andesite wall: $(block_state "$AWALL_X" "$AWALL_Y" "$AWALL_Z")"
ctl tp "$((AWALL_X-1)).5" "$((AWALL_Y+1))" "$((AWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$AWALL_X" "$AWALL_Y" "$AWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the andesite wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$AWALL_X" "$AWALL_Y" "$AWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla andesite wall: $reply"
ctl wait 6
converted_andesite_wall_id=$(block_name "$AWALL_X" "$AWALL_Y" "$AWALL_Z")
converted_andesite_wall_state=$(block_state "$AWALL_X" "$AWALL_Y" "$AWALL_Z")
echo "andesite wall after the reinforcer: $converted_andesite_wall_id / $converted_andesite_wall_state"
if [ "$SELFTEST" = andesite-wall ]; then
    [ "$converted_andesite_wall_state" = "securitycraft:reinforced_andesite_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_andesite_wall_state)"
fi
[ "$converted_andesite_wall_id" = securitycraft:reinforced_andesite_wall ] \
    || fail "the andesite wall did not convert to the reinforced counterpart ($converted_andesite_wall_id)"
[ "$converted_andesite_wall_state" = "securitycraft:reinforced_andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_andesite_wall_state)"

echo "PASS-andesite-wall: a placed vanilla andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_andesite_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 36. THE SIX-PROPERTY BLACKSTONE WALL PAIR: the next remaining jar wall after
# phase 35 (the jar's wall ids walk alphabetically: andesite, blackstone,
# brick, ...). The jar's blockstate is the same nine-way multipart over `up`
# and the four sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/blackstone`).
# 26.3's blackstone wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus
# `up` and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=blackstone-wall inverts `north`.
say "phase 36: the six-property blackstone wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 35's proven cell (see the phase-33 flake note): recomputing from
# the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
BWALL_X=$AWALL_X; BWALL_Y=$AWALL_Y; BWALL_Z=$AWALL_Z
ctl command "setblock $((BWALL_X+1)) $BWALL_Y $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $((BWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $((BWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $((BWALL_Y+1)) $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BWALL_X $BWALL_Y $BWALL_Z minecraft:blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((BWALL_X-2)) $((BWALL_Y-1)) $BWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((BWALL_X-1)) $((BWALL_Y-2)) $((BWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla blackstone wall before: $(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z") / $(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")"
[ "$(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z")" = minecraft:blackstone_wall ] \
    || fail "the game refused the vanilla blackstone wall: $(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")"
ctl tp "$((BWALL_X-1)).5" "$((BWALL_Y+1))" "$((BWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BWALL_X" "$BWALL_Y" "$BWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the blackstone wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$BWALL_X" "$BWALL_Y" "$BWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla blackstone wall: $reply"
ctl wait 6
converted_blackstone_wall_id=$(block_name "$BWALL_X" "$BWALL_Y" "$BWALL_Z")
converted_blackstone_wall_state=$(block_state "$BWALL_X" "$BWALL_Y" "$BWALL_Z")
echo "blackstone wall after the reinforcer: $converted_blackstone_wall_id / $converted_blackstone_wall_state"
if [ "$SELFTEST" = blackstone-wall ]; then
    [ "$converted_blackstone_wall_state" = "securitycraft:reinforced_blackstone_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_blackstone_wall_state)"
fi
[ "$converted_blackstone_wall_id" = securitycraft:reinforced_blackstone_wall ] \
    || fail "the blackstone wall did not convert to the reinforced counterpart ($converted_blackstone_wall_id)"
[ "$converted_blackstone_wall_state" = "securitycraft:reinforced_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_blackstone_wall_state)"

echo "PASS-blackstone-wall: a placed vanilla blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_blackstone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 37. THE SIX-PROPERTY BRICK WALL PAIR: the next remaining jar wall after
# phase 36 (the jar's wall ids walk alphabetically: andesite, blackstone,
# brick, cobbled deepslate, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/bricks`). 26.3's brick wall declares the same six
# properties (324 states): east/north/south/west are three-valued
# (`low`/`none`/`tall`), plus `up` and `waterlogged`. All six are copied.
# The rig mirrors phase 30's solid same-height neighbours with the west
# side open for a clickable face. SELFTEST=brick-wall inverts `north`.
say "phase 37: the six-property brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 36's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
BRICKWALL_X=$BWALL_X; BRICKWALL_Y=$BWALL_Y; BRICKWALL_Z=$BWALL_Z
ctl command "setblock $((BRICKWALL_X+1)) $BRICKWALL_Y $BRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BRICKWALL_X $BRICKWALL_Y $((BRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $BRICKWALL_X $BRICKWALL_Y $((BRICKWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $BRICKWALL_X $((BRICKWALL_Y+1)) $BRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $BRICKWALL_X $BRICKWALL_Y $BRICKWALL_Z minecraft:brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((BRICKWALL_X-2)) $((BRICKWALL_Y-1)) $BRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((BRICKWALL_X-1)) $((BRICKWALL_Y-2)) $((BRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla brick wall before: $(block_name "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z") / $(block_state "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z")"
[ "$(block_name "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z")" = minecraft:brick_wall ] \
    || fail "the game refused the vanilla brick wall: $(block_state "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z")"
ctl tp "$((BRICKWALL_X-1)).5" "$((BRICKWALL_Y+1))" "$((BRICKWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla brick wall: $reply"
ctl wait 6
converted_brick_wall_id=$(block_name "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z")
converted_brick_wall_state=$(block_state "$BRICKWALL_X" "$BRICKWALL_Y" "$BRICKWALL_Z")
echo "brick wall after the reinforcer: $converted_brick_wall_id / $converted_brick_wall_state"
if [ "$SELFTEST" = brick-wall ]; then
    [ "$converted_brick_wall_state" = "securitycraft:reinforced_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_brick_wall_state)"
fi
[ "$converted_brick_wall_id" = securitycraft:reinforced_brick_wall ] \
    || fail "the brick wall did not convert to the reinforced counterpart ($converted_brick_wall_id)"
[ "$converted_brick_wall_state" = "securitycraft:reinforced_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_brick_wall_state)"

echo "PASS-brick-wall: a placed vanilla brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 38. THE SIX-PROPERTY COBBLED DEEPSLATE WALL PAIR: the next remaining jar
# wall after phase 37 (the jar's wall ids walk alphabetically: andesite,
# blackstone, brick, cobbled deepslate, cobblestone, ...). The jar's
# blockstate is the same nine-way multipart over `up` and the four sides'
# low/tall values, and its four leaf meshes parent to the already-carried
# wall template chain (texture `minecraft:block/cobbled_deepslate`).
# 26.3's cobbled deepslate wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 30's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=cobbled-deepslate-wall inverts `north`.
say "phase 38: the six-property cobbled deepslate wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 37's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
CDWALL_X=$BRICKWALL_X; CDWALL_Y=$BRICKWALL_Y; CDWALL_Z=$BRICKWALL_Z
ctl command "setblock $((CDWALL_X+1)) $CDWALL_Y $CDWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $CDWALL_X $CDWALL_Y $((CDWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $CDWALL_X $CDWALL_Y $((CDWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $CDWALL_X $((CDWALL_Y+1)) $CDWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $CDWALL_X $CDWALL_Y $CDWALL_Z minecraft:cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((CDWALL_X-2)) $((CDWALL_Y-1)) $CDWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((CDWALL_X-1)) $((CDWALL_Y-2)) $((CDWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cobbled deepslate wall before: $(block_name "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z") / $(block_state "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z")"
[ "$(block_name "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z")" = minecraft:cobbled_deepslate_wall ] \
    || fail "the game refused the vanilla cobbled deepslate wall: $(block_state "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z")"
ctl tp "$((CDWALL_X-1)).5" "$((CDWALL_Y+1))" "$((CDWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cobbled deepslate wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla cobbled deepslate wall: $reply"
ctl wait 6
converted_cobbled_deepslate_id=$(block_name "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z")
converted_cobbled_deepslate_state=$(block_state "$CDWALL_X" "$CDWALL_Y" "$CDWALL_Z")
echo "cobbled deepslate wall after the reinforcer: $converted_cobbled_deepslate_id / $converted_cobbled_deepslate_state"
if [ "$SELFTEST" = cobbled-deepslate-wall ]; then
    [ "$converted_cobbled_deepslate_state" = "securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_cobbled_deepslate_state)"
fi
[ "$converted_cobbled_deepslate_id" = securitycraft:reinforced_cobbled_deepslate_wall ] \
    || fail "the cobbled deepslate wall did not convert to the reinforced counterpart ($converted_cobbled_deepslate_id)"
[ "$converted_cobbled_deepslate_state" = "securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_cobbled_deepslate_state)"

echo "PASS-cobbled-deepslate-wall: a placed vanilla cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_cobbled_deepslate_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 39. THE SIX-PROPERTY DEEPSLATE BRICK WALL PAIR: the next remaining jar
# wall after phase 38 (the jar's wall ids walk alphabetically: andesite,
# blackstone, brick, cobbled deepslate, cobblestone, deepslate brick, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture
# `minecraft:block/deepslate_bricks`). 26.3's deepslate brick wall declares
# the same six properties (324 states): east/north/south/west are
# three-valued (`low`/`none`/`tall`), plus `up` and `waterlogged`. All six
# are copied. The rig mirrors phase 30's solid same-height neighbours with
# the west side open for a clickable face. SELFTEST=deepslate-brick-wall
# inverts `north`.
say "phase 39: the six-property deepslate brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 38's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
DBWALL_X=$CDWALL_X; DBWALL_Y=$CDWALL_Y; DBWALL_Z=$CDWALL_Z
ctl command "setblock $((DBWALL_X+1)) $DBWALL_Y $DBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DBWALL_X $DBWALL_Y $((DBWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $DBWALL_X $DBWALL_Y $((DBWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $DBWALL_X $((DBWALL_Y+1)) $DBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DBWALL_X $DBWALL_Y $DBWALL_Z minecraft:deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((DBWALL_X-2)) $((DBWALL_Y-1)) $DBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((DBWALL_X-1)) $((DBWALL_Y-2)) $((DBWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate brick wall before: $(block_name "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z") / $(block_state "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z")"
[ "$(block_name "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z")" = minecraft:deepslate_brick_wall ] \
    || fail "the game refused the vanilla deepslate brick wall: $(block_state "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z")"
ctl tp "$((DBWALL_X-1)).5" "$((DBWALL_Y+1))" "$((DBWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla deepslate brick wall: $reply"
ctl wait 6
converted_deepslate_brick_id=$(block_name "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z")
converted_deepslate_brick_state=$(block_state "$DBWALL_X" "$DBWALL_Y" "$DBWALL_Z")
echo "deepslate brick wall after the reinforcer: $converted_deepslate_brick_id / $converted_deepslate_brick_state"
if [ "$SELFTEST" = deepslate-brick-wall ]; then
    [ "$converted_deepslate_brick_state" = "securitycraft:reinforced_deepslate_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_deepslate_brick_state)"
fi
[ "$converted_deepslate_brick_id" = securitycraft:reinforced_deepslate_brick_wall ] \
    || fail "the deepslate brick wall did not convert to the reinforced counterpart ($converted_deepslate_brick_id)"
[ "$converted_deepslate_brick_state" = "securitycraft:reinforced_deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_deepslate_brick_state)"

echo "PASS-deepslate-brick-wall: a placed vanilla deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_deepslate_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 40. THE SIX-PROPERTY DEEPSLATE TILE WALL PAIR: the next remaining jar
# wall after phase 39 (the jar's wall ids walk alphabetically: andesite,
# blackstone, brick, cobbled deepslate, cobblestone, deepslate brick,
# deepslate tile, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture
# `minecraft:block/deepslate_tiles`). 26.3's deepslate tile wall declares
# the same six properties (324 states): east/north/south/west are
# three-valued (`low`/`none`/`tall`), plus `up` and `waterlogged`. All six
# are copied. The rig mirrors phase 30's solid same-height neighbours with
# the west side open for a clickable face. SELFTEST=deepslate-tile-wall
# inverts `north`.
say "phase 40: the six-property deepslate tile wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 39's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
DTWALL_X=$DBWALL_X; DTWALL_Y=$DBWALL_Y; DTWALL_Z=$DBWALL_Z
ctl command "setblock $((DTWALL_X+1)) $DTWALL_Y $DTWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DTWALL_X $DTWALL_Y $((DTWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $DTWALL_X $DTWALL_Y $((DTWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $DTWALL_X $((DTWALL_Y+1)) $DTWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DTWALL_X $DTWALL_Y $DTWALL_Z minecraft:deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((DTWALL_X-2)) $((DTWALL_Y-1)) $DTWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((DTWALL_X-1)) $((DTWALL_Y-2)) $((DTWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate tile wall before: $(block_name "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z") / $(block_state "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z")"
[ "$(block_name "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z")" = minecraft:deepslate_tile_wall ] \
    || fail "the game refused the vanilla deepslate tile wall: $(block_state "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z")"
ctl tp "$((DTWALL_X-1)).5" "$((DTWALL_Y+1))" "$((DTWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate tile wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla deepslate tile wall: $reply"
ctl wait 6
converted_deepslate_tile_id=$(block_name "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z")
converted_deepslate_tile_state=$(block_state "$DTWALL_X" "$DTWALL_Y" "$DTWALL_Z")
echo "deepslate tile wall after the reinforcer: $converted_deepslate_tile_id / $converted_deepslate_tile_state"
if [ "$SELFTEST" = deepslate-tile-wall ]; then
    [ "$converted_deepslate_tile_state" = "securitycraft:reinforced_deepslate_tile_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_deepslate_tile_state)"
fi
[ "$converted_deepslate_tile_id" = securitycraft:reinforced_deepslate_tile_wall ] \
    || fail "the deepslate tile wall did not convert to the reinforced counterpart ($converted_deepslate_tile_id)"
[ "$converted_deepslate_tile_state" = "securitycraft:reinforced_deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_deepslate_tile_state)"

echo "PASS-deepslate-tile-wall: a placed vanilla deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_deepslate_tile_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 41. THE SIX-PROPERTY DIORITE WALL PAIR: the next remaining jar wall after
# phase 40 (the jar's wall ids walk alphabetically: ..., deepslate tile,
# diorite, end stone-brick (carried, phase 34), granite, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/diorite`).
# 26.3's diorite wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus `up`
# and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=diorite-wall inverts `north`.
say "phase 41: the six-property diorite wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 40's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
DWALL_X=$DTWALL_X; DWALL_Y=$DTWALL_Y; DWALL_Z=$DTWALL_Z
ctl command "setblock $((DWALL_X+1)) $DWALL_Y $DWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DWALL_X $DWALL_Y $((DWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $DWALL_X $DWALL_Y $((DWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $DWALL_X $((DWALL_Y+1)) $DWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $DWALL_X $DWALL_Y $DWALL_Z minecraft:diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((DWALL_X-2)) $((DWALL_Y-1)) $DWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((DWALL_X-1)) $((DWALL_Y-2)) $((DWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla diorite wall before: $(block_name "$DWALL_X" "$DWALL_Y" "$DWALL_Z") / $(block_state "$DWALL_X" "$DWALL_Y" "$DWALL_Z")"
[ "$(block_name "$DWALL_X" "$DWALL_Y" "$DWALL_Z")" = minecraft:diorite_wall ] \
    || fail "the game refused the vanilla diorite wall: $(block_state "$DWALL_X" "$DWALL_Y" "$DWALL_Z")"
ctl tp "$((DWALL_X-1)).5" "$((DWALL_Y+1))" "$((DWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DWALL_X" "$DWALL_Y" "$DWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the diorite wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$DWALL_X" "$DWALL_Y" "$DWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla diorite wall: $reply"
ctl wait 6
converted_diorite_id=$(block_name "$DWALL_X" "$DWALL_Y" "$DWALL_Z")
converted_diorite_state=$(block_state "$DWALL_X" "$DWALL_Y" "$DWALL_Z")
echo "diorite wall after the reinforcer: $converted_diorite_id / $converted_diorite_state"
if [ "$SELFTEST" = diorite-wall ]; then
    [ "$converted_diorite_state" = "securitycraft:reinforced_diorite_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_diorite_state)"
fi
[ "$converted_diorite_id" = securitycraft:reinforced_diorite_wall ] \
    || fail "the diorite wall did not convert to the reinforced counterpart ($converted_diorite_id)"
[ "$converted_diorite_state" = "securitycraft:reinforced_diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_diorite_state)"

echo "PASS-diorite-wall: a placed vanilla diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_diorite_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 42. THE SIX-PROPERTY GRANITE WALL PAIR: the next remaining jar wall after
# phase 41 (the jar's wall ids walk alphabetically: ..., diorite,
# end stone-brick (carried, phase 34), granite, mossy cobblestone
# (carried, phase 31), mud brick, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/granite`).
# 26.3's granite wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus `up`
# and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=granite-wall inverts `north`.
say "phase 42: the six-property granite wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 41's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
GWALL_X=$DWALL_X; GWALL_Y=$DWALL_Y; GWALL_Z=$DWALL_Z
ctl command "setblock $((GWALL_X+1)) $GWALL_Y $GWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $GWALL_X $GWALL_Y $((GWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $GWALL_X $GWALL_Y $((GWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $GWALL_X $((GWALL_Y+1)) $GWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $GWALL_X $GWALL_Y $GWALL_Z minecraft:granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((GWALL_X-2)) $((GWALL_Y-1)) $GWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((GWALL_X-1)) $((GWALL_Y-2)) $((GWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla granite wall before: $(block_name "$GWALL_X" "$GWALL_Y" "$GWALL_Z") / $(block_state "$GWALL_X" "$GWALL_Y" "$GWALL_Z")"
[ "$(block_name "$GWALL_X" "$GWALL_Y" "$GWALL_Z")" = minecraft:granite_wall ] \
    || fail "the game refused the vanilla granite wall: $(block_state "$GWALL_X" "$GWALL_Y" "$GWALL_Z")"
ctl tp "$((GWALL_X-1)).5" "$((GWALL_Y+1))" "$((GWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$GWALL_X" "$GWALL_Y" "$GWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the granite wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$GWALL_X" "$GWALL_Y" "$GWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla granite wall: $reply"
ctl wait 6
converted_granite_id=$(block_name "$GWALL_X" "$GWALL_Y" "$GWALL_Z")
converted_granite_state=$(block_state "$GWALL_X" "$GWALL_Y" "$GWALL_Z")
echo "granite wall after the reinforcer: $converted_granite_id / $converted_granite_state"
if [ "$SELFTEST" = granite-wall ]; then
    [ "$converted_granite_state" = "securitycraft:reinforced_granite_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_granite_state)"
fi
[ "$converted_granite_id" = securitycraft:reinforced_granite_wall ] \
    || fail "the granite wall did not convert to the reinforced counterpart ($converted_granite_id)"
[ "$converted_granite_state" = "securitycraft:reinforced_granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_granite_state)"

echo "PASS-granite-wall: a placed vanilla granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_granite_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 43. THE SIX-PROPERTY MUD BRICK WALL PAIR: the next remaining jar wall after
# phase 42 (the jar's wall ids walk in lang order: ..., granite (carried,
# phase 42), mossy cobblestone (carried, phase 31), mossy stone-brick
# (carried, phase 32), mud brick, nether brick, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/mud_bricks`).
# 26.3's mud_brick_wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus `up`
# and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=mud-brick-wall inverts `north`.
say "phase 43: the six-property mud brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 42's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
MBWALL_X=$GWALL_X; MBWALL_Y=$GWALL_Y; MBWALL_Z=$GWALL_Z
ctl command "setblock $((MBWALL_X+1)) $MBWALL_Y $MBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $MBWALL_X $MBWALL_Y $((MBWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $MBWALL_X $MBWALL_Y $((MBWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $MBWALL_X $((MBWALL_Y+1)) $MBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $MBWALL_X $MBWALL_Y $MBWALL_Z minecraft:mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((MBWALL_X-2)) $((MBWALL_Y-1)) $MBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((MBWALL_X-1)) $((MBWALL_Y-2)) $((MBWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mud brick wall before: $(block_name "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z") / $(block_state "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z")"
[ "$(block_name "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z")" = minecraft:mud_brick_wall ] \
    || fail "the game refused the vanilla mud brick wall: $(block_state "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z")"
ctl tp "$((MBWALL_X-1)).5" "$((MBWALL_Y+1))" "$((MBWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mud brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla mud brick wall: $reply"
ctl wait 6
converted_mud_brick_id=$(block_name "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z")
converted_mud_brick_state=$(block_state "$MBWALL_X" "$MBWALL_Y" "$MBWALL_Z")
echo "mud brick wall after the reinforcer: $converted_mud_brick_id / $converted_mud_brick_state"
if [ "$SELFTEST" = mud-brick-wall ]; then
    [ "$converted_mud_brick_state" = "securitycraft:reinforced_mud_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_mud_brick_state)"
fi
[ "$converted_mud_brick_id" = securitycraft:reinforced_mud_brick_wall ] \
    || fail "the mud brick wall did not convert to the reinforced counterpart ($converted_mud_brick_id)"
[ "$converted_mud_brick_state" = "securitycraft:reinforced_mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_mud_brick_state)"

echo "PASS-mud-brick-wall: a placed vanilla mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_mud_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 44. THE SIX-PROPERTY NETHER BRICK WALL PAIR: the next remaining jar wall
# after phase 43 (the jar's wall ids walk in lang order: ..., mud brick
# (carried, phase 43), nether brick, polished blackstone brick, ...).
# The jar's blockstate is the same nine-way multipart over `up` and the four
# sides' low/tall values, and its four leaf meshes parent to the
# already-carried wall template chain (texture `minecraft:block/nether_bricks`).
# 26.3's nether_brick_wall declares the same six properties (324 states):
# east/north/south/west are three-valued (`low`/`none`/`tall`), plus `up`
# and `waterlogged`. All six are copied. The rig mirrors phase 30's solid
# same-height neighbours with the west side open for a clickable face.
# SELFTEST=nether-brick-wall inverts `north`.
say "phase 44: the six-property nether brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 43's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
NBWALL_X=$MBWALL_X; NBWALL_Y=$MBWALL_Y; NBWALL_Z=$MBWALL_Z
ctl command "setblock $((NBWALL_X+1)) $NBWALL_Y $NBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $NBWALL_X $NBWALL_Y $((NBWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $NBWALL_X $NBWALL_Y $((NBWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $NBWALL_X $((NBWALL_Y+1)) $NBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $NBWALL_X $NBWALL_Y $NBWALL_Z minecraft:nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((NBWALL_X-2)) $((NBWALL_Y-1)) $NBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((NBWALL_X-1)) $((NBWALL_Y-2)) $((NBWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla nether brick wall before: $(block_name "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z") / $(block_state "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z")"
[ "$(block_name "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z")" = minecraft:nether_brick_wall ] \
    || fail "the game refused the vanilla nether brick wall: $(block_state "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z")"
ctl tp "$((NBWALL_X-1)).5" "$((NBWALL_Y+1))" "$((NBWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the nether brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla nether brick wall: $reply"
ctl wait 6
converted_nether_brick_id=$(block_name "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z")
converted_nether_brick_state=$(block_state "$NBWALL_X" "$NBWALL_Y" "$NBWALL_Z")
echo "nether brick wall after the reinforcer: $converted_nether_brick_id / $converted_nether_brick_state"
if [ "$SELFTEST" = nether-brick-wall ]; then
    [ "$converted_nether_brick_state" = "securitycraft:reinforced_nether_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_nether_brick_state)"
fi
[ "$converted_nether_brick_id" = securitycraft:reinforced_nether_brick_wall ] \
    || fail "the nether brick wall did not convert to the reinforced counterpart ($converted_nether_brick_id)"
[ "$converted_nether_brick_state" = "securitycraft:reinforced_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_nether_brick_state)"

echo "PASS-nether-brick-wall: a placed vanilla nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_nether_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 45. THE SIX-PROPERTY POLISHED BLACKSTONE BRICK WALL PAIR: the next
# remaining jar wall after phase 44 (the jar's wall ids walk in lang order:
# ..., nether brick (carried, phase 44), polished blackstone brick,
# polished blackstone, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/polished_blackstone_bricks`). 26.3's
# polished_blackstone_brick_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 44's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=polished-blackstone-brick-wall inverts `north`.
say "phase 45: the six-property polished blackstone brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 44's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
PBWALL_X=$NBWALL_X; PBWALL_Y=$NBWALL_Y; PBWALL_Z=$NBWALL_Z
ctl command "setblock $((PBWALL_X+1)) $PBWALL_Y $PBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PBWALL_X $PBWALL_Y $((PBWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $PBWALL_X $PBWALL_Y $((PBWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $PBWALL_X $((PBWALL_Y+1)) $PBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PBWALL_X $PBWALL_Y $PBWALL_Z minecraft:polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((PBWALL_X-2)) $((PBWALL_Y-1)) $PBWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((PBWALL_X-1)) $((PBWALL_Y-2)) $((PBWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone brick wall before: $(block_name "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z") / $(block_state "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z")"
[ "$(block_name "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z")" = minecraft:polished_blackstone_brick_wall ] \
    || fail "the game refused the vanilla polished blackstone brick wall: $(block_state "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z")"
ctl tp "$((PBWALL_X-1)).5" "$((PBWALL_Y+1))" "$((PBWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished blackstone brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone brick wall: $reply"
ctl wait 6
converted_polished_blackstone_brick_id=$(block_name "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z")
converted_polished_blackstone_brick_state=$(block_state "$PBWALL_X" "$PBWALL_Y" "$PBWALL_Z")
echo "polished blackstone brick wall after the reinforcer: $converted_polished_blackstone_brick_id / $converted_polished_blackstone_brick_state"
if [ "$SELFTEST" = polished-blackstone-brick-wall ]; then
    [ "$converted_polished_blackstone_brick_state" = "securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_polished_blackstone_brick_state)"
fi
[ "$converted_polished_blackstone_brick_id" = securitycraft:reinforced_polished_blackstone_brick_wall ] \
    || fail "the polished blackstone brick wall did not convert to the reinforced counterpart ($converted_polished_blackstone_brick_id)"
[ "$converted_polished_blackstone_brick_state" = "securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_polished_blackstone_brick_state)"

echo "PASS-polished-blackstone-brick-wall: a placed vanilla polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_blackstone_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 46. THE SIX-PROPERTY POLISHED BLACKSTONE WALL PAIR: the next
# remaining jar wall after phase 45 (the jar's wall ids walk in lang order:
# ..., polished blackstone brick (carried, phase 45), polished blackstone,
# polished deepslate, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/polished_blackstone`). 26.3's
# polished_blackstone_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 45's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=polished-blackstone-wall inverts `north`.
say "phase 46: the six-property polished blackstone wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 45's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
POLWALL_X=$PBWALL_X; POLWALL_Y=$PBWALL_Y; POLWALL_Z=$PBWALL_Z
ctl command "setblock $((POLWALL_X+1)) $POLWALL_Y $POLWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $POLWALL_X $POLWALL_Y $((POLWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $POLWALL_X $POLWALL_Y $((POLWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $POLWALL_X $((POLWALL_Y+1)) $POLWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $POLWALL_X $POLWALL_Y $POLWALL_Z minecraft:polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((POLWALL_X-2)) $((POLWALL_Y-1)) $POLWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLWALL_X-1)) $((POLWALL_Y-2)) $((POLWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone wall before: $(block_name "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z") / $(block_state "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z")"
[ "$(block_name "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z")" = minecraft:polished_blackstone_wall ] \
    || fail "the game refused the vanilla polished blackstone wall: $(block_state "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z")"
ctl tp "$((POLWALL_X-1)).5" "$((POLWALL_Y+1))" "$((POLWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished blackstone wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone wall: $reply"
ctl wait 6
converted_polished_blackstone_id=$(block_name "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z")
converted_polished_blackstone_state=$(block_state "$POLWALL_X" "$POLWALL_Y" "$POLWALL_Z")
echo "polished blackstone wall after the reinforcer: $converted_polished_blackstone_id / $converted_polished_blackstone_state"
if [ "$SELFTEST" = polished-blackstone-wall ]; then
    [ "$converted_polished_blackstone_state" = "securitycraft:reinforced_polished_blackstone_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_polished_blackstone_state)"
fi
[ "$converted_polished_blackstone_id" = securitycraft:reinforced_polished_blackstone_wall ] \
    || fail "the polished blackstone wall did not convert to the reinforced counterpart ($converted_polished_blackstone_id)"
[ "$converted_polished_blackstone_state" = "securitycraft:reinforced_polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_polished_blackstone_state)"

echo "PASS-polished-blackstone-wall: a placed vanilla polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_blackstone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 47. THE SIX-PROPERTY POLISHED DEEPSLATE WALL PAIR: the next
# remaining jar wall after phase 46 (the jar's wall ids walk in lang order:
# ..., polished blackstone (carried, phase 46), polished deepslate,
# polished tuff, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/polished_deepslate`). 26.3's
# polished_deepslate_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 46's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=polished-deepslate-wall inverts `north`.
say "phase 47: the six-property polished deepslate wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 46's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
PDEEPWALL_X=$POLWALL_X; PDEEPWALL_Y=$POLWALL_Y; PDEEPWALL_Z=$POLWALL_Z
ctl command "setblock $((PDEEPWALL_X+1)) $PDEEPWALL_Y $PDEEPWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PDEEPWALL_X $PDEEPWALL_Y $((PDEEPWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $PDEEPWALL_X $PDEEPWALL_Y $((PDEEPWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $PDEEPWALL_X $((PDEEPWALL_Y+1)) $PDEEPWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PDEEPWALL_X $PDEEPWALL_Y $PDEEPWALL_Z minecraft:polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((PDEEPWALL_X-2)) $((PDEEPWALL_Y-1)) $PDEEPWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((PDEEPWALL_X-1)) $((PDEEPWALL_Y-2)) $((PDEEPWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished deepslate wall before: $(block_name "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z") / $(block_state "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z")"
[ "$(block_name "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z")" = minecraft:polished_deepslate_wall ] \
    || fail "the game refused the vanilla polished deepslate wall: $(block_state "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z")"
ctl tp "$((PDEEPWALL_X-1)).5" "$((PDEEPWALL_Y+1))" "$((PDEEPWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished deepslate wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished deepslate wall: $reply"
ctl wait 6
converted_polished_deepslate_id=$(block_name "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z")
converted_polished_deepslate_state=$(block_state "$PDEEPWALL_X" "$PDEEPWALL_Y" "$PDEEPWALL_Z")
echo "polished deepslate wall after the reinforcer: $converted_polished_deepslate_id / $converted_polished_deepslate_state"
if [ "$SELFTEST" = polished-deepslate-wall ]; then
    [ "$converted_polished_deepslate_state" = "securitycraft:reinforced_polished_deepslate_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_polished_deepslate_state)"
fi
[ "$converted_polished_deepslate_id" = securitycraft:reinforced_polished_deepslate_wall ] \
    || fail "the polished deepslate wall did not convert to the reinforced counterpart ($converted_polished_deepslate_id)"
[ "$converted_polished_deepslate_state" = "securitycraft:reinforced_polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_polished_deepslate_state)"

echo "PASS-polished-deepslate-wall: a placed vanilla polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_deepslate_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 48. THE SIX-PROPERTY POLISHED TUFF WALL PAIR: the next
# remaining jar wall after phase 47 (the jar's wall ids walk in lang order:
# ..., polished deepslate (carried, phase 47), polished tuff,
# prismarine, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/polished_tuff`). 26.3's
# polished_tuff_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 47's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=polished-tuff-wall inverts `north`.
say "phase 48: the six-property polished tuff wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 47's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
PTUFFWALL_X=$PDEEPWALL_X; PTUFFWALL_Y=$PDEEPWALL_Y; PTUFFWALL_Z=$PDEEPWALL_Z
ctl command "setblock $((PTUFFWALL_X+1)) $PTUFFWALL_Y $PTUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PTUFFWALL_X $PTUFFWALL_Y $((PTUFFWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $PTUFFWALL_X $PTUFFWALL_Y $((PTUFFWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $PTUFFWALL_X $((PTUFFWALL_Y+1)) $PTUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PTUFFWALL_X $PTUFFWALL_Y $PTUFFWALL_Z minecraft:polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((PTUFFWALL_X-2)) $((PTUFFWALL_Y-1)) $PTUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((PTUFFWALL_X-1)) $((PTUFFWALL_Y-2)) $((PTUFFWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished tuff wall before: $(block_name "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z") / $(block_state "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z")"
[ "$(block_name "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z")" = minecraft:polished_tuff_wall ] \
    || fail "the game refused the vanilla polished tuff wall: $(block_state "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z")"
ctl tp "$((PTUFFWALL_X-1)).5" "$((PTUFFWALL_Y+1))" "$((PTUFFWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished tuff wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished tuff wall: $reply"
ctl wait 6
converted_polished_tuff_id=$(block_name "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z")
converted_polished_tuff_state=$(block_state "$PTUFFWALL_X" "$PTUFFWALL_Y" "$PTUFFWALL_Z")
echo "polished tuff wall after the reinforcer: $converted_polished_tuff_id / $converted_polished_tuff_state"
if [ "$SELFTEST" = polished-tuff-wall ]; then
    [ "$converted_polished_tuff_state" = "securitycraft:reinforced_polished_tuff_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_polished_tuff_state)"
fi
[ "$converted_polished_tuff_id" = securitycraft:reinforced_polished_tuff_wall ] \
    || fail "the polished tuff wall did not convert to the reinforced counterpart ($converted_polished_tuff_id)"
[ "$converted_polished_tuff_state" = "securitycraft:reinforced_polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_polished_tuff_state)"

echo "PASS-polished-tuff-wall: a placed vanilla polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_polished_tuff_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 49. THE SIX-PROPERTY PRISMARINE WALL PAIR: the next
# remaining jar wall after phase 48 (the jar's wall ids walk in lang order:
# ..., polished tuff (carried, phase 48), prismarine,
# red nether brick, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/prismarine`). 26.3's
# prismarine_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 48's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=prismarine-wall inverts `north`.
say "phase 49: the six-property prismarine wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 48's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
PRISMARINEWALL_X=$PTUFFWALL_X; PRISMARINEWALL_Y=$PTUFFWALL_Y; PRISMARINEWALL_Z=$PTUFFWALL_Z
ctl command "setblock $((PRISMARINEWALL_X+1)) $PRISMARINEWALL_Y $PRISMARINEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PRISMARINEWALL_X $PRISMARINEWALL_Y $((PRISMARINEWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $PRISMARINEWALL_X $PRISMARINEWALL_Y $((PRISMARINEWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $PRISMARINEWALL_X $((PRISMARINEWALL_Y+1)) $PRISMARINEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $PRISMARINEWALL_X $PRISMARINEWALL_Y $PRISMARINEWALL_Z minecraft:prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((PRISMARINEWALL_X-2)) $((PRISMARINEWALL_Y-1)) $PRISMARINEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((PRISMARINEWALL_X-1)) $((PRISMARINEWALL_Y-2)) $((PRISMARINEWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla prismarine wall before: $(block_name "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z") / $(block_state "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z")"
[ "$(block_name "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z")" = minecraft:prismarine_wall ] \
    || fail "the game refused the vanilla prismarine wall: $(block_state "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z")"
ctl tp "$((PRISMARINEWALL_X-1)).5" "$((PRISMARINEWALL_Y+1))" "$((PRISMARINEWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the prismarine wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla prismarine wall: $reply"
ctl wait 6
converted_prismarine_id=$(block_name "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z")
converted_prismarine_state=$(block_state "$PRISMARINEWALL_X" "$PRISMARINEWALL_Y" "$PRISMARINEWALL_Z")
echo "prismarine wall after the reinforcer: $converted_prismarine_id / $converted_prismarine_state"
if [ "$SELFTEST" = prismarine-wall ]; then
    [ "$converted_prismarine_state" = "securitycraft:reinforced_prismarine_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_prismarine_state)"
fi
[ "$converted_prismarine_id" = securitycraft:reinforced_prismarine_wall ] \
    || fail "the prismarine wall did not convert to the reinforced counterpart ($converted_prismarine_id)"
[ "$converted_prismarine_state" = "securitycraft:reinforced_prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_prismarine_state)"

echo "PASS-prismarine-wall: a placed vanilla prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_prismarine_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"


# 50. THE SIX-PROPERTY RED NETHER BRICK WALL PAIR: the next
# remaining jar wall after phase 49 (the jar's wall ids walk in lang order:
# ..., prismarine (carried, phase 49), red nether brick,
# red sandstone, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/red_nether_bricks`). 26.3's
# red_nether_brick_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 49's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=red-nether-brick-wall inverts `north`.
say "phase 50: the six-property red nether brick wall pair copies east, north, south, up, waterlogged and west"
# Reuse phase 49's proven cell (see the phase-33 flake note): recomputing
# from the player's vantage drifted out of reach in slice 25. The same
# solid-neighbour rig is re-set below, so reusing the cell changes only the
# coordinates/block id.
REDNETHERBRICKWALL_X=$PRISMARINEWALL_X; REDNETHERBRICKWALL_Y=$PRISMARINEWALL_Y; REDNETHERBRICKWALL_Z=$PRISMARINEWALL_Z
ctl command "setblock $((REDNETHERBRICKWALL_X+1)) $REDNETHERBRICKWALL_Y $REDNETHERBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $REDNETHERBRICKWALL_X $REDNETHERBRICKWALL_Y $((REDNETHERBRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $REDNETHERBRICKWALL_X $REDNETHERBRICKWALL_Y $((REDNETHERBRICKWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $REDNETHERBRICKWALL_X $((REDNETHERBRICKWALL_Y+1)) $REDNETHERBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $REDNETHERBRICKWALL_X $REDNETHERBRICKWALL_Y $REDNETHERBRICKWALL_Z minecraft:red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((REDNETHERBRICKWALL_X-2)) $((REDNETHERBRICKWALL_Y-1)) $REDNETHERBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((REDNETHERBRICKWALL_X-1)) $((REDNETHERBRICKWALL_Y-2)) $((REDNETHERBRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla red nether brick wall before: $(block_name "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z") / $(block_state "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z")"
[ "$(block_name "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z")" = minecraft:red_nether_brick_wall ] \
    || fail "the game refused the vanilla red nether brick wall: $(block_state "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z")"
ctl tp "$((REDNETHERBRICKWALL_X-1)).5" "$((REDNETHERBRICKWALL_Y+1))" "$((REDNETHERBRICKWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the red nether brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla red nether brick wall: $reply"
ctl wait 6
converted_red_nether_brick_id=$(block_name "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z")
converted_red_nether_brick_state=$(block_state "$REDNETHERBRICKWALL_X" "$REDNETHERBRICKWALL_Y" "$REDNETHERBRICKWALL_Z")
echo "red nether brick wall after the reinforcer: $converted_red_nether_brick_id / $converted_red_nether_brick_state"
if [ "$SELFTEST" = red-nether-brick-wall ]; then
    [ "$converted_red_nether_brick_state" = "securitycraft:reinforced_red_nether_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_red_nether_brick_state)"
fi
[ "$converted_red_nether_brick_id" = securitycraft:reinforced_red_nether_brick_wall ] \
    || fail "the red nether brick wall did not convert to the reinforced counterpart ($converted_red_nether_brick_id)"
[ "$converted_red_nether_brick_state" = "securitycraft:reinforced_red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_red_nether_brick_state)"

echo "PASS-red-nether-brick-wall: a placed vanilla red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_red_nether_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 51. THE SIX-PROPERTY RED SANDSTONE WALL PAIR: the next
# remaining jar wall after phase 50 (the jar's wall ids walk in lang order:
# ..., red nether brick (carried, phase 50), red sandstone,
# sandstone, ...). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/red_sandstone`). 26.3's
# red_sandstone_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 50's solid same-height neighbours with the west side open for a clickable
# face. SELFTEST=red-sandstone-wall inverts `north`.
say "phase 51: the six-property red sandstone wall pair copies east, north, south, up, waterlogged and west"
REDSANDSTONEWALL_X=$REDNETHERBRICKWALL_X; REDSANDSTONEWALL_Y=$REDNETHERBRICKWALL_Y; REDSANDSTONEWALL_Z=$REDNETHERBRICKWALL_Z
ctl command "setblock $((REDSANDSTONEWALL_X+1)) $REDSANDSTONEWALL_Y $REDSANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $REDSANDSTONEWALL_X $REDSANDSTONEWALL_Y $((REDSANDSTONEWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $REDSANDSTONEWALL_X $REDSANDSTONEWALL_Y $((REDSANDSTONEWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $REDSANDSTONEWALL_X $((REDSANDSTONEWALL_Y+1)) $REDSANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $REDSANDSTONEWALL_X $REDSANDSTONEWALL_Y $REDSANDSTONEWALL_Z minecraft:red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((REDSANDSTONEWALL_X-2)) $((REDSANDSTONEWALL_Y-1)) $REDSANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((REDSANDSTONEWALL_X-1)) $((REDSANDSTONEWALL_Y-2)) $((REDSANDSTONEWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla red sandstone wall before: $(block_name "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z") / $(block_state "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z")"
[ "$(block_name "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z")" = minecraft:red_sandstone_wall ] \
    || fail "the game refused the vanilla red sandstone wall: $(block_state "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z")"
ctl tp "$((REDSANDSTONEWALL_X-1)).5" "$((REDSANDSTONEWALL_Y+1))" "$((REDSANDSTONEWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the red sandstone wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla red sandstone wall: $reply"
ctl wait 6
converted_red_sandstone_id=$(block_name "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z")
converted_red_sandstone_state=$(block_state "$REDSANDSTONEWALL_X" "$REDSANDSTONEWALL_Y" "$REDSANDSTONEWALL_Z")
echo "red sandstone wall after the reinforcer: $converted_red_sandstone_id / $converted_red_sandstone_state"
if [ "$SELFTEST" = red-sandstone-wall ]; then
    [ "$converted_red_sandstone_state" = "securitycraft:reinforced_red_sandstone_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_red_sandstone_state)"
fi
[ "$converted_red_sandstone_id" = securitycraft:reinforced_red_sandstone_wall ] \
    || fail "the red sandstone wall did not convert to the reinforced counterpart ($converted_red_sandstone_id)"
[ "$converted_red_sandstone_state" = "securitycraft:reinforced_red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_red_sandstone_state)"

echo "PASS-red-sandstone-wall: a placed vanilla red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_red_sandstone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the red nether brick wall, prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 52. THE SIX-PROPERTY SANDSTONE WALL PAIR: the next
# remaining jar wall after phase 51 (the jar's wall ids walk in lang order:
# ..., red sandstone (carried, phase 51), sandstone,
# tuff brick, tuff). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/sandstone`). 26.3's
# sandstone_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 51's solid same-height neighbours with the west side open for a clickable
# face, reusing phase 51's cell verbatim. SELFTEST=sandstone-wall inverts `north`.
say "phase 52: the six-property sandstone wall pair copies east, north, south, up, waterlogged and west"
SANDSTONEWALL_X=$REDSANDSTONEWALL_X; SANDSTONEWALL_Y=$REDSANDSTONEWALL_Y; SANDSTONEWALL_Z=$REDSANDSTONEWALL_Z
ctl command "setblock $((SANDSTONEWALL_X+1)) $SANDSTONEWALL_Y $SANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $SANDSTONEWALL_X $SANDSTONEWALL_Y $((SANDSTONEWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $SANDSTONEWALL_X $SANDSTONEWALL_Y $((SANDSTONEWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $SANDSTONEWALL_X $((SANDSTONEWALL_Y+1)) $SANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $SANDSTONEWALL_X $SANDSTONEWALL_Y $SANDSTONEWALL_Z minecraft:sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((SANDSTONEWALL_X-2)) $((SANDSTONEWALL_Y-1)) $SANDSTONEWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((SANDSTONEWALL_X-1)) $((SANDSTONEWALL_Y-2)) $((SANDSTONEWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla sandstone wall before: $(block_name "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z") / $(block_state "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z")"
[ "$(block_name "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z")" = minecraft:sandstone_wall ] \
    || fail "the game refused the vanilla sandstone wall: $(block_state "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z")"
ctl tp "$((SANDSTONEWALL_X-1)).5" "$((SANDSTONEWALL_Y+1))" "$((SANDSTONEWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the sandstone wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla sandstone wall: $reply"
ctl wait 6
converted_sandstone_id=$(block_name "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z")
converted_sandstone_state=$(block_state "$SANDSTONEWALL_X" "$SANDSTONEWALL_Y" "$SANDSTONEWALL_Z")
echo "sandstone wall after the reinforcer: $converted_sandstone_id / $converted_sandstone_state"
if [ "$SELFTEST" = sandstone-wall ]; then
    [ "$converted_sandstone_state" = "securitycraft:reinforced_sandstone_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_sandstone_state)"
fi
[ "$converted_sandstone_id" = securitycraft:reinforced_sandstone_wall ] \
    || fail "the sandstone wall did not convert to the reinforced counterpart ($converted_sandstone_id)"
[ "$converted_sandstone_state" = "securitycraft:reinforced_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_sandstone_state)"

echo "PASS-sandstone-wall: a placed vanilla sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_sandstone_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the red sandstone wall, red nether brick wall, prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 53. THE SIX-PROPERTY TUFF BRICK WALL PAIR: the next
# remaining jar wall after phase 52 (the jar's wall ids walk in lang order:
# ..., sandstone (carried, phase 52), tuff brick,
# tuff). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/tuff_bricks`). 26.3's
# tuff_brick_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 52's solid same-height neighbours with the west side open for a clickable
# face, reusing phase 52's cell verbatim. SELFTEST=tuff-brick-wall inverts `north`.
say "phase 53: the six-property tuff brick wall pair copies east, north, south, up, waterlogged and west"
TUFFBRICKWALL_X=$SANDSTONEWALL_X; TUFFBRICKWALL_Y=$SANDSTONEWALL_Y; TUFFBRICKWALL_Z=$SANDSTONEWALL_Z
ctl command "setblock $((TUFFBRICKWALL_X+1)) $TUFFBRICKWALL_Y $TUFFBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKWALL_X $TUFFBRICKWALL_Y $((TUFFBRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKWALL_X $TUFFBRICKWALL_Y $((TUFFBRICKWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKWALL_X $((TUFFBRICKWALL_Y+1)) $TUFFBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKWALL_X $TUFFBRICKWALL_Y $TUFFBRICKWALL_Z minecraft:tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((TUFFBRICKWALL_X-2)) $((TUFFBRICKWALL_Y-1)) $TUFFBRICKWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFBRICKWALL_X-1)) $((TUFFBRICKWALL_Y-2)) $((TUFFBRICKWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff brick wall before: $(block_name "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z") / $(block_state "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z")"
[ "$(block_name "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z")" = minecraft:tuff_brick_wall ] \
    || fail "the game refused the vanilla tuff brick wall: $(block_state "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z")"
ctl tp "$((TUFFBRICKWALL_X-1)).5" "$((TUFFBRICKWALL_Y+1))" "$((TUFFBRICKWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff brick wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff brick wall: $reply"
ctl wait 6
converted_tuff_brick_id=$(block_name "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z")
converted_tuff_brick_state=$(block_state "$TUFFBRICKWALL_X" "$TUFFBRICKWALL_Y" "$TUFFBRICKWALL_Z")
echo "tuff brick wall after the reinforcer: $converted_tuff_brick_id / $converted_tuff_brick_state"
if [ "$SELFTEST" = tuff-brick-wall ]; then
    [ "$converted_tuff_brick_state" = "securitycraft:reinforced_tuff_brick_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_tuff_brick_state)"
fi
[ "$converted_tuff_brick_id" = securitycraft:reinforced_tuff_brick_wall ] \
    || fail "the tuff brick wall did not convert to the reinforced counterpart ($converted_tuff_brick_id)"
[ "$converted_tuff_brick_state" = "securitycraft:reinforced_tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_tuff_brick_state)"

echo "PASS-tuff-brick-wall: a placed vanilla tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_tuff_brick_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the sandstone wall, red sandstone wall, red nether brick wall, prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 54. THE SIX-PROPERTY TUFF WALL PAIR: the last
# remaining jar wall after phase 53 (the jar's wall ids walk in lang order:
# ..., tuff brick (carried, phase 53), tuff). The jar's blockstate is the same nine-way
# multipart over `up` and the four sides' low/tall values, and its four leaf
# meshes parent to the already-carried wall template chain (texture
# `minecraft:block/tuff`). 26.3's
# tuff_wall declares the same six properties (324
# states): east/north/south/west are three-valued (`low`/`none`/`tall`),
# plus `up` and `waterlogged`. All six are copied. The rig mirrors phase
# 53's solid same-height neighbours with the west side open for a clickable
# face, reusing phase 53's cell verbatim. SELFTEST=tuff-wall inverts `north`.
say "phase 54: the six-property tuff wall pair copies east, north, south, up, waterlogged and west"
TUFFWALL_X=$TUFFBRICKWALL_X; TUFFWALL_Y=$TUFFBRICKWALL_Y; TUFFWALL_Z=$TUFFBRICKWALL_Z
ctl command "setblock $((TUFFWALL_X+1)) $TUFFWALL_Y $TUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFWALL_X $TUFFWALL_Y $((TUFFWALL_Z+1)) minecraft:stone" >/dev/null
ctl command "setblock $TUFFWALL_X $TUFFWALL_Y $((TUFFWALL_Z-1)) minecraft:stone" >/dev/null
ctl command "setblock $TUFFWALL_X $((TUFFWALL_Y+1)) $TUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFWALL_X $TUFFWALL_Y $TUFFWALL_Z minecraft:tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" >/dev/null
ctl command "setblock $((TUFFWALL_X-2)) $((TUFFWALL_Y-1)) $TUFFWALL_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFWALL_X-1)) $((TUFFWALL_Y-2)) $((TUFFWALL_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff wall before: $(block_name "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z") / $(block_state "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z")"
[ "$(block_name "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z")" = minecraft:tuff_wall ] \
    || fail "the game refused the vanilla tuff wall: $(block_state "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z")"
ctl tp "$((TUFFWALL_X-1)).5" "$((TUFFWALL_Y+1))" "$((TUFFWALL_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff wall conversion: $(ctl screen | jq -r '.screen // "?"')"
reply=$(ctl interact "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff wall: $reply"
ctl wait 6
converted_tuff_id=$(block_name "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z")
converted_tuff_state=$(block_state "$TUFFWALL_X" "$TUFFWALL_Y" "$TUFFWALL_Z")
echo "tuff wall after the reinforcer: $converted_tuff_id / $converted_tuff_state"
if [ "$SELFTEST" = tuff-wall ]; then
    [ "$converted_tuff_state" = "securitycraft:reinforced_tuff_wall[east=low,north=none,south=low,up=true,waterlogged=false,west=none]" ] \
        || fail_selftest "SELFTEST: expected north NOT to be copied ($converted_tuff_state)"
fi
[ "$converted_tuff_id" = securitycraft:reinforced_tuff_wall ] \
    || fail "the tuff wall did not convert to the reinforced counterpart ($converted_tuff_id)"
[ "$converted_tuff_state" = "securitycraft:reinforced_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none]" ] \
    || fail "the copied state lost one of east/north/south/up/waterlogged/west ($converted_tuff_state)"

echo "PASS-tuff-wall: a placed vanilla tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=none] converted to securitycraft:reinforced_tuff_wall with all six properties copied (read from parsed ctl block); the west side is none because a fully enclosed wall has no clickable face, and the tuff brick wall, sandstone wall, red sandstone wall, red nether brick wall, prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 55. THE PROPERTYLESS TUFF CUBE PAIR: the jar's cube blockstate is a single
# variant (no wall properties), its mesh parents to the already-carried
# `reinforced_cube_all` (texture `minecraft:block/tuff`), and 26.3's
# `minecraft:tuff` declares an empty schema (one state), so there is nothing
# to copy — conversion is the bare id, as for the stone/iron-block/oak-planks
# cubes of phase 24, via the tool's `ItemPart::use_on` (no block-scoped part).
# The rig reuses phase 54's cell verbatim. SELFTEST=tuff-cube inverts the
# converted id (expects the cube NOT to convert).
say "phase 55: the propertyless tuff cube pair converts minecraft:tuff to securitycraft:reinforced_tuff"
TUFFCUBE_X=$TUFFWALL_X; TUFFCUBE_Y=$TUFFWALL_Y; TUFFCUBE_Z=$TUFFWALL_Z
ctl command "setblock $TUFFCUBE_X $TUFFCUBE_Y $TUFFCUBE_Z minecraft:tuff" >/dev/null
ctl command "setblock $((TUFFCUBE_X-2)) $((TUFFCUBE_Y-1)) $TUFFCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFCUBE_X-1)) $((TUFFCUBE_Y-2)) $((TUFFCUBE_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff cube before: $(block_name "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z") / $(block_state "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z")"
[ "$(block_name "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z")" = minecraft:tuff ] \
    || fail "the game refused the vanilla tuff cube: $(block_state "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z")"
ctl tp "$((TUFFCUBE_X-1)).5" "$((TUFFCUBE_Y+1))" "$((TUFFCUBE_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff cube conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff cube: $reply"
ctl wait 6
converted_tuff_cube_id=$(block_name "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z")
converted_tuff_cube_state=$(block_state "$TUFFCUBE_X" "$TUFFCUBE_Y" "$TUFFCUBE_Z")
echo "tuff cube after the reinforcer: $converted_tuff_cube_id / $converted_tuff_cube_state"
if [ "$SELFTEST" = tuff-cube ]; then
    [ "$converted_tuff_cube_id" = minecraft:tuff ] \
        || fail_selftest "SELFTEST: expected the tuff cube NOT to convert ($converted_tuff_cube_id)"
fi
[ "$converted_tuff_cube_id" = securitycraft:reinforced_tuff ] \
    || fail "the tuff cube did not convert to the reinforced counterpart ($converted_tuff_cube_id)"
[ "$converted_tuff_cube_state" = "securitycraft:reinforced_tuff" ] \
    || fail "the converted tuff cube state is not the bare reinforced id ($converted_tuff_cube_state)"

echo "PASS-tuff-cube: a placed vanilla minecraft:tuff converted to securitycraft:reinforced_tuff with no properties to copy (read from parsed ctl block); the tuff wall, tuff brick wall, sandstone wall, red sandstone wall, red nether brick wall, prismarine wall, polished tuff wall, polished deepslate wall, polished blackstone wall, polished blackstone brick wall, nether brick wall, mud brick wall, granite wall, diorite wall, deepslate tile wall, deepslate brick wall, cobbled deepslate wall, brick wall, blackstone wall, andesite wall, end stone-brick wall, stone-brick wall, mossy stone-brick wall, mossy cobblestone wall, cobblestone wall, fence, gate, slab, log, stair and cube pairs from the earlier phases stayed green"

# 56. COMMAND AUTHORIZATION (PR #1805 review items 1/2/5): the reinforcer harness commands
# rinfo/rmenu/ropen/rput/rtake are op level 2, handler-checked. At level 0 `rinfo` printed
# block_at for ANY block at ANY coords (a remote probing oracle) and `ropen`+`rput` opened a
# live reinforcer menu and conjured items into it without consuming inventory. `op`/`deop`
# cannot make a non-operator on an integrated server (the owner's level survives deop, and an
# earlier port's deop probe matched the failed deop's own refusal while staying level 4), so
# the level-0 caller is a LAN guest (`lan open 0`: guest commands off, guests join at level 0)
# and the proof is a differential: the same guest runs level-0 commands (/help, /me — /list is
# refused for a level-0 guest at this pin, see the witness below and the probe log), and
# only then is its refusal of the gated usages evidence. The owner (this script's player)
# keeps the op path: rinfo answers and phases 24/25/55's parsed conversions stand in the same
# leg. SELFTEST=commandauthz inverts the guest-rinfo refusal and ends EXIT:1.
say "phase 56: the reinforcer harness commands are operator-only (a level-0 LAN guest is refused, the owner is not)"
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "owner rinfo before the guest: $line"
[ "$(field owner "$line")" = set ] && [ "$(field code "$line")" = set ] \
    || fail "the owner could not rinfo the coded cube before the guest leg: $line"
LAN_PORT=$(ctl lan open 0 | jq -r '.port')
[ "$LAN_PORT" != "null" ] || fail "the host did not open its world to LAN"
echo "  LAN port $LAN_PORT (guest commands off: a guest joins at level 0)"
rm -f "$GSOCK"
HORIZON_HOME=$SCRATCH/guest "$CTL" --socket "$GSOCK" launch \
    --game "$GAME" --headless --resources "$RES" --no-pause >/dev/null
sleep 3
CONNECT=$(gctl connect "127.0.0.1:$LAN_PORT" Guest 2>&1 || true)
echo "  guest connect: $CONNECT"
JOINED=false
for _ in $(seq 1 60); do
    if [ "$(gctl status 2>/dev/null | jq -r '.server.joined // false')" = true ] \
        && [ "$(gctl status 2>/dev/null | jq -r '.server.loaded // false')" = true ]; then
        JOINED=true
        break
    fi
    sleep 2
done
[ "$JOINED" = true ] || fail "the guest never joined the LAN world"
gctl command "/help" >/dev/null
HELP_REPLY=""
for _ in $(seq 1 20); do
    HELP_REPLY=$(gctl messages 12 | jq -r '.chat[]' 2>/dev/null | grep -m1 '^/' || true)
    [ -n "$HELP_REPLY" ] && break
    sleep 1
done
echo "  the level-0 guest runs /help: ${HELP_REPLY:-<none>}"
[ -n "$HELP_REPLY" ] \
    || fail "the level-0 guest cannot run /help, so a refusal below would prove nothing"
# Pin behaviour (7ec3f5b, measured in granitestairs-proof-guest-probe.log): a level-0
# guest that runs /help and /me is refused /list with "Unknown or incomplete command"
# even though the tree sent to the guest advertises /list — the dispatcher gates that
# vanilla node above level 0 at this pin (cmd_list itself is unchanged from 11cd443).
# The level-0 witness is therefore /me, whose broadcast is parsed in the guest chat;
# it proves the same thing /list proved (the guest command path works at level 0, so
# the gated refusals below are evidence), and fails the same way if it stops working.
gctl command "/me authzprobe" >/dev/null
ME_REPLY=""
for _ in $(seq 1 20); do
    ME_REPLY=$(gctl messages 6 | jq -r '.chat[]' 2>/dev/null | grep -m1 'authzprobe' || true)
    [ -n "$ME_REPLY" ] && break
    sleep 1
done
echo "  the level-0 guest runs /me: ${ME_REPLY:-<none>}"
[ -n "$ME_REPLY" ] || fail "the level-0 guest cannot run /me either"
guest_refused() { # guest_refused CMD... -> window on stdout; fails unless a refusal was parsed
    gctl command "$*" >/dev/null
    local window="" _i
    for _i in $(seq 1 20); do
        window=$(gctl messages 4 | jq -r '.chat[]' 2>/dev/null || true)
        grep -qiE 'unknown or incomplete command|permission|incorrect argument|needs an operator' <<<"$window" && break
        sleep 1
    done
    echo "  guest $*: $(tr '\n' ' ' <<<"$window")"
    grep -qiE 'unknown or incomplete command|permission|incorrect argument|needs an operator' <<<"$window" \
        || fail "a level-0 guest was not refused: $* -> $window"
    printf '%s' "$window"
}
GUEST_WINDOW=$(guest_refused "/securitycraft rinfo $UNI_X $UNI_Y $UNI_Z")
if [ "$SELFTEST" = commandauthz ]; then
    grep -q '^securitycraft reinforced ' <<<"$GUEST_WINDOW" \
        || fail_selftest "SELFTEST: expected a level-0 guest rinfo to be ANSWERED ($GUEST_WINDOW)"
fi
if grep -q '^securitycraft reinforced ' <<<"$GUEST_WINDOW"; then
    fail "a level-0 guest received the rinfo readout (the probing oracle): $GUEST_WINDOW"
fi
GUEST_WINDOW=$(guest_refused "/securitycraft ropen")
# No guest-screen assertion here: a headless guest's `screen` query times out waiting for the
# game's reply (measured in commandauthz-guest-probe.log), so the menu-opening proof is the
# parsed refusal above plus the owner's untouched menu after the guest leaves (below).
GUEST_WINDOW=$(guest_refused "/securitycraft rput 1")
if grep -q 'Put 1 vanilla stairs' <<<"$GUEST_WINDOW"; then
    fail "a level-0 guest conjured an item into the reinforcer menu with rput: $GUEST_WINDOW"
fi
GUEST_WINDOW=$(guest_refused "/securitycraft rmenu")
if grep -q '^securitycraft reinforcer ' <<<"$GUEST_WINDOW"; then
    fail "a level-0 guest received the rmenu readout: $GUEST_WINDOW"
fi
GUEST_WINDOW=$(guest_refused "/securitycraft rtake")
if grep -q 'Took the result' <<<"$GUEST_WINDOW"; then
    fail "a level-0 guest took a reinforcer result with rtake: $GUEST_WINDOW"
fi
gctl quit >/dev/null 2>&1 || true
sleep 1
ctl lan close >/dev/null 2>&1 || true
line=$(rinfo "$UNI_X" "$UNI_Y" "$UNI_Z"); echo "owner rinfo after the guest: $line"
[ "$(field owner "$line")" = set ] && [ "$(field code "$line")" = set ] \
    || fail "the owner lost rinfo after the guest leg: $line"
line=$(rmenu_line); echo "owner rmenu after the guest: $line"
[ "$(field input "$line")" = empty ] && [ "$(field result "$line")" = empty ] \
    || fail "the guest's attempts changed the owner's reinforcer menu: $line"

echo "PASS-commandauthz: a level-0 LAN guest ran /help and /me but was refused rinfo (no block readout for the coded cube), ropen (no menu opened), rput (nothing conjured), rmenu and rtake, while the owner still read rinfo/rmenu unchanged and the reinforcer conversions of phases 24/25/55 stand in the same leg; inverted by SELFTEST=commandauthz"

# 57. THE PROPERTYLESS POLISHED TUFF CUBE PAIR: the jar's cube blockstate is a
# single variant (no properties), its mesh parents to the already-carried
# `reinforced_cube_all` (texture `minecraft:block/polished_tuff`), and 26.3's
# `minecraft:polished_tuff` declares an empty schema (one state), so conversion
# is the bare id, as for the tuff cube of phase 55, via the tool's
# `ItemPart::use_on` (no block-scoped part). The rig reuses phase 55's cell
# verbatim. The harness calls the reinforcer as the owner (op) player through
# gameplay `ctl interact` with the carried reinforcer selected — not through
# the rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated — so
# command authorization cannot block the conversion; phase 56's guest refusal
# stays green in the same leg. SELFTEST=polished-tuff-cube inverts the id.
say "phase 57: the propertyless polished tuff cube pair converts minecraft:polished_tuff to securitycraft:reinforced_polished_tuff"
POLISHEDTUFFCUBE_X=$TUFFCUBE_X; POLISHEDTUFFCUBE_Y=$TUFFCUBE_Y; POLISHEDTUFFCUBE_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDTUFFCUBE_X $POLISHEDTUFFCUBE_Y $POLISHEDTUFFCUBE_Z minecraft:polished_tuff" >/dev/null
ctl command "setblock $((POLISHEDTUFFCUBE_X-2)) $((POLISHEDTUFFCUBE_Y-1)) $POLISHEDTUFFCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDTUFFCUBE_X-1)) $((POLISHEDTUFFCUBE_Y-2)) $((POLISHEDTUFFCUBE_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished tuff cube before: $(block_name "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z") / $(block_state "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z")"
[ "$(block_name "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z")" = minecraft:polished_tuff ] \
    || fail "the game refused the vanilla polished tuff cube: $(block_state "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z")"
ctl tp "$((POLISHEDTUFFCUBE_X-1)).5" "$((POLISHEDTUFFCUBE_Y+1))" "$((POLISHEDTUFFCUBE_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished tuff cube conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished tuff cube: $reply"
ctl wait 6
converted_polished_tuff_cube_id=$(block_name "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z")
converted_polished_tuff_cube_state=$(block_state "$POLISHEDTUFFCUBE_X" "$POLISHEDTUFFCUBE_Y" "$POLISHEDTUFFCUBE_Z")
echo "polished tuff cube after the reinforcer: $converted_polished_tuff_cube_id / $converted_polished_tuff_cube_state"
if [ "$SELFTEST" = polished-tuff-cube ]; then
    [ "$converted_polished_tuff_cube_id" = minecraft:polished_tuff ] \
        || fail_selftest "SELFTEST: expected the polished tuff cube NOT to convert ($converted_polished_tuff_cube_id)"
fi
[ "$converted_polished_tuff_cube_id" = securitycraft:reinforced_polished_tuff ] \
    || fail "the polished tuff cube did not convert to the reinforced counterpart ($converted_polished_tuff_cube_id)"
[ "$converted_polished_tuff_cube_state" = "securitycraft:reinforced_polished_tuff" ] \
    || fail "the converted polished tuff cube state is not the bare reinforced id ($converted_polished_tuff_cube_state)"

echo "PASS-polished-tuff-cube: a placed vanilla minecraft:polished_tuff converted to securitycraft:reinforced_polished_tuff with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green"

# 58. THE PROPERTYLESS CHISELED TUFF CUBE PAIR: the jar's cube blockstate is a
# single variant (no properties), its mesh parents to the already-carried
# `reinforced_cube_column` (textures `minecraft:block/chiseled_tuff` /
# `minecraft:block/chiseled_tuff_top`), and 26.3's `minecraft:chiseled_tuff`
# declares an empty schema (one state), so conversion is the bare id, as for
# the polished tuff cube of phase 57, via the tool's `ItemPart::use_on` (no
# block-scoped part). The rig reuses phase 55's cell verbatim. The harness
# calls the reinforcer as the owner (op) player through gameplay
# `ctl interact` with the carried reinforcer selected — not through the
# rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated — so
# command authorization cannot block the conversion; phase 56's guest refusal
# stays green in the same leg. SELFTEST=chiseled-tuff-cube inverts the id.
say "phase 58: the propertyless chiseled tuff cube pair converts minecraft:chiseled_tuff to securitycraft:reinforced_chiseled_tuff"
CHISELEDTUFFCUBE_X=$TUFFCUBE_X; CHISELEDTUFFCUBE_Y=$TUFFCUBE_Y; CHISELEDTUFFCUBE_Z=$TUFFCUBE_Z
ctl command "setblock $CHISELEDTUFFCUBE_X $CHISELEDTUFFCUBE_Y $CHISELEDTUFFCUBE_Z minecraft:chiseled_tuff" >/dev/null
ctl command "setblock $((CHISELEDTUFFCUBE_X-2)) $((CHISELEDTUFFCUBE_Y-1)) $CHISELEDTUFFCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $((CHISELEDTUFFCUBE_X-1)) $((CHISELEDTUFFCUBE_Y-2)) $((CHISELEDTUFFCUBE_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla chiseled tuff cube before: $(block_name "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z") / $(block_state "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z")"
[ "$(block_name "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z")" = minecraft:chiseled_tuff ] \
    || fail "the game refused the vanilla chiseled tuff cube: $(block_state "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z")"
ctl tp "$((CHISELEDTUFFCUBE_X-1)).5" "$((CHISELEDTUFFCUBE_Y+1))" "$((CHISELEDTUFFCUBE_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the chiseled tuff cube conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z" 2>&1 || true)
echo "reinforcer on the vanilla chiseled tuff cube: $reply"
ctl wait 6
converted_chiseled_tuff_cube_id=$(block_name "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z")
converted_chiseled_tuff_cube_state=$(block_state "$CHISELEDTUFFCUBE_X" "$CHISELEDTUFFCUBE_Y" "$CHISELEDTUFFCUBE_Z")
echo "chiseled tuff cube after the reinforcer: $converted_chiseled_tuff_cube_id / $converted_chiseled_tuff_cube_state"
if [ "$SELFTEST" = chiseled-tuff-cube ]; then
    [ "$converted_chiseled_tuff_cube_id" = minecraft:chiseled_tuff ] \
        || fail_selftest "SELFTEST: expected the chiseled tuff cube NOT to convert ($converted_chiseled_tuff_cube_id)"
fi
[ "$converted_chiseled_tuff_cube_id" = securitycraft:reinforced_chiseled_tuff ] \
    || fail "the chiseled tuff cube did not convert to the reinforced counterpart ($converted_chiseled_tuff_cube_id)"
[ "$converted_chiseled_tuff_cube_state" = "securitycraft:reinforced_chiseled_tuff" ] \
    || fail "the converted chiseled tuff cube state is not the bare reinforced id ($converted_chiseled_tuff_cube_state)"

echo "PASS-chiseled-tuff-cube: a placed vanilla minecraft:chiseled_tuff converted to securitycraft:reinforced_chiseled_tuff with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff cube, tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green"

# 59. THE PROPERTYLESS CHISELED TUFF BRICKS CUBE PAIR: the jar's cube
# blockstate is a single variant (no properties), its mesh parents to the
# already-carried `reinforced_cube_column` (textures
# `minecraft:block/chiseled_tuff_bricks` /
# `minecraft:block/chiseled_tuff_bricks_top`), and 26.3's
# `minecraft:chiseled_tuff_bricks` declares an empty schema (one state), so
# conversion is the bare id, as for the chiseled tuff cube of phase 58, via
# the tool's `ItemPart::use_on` (no block-scoped part). The rig reuses
# phase 55's cell verbatim. The harness calls the reinforcer as the owner
# (op) player through gameplay `ctl interact` with the carried reinforcer
# selected — not through the rinfo/rmenu/ropen/rput/rtake harness commands
# phase 56 op-gated — so command authorization cannot block the conversion;
# phase 56's guest refusal stays green in the same leg.
# SELFTEST=chiseled-tuff-bricks-cube inverts the id.
say "phase 59: the propertyless chiseled tuff bricks cube pair converts minecraft:chiseled_tuff_bricks to securitycraft:reinforced_chiseled_tuff_bricks"
CHISELEDTUFFBRICKSCUBE_X=$TUFFCUBE_X; CHISELEDTUFFBRICKSCUBE_Y=$TUFFCUBE_Y; CHISELEDTUFFBRICKSCUBE_Z=$TUFFCUBE_Z
ctl command "setblock $CHISELEDTUFFBRICKSCUBE_X $CHISELEDTUFFBRICKSCUBE_Y $CHISELEDTUFFBRICKSCUBE_Z minecraft:chiseled_tuff_bricks" >/dev/null
ctl command "setblock $((CHISELEDTUFFBRICKSCUBE_X-2)) $((CHISELEDTUFFBRICKSCUBE_Y-1)) $CHISELEDTUFFBRICKSCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $((CHISELEDTUFFBRICKSCUBE_X-1)) $((CHISELEDTUFFBRICKSCUBE_Y-2)) $((CHISELEDTUFFBRICKSCUBE_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla chiseled tuff bricks cube before: $(block_name "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z") / $(block_state "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z")"
[ "$(block_name "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z")" = minecraft:chiseled_tuff_bricks ] \
    || fail "the game refused the vanilla chiseled tuff bricks cube: $(block_state "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z")"
ctl tp "$((CHISELEDTUFFBRICKSCUBE_X-1)).5" "$((CHISELEDTUFFBRICKSCUBE_Y+1))" "$((CHISELEDTUFFBRICKSCUBE_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the chiseled tuff bricks cube conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z" 2>&1 || true)
echo "reinforcer on the vanilla chiseled tuff bricks cube: $reply"
ctl wait 6
converted_chiseled_tuff_bricks_cube_id=$(block_name "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z")
converted_chiseled_tuff_bricks_cube_state=$(block_state "$CHISELEDTUFFBRICKSCUBE_X" "$CHISELEDTUFFBRICKSCUBE_Y" "$CHISELEDTUFFBRICKSCUBE_Z")
echo "chiseled tuff bricks cube after the reinforcer: $converted_chiseled_tuff_bricks_cube_id / $converted_chiseled_tuff_bricks_cube_state"
if [ "$SELFTEST" = chiseled-tuff-bricks-cube ]; then
    [ "$converted_chiseled_tuff_bricks_cube_id" = minecraft:chiseled_tuff_bricks ] \
        || fail_selftest "SELFTEST: expected the chiseled tuff bricks cube NOT to convert ($converted_chiseled_tuff_bricks_cube_id)"
fi
[ "$converted_chiseled_tuff_bricks_cube_id" = securitycraft:reinforced_chiseled_tuff_bricks ] \
    || fail "the chiseled tuff bricks cube did not convert to the reinforced counterpart ($converted_chiseled_tuff_bricks_cube_id)"
[ "$converted_chiseled_tuff_bricks_cube_state" = "securitycraft:reinforced_chiseled_tuff_bricks" ] \
    || fail "the converted chiseled tuff bricks cube state is not the bare reinforced id ($converted_chiseled_tuff_bricks_cube_state)"

echo "PASS-chiseled-tuff-bricks-cube: a placed vanilla minecraft:chiseled_tuff_bricks converted to securitycraft:reinforced_chiseled_tuff_bricks with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact (not the op-gated harness commands of phase 56, which stay green in the same leg); the chiseled tuff cube, polished tuff cube, tuff cube, tuff wall, tuff brick wall and all earlier pairs from the earlier phases stayed green"

# 60. THE POLISHED TUFF SLAB PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_polished_tuff_slab blockstate varies only
# type=bottom|double|top (naming the slab, slab_top and the already-carried
# reinforced_polished_tuff cube meshes), the artefact's ReinforcedSlabBlock
# declares WATERLOGGED (oak slab ruling, slice 18), and 26.3's
# minecraft:polished_tuff_slab declares type x waterlogged (6 states), so both
# properties are copied, as the oak slab pair of phase 27 does. The rig reuses
# phase 55's cell verbatim. The harness calls the reinforcer as the owner (op)
# player through gameplay ctl interact with the carried reinforcer selected --
# not through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56's
# guest refusal stays green in the same leg. Any mod-opened menu is closed
# before the click, and the half-height top slab is clicked with no fixed face
# (the phase-27 lesson: its fully exposed top face is the reachable one).
# SELFTEST=polished-tuff-slab inverts the waterlogged copy.
say "phase 60: the polished tuff slab pair copies type and waterlogged"
POLISHEDTUFFSLAB_X=$TUFFCUBE_X; POLISHEDTUFFSLAB_Y=$TUFFCUBE_Y; POLISHEDTUFFSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDTUFFSLAB_X $((POLISHEDTUFFSLAB_Y-1)) $POLISHEDTUFFSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDTUFFSLAB_X $POLISHEDTUFFSLAB_Y $POLISHEDTUFFSLAB_Z minecraft:polished_tuff_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDTUFFSLAB_X-2)) $((POLISHEDTUFFSLAB_Y-1)) $POLISHEDTUFFSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDTUFFSLAB_X-1)) $((POLISHEDTUFFSLAB_Y-2)) $((POLISHEDTUFFSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished tuff slab before: $(block_name "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z") / $(block_state "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")"
[ "$(block_name "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")" = minecraft:polished_tuff_slab ] \
    || fail "the game refused the vanilla polished tuff slab: $(block_state "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")"
[ "$(block_state "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")" = "minecraft:polished_tuff_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished tuff slab lost its non-default state: $(block_state "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")"
ctl tp "$((POLISHEDTUFFSLAB_X-1)).5" "$((POLISHEDTUFFSLAB_Y+1))" "$((POLISHEDTUFFSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished tuff slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished tuff slab: $reply"
ctl wait 6
converted_polished_tuff_slab_id=$(block_name "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")
converted_polished_tuff_slab_state=$(block_state "$POLISHEDTUFFSLAB_X" "$POLISHEDTUFFSLAB_Y" "$POLISHEDTUFFSLAB_Z")
echo "polished tuff slab after the reinforcer: $converted_polished_tuff_slab_id / $converted_polished_tuff_slab_state"
if [ "$SELFTEST" = polished-tuff-slab ]; then
    [ "$converted_polished_tuff_slab_state" = "securitycraft:reinforced_polished_tuff_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_tuff_slab_state)"
fi
[ "$converted_polished_tuff_slab_id" = securitycraft:reinforced_polished_tuff_slab ] \
    || fail "the polished tuff slab did not convert to the reinforced counterpart ($converted_polished_tuff_slab_id)"
[ "$converted_polished_tuff_slab_state" = "securitycraft:reinforced_polished_tuff_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_tuff_slab_state)"

echo "PASS-polished-tuff-slab: a placed vanilla minecraft:polished_tuff_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_tuff_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 61. THE POLISHED TUFF STAIRS PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_polished_tuff_stairs blockstate has 40 variants
# keyed facing/half/shape (the meshes do not vary by waterlogged), the artefact's
# ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false), and 26.3's
# minecraft:polished_tuff_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied -- the settled ruling at this
# gate, correcting slice 16's three-property oak-stair set, which followed the
# model-invariant blockstate (phase 25 used waterlogged=false, the default, so
# its expected state is unchanged). The rig reuses phase 55's cell verbatim. The
# harness calls the reinforcer as the owner (op) player through gameplay ctl
# interact with the carried reinforcer selected -- not through the
# rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated -- so command
# authorization cannot block the conversion; phase 56 stays green in the same leg.
# Any mod-opened menu is closed before the click.
# SELFTEST=polished-tuff-stairs inverts the waterlogged copy.
say "phase 61: the polished tuff stairs pair copies facing, half, shape and waterlogged"
POLISHEDTUFFSTAIRS_X=$TUFFCUBE_X; POLISHEDTUFFSTAIRS_Y=$TUFFCUBE_Y; POLISHEDTUFFSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDTUFFSTAIRS_X $((POLISHEDTUFFSTAIRS_Y-1)) $POLISHEDTUFFSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDTUFFSTAIRS_X $POLISHEDTUFFSTAIRS_Y $POLISHEDTUFFSTAIRS_Z minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDTUFFSTAIRS_X-2)) $((POLISHEDTUFFSTAIRS_Y-1)) $POLISHEDTUFFSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDTUFFSTAIRS_X-1)) $((POLISHEDTUFFSTAIRS_Y-2)) $((POLISHEDTUFFSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished tuff stairs before: $(block_name "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z") / $(block_state "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")"
[ "$(block_name "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")" = minecraft:polished_tuff_stairs ] \
    || fail "the game refused the vanilla polished tuff stairs: $(block_state "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")"
[ "$(block_state "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")" = "minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished tuff stairs lost its non-default state: $(block_state "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")"
ctl tp "$((POLISHEDTUFFSTAIRS_X-1)).5" "$((POLISHEDTUFFSTAIRS_Y+1))" "$((POLISHEDTUFFSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished tuff stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished tuff stairs: $reply"
ctl wait 6
converted_polished_tuff_stairs_id=$(block_name "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")
converted_polished_tuff_stairs_state=$(block_state "$POLISHEDTUFFSTAIRS_X" "$POLISHEDTUFFSTAIRS_Y" "$POLISHEDTUFFSTAIRS_Z")
echo "polished tuff stairs after the reinforcer: $converted_polished_tuff_stairs_id / $converted_polished_tuff_stairs_state"
if [ "$SELFTEST" = polished-tuff-stairs ]; then
    [ "$converted_polished_tuff_stairs_state" = "securitycraft:reinforced_polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_tuff_stairs_state)"
fi
[ "$converted_polished_tuff_stairs_id" = securitycraft:reinforced_polished_tuff_stairs ] \
    || fail "the polished tuff stairs did not convert to the reinforced counterpart ($converted_polished_tuff_stairs_id)"
[ "$converted_polished_tuff_stairs_state" = "securitycraft:reinforced_polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_polished_tuff_stairs_state)"

echo "PASS-polished-tuff-stairs: a placed vanilla minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_tuff_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 62. THE TUFF BRICK SLAB PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_tuff_brick_slab blockstate varies only
# type=bottom|double|top (naming the slab, slab_top meshes and the
# reinforced_tuff_bricks cube mesh carried with this slab for the double
# variant), the artefact's ReinforcedSlabBlock declares WATERLOGGED (slab
# ruling settled in slice 52: copy type+waterlogged), and 26.3's
# minecraft:tuff_brick_slab declares type x waterlogged (6 states), so both
# properties are copied, as the oak and polished tuff slab pairs do. The rig
# reuses phase 55's cell verbatim. The harness calls the reinforcer as the
# owner (op) player through gameplay ctl interact with the carried reinforcer
# selected -- not through the rinfo/rmenu/ropen/rput/rtake harness commands
# phase 56 op-gated -- so command authorization cannot block the conversion;
# phase 56 stays green in the same leg. Any mod-opened menu is closed before
# the click, and the half-height top slab is clicked with look-at up (the
# phase-27/60 lesson).
# SELFTEST=tuff-brick-slab inverts the waterlogged copy.
say "phase 62: the tuff brick slab pair copies type and waterlogged"
TUFFBRICKSLAB_X=$TUFFCUBE_X; TUFFBRICKSLAB_Y=$TUFFCUBE_Y; TUFFBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $TUFFBRICKSLAB_X $((TUFFBRICKSLAB_Y-1)) $TUFFBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKSLAB_X $TUFFBRICKSLAB_Y $TUFFBRICKSLAB_Z minecraft:tuff_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((TUFFBRICKSLAB_X-2)) $((TUFFBRICKSLAB_Y-1)) $TUFFBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFBRICKSLAB_X-1)) $((TUFFBRICKSLAB_Y-2)) $((TUFFBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff brick slab before: $(block_name "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z") / $(block_state "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")"
[ "$(block_name "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")" = minecraft:tuff_brick_slab ] \
    || fail "the game refused the vanilla tuff brick slab: $(block_state "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")"
[ "$(block_state "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")" = "minecraft:tuff_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla tuff brick slab lost its non-default state: $(block_state "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")"
ctl tp "$((TUFFBRICKSLAB_X-1)).5" "$((TUFFBRICKSLAB_Y+1))" "$((TUFFBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff brick slab: $reply"
ctl wait 6
converted_tuff_brick_slab_id=$(block_name "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")
converted_tuff_brick_slab_state=$(block_state "$TUFFBRICKSLAB_X" "$TUFFBRICKSLAB_Y" "$TUFFBRICKSLAB_Z")
echo "tuff brick slab after the reinforcer: $converted_tuff_brick_slab_id / $converted_tuff_brick_slab_state"
if [ "$SELFTEST" = tuff-brick-slab ]; then
    [ "$converted_tuff_brick_slab_state" = "securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_tuff_brick_slab_state)"
fi
[ "$converted_tuff_brick_slab_id" = securitycraft:reinforced_tuff_brick_slab ] \
    || fail "the tuff brick slab did not convert to the reinforced counterpart ($converted_tuff_brick_slab_id)"
[ "$converted_tuff_brick_slab_state" = "securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_tuff_brick_slab_state)"

echo "PASS-tuff-brick-slab: a placed vanilla minecraft:tuff_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_tuff_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 63. THE TUFF BRICK STAIRS PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_tuff_brick_stairs blockstate has 40 variants
# keyed facing/half/shape (the meshes do not vary by waterlogged), the
# artefact's ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false; ruling settled
# slice 52), and 26.3's minecraft:tuff_brick_stairs declares facing x half x
# shape x waterlogged (80 states), so all four properties are copied. The rig
# reuses phase 55's cell verbatim. The harness calls the reinforcer as the
# owner (op) player through gameplay ctl interact with the carried reinforcer
# selected -- not through the rinfo/rmenu/ropen/rput/rtake harness commands
# phase 56 op-gated -- so command authorization cannot block the conversion;
# phase 56 stays green in the same leg. Any mod-opened menu is closed before
# the click.
# SELFTEST=tuff-brick-stairs inverts the waterlogged copy.
say "phase 63: the tuff brick stairs pair copies facing, half, shape and waterlogged"
TUFFBRICKSTAIRS_X=$TUFFCUBE_X; TUFFBRICKSTAIRS_Y=$TUFFCUBE_Y; TUFFBRICKSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $TUFFBRICKSTAIRS_X $((TUFFBRICKSTAIRS_Y-1)) $TUFFBRICKSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKSTAIRS_X $TUFFBRICKSTAIRS_Y $TUFFBRICKSTAIRS_Z minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((TUFFBRICKSTAIRS_X-2)) $((TUFFBRICKSTAIRS_Y-1)) $TUFFBRICKSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFBRICKSTAIRS_X-1)) $((TUFFBRICKSTAIRS_Y-2)) $((TUFFBRICKSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff brick stairs before: $(block_name "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z") / $(block_state "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")"
[ "$(block_name "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")" = minecraft:tuff_brick_stairs ] \
    || fail "the game refused the vanilla tuff brick stairs: $(block_state "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")"
[ "$(block_state "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")" = "minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla tuff brick stairs lost its non-default state: $(block_state "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")"
ctl tp "$((TUFFBRICKSTAIRS_X-1)).5" "$((TUFFBRICKSTAIRS_Y+1))" "$((TUFFBRICKSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff brick stairs: $reply"
ctl wait 6
converted_tuff_brick_stairs_id=$(block_name "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")
converted_tuff_brick_stairs_state=$(block_state "$TUFFBRICKSTAIRS_X" "$TUFFBRICKSTAIRS_Y" "$TUFFBRICKSTAIRS_Z")
echo "tuff brick stairs after the reinforcer: $converted_tuff_brick_stairs_id / $converted_tuff_brick_stairs_state"
if [ "$SELFTEST" = tuff-brick-stairs ]; then
    [ "$converted_tuff_brick_stairs_state" = "securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_tuff_brick_stairs_state)"
fi
[ "$converted_tuff_brick_stairs_id" = securitycraft:reinforced_tuff_brick_stairs ] \
    || fail "the tuff brick stairs did not convert to the reinforced counterpart ($converted_tuff_brick_stairs_id)"
[ "$converted_tuff_brick_stairs_state" = "securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_tuff_brick_stairs_state)"

echo "PASS-tuff-brick-stairs: a placed vanilla minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_tuff_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 64. THE TUFF BRICKS CUBE PAIR: propertyless, like the tuff cube (phase 55).
# The jar's reinforced_tuff_bricks blockstate is a single unnamed variant
# naming the cube mesh (already carried byte-for-byte with the tuff brick
# slab for the double variant, slice 53; parent reinforced_cube_all ->
# reinforced_block), and 26.3's minecraft:tuff_bricks declares an empty
# schema (1 state), so conversion is the bare id with no properties to copy.
# The rig reuses phase 55's cell verbatim. The harness calls the reinforcer
# as the owner (op) player through gameplay ctl interact with the carried
# reinforcer selected -- not through the rinfo/rmenu/ropen/rput/rtake harness
# commands phase 56 op-gated -- so command authorization cannot block the
# conversion; phase 56 stays green in the same leg. Any menu is closed before
# the click.
# SELFTEST=tuff-bricks-cube inverts the conversion.
say "phase 64: the propertyless tuff bricks cube pair converts minecraft:tuff_bricks to securitycraft:reinforced_tuff_bricks"
TUFFBRICKSCUBE_X=$TUFFCUBE_X; TUFFBRICKSCUBE_Y=$TUFFCUBE_Y; TUFFBRICKSCUBE_Z=$TUFFCUBE_Z
ctl command "setblock $TUFFBRICKSCUBE_X $((TUFFBRICKSCUBE_Y-1)) $TUFFBRICKSCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFBRICKSCUBE_X $TUFFBRICKSCUBE_Y $TUFFBRICKSCUBE_Z minecraft:tuff_bricks" >/dev/null
ctl command "setblock $((TUFFBRICKSCUBE_X-2)) $((TUFFBRICKSCUBE_Y-1)) $TUFFBRICKSCUBE_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFBRICKSCUBE_X-1)) $((TUFFBRICKSCUBE_Y-2)) $((TUFFBRICKSCUBE_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff bricks cube before: $(block_name "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z") / $(block_state "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z")"
[ "$(block_name "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z")" = minecraft:tuff_bricks ] \
    || fail "the game refused the vanilla tuff bricks cube: $(block_state "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z")"
ctl tp "$((TUFFBRICKSCUBE_X-1)).5" "$((TUFFBRICKSCUBE_Y+1))" "$((TUFFBRICKSCUBE_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff bricks cube conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff bricks cube: $reply"
ctl wait 6
converted_tuff_bricks_cube_id=$(block_name "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z")
converted_tuff_bricks_cube_state=$(block_state "$TUFFBRICKSCUBE_X" "$TUFFBRICKSCUBE_Y" "$TUFFBRICKSCUBE_Z")
echo "tuff bricks cube after the reinforcer: $converted_tuff_bricks_cube_id / $converted_tuff_bricks_cube_state"
if [ "$SELFTEST" = tuff-bricks-cube ]; then
    [ "$converted_tuff_bricks_cube_id" = minecraft:tuff_bricks ] \
        || fail_selftest "SELFTEST: expected the tuff bricks cube NOT to convert ($converted_tuff_bricks_cube_id)"
fi
[ "$converted_tuff_bricks_cube_id" = securitycraft:reinforced_tuff_bricks ] \
    || fail "the tuff bricks cube did not convert to the reinforced counterpart ($converted_tuff_bricks_cube_id)"
[ "$converted_tuff_bricks_cube_state" = "securitycraft:reinforced_tuff_bricks" ] \
    || fail "the converted tuff bricks cube state is not the bare reinforced id ($converted_tuff_bricks_cube_state)"

echo "PASS-tuff-bricks-cube: a placed vanilla minecraft:tuff_bricks converted to securitycraft:reinforced_tuff_bricks with no properties to copy (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 65. THE TUFF SLAB PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_tuff_slab blockstate varies only
# type=bottom|double|top (naming the slab, slab_top meshes and the
# reinforced_tuff cube mesh already carried for the double variant), the
# artefact's ReinforcedSlabBlock declares WATERLOGGED (slab ruling settled:
# copy type+waterlogged), and 26.3's minecraft:tuff_slab declares type x
# waterlogged (6 states), so both properties are copied, as the oak,
# polished tuff and tuff brick slab pairs do. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected --
# not through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion;
# phase 56 stays green in the same leg. Any mod-opened menu is closed before
# the click, and the half-height top slab is clicked with look-at up (the
# phase-27/60/62 lesson).
# SELFTEST=tuff-slab inverts the waterlogged copy.
say "phase 65: the tuff slab pair copies type and waterlogged"
TUFFSLAB_X=$TUFFCUBE_X; TUFFSLAB_Y=$TUFFCUBE_Y; TUFFSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $TUFFSLAB_X $((TUFFSLAB_Y-1)) $TUFFSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFSLAB_X $TUFFSLAB_Y $TUFFSLAB_Z minecraft:tuff_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((TUFFSLAB_X-2)) $((TUFFSLAB_Y-1)) $TUFFSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFSLAB_X-1)) $((TUFFSLAB_Y-2)) $((TUFFSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff slab before: $(block_name "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z") / $(block_state "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")"
[ "$(block_name "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")" = minecraft:tuff_slab ] \
    || fail "the game refused the vanilla tuff slab: $(block_state "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")"
[ "$(block_state "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")" = "minecraft:tuff_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla tuff slab lost its non-default state: $(block_state "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")"
ctl tp "$((TUFFSLAB_X-1)).5" "$((TUFFSLAB_Y+1))" "$((TUFFSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff slab: $reply"
ctl wait 6
converted_tuff_slab_id=$(block_name "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")
converted_tuff_slab_state=$(block_state "$TUFFSLAB_X" "$TUFFSLAB_Y" "$TUFFSLAB_Z")
echo "tuff slab after the reinforcer: $converted_tuff_slab_id / $converted_tuff_slab_state"
if [ "$SELFTEST" = tuff-slab ]; then
    [ "$converted_tuff_slab_state" = "securitycraft:reinforced_tuff_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_tuff_slab_state)"
fi
[ "$converted_tuff_slab_id" = securitycraft:reinforced_tuff_slab ] \
    || fail "the tuff slab did not convert to the reinforced counterpart ($converted_tuff_slab_id)"
[ "$converted_tuff_slab_state" = "securitycraft:reinforced_tuff_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_tuff_slab_state)"

echo "PASS-tuff-slab: a placed vanilla minecraft:tuff_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_tuff_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 66. THE TUFF STAIRS PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_tuff_stairs blockstate has 40 variants
# keyed facing/half/shape (the meshes do not vary by waterlogged), the
# artefact's ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false; ruling settled
# slice 52), and 26.3's minecraft:tuff_stairs declares facing x half x
# shape x waterlogged (80 states), so all four properties are copied. The rig
# reuses phase 55's cell verbatim. The harness calls the reinforcer as the
# owner (op) player through gameplay ctl interact with the carried reinforcer
# selected -- not through the rinfo/rmenu/ropen/rput/rtake harness commands
# phase 56 op-gated -- so command authorization cannot block the conversion;
# phase 56 stays green in the same leg. Any mod-opened menu is closed before
# the click.
# SELFTEST=tuff-stairs inverts the waterlogged copy.
say "phase 66: the tuff stairs pair copies facing, half, shape and waterlogged"
TUFFSTAIRS_X=$TUFFCUBE_X; TUFFSTAIRS_Y=$TUFFCUBE_Y; TUFFSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $TUFFSTAIRS_X $((TUFFSTAIRS_Y-1)) $TUFFSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $TUFFSTAIRS_X $TUFFSTAIRS_Y $TUFFSTAIRS_Z minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((TUFFSTAIRS_X-2)) $((TUFFSTAIRS_Y-1)) $TUFFSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((TUFFSTAIRS_X-1)) $((TUFFSTAIRS_Y-2)) $((TUFFSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla tuff stairs before: $(block_name "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z") / $(block_state "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")"
[ "$(block_name "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")" = minecraft:tuff_stairs ] \
    || fail "the game refused the vanilla tuff stairs: $(block_state "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")"
[ "$(block_state "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")" = "minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla tuff stairs lost its non-default state: $(block_state "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")"
ctl tp "$((TUFFSTAIRS_X-1)).5" "$((TUFFSTAIRS_Y+1))" "$((TUFFSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the tuff stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla tuff stairs: $reply"
ctl wait 6
converted_tuff_stairs_id=$(block_name "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")
converted_tuff_stairs_state=$(block_state "$TUFFSTAIRS_X" "$TUFFSTAIRS_Y" "$TUFFSTAIRS_Z")
echo "tuff stairs after the reinforcer: $converted_tuff_stairs_id / $converted_tuff_stairs_state"
if [ "$SELFTEST" = tuff-stairs ]; then
    [ "$converted_tuff_stairs_state" = "securitycraft:reinforced_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_tuff_stairs_state)"
fi
[ "$converted_tuff_stairs_id" = securitycraft:reinforced_tuff_stairs ] \
    || fail "the tuff stairs did not convert to the reinforced counterpart ($converted_tuff_stairs_id)"
[ "$converted_tuff_stairs_state" = "securitycraft:reinforced_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_tuff_stairs_state)"

echo "PASS-tuff-stairs: a placed vanilla minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_tuff_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 67. THE ACACIA STAIRS PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_acacia_stairs blockstate has 40 variants
# keyed facing/half/shape (the meshes do not vary by waterlogged), the
# artefact's ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false; ruling settled
# slice 52, re-derived at this gate), and 26.3's minecraft:acacia_stairs
# declares facing x half x shape x waterlogged (80 states), so all four
# properties are copied. The rig reuses phase 55's cell verbatim. The harness
# calls the reinforcer as the owner (op) player through gameplay ctl interact
# with the carried reinforcer selected -- not through the
# rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated -- so
# command authorization cannot block the conversion; phase 56 stays green in
# the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=acacia-stairs inverts the waterlogged copy.
say "phase 67: the acacia stairs pair copies facing, half, shape and waterlogged"
ACACIASTAIRS_X=$TUFFCUBE_X; ACACIASTAIRS_Y=$TUFFCUBE_Y; ACACIASTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $ACACIASTAIRS_X $((ACACIASTAIRS_Y-1)) $ACACIASTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $ACACIASTAIRS_X $ACACIASTAIRS_Y $ACACIASTAIRS_Z minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((ACACIASTAIRS_X-2)) $((ACACIASTAIRS_Y-1)) $ACACIASTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((ACACIASTAIRS_X-1)) $((ACACIASTAIRS_Y-2)) $((ACACIASTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla acacia stairs before: $(block_name "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z") / $(block_state "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")"
[ "$(block_name "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")" = minecraft:acacia_stairs ] \
    || fail "the game refused the vanilla acacia stairs: $(block_state "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")"
[ "$(block_state "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")" = "minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla acacia stairs lost its non-default state: $(block_state "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")"
ctl tp "$((ACACIASTAIRS_X-1)).5" "$((ACACIASTAIRS_Y+1))" "$((ACACIASTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the acacia stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla acacia stairs: $reply"
ctl wait 6
converted_acacia_stairs_id=$(block_name "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")
converted_acacia_stairs_state=$(block_state "$ACACIASTAIRS_X" "$ACACIASTAIRS_Y" "$ACACIASTAIRS_Z")
echo "acacia stairs after the reinforcer: $converted_acacia_stairs_id / $converted_acacia_stairs_state"
if [ "$SELFTEST" = acacia-stairs ]; then
    [ "$converted_acacia_stairs_state" = "securitycraft:reinforced_acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_acacia_stairs_state)"
fi
[ "$converted_acacia_stairs_id" = securitycraft:reinforced_acacia_stairs ] \
    || fail "the acacia stairs did not convert to the reinforced counterpart ($converted_acacia_stairs_id)"
[ "$converted_acacia_stairs_state" = "securitycraft:reinforced_acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_acacia_stairs_state)"

echo "PASS-acacia-stairs: a placed vanilla minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_acacia_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 68. THE ANDESITE STAIRS PAIR: convertTo* copies every property the target
# declares. The jar's reinforced_andesite_stairs blockstate has 40 variants
# keyed facing/half/shape (the meshes do not vary by waterlogged), the
# artefact's ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false; ruling settled
# slice 52, re-derived at this gate), and 26.3's minecraft:andesite_stairs
# declares facing x half x shape x waterlogged (80 states), so all four
# properties are copied. The rig reuses phase 55's cell verbatim. The harness
# calls the reinforcer as the owner (op) player through gameplay ctl interact
# with the carried reinforcer selected -- not through the
# rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated -- so
# command authorization cannot block the conversion; phase 56 stays green in
# the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=andesite-stairs inverts the waterlogged copy.
say "phase 68: the andesite stairs pair copies facing, half, shape and waterlogged"
ANDESITESTAIRS_X=$TUFFCUBE_X; ANDESITESTAIRS_Y=$TUFFCUBE_Y; ANDESITESTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $ANDESITESTAIRS_X $((ANDESITESTAIRS_Y-1)) $ANDESITESTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $ANDESITESTAIRS_X $ANDESITESTAIRS_Y $ANDESITESTAIRS_Z minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((ANDESITESTAIRS_X-2)) $((ANDESITESTAIRS_Y-1)) $ANDESITESTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((ANDESITESTAIRS_X-1)) $((ANDESITESTAIRS_Y-2)) $((ANDESITESTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla andesite stairs before: $(block_name "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z") / $(block_state "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")"
[ "$(block_name "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")" = minecraft:andesite_stairs ] \
    || fail "the game refused the vanilla andesite stairs: $(block_state "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")"
[ "$(block_state "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")" = "minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla andesite stairs lost its non-default state: $(block_state "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")"
ctl tp "$((ANDESITESTAIRS_X-1)).5" "$((ANDESITESTAIRS_Y+1))" "$((ANDESITESTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the andesite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla andesite stairs: $reply"
ctl wait 6
converted_andesite_stairs_id=$(block_name "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")
converted_andesite_stairs_state=$(block_state "$ANDESITESTAIRS_X" "$ANDESITESTAIRS_Y" "$ANDESITESTAIRS_Z")
echo "andesite stairs after the reinforcer: $converted_andesite_stairs_id / $converted_andesite_stairs_state"
if [ "$SELFTEST" = andesite-stairs ]; then
    [ "$converted_andesite_stairs_state" = "securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_andesite_stairs_state)"
fi
[ "$converted_andesite_stairs_id" = securitycraft:reinforced_andesite_stairs ] \
    || fail "the andesite stairs did not convert to the reinforced counterpart ($converted_andesite_stairs_id)"
[ "$converted_andesite_stairs_state" = "securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_andesite_stairs_state)"

echo "PASS-andesite-stairs: a placed vanilla minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_andesite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 69. THE BAMBOO MOSAIC STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_bamboo_mosaic_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:bamboo_mosaic_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=bamboo-mosaic-stairs inverts the waterlogged copy.
say "phase 69: the bamboo mosaic stairs pair copies facing, half, shape and waterlogged"
BAMBOOMOSAICSTAIRS_X=$TUFFCUBE_X; BAMBOOMOSAICSTAIRS_Y=$TUFFCUBE_Y; BAMBOOMOSAICSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $BAMBOOMOSAICSTAIRS_X $((BAMBOOMOSAICSTAIRS_Y-1)) $BAMBOOMOSAICSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $BAMBOOMOSAICSTAIRS_X $BAMBOOMOSAICSTAIRS_Y $BAMBOOMOSAICSTAIRS_Z minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((BAMBOOMOSAICSTAIRS_X-2)) $((BAMBOOMOSAICSTAIRS_Y-1)) $BAMBOOMOSAICSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((BAMBOOMOSAICSTAIRS_X-1)) $((BAMBOOMOSAICSTAIRS_Y-2)) $((BAMBOOMOSAICSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla bamboo mosaic stairs before: $(block_name "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z") / $(block_state "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")"
[ "$(block_name "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")" = minecraft:bamboo_mosaic_stairs ] \
    || fail "the game refused the vanilla bamboo mosaic stairs: $(block_state "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")"
[ "$(block_state "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")" = "minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla bamboo mosaic stairs lost its non-default state: $(block_state "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")"
ctl tp "$((BAMBOOMOSAICSTAIRS_X-1)).5" "$((BAMBOOMOSAICSTAIRS_Y+1))" "$((BAMBOOMOSAICSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the bamboo mosaic stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla bamboo mosaic stairs: $reply"
ctl wait 6
converted_bamboo_mosaic_stairs_id=$(block_name "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")
converted_bamboo_mosaic_stairs_state=$(block_state "$BAMBOOMOSAICSTAIRS_X" "$BAMBOOMOSAICSTAIRS_Y" "$BAMBOOMOSAICSTAIRS_Z")
echo "bamboo mosaic stairs after the reinforcer: $converted_bamboo_mosaic_stairs_id / $converted_bamboo_mosaic_stairs_state"
if [ "$SELFTEST" = bamboo-mosaic-stairs ]; then
    [ "$converted_bamboo_mosaic_stairs_state" = "securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_bamboo_mosaic_stairs_state)"
fi
[ "$converted_bamboo_mosaic_stairs_id" = securitycraft:reinforced_bamboo_mosaic_stairs ] \
    || fail "the bamboo mosaic stairs did not convert to the reinforced counterpart ($converted_bamboo_mosaic_stairs_id)"
[ "$converted_bamboo_mosaic_stairs_state" = "securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_bamboo_mosaic_stairs_state)"

echo "PASS-bamboo-mosaic-stairs: a placed vanilla minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_bamboo_mosaic_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 70. THE BAMBOO STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_bamboo_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:bamboo_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=bamboo-stairs inverts the waterlogged copy.
say "phase 70: the bamboo stairs pair copies facing, half, shape and waterlogged"
BAMBOOSTAIRS_X=$TUFFCUBE_X; BAMBOOSTAIRS_Y=$TUFFCUBE_Y; BAMBOOSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $BAMBOOSTAIRS_X $((BAMBOOSTAIRS_Y-1)) $BAMBOOSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $BAMBOOSTAIRS_X $BAMBOOSTAIRS_Y $BAMBOOSTAIRS_Z minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((BAMBOOSTAIRS_X-2)) $((BAMBOOSTAIRS_Y-1)) $BAMBOOSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((BAMBOOSTAIRS_X-1)) $((BAMBOOSTAIRS_Y-2)) $((BAMBOOSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla bamboo stairs before: $(block_name "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z") / $(block_state "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")"
[ "$(block_name "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")" = minecraft:bamboo_stairs ] \
    || fail "the game refused the vanilla bamboo stairs: $(block_state "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")"
[ "$(block_state "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")" = "minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla bamboo stairs lost its non-default state: $(block_state "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")"
ctl tp "$((BAMBOOSTAIRS_X-1)).5" "$((BAMBOOSTAIRS_Y+1))" "$((BAMBOOSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the bamboo stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla bamboo stairs: $reply"
ctl wait 6
converted_bamboo_stairs_id=$(block_name "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")
converted_bamboo_stairs_state=$(block_state "$BAMBOOSTAIRS_X" "$BAMBOOSTAIRS_Y" "$BAMBOOSTAIRS_Z")
echo "bamboo stairs after the reinforcer: $converted_bamboo_stairs_id / $converted_bamboo_stairs_state"
if [ "$SELFTEST" = bamboo-stairs ]; then
    [ "$converted_bamboo_stairs_state" = "securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_bamboo_stairs_state)"
fi
[ "$converted_bamboo_stairs_id" = securitycraft:reinforced_bamboo_stairs ] \
    || fail "the bamboo stairs did not convert to the reinforced counterpart ($converted_bamboo_stairs_id)"
[ "$converted_bamboo_stairs_state" = "securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_bamboo_stairs_state)"

echo "PASS-bamboo-stairs: a placed vanilla minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_bamboo_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# 71. THE BIRCH STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_birch_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:birch_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=birch-stairs inverts the waterlogged copy.
say "phase 71: the birch stairs pair copies facing, half, shape and waterlogged"
BIRCHSTAIRS_X=$TUFFCUBE_X; BIRCHSTAIRS_Y=$TUFFCUBE_Y; BIRCHSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $BIRCHSTAIRS_X $((BIRCHSTAIRS_Y-1)) $BIRCHSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $BIRCHSTAIRS_X $BIRCHSTAIRS_Y $BIRCHSTAIRS_Z minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((BIRCHSTAIRS_X-2)) $((BIRCHSTAIRS_Y-1)) $BIRCHSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((BIRCHSTAIRS_X-1)) $((BIRCHSTAIRS_Y-2)) $((BIRCHSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla birch stairs before: $(block_name "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z") / $(block_state "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")"
[ "$(block_name "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")" = minecraft:birch_stairs ] \
    || fail "the game refused the vanilla birch stairs: $(block_state "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")"
[ "$(block_state "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")" = "minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla birch stairs lost its non-default state: $(block_state "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")"
ctl tp "$((BIRCHSTAIRS_X-1)).5" "$((BIRCHSTAIRS_Y+1))" "$((BIRCHSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the birch stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla birch stairs: $reply"
ctl wait 6
converted_birch_stairs_id=$(block_name "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")
converted_birch_stairs_state=$(block_state "$BIRCHSTAIRS_X" "$BIRCHSTAIRS_Y" "$BIRCHSTAIRS_Z")
echo "birch stairs after the reinforcer: $converted_birch_stairs_id / $converted_birch_stairs_state"
if [ "$SELFTEST" = birch-stairs ]; then
    [ "$converted_birch_stairs_state" = "securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_birch_stairs_state)"
fi
[ "$converted_birch_stairs_id" = securitycraft:reinforced_birch_stairs ] \
    || fail "the birch stairs did not convert to the reinforced counterpart ($converted_birch_stairs_id)"
[ "$converted_birch_stairs_state" = "securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_birch_stairs_state)"

echo "PASS-birch-stairs: a placed vanilla minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_birch_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 72. THE BLACKSTONE STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_blackstone_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:blackstone_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=blackstone-stairs inverts the waterlogged copy.
say "phase 72: the blackstone stairs pair copies facing, half, shape and waterlogged"
BLACKSTONESTAIRS_X=$TUFFCUBE_X; BLACKSTONESTAIRS_Y=$TUFFCUBE_Y; BLACKSTONESTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $BLACKSTONESTAIRS_X $((BLACKSTONESTAIRS_Y-1)) $BLACKSTONESTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $BLACKSTONESTAIRS_X $BLACKSTONESTAIRS_Y $BLACKSTONESTAIRS_Z minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((BLACKSTONESTAIRS_X-2)) $((BLACKSTONESTAIRS_Y-1)) $BLACKSTONESTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((BLACKSTONESTAIRS_X-1)) $((BLACKSTONESTAIRS_Y-2)) $((BLACKSTONESTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla blackstone stairs before: $(block_name "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z") / $(block_state "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")"
[ "$(block_name "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")" = minecraft:blackstone_stairs ] \
    || fail "the game refused the vanilla blackstone stairs: $(block_state "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")"
[ "$(block_state "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")" = "minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla blackstone stairs lost its non-default state: $(block_state "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")"
ctl tp "$((BLACKSTONESTAIRS_X-1)).5" "$((BLACKSTONESTAIRS_Y+1))" "$((BLACKSTONESTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the blackstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla blackstone stairs: $reply"
ctl wait 6
converted_blackstone_stairs_id=$(block_name "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")
converted_blackstone_stairs_state=$(block_state "$BLACKSTONESTAIRS_X" "$BLACKSTONESTAIRS_Y" "$BLACKSTONESTAIRS_Z")
echo "blackstone stairs after the reinforcer: $converted_blackstone_stairs_id / $converted_blackstone_stairs_state"
if [ "$SELFTEST" = blackstone-stairs ]; then
    [ "$converted_blackstone_stairs_state" = "securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_blackstone_stairs_state)"
fi
[ "$converted_blackstone_stairs_id" = securitycraft:reinforced_blackstone_stairs ] \
    || fail "the blackstone stairs did not convert to the reinforced counterpart ($converted_blackstone_stairs_id)"
[ "$converted_blackstone_stairs_state" = "securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_blackstone_stairs_state)"

echo "PASS-blackstone-stairs: a placed vanilla minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_blackstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 73. THE BRICK STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_brick_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:brick_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=brick-stairs inverts the waterlogged copy.
say "phase 73: the brick stairs pair copies facing, half, shape and waterlogged"
BRICKSTAIRS_X=$TUFFCUBE_X; BRICKSTAIRS_Y=$TUFFCUBE_Y; BRICKSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $BRICKSTAIRS_X $((BRICKSTAIRS_Y-1)) $BRICKSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $BRICKSTAIRS_X $BRICKSTAIRS_Y $BRICKSTAIRS_Z minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((BRICKSTAIRS_X-2)) $((BRICKSTAIRS_Y-1)) $BRICKSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((BRICKSTAIRS_X-1)) $((BRICKSTAIRS_Y-2)) $((BRICKSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla brick stairs before: $(block_name "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z") / $(block_state "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")"
[ "$(block_name "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")" = minecraft:brick_stairs ] \
    || fail "the game refused the vanilla brick stairs: $(block_state "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")"
[ "$(block_state "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")" = "minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla brick stairs lost its non-default state: $(block_state "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")"
ctl tp "$((BRICKSTAIRS_X-1)).5" "$((BRICKSTAIRS_Y+1))" "$((BRICKSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla brick stairs: $reply"
ctl wait 6
converted_brick_stairs_id=$(block_name "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")
converted_brick_stairs_state=$(block_state "$BRICKSTAIRS_X" "$BRICKSTAIRS_Y" "$BRICKSTAIRS_Z")
echo "brick stairs after the reinforcer: $converted_brick_stairs_id / $converted_brick_stairs_state"
if [ "$SELFTEST" = brick-stairs ]; then
    [ "$converted_brick_stairs_state" = "securitycraft:reinforced_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_brick_stairs_state)"
fi
[ "$converted_brick_stairs_id" = securitycraft:reinforced_brick_stairs ] \
    || fail "the brick stairs did not convert to the reinforced counterpart ($converted_brick_stairs_id)"
[ "$converted_brick_stairs_state" = "securitycraft:reinforced_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_brick_stairs_state)"

echo "PASS-brick-stairs: a placed vanilla minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 74. THE CHERRY STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_cherry_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:cherry_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=cherry-stairs inverts the waterlogged copy.
say "phase 74: the cherry stairs pair copies facing, half, shape and waterlogged"
CHERRYSTAIRS_X=$TUFFCUBE_X; CHERRYSTAIRS_Y=$TUFFCUBE_Y; CHERRYSTAIRS_Z=$TUFFCUBE_Z
ctl command "setblock $CHERRYSTAIRS_X $((CHERRYSTAIRS_Y-1)) $CHERRYSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $CHERRYSTAIRS_X $CHERRYSTAIRS_Y $CHERRYSTAIRS_Z minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CHERRYSTAIRS_X-2)) $((CHERRYSTAIRS_Y-1)) $CHERRYSTAIRS_Z minecraft:stone" >/dev/null
ctl command "setblock $((CHERRYSTAIRS_X-1)) $((CHERRYSTAIRS_Y-2)) $((CHERRYSTAIRS_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cherry stairs before: $(block_name "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z") / $(block_state "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")"
[ "$(block_name "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")" = minecraft:cherry_stairs ] \
    || fail "the game refused the vanilla cherry stairs: $(block_state "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")"
[ "$(block_state "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")" = "minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla cherry stairs lost its non-default state: $(block_state "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")"
ctl tp "$((CHERRYSTAIRS_X-1)).5" "$((CHERRYSTAIRS_Y+1))" "$((CHERRYSTAIRS_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cherry stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z" 2>&1 || true)
echo "reinforcer on the vanilla cherry stairs: $reply"
ctl wait 6
converted_cherry_stairs_id=$(block_name "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")
converted_cherry_stairs_state=$(block_state "$CHERRYSTAIRS_X" "$CHERRYSTAIRS_Y" "$CHERRYSTAIRS_Z")
echo "cherry stairs after the reinforcer: $converted_cherry_stairs_id / $converted_cherry_stairs_state"
if [ "$SELFTEST" = cherry-stairs ]; then
    [ "$converted_cherry_stairs_state" = "securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cherry_stairs_state)"
fi
[ "$converted_cherry_stairs_id" = securitycraft:reinforced_cherry_stairs ] \
    || fail "the cherry stairs did not convert to the reinforced counterpart ($converted_cherry_stairs_id)"
[ "$converted_cherry_stairs_state" = "securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cherry_stairs_state)"

echo "PASS-cherry-stairs: a placed vanilla minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_cherry_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 75. THE COBBLED DEEPSLATE STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_cobbled_deepslate_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:cobbled_deepslate_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=cobbled-deepslate-stairs inverts the waterlogged copy.
say "phase 75: the cobbled deepslate stairs pair copies facing, half, shape and waterlogged"
COBBLEDX=$TUFFCUBE_X; COBBLEDY=$TUFFCUBE_Y; COBBLEDZ=$TUFFCUBE_Z
ctl command "setblock $COBBLEDX $((COBBLEDY-1)) $COBBLEDZ minecraft:stone" >/dev/null
ctl command "setblock $COBBLEDX $COBBLEDY $COBBLEDZ minecraft:cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((COBBLEDX-2)) $((COBBLEDY-1)) $COBBLEDZ minecraft:stone" >/dev/null
ctl command "setblock $((COBBLEDX-1)) $((COBBLEDY-2)) $((COBBLEDZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cobbled deepslate stairs before: $(block_name "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ") / $(block_state "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")"
[ "$(block_name "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")" = minecraft:cobbled_deepslate_stairs ] \
    || fail "the game refused the vanilla cobbled deepslate stairs: $(block_state "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")"
[ "$(block_state "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")" = "minecraft:cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla cobbled deepslate stairs lost its non-default state: $(block_state "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")"
ctl tp "$((COBBLEDX-1)).5" "$((COBBLEDY+1))" "$((COBBLEDZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cobbled deepslate stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ" 2>&1 || true)
echo "reinforcer on the vanilla cobbled deepslate stairs: $reply"
ctl wait 6
converted_cobbled_id=$(block_name "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")
converted_cobbled_state=$(block_state "$COBBLEDX" "$COBBLEDY" "$COBBLEDZ")
echo "cobbled deepslate stairs after the reinforcer: $converted_cobbled_id / $converted_cobbled_state"
if [ "$SELFTEST" = cobbled-deepslate-stairs ]; then
    [ "$converted_cobbled_state" = "securitycraft:reinforced_cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cobbled_state)"
fi
[ "$converted_cobbled_id" = securitycraft:reinforced_cobbled_deepslate_stairs ] \
    || fail "the cobbled deepslate stairs did not convert to the reinforced counterpart ($converted_cobbled_id)"
[ "$converted_cobbled_state" = "securitycraft:reinforced_cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cobbled_state)"

echo "PASS-cobbled-deepslate-stairs: a placed vanilla minecraft:cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_cobbled_deepslate_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 76. THE COBBLESTONE STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_cobblestone_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:cobblestone_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=cobblestone-stairs inverts the waterlogged copy.
say "phase 76: the cobblestone stairs pair copies facing, half, shape and waterlogged"
COBBLESTONEX=$TUFFCUBE_X; COBBLESTONEY=$TUFFCUBE_Y; COBBLESTONEZ=$TUFFCUBE_Z
ctl command "setblock $COBBLESTONEX $((COBBLESTONEY-1)) $COBBLESTONEZ minecraft:stone" >/dev/null
ctl command "setblock $COBBLESTONEX $COBBLESTONEY $COBBLESTONEZ minecraft:cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((COBBLESTONEX-2)) $((COBBLESTONEY-1)) $COBBLESTONEZ minecraft:stone" >/dev/null
ctl command "setblock $((COBBLESTONEX-1)) $((COBBLESTONEY-2)) $((COBBLESTONEZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cobblestone stairs before: $(block_name "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ") / $(block_state "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")"
[ "$(block_name "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")" = minecraft:cobblestone_stairs ] \
    || fail "the game refused the vanilla cobblestone stairs: $(block_state "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")"
[ "$(block_state "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")" = "minecraft:cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla cobblestone stairs lost its non-default state: $(block_state "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")"
ctl tp "$((COBBLESTONEX-1)).5" "$((COBBLESTONEY+1))" "$((COBBLESTONEZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cobblestone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ" 2>&1 || true)
echo "reinforcer on the vanilla cobblestone stairs: $reply"
ctl wait 6
converted_cobblestone_id=$(block_name "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")
converted_cobblestone_state=$(block_state "$COBBLESTONEX" "$COBBLESTONEY" "$COBBLESTONEZ")
echo "cobblestone stairs after the reinforcer: $converted_cobblestone_id / $converted_cobblestone_state"
if [ "$SELFTEST" = cobblestone-stairs ]; then
    [ "$converted_cobblestone_state" = "securitycraft:reinforced_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cobblestone_state)"
fi
[ "$converted_cobblestone_id" = securitycraft:reinforced_cobblestone_stairs ] \
    || fail "the cobblestone stairs did not convert to the reinforced counterpart ($converted_cobblestone_id)"
[ "$converted_cobblestone_state" = "securitycraft:reinforced_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cobblestone_state)"

echo "PASS-cobblestone-stairs: a placed vanilla minecraft:cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_cobblestone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 77. THE CRIMSON STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_crimson_stairs blockstate has
# 40 variants keyed facing/half/shape (the meshes do not vary by waterlogged),
# the artefact's ReinforcedStairsBlock declares its own WATERLOGGED and
# implements SimpleWaterloggedBlock (default north/bottom/straight/false;
# ruling settled slice 52, re-derived at this gate), and 26.3's
# minecraft:crimson_stairs declares facing x half x shape x waterlogged
# (80 states), so all four properties are copied. The rig reuses phase 55's
# cell verbatim. The harness calls the reinforcer as the owner (op) player
# through gameplay ctl interact with the carried reinforcer selected -- not
# through the rinfo/rmenu/ropen/rput/rtake harness commands phase 56
# op-gated -- so command authorization cannot block the conversion; phase 56
# stays green in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=crimson-stairs inverts the waterlogged copy.
say "phase 77: the crimson stairs pair copies facing, half, shape and waterlogged"
CRIMSONX=$TUFFCUBE_X; CRIMSONY=$TUFFCUBE_Y; CRIMSONZ=$TUFFCUBE_Z
ctl command "setblock $CRIMSONX $((CRIMSONY-1)) $CRIMSONZ minecraft:stone" >/dev/null
ctl command "setblock $CRIMSONX $CRIMSONY $CRIMSONZ minecraft:crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CRIMSONX-2)) $((CRIMSONY-1)) $CRIMSONZ minecraft:stone" >/dev/null
ctl command "setblock $((CRIMSONX-1)) $((CRIMSONY-2)) $((CRIMSONZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla crimson stairs before: $(block_name "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ") / $(block_state "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")"
[ "$(block_name "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")" = minecraft:crimson_stairs ] \
    || fail "the game refused the vanilla crimson stairs: $(block_state "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")"
[ "$(block_state "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")" = "minecraft:crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla crimson stairs lost its non-default state: $(block_state "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")"
ctl tp "$((CRIMSONX-1)).5" "$((CRIMSONY+1))" "$((CRIMSONZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the crimson stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ" 2>&1 || true)
echo "reinforcer on the vanilla crimson stairs: $reply"
ctl wait 6
converted_crimson_id=$(block_name "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")
converted_crimson_state=$(block_state "$CRIMSONX" "$CRIMSONY" "$CRIMSONZ")
echo "crimson stairs after the reinforcer: $converted_crimson_id / $converted_crimson_state"
if [ "$SELFTEST" = crimson-stairs ]; then
    [ "$converted_crimson_state" = "securitycraft:reinforced_crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_crimson_state)"
fi
[ "$converted_crimson_id" = securitycraft:reinforced_crimson_stairs ] \
    || fail "the crimson stairs did not convert to the reinforced counterpart ($converted_crimson_id)"
[ "$converted_crimson_state" = "securitycraft:reinforced_crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_crimson_state)"

echo "PASS-crimson-stairs: a placed vanilla minecraft:crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_crimson_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# 78. THE CRYSTAL QUARTZ STAIRS PAIR: convertTo* copies every property the
# target declares. The jar's reinforced_crystal_quartz_stairs and its
# counterpart crystal_quartz_stairs blockstates each have 40 variants keyed
# facing/half/shape (the meshes do not vary by waterlogged), the artefact's
# ReinforcedStairsBlock declares its own WATERLOGGED and implements
# SimpleWaterloggedBlock (default north/bottom/straight/false; ruling
# settled slice 52, re-derived at this gate), and the
# minecraft:quartz_stairs template both carried blocks declare carries
# facing x half x shape x waterlogged (80 states), so all four properties
# are copied. The counterpart is the jar's own
# securitycraft:crystal_quartz_stairs (its crafting and stonecutting recipes
# result in that id), not a minecraft: block; this slice carries that plain
# block here too (gate COUNTERPART verdict: carry-it-here) so the placed
# counterpart exists in game. The rig reuses phase 55's cell verbatim. The
# harness calls the reinforcer as the owner (op) player through gameplay
# ctl interact with the carried reinforcer selected -- not through the
# rinfo/rmenu/ropen/rput/rtake harness commands phase 56 op-gated -- so
# command authorization cannot block the conversion; phase 56 stays green
# in the same leg. Any mod-opened menu is closed before the click.
# SELFTEST=crystal-quartz-stairs inverts the waterlogged copy.
say "phase 78: the crystal quartz stairs pair copies facing, half, shape and waterlogged"
CRYSTALX=$TUFFCUBE_X; CRYSTALY=$TUFFCUBE_Y; CRYSTALZ=$TUFFCUBE_Z
ctl command "setblock $CRYSTALX $((CRYSTALY-1)) $CRYSTALZ minecraft:stone" >/dev/null
ctl command "setblock $CRYSTALX $CRYSTALY $CRYSTALZ securitycraft:crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CRYSTALX-2)) $((CRYSTALY-1)) $CRYSTALZ minecraft:stone" >/dev/null
ctl command "setblock $((CRYSTALX-1)) $((CRYSTALY-2)) $((CRYSTALZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "counterpart crystal quartz stairs before: $(block_name "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ") / $(block_state "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")"
[ "$(block_name "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")" = securitycraft:crystal_quartz_stairs ] \
    || fail "the game refused the counterpart crystal quartz stairs: $(block_state "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")"
[ "$(block_state "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")" = "securitycraft:crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed counterpart crystal quartz stairs lost its non-default state: $(block_state "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")"
ctl tp "$((CRYSTALX-1)).5" "$((CRYSTALY+1))" "$((CRYSTALZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the crystal quartz stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ" 2>&1 || true)
echo "reinforcer on the counterpart crystal quartz stairs: $reply"
ctl wait 6
converted_crystal_id=$(block_name "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")
converted_crystal_state=$(block_state "$CRYSTALX" "$CRYSTALY" "$CRYSTALZ")
echo "crystal quartz stairs after the reinforcer: $converted_crystal_id / $converted_crystal_state"
if [ "$SELFTEST" = crystal-quartz-stairs ]; then
    [ "$converted_crystal_state" = "securitycraft:reinforced_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_crystal_state)"
fi
[ "$converted_crystal_id" = securitycraft:reinforced_crystal_quartz_stairs ] \
    || fail "the crystal quartz stairs did not convert to the reinforced counterpart ($converted_crystal_id)"
[ "$converted_crystal_state" = "securitycraft:reinforced_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_crystal_state)"

echo "PASS-crystal-quartz-stairs: a placed counterpart securitycraft:crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_crystal_quartz_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 79: the cut copper stairs pair copies all four properties. The
# counterpart is vanilla minecraft:cut_copper_stairs (gate verdict: no
# jar-own securitycraft:cut_copper_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states; oxidation/wax are
# separate block ids, out of scope), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-78 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=cut-copper-stairs inverts the waterlogged copy.
say "phase 79: the cut copper stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cut copper stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:cut_copper_stairs ] \
    || fail "the game refused the vanilla cut copper stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla cut copper stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cut copper stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla cut copper stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "cut copper stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = cut-copper-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_cut_copper_stairs ] \
    || fail "the cut copper stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-cut-copper-stairs: a placed vanilla minecraft:cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_cut_copper_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 80: the dark oak stairs pair copies all four properties. The
# counterpart is vanilla minecraft:dark_oak_stairs (gate verdict: no
# jar-own securitycraft:dark_oak_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-79 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=dark-oak-stairs inverts the waterlogged copy.
say "phase 80: the dark oak stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla dark oak stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:dark_oak_stairs ] \
    || fail "the game refused the vanilla dark oak stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla dark oak stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the dark oak stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla dark oak stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "dark oak stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = dark-oak-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_dark_oak_stairs ] \
    || fail "the dark oak stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-dark-oak-stairs: a placed vanilla minecraft:dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_dark_oak_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 81: the dark prismarine stairs pair copies all four properties. The
# counterpart is vanilla minecraft:dark_prismarine_stairs (gate verdict: no
# jar-own securitycraft:dark_prismarine_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-80 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=dark-prismarine-stairs inverts the waterlogged copy.
say "phase 81: the dark prismarine stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla dark prismarine stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:dark_prismarine_stairs ] \
    || fail "the game refused the vanilla dark prismarine stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla dark prismarine stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the dark prismarine stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla dark prismarine stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "dark prismarine stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = dark-prismarine-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_dark_prismarine_stairs ] \
    || fail "the dark prismarine stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-dark-prismarine-stairs: a placed vanilla minecraft:dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_dark_prismarine_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 82: the deepslate brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:deepslate_brick_stairs (gate verdict: no
# jar-own securitycraft:deepslate_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-81 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=deepslate-brick-stairs inverts the waterlogged copy.
say "phase 82: the deepslate brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:deepslate_brick_stairs ] \
    || fail "the game refused the vanilla deepslate brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla deepslate brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla deepslate brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "deepslate brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = deepslate-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_deepslate_brick_stairs ] \
    || fail "the deepslate brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-deepslate-brick-stairs: a placed vanilla minecraft:deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_deepslate_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 83: the deepslate tile stairs pair copies all four properties. The
# counterpart is vanilla minecraft:deepslate_tile_stairs (gate verdict: no
# jar-own securitycraft:deepslate_tile_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-82 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=deepslate-tile-stairs inverts the waterlogged copy.
say "phase 83: the deepslate tile stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate tile stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:deepslate_tile_stairs ] \
    || fail "the game refused the vanilla deepslate tile stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla deepslate tile stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate tile stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla deepslate tile stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "deepslate tile stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = deepslate-tile-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_deepslate_tile_stairs ] \
    || fail "the deepslate tile stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-deepslate-tile-stairs: a placed vanilla minecraft:deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_deepslate_tile_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 84: the diorite stairs pair copies all four properties. The
# counterpart is vanilla minecraft:diorite_stairs (gate verdict: no
# jar-own securitycraft:diorite_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-83 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=diorite-stairs inverts the waterlogged copy.
say "phase 84: the diorite stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla diorite stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:diorite_stairs ] \
    || fail "the game refused the vanilla diorite stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla diorite stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the diorite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla diorite stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "diorite stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = diorite-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_diorite_stairs ] \
    || fail "the diorite stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-diorite-stairs: a placed vanilla minecraft:diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_diorite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 85: the end stone brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:end_stone_brick_stairs (gate verdict: no
# jar-own securitycraft:end_stone_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-84 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=end-stone-brick-stairs inverts the waterlogged copy.
say "phase 85: the end stone brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla end stone brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:end_stone_brick_stairs ] \
    || fail "the game refused the vanilla end stone brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla end stone brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the end stone brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla end stone brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "end stone brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = end-stone-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_end_stone_brick_stairs ] \
    || fail "the end stone brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-end-stone-brick-stairs: a placed vanilla minecraft:end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_end_stone_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"

# Phase 86: the exposed cut copper stairs pair copies all four properties. The
# counterpart is vanilla minecraft:exposed_cut_copper_stairs (gate verdict: no
# jar-own securitycraft:exposed_cut_copper_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-85 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=exposed-cut-copper-stairs inverts the waterlogged copy.
say "phase 86: the exposed cut copper stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla exposed cut copper stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:exposed_cut_copper_stairs ] \
    || fail "the game refused the vanilla exposed cut copper stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla exposed cut copper stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the exposed cut copper stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla exposed cut copper stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "exposed cut copper stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = exposed-cut-copper-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_exposed_cut_copper_stairs ] \
    || fail "the exposed cut copper stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-exposed-cut-copper-stairs: a placed vanilla minecraft:exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_exposed_cut_copper_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 87: the granite stairs pair copies all four properties. The
# counterpart is vanilla minecraft:granite_stairs (gate verdict: no
# jar-own securitycraft:granite_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-86 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=granite-stairs inverts the waterlogged copy.
say "phase 87: the granite stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla granite stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:granite_stairs ] \
    || fail "the game refused the vanilla granite stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla granite stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the granite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla granite stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "granite stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = granite-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_granite_stairs ] \
    || fail "the granite stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-granite-stairs: a placed vanilla minecraft:granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_granite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 88: the jungle stairs pair copies all four properties. The
# counterpart is vanilla minecraft:jungle_stairs (gate verdict: no
# jar-own securitycraft:jungle_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-87 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=jungle-stairs inverts the waterlogged copy.
say "phase 88: the jungle stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla jungle stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:jungle_stairs ] \
    || fail "the game refused the vanilla jungle stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla jungle stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the jungle stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla jungle stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "jungle stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = jungle-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_jungle_stairs ] \
    || fail "the jungle stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-jungle-stairs: a placed vanilla minecraft:jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_jungle_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 89: the mangrove stairs pair copies all four properties. The
# counterpart is vanilla minecraft:mangrove_stairs (gate verdict: no
# jar-own securitycraft:mangrove_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-88 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=mangrove-stairs inverts the waterlogged copy.
say "phase 89: the mangrove stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mangrove stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:mangrove_stairs ] \
    || fail "the game refused the vanilla mangrove stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla mangrove stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mangrove stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla mangrove stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "mangrove stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = mangrove-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_mangrove_stairs ] \
    || fail "the mangrove stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-mangrove-stairs: a placed vanilla minecraft:mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_mangrove_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 90: the mossy cobblestone stairs pair copies all four properties. The
# counterpart is vanilla minecraft:mossy_cobblestone_stairs (gate verdict: no
# jar-own securitycraft:mossy_cobblestone_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-89 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=mossy-cobblestone-stairs inverts the waterlogged copy.
say "phase 90: the mossy cobblestone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy cobblestone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:mossy_cobblestone_stairs ] \
    || fail "the game refused the vanilla mossy cobblestone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla mossy cobblestone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy cobblestone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla mossy cobblestone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "mossy cobblestone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = mossy-cobblestone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_mossy_cobblestone_stairs ] \
    || fail "the mossy cobblestone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-mossy-cobblestone-stairs: a placed vanilla minecraft:mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_mossy_cobblestone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 91: the mossy stone brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:mossy_stone_brick_stairs (gate verdict: no
# jar-own securitycraft:mossy_stone_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-90 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=mossy-stone-brick-stairs inverts the waterlogged copy.
say "phase 91: the mossy stone brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy stone brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:mossy_stone_brick_stairs ] \
    || fail "the game refused the vanilla mossy stone brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla mossy stone brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy stone brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla mossy stone brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "mossy stone brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = mossy-stone-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_mossy_stone_brick_stairs ] \
    || fail "the mossy stone brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-mossy-stone-brick-stairs: a placed vanilla minecraft:mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_mossy_stone_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 92: the mud brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:mud_brick_stairs (gate verdict: no
# jar-own securitycraft:mud_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-91 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=mud-brick-stairs inverts the waterlogged copy.
say "phase 92: the mud brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mud brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:mud_brick_stairs ] \
    || fail "the game refused the vanilla mud brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla mud brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mud brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla mud brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "mud brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = mud-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_mud_brick_stairs ] \
    || fail "the mud brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-mud-brick-stairs: a placed vanilla minecraft:mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_mud_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 93: the nether brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:nether_brick_stairs (gate verdict: no
# jar-own securitycraft:nether_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-92 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=nether-brick-stairs inverts the waterlogged copy.
say "phase 93: the nether brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla nether brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:nether_brick_stairs ] \
    || fail "the game refused the vanilla nether brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla nether brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the nether brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla nether brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "nether brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = nether-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_nether_brick_stairs ] \
    || fail "the nether brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-nether-brick-stairs: a placed vanilla minecraft:nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_nether_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 94: the oxidized cut copper stairs pair copies all four properties. The
# counterpart is vanilla minecraft:oxidized_cut_copper_stairs (gate verdict: no
# jar-own securitycraft:oxidized_cut_copper_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-93 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=oxidized-cut-copper-stairs inverts the waterlogged copy.
say "phase 94: the oxidized cut copper stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla oxidized cut copper stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:oxidized_cut_copper_stairs ] \
    || fail "the game refused the vanilla oxidized cut copper stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla oxidized cut copper stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the oxidized cut copper stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla oxidized cut copper stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "oxidized cut copper stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = oxidized-cut-copper-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_oxidized_cut_copper_stairs ] \
    || fail "the oxidized cut copper stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-oxidized-cut-copper-stairs: a placed vanilla minecraft:oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_oxidized_cut_copper_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 95: the polished andesite stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_andesite_stairs (gate verdict: no
# jar-own securitycraft:polished_andesite_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-94 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-andesite-stairs inverts the waterlogged copy.
say "phase 95: the polished andesite stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished andesite stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_andesite_stairs ] \
    || fail "the game refused the vanilla polished andesite stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished andesite stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished andesite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished andesite stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished andesite stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-andesite-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_andesite_stairs ] \
    || fail "the polished andesite stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-andesite-stairs: a placed vanilla minecraft:polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_andesite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 96: the polished blackstone brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_blackstone_brick_stairs (gate verdict: no
# jar-own securitycraft:polished_blackstone_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-95 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-blackstone-brick-stairs inverts the waterlogged copy.
say "phase 96: the polished blackstone brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_blackstone_brick_stairs ] \
    || fail "the game refused the vanilla polished blackstone brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished blackstone brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished blackstone brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished blackstone brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-blackstone-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_blackstone_brick_stairs ] \
    || fail "the polished blackstone brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-blackstone-brick-stairs: a placed vanilla minecraft:polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_blackstone_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 97: the polished blackstone stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_blackstone_stairs (gate verdict: no
# jar-own securitycraft:polished_blackstone_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-96 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-blackstone-stairs inverts the waterlogged copy.
say "phase 97: the polished blackstone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_blackstone_stairs ] \
    || fail "the game refused the vanilla polished blackstone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished blackstone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished blackstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished blackstone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-blackstone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_blackstone_stairs ] \
    || fail "the polished blackstone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-blackstone-stairs: a placed vanilla minecraft:polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_blackstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 98: the polished deepslate stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_deepslate_stairs (gate verdict: no
# jar-own securitycraft:polished_deepslate_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-97 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-deepslate-stairs inverts the waterlogged copy.
say "phase 98: the polished deepslate stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished deepslate stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_deepslate_stairs ] \
    || fail "the game refused the vanilla polished deepslate stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished deepslate stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished deepslate stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished deepslate stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished deepslate stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-deepslate-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_deepslate_stairs ] \
    || fail "the polished deepslate stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-deepslate-stairs: a placed vanilla minecraft:polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_deepslate_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 99: the polished diorite stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_diorite_stairs (gate verdict: no
# jar-own securitycraft:polished_diorite_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-98 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-diorite-stairs inverts the waterlogged copy.
say "phase 99: the polished diorite stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished diorite stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_diorite_stairs ] \
    || fail "the game refused the vanilla polished diorite stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished diorite stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished diorite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished diorite stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished diorite stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-diorite-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_diorite_stairs ] \
    || fail "the polished diorite stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-diorite-stairs: a placed vanilla minecraft:polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_diorite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 100: the polished granite stairs pair copies all four properties. The
# counterpart is vanilla minecraft:polished_granite_stairs (gate verdict: no
# jar-own securitycraft:polished_granite_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-99 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=polished-granite-stairs inverts the waterlogged copy.
say "phase 100: the polished granite stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished granite stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:polished_granite_stairs ] \
    || fail "the game refused the vanilla polished granite stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla polished granite stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the polished granite stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla polished granite stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "polished granite stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = polished-granite-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_polished_granite_stairs ] \
    || fail "the polished granite stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-polished-granite-stairs: a placed vanilla minecraft:polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_polished_granite_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 101: the prismarine brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:prismarine_brick_stairs (gate verdict: no
# jar-own securitycraft:prismarine_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-100 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=prismarine-brick-stairs inverts the waterlogged copy.
say "phase 101: the prismarine brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla prismarine brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:prismarine_brick_stairs ] \
    || fail "the game refused the vanilla prismarine brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla prismarine brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the prismarine brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla prismarine brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "prismarine brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = prismarine-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_prismarine_brick_stairs ] \
    || fail "the prismarine brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-prismarine-brick-stairs: a placed vanilla minecraft:prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_prismarine_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 102: the prismarine stairs pair copies all four properties. The
# counterpart is vanilla minecraft:prismarine_stairs (gate verdict: no
# jar-own securitycraft:prismarine_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-101 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=prismarine-stairs inverts the waterlogged copy.
say "phase 102: the prismarine stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla prismarine stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:prismarine_stairs ] \
    || fail "the game refused the vanilla prismarine stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla prismarine stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the prismarine stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla prismarine stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "prismarine stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = prismarine-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_prismarine_stairs ] \
    || fail "the prismarine stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-prismarine-stairs: a placed vanilla minecraft:prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_prismarine_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 103: the purpur stairs pair copies all four properties. The
# counterpart is vanilla minecraft:purpur_stairs (gate verdict: no
# jar-own securitycraft:purpur_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-102 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=purpur-stairs inverts the waterlogged copy.
say "phase 103: the purpur stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla purpur stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:purpur_stairs ] \
    || fail "the game refused the vanilla purpur stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla purpur stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the purpur stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla purpur stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "purpur stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = purpur-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_purpur_stairs ] \
    || fail "the purpur stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-purpur-stairs: a placed vanilla minecraft:purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_purpur_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark purpur stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 104: the quartz stairs pair copies all four properties. The
# counterpart is vanilla minecraft:quartz_stairs (gate verdict: no
# jar-own securitycraft:quartz_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-103 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=quartz-stairs inverts the waterlogged copy.
say "phase 104: the quartz stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla quartz stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:quartz_stairs ] \
    || fail "the game refused the vanilla quartz stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla quartz stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the quartz stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla quartz stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "quartz stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = quartz-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_quartz_stairs ] \
    || fail "the quartz stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-quartz-stairs: a placed vanilla minecraft:quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_quartz_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark quartz stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 105: the red nether brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:red_nether_brick_stairs (gate verdict: no
# jar-own securitycraft:red_nether_brick_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-104 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=red-nether-brick-stairs inverts the waterlogged copy.
say "phase 105: the red nether brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla red nether brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:red_nether_brick_stairs ] \
    || fail "the game refused the vanilla red nether brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla red nether brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the red nether brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla red nether brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "red nether brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = red-nether-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_red_nether_brick_stairs ] \
    || fail "the red nether brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-red-nether-brick-stairs: a placed vanilla minecraft:red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_red_nether_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark red nether brick stairs, dark oak stairs, cut copper stairs, crystal red nether brick stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 106: the red sandstone stairs pair copies all four properties. The
# counterpart is vanilla minecraft:red_sandstone_stairs (gate verdict: no
# jar-own securitycraft:red_sandstone_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-105 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=red-sandstone-stairs inverts the waterlogged copy.
say "phase 106: the red sandstone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla red sandstone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:red_sandstone_stairs ] \
    || fail "the game refused the vanilla red sandstone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla red sandstone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the red sandstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla red sandstone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "red sandstone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = red-sandstone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_red_sandstone_stairs ] \
    || fail "the red sandstone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-red-sandstone-stairs: a placed vanilla minecraft:red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_red_sandstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark red sandstone stairs, dark oak stairs, cut copper stairs, crystal red sandstone stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 107: the sandstone stairs pair copies all four properties. The
# counterpart is vanilla minecraft:sandstone_stairs (gate verdict: no
# jar-own securitycraft:sandstone_stairs exists); 26.3's schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-106 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=sandstone-stairs inverts the waterlogged copy.
say "phase 107: the sandstone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla sandstone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:sandstone_stairs ] \
    || fail "the game refused the vanilla sandstone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla sandstone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the sandstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla sandstone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "sandstone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = sandstone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_sandstone_stairs ] \
    || fail "the sandstone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-sandstone-stairs: a placed vanilla minecraft:sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_sandstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark sandstone stairs, dark oak stairs, cut copper stairs, crystal sandstone stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 108: the smooth crystal quartz stairs pair copies all four properties. The
# counterpart is jar-own securitycraft:smooth_crystal_quartz_stairs (gate verdict: the jar
# carries it and no vanilla minecraft:smooth_crystal_quartz_stairs exists at 26.3; both blocks
# declare on the minecraft:quartz_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-107 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=smooth-crystal-quartz-stairs inverts the waterlogged copy.
say "phase 108: the smooth crystal quartz stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ securitycraft:smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla smooth crystal quartz stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = securitycraft:smooth_crystal_quartz_stairs ] \
    || fail "the game refused the vanilla smooth crystal quartz stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "securitycraft:smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla smooth crystal quartz stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the smooth crystal quartz stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla smooth crystal quartz stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "smooth crystal quartz stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = smooth-crystal-quartz-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_smooth_crystal_quartz_stairs ] \
    || fail "the smooth crystal quartz stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-smooth-crystal-quartz-stairs: a placed vanilla securitycraft:smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_smooth_crystal_quartz_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark smooth crystal quartz stairs, dark oak stairs, cut copper stairs, crystal smooth crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 109: the smooth quartz stairs pair copies all four properties. The
# counterpart is jar-own minecraft:smooth_quartz_stairs (gate verdict: the jar
# carries it and no vanilla minecraft:smooth_quartz_stairs exists at 26.3; both blocks
# declare on the minecraft:quartz_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-108 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=smooth-quartz-stairs inverts the waterlogged copy.
say "phase 109: the smooth quartz stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla smooth quartz stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:smooth_quartz_stairs ] \
    || fail "the game refused the vanilla smooth quartz stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla smooth quartz stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the smooth quartz stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla smooth quartz stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "smooth quartz stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = smooth-quartz-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_smooth_quartz_stairs ] \
    || fail "the smooth quartz stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-smooth-quartz-stairs: a placed vanilla minecraft:smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_smooth_quartz_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark smooth quartz stairs, dark oak stairs, cut copper stairs, crystal smooth quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 110: the smooth red sandstone stairs pair copies all four properties. The
# counterpart is jar-own minecraft:smooth_red_sandstone_stairs (gate verdict: the jar
# carries it and no vanilla minecraft:smooth_red_sandstone_stairs exists at 26.3; both blocks
# declare on the minecraft:quartz_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-109 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=smooth-red-sandstone-stairs inverts the waterlogged copy.
say "phase 110: the smooth red sandstone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla smooth red sandstone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:smooth_red_sandstone_stairs ] \
    || fail "the game refused the vanilla smooth red sandstone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla smooth red sandstone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the smooth red sandstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla smooth red sandstone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "smooth red sandstone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = smooth-red-sandstone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_smooth_red_sandstone_stairs ] \
    || fail "the smooth red sandstone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-smooth-red-sandstone-stairs: a placed vanilla minecraft:smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_smooth_red_sandstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark smooth red sandstone stairs, dark oak stairs, cut copper stairs, crystal smooth red sandstone stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 111: the smooth sandstone stairs pair copies all four properties. The
# counterpart is jar-own minecraft:smooth_sandstone_stairs (gate verdict: the jar
# carries it and no vanilla minecraft:smooth_sandstone_stairs exists at 26.3; both blocks
# declare on the minecraft:quartz_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-110 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=smooth-sandstone-stairs inverts the waterlogged copy.
say "phase 111: the smooth sandstone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla smooth sandstone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:smooth_sandstone_stairs ] \
    || fail "the game refused the vanilla smooth sandstone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla smooth sandstone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the smooth sandstone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla smooth sandstone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "smooth sandstone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = smooth-sandstone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_smooth_sandstone_stairs ] \
    || fail "the smooth sandstone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-smooth-sandstone-stairs: a placed vanilla minecraft:smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_smooth_sandstone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark smooth sandstone stairs, dark oak stairs, cut copper stairs, crystal smooth sandstone stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 112: the spruce stairs pair copies all four properties. The
# counterpart is vanilla minecraft:spruce_stairs (gate verdict: no jar-own
# securitycraft:spruce_stairs exists; the reinforced block declares on the
# minecraft:spruce_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-111 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=spruce-stairs inverts the waterlogged copy.
say "phase 112: the spruce stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla spruce stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:spruce_stairs ] \
    || fail "the game refused the vanilla spruce stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla spruce stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the spruce stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla spruce stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "spruce stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = spruce-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_spruce_stairs ] \
    || fail "the spruce stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-spruce-stairs: a placed vanilla minecraft:spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_spruce_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"


# Phase 113: the stone brick stairs pair copies all four properties. The
# counterpart is vanilla minecraft:stone_brick_stairs (gate verdict: no jar-own
# securitycraft:stone_brick_stairs exists; the reinforced block declares on the
# minecraft:stone_brick_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-112 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=stone-brick-stairs inverts the waterlogged copy.
say "phase 113: the stone brick stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla stone brick stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:stone_brick_stairs ] \
    || fail "the game refused the vanilla stone brick stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla stone brick stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the stone brick stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla stone brick stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "stone brick stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = stone-brick-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_stone_brick_stairs ] \
    || fail "the stone brick stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-stone-brick-stairs: a placed vanilla minecraft:stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_stone_brick_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"
# Phase 114: the stone stairs pair copies all four properties. The
# counterpart is vanilla minecraft:stone_stairs (gate verdict: no jar-own
# securitycraft:stone_stairs exists; the reinforced block declares on the
# minecraft:stone_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-113 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=stone-stairs inverts the waterlogged copy.
say "phase 114: the stone stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla stone stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:stone_stairs ] \
    || fail "the game refused the vanilla stone stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla stone stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the stone stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla stone stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "stone stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = stone-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_stone_stairs ] \
    || fail "the stone stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-stone-stairs: a placed vanilla minecraft:stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_stone_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the stone brick stairs, red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green"
# Phase 115: the warped stairs pair copies all four properties. The
# counterpart is vanilla minecraft:warped_stairs (gate verdict: no jar-own
# securitycraft:warped_stairs exists; the reinforced block declares on the
# minecraft:warped_stairs template); its schema is
# facing x half x shape x waterlogged (80 states), and ReinforcedStairsBlock declares
# its own WATERLOGGED, so all four are copied. The rig reuses phase 55's
# cell verbatim and the owner gameplay interact path of phases 24/25/27/
# 55/57-114 (menu closed first; not the phase-56 op-gated harness commands).
# SELFTEST=warped-stairs inverts the waterlogged copy.
say "phase 115: the warped stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla warped stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:warped_stairs ] \
    || fail "the game refused the vanilla warped stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla warped stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the warped stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla warped stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "warped stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = warped-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_warped_stairs ] \
    || fail "the warped stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-warped-stairs: a placed vanilla minecraft:warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_warped_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the stone brick stairs, red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green; the warped stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:warped_stairs to securitycraft:reinforced_warped_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=warped-stairs"
# Phase 116: the weathered cut copper stairs pair copies all four properties.
# The counterpart is vanilla minecraft:weathered_cut_copper_stairs (gate
# verdict: no jar-own securitycraft:weathered_cut_copper_stairs exists; the
# reinforced block declares on the minecraft:weathered_cut_copper_stairs
# template); its schema is facing x half x shape x waterlogged (80 states), and
# ReinforcedStairsBlock declares its own WATERLOGGED, so all four are copied.
# The rig reuses phase 55's cell verbatim and the owner gameplay interact path
# of phases 24/25/27/55/57-115 (menu closed first; not the phase-56 op-gated
# harness commands). SELFTEST=weathered-cut-copper-stairs inverts the
# waterlogged copy.
say "phase 116: the weathered cut copper stairs pair copies facing, half, shape and waterlogged"
CUTX=$TUFFCUBE_X; CUTY=$TUFFCUBE_Y; CUTZ=$TUFFCUBE_Z
ctl command "setblock $CUTX $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $CUTX $CUTY $CUTZ minecraft:weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTX-2)) $((CUTY-1)) $CUTZ minecraft:stone" >/dev/null
ctl command "setblock $((CUTX-1)) $((CUTY-2)) $((CUTZ+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla weathered cut copper stairs before: $(block_name "$CUTX" "$CUTY" "$CUTZ") / $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_name "$CUTX" "$CUTY" "$CUTZ")" = minecraft:weathered_cut_copper_stairs ] \
    || fail "the game refused the vanilla weathered cut copper stairs: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
[ "$(block_state "$CUTX" "$CUTY" "$CUTZ")" = "minecraft:weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the placed vanilla weathered cut copper stairs lost its non-default state: $(block_state "$CUTX" "$CUTY" "$CUTZ")"
ctl tp "$((CUTX-1)).5" "$((CUTY+1))" "$((CUTZ+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the weathered cut copper stairs conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTX" "$CUTY" "$CUTZ" >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTX" "$CUTY" "$CUTZ" 2>&1 || true)
echo "reinforcer on the vanilla weathered cut copper stairs: $reply"
ctl wait 6
converted_cut_id=$(block_name "$CUTX" "$CUTY" "$CUTZ")
converted_cut_state=$(block_state "$CUTX" "$CUTY" "$CUTZ")
echo "weathered cut copper stairs after the reinforcer: $converted_cut_id / $converted_cut_state"
if [ "$SELFTEST" = weathered-cut-copper-stairs ]; then
    [ "$converted_cut_state" = "securitycraft:reinforced_weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_state)"
fi
[ "$converted_cut_id" = securitycraft:reinforced_weathered_cut_copper_stairs ] \
    || fail "the weathered cut copper stairs did not convert to the reinforced counterpart ($converted_cut_id)"
[ "$converted_cut_state" = "securitycraft:reinforced_weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]" ] \
    || fail "the copied state lost facing=east,half=top,shape=inner_left,waterlogged=true ($converted_cut_state)"

echo "PASS-weathered-cut-copper-stairs: a placed vanilla minecraft:weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true] converted to securitycraft:reinforced_weathered_cut_copper_stairs with facing, half, shape and waterlogged all copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the warped stairs, stone stairs, stone brick stairs, red nether brick stairs, quartz stairs, purpur stairs, prismarine stairs, prismarine brick stairs, polished granite stairs, polished diorite stairs, polished deepslate stairs, polished blackstone stairs, polished blackstone brick stairs, polished andesite stairs, oxidized cut copper stairs, nether brick stairs, mud brick stairs, mossy stone brick stairs, mossy cobblestone stairs, mangrove stairs, jungle stairs, granite stairs, exposed cut copper stairs, end stone brick stairs, diorite stairs, deepslate tile stairs, deepslate brick stairs, dark prismarine stairs, dark oak stairs, cut copper stairs, crystal quartz stairs, crimson stairs, cobblestone stairs, cobbled deepslate stairs, cherry stairs, brick stairs, blackstone stairs, birch stairs, bamboo stairs, bamboo mosaic stairs, andesite stairs, acacia stairs, tuff stairs, tuff slab, tuff bricks cube, tuff brick stairs, tuff brick slab, polished tuff stairs, polished tuff slab, chiseled tuff bricks cube, chiseled tuff cube, polished tuff cube, tuff cube, tuff wall and all earlier pairs from the earlier phases stayed green; the weathered cut copper stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:weathered_cut_copper_stairs to securitycraft:reinforced_weathered_cut_copper_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=weathered-cut-copper-stairs"





# Phase 117: the acacia slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:acacia_slab (gate verdict: no jar-own
# securitycraft:acacia_slab exists; the reinforced block declares on the
# minecraft:acacia_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-116 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=acacia-slab inverts the
# waterlogged copy.
say "phase 117: the acacia slab pair copies type and waterlogged"
ACACIASLAB_X=$TUFFCUBE_X; ACACIASLAB_Y=$TUFFCUBE_Y; ACACIASLAB_Z=$TUFFCUBE_Z
ctl command "setblock $ACACIASLAB_X $((ACACIASLAB_Y-1)) $ACACIASLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $ACACIASLAB_X $ACACIASLAB_Y $ACACIASLAB_Z minecraft:acacia_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((ACACIASLAB_X-2)) $((ACACIASLAB_Y-1)) $ACACIASLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((ACACIASLAB_X-1)) $((ACACIASLAB_Y-2)) $((ACACIASLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla acacia slab before: $(block_name "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z") / $(block_state "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")"
[ "$(block_name "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")" = minecraft:acacia_slab ] \
    || fail "the game refused the vanilla acacia slab: $(block_state "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")"
[ "$(block_state "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")" = "minecraft:acacia_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla acacia slab lost its non-default state: $(block_state "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")"
ctl tp "$((ACACIASLAB_X-1)).5" "$((ACACIASLAB_Y+1))" "$((ACACIASLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the acacia slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla acacia slab: $reply"
ctl wait 6
converted_acacia_slab_id=$(block_name "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")
converted_acacia_slab_state=$(block_state "$ACACIASLAB_X" "$ACACIASLAB_Y" "$ACACIASLAB_Z")
echo "acacia slab after the reinforcer: $converted_acacia_slab_id / $converted_acacia_slab_state"
if [ "$SELFTEST" = acacia-slab ]; then
    [ "$converted_acacia_slab_state" = "securitycraft:reinforced_acacia_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_acacia_slab_state)"
fi
[ "$converted_acacia_slab_id" = securitycraft:reinforced_acacia_slab ] \
    || fail "the acacia slab did not convert to the reinforced counterpart ($converted_acacia_slab_id)"
[ "$converted_acacia_slab_state" = "securitycraft:reinforced_acacia_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_acacia_slab_state)"

echo "PASS-acacia-slab: a placed vanilla minecraft:acacia_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_acacia_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the weathered cut copper stairs and all earlier pairs from the earlier phases stayed green; the acacia slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:acacia_slab to securitycraft:reinforced_acacia_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=acacia-slab"

# Phase 118: the andesite slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:andesite_slab (gate verdict: no jar-own
# securitycraft:andesite_slab exists; the reinforced block declares on the
# minecraft:andesite_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-117 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=andesite-slab inverts the
# waterlogged copy.
say "phase 118: the andesite slab pair copies type and waterlogged"
ANDESITESLAB_X=$TUFFCUBE_X; ANDESITESLAB_Y=$TUFFCUBE_Y; ANDESITESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $ANDESITESLAB_X $((ANDESITESLAB_Y-1)) $ANDESITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $ANDESITESLAB_X $ANDESITESLAB_Y $ANDESITESLAB_Z minecraft:andesite_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((ANDESITESLAB_X-2)) $((ANDESITESLAB_Y-1)) $ANDESITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((ANDESITESLAB_X-1)) $((ANDESITESLAB_Y-2)) $((ANDESITESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla andesite slab before: $(block_name "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z") / $(block_state "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")"
[ "$(block_name "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")" = minecraft:andesite_slab ] \
    || fail "the game refused the vanilla andesite slab: $(block_state "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")"
[ "$(block_state "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")" = "minecraft:andesite_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla andesite slab lost its non-default state: $(block_state "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")"
ctl tp "$((ANDESITESLAB_X-1)).5" "$((ANDESITESLAB_Y+1))" "$((ANDESITESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the andesite slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla andesite slab: $reply"
ctl wait 6
converted_andesite_slab_id=$(block_name "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")
converted_andesite_slab_state=$(block_state "$ANDESITESLAB_X" "$ANDESITESLAB_Y" "$ANDESITESLAB_Z")
echo "andesite slab after the reinforcer: $converted_andesite_slab_id / $converted_andesite_slab_state"
if [ "$SELFTEST" = andesite-slab ]; then
    [ "$converted_andesite_slab_state" = "securitycraft:reinforced_andesite_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_andesite_slab_state)"
fi
[ "$converted_andesite_slab_id" = securitycraft:reinforced_andesite_slab ] \
    || fail "the andesite slab did not convert to the reinforced counterpart ($converted_andesite_slab_id)"
[ "$converted_andesite_slab_state" = "securitycraft:reinforced_andesite_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_andesite_slab_state)"

echo "PASS-andesite-slab: a placed vanilla minecraft:andesite_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_andesite_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the acacia slab and all earlier pairs from the earlier phases stayed green; the andesite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:andesite_slab to securitycraft:reinforced_andesite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=andesite-slab"

# Phase 119: the bamboo mosaic slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:bamboo_mosaic_slab (gate verdict: no jar-own
# securitycraft:bamboo_mosaic_slab exists; the reinforced block declares on the
# minecraft:bamboo_mosaic_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-118 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=bamboo-mosaic-slab inverts the
# waterlogged copy.
say "phase 119: the bamboo mosaic slab pair copies type and waterlogged"
BAMBOOMOSAICSLAB_X=$TUFFCUBE_X; BAMBOOMOSAICSLAB_Y=$TUFFCUBE_Y; BAMBOOMOSAICSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $BAMBOOMOSAICSLAB_X $((BAMBOOMOSAICSLAB_Y-1)) $BAMBOOMOSAICSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $BAMBOOMOSAICSLAB_X $BAMBOOMOSAICSLAB_Y $BAMBOOMOSAICSLAB_Z minecraft:bamboo_mosaic_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((BAMBOOMOSAICSLAB_X-2)) $((BAMBOOMOSAICSLAB_Y-1)) $BAMBOOMOSAICSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((BAMBOOMOSAICSLAB_X-1)) $((BAMBOOMOSAICSLAB_Y-2)) $((BAMBOOMOSAICSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla bamboo mosaic slab before: $(block_name "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z") / $(block_state "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")"
[ "$(block_name "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")" = minecraft:bamboo_mosaic_slab ] \
    || fail "the game refused the vanilla bamboo mosaic slab: $(block_state "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")"
[ "$(block_state "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")" = "minecraft:bamboo_mosaic_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla bamboo mosaic slab lost its non-default state: $(block_state "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")"
ctl tp "$((BAMBOOMOSAICSLAB_X-1)).5" "$((BAMBOOMOSAICSLAB_Y+1))" "$((BAMBOOMOSAICSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the bamboo mosaic slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla bamboo mosaic slab: $reply"
ctl wait 6
converted_bamboo_mosaic_slab_id=$(block_name "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")
converted_bamboo_mosaic_slab_state=$(block_state "$BAMBOOMOSAICSLAB_X" "$BAMBOOMOSAICSLAB_Y" "$BAMBOOMOSAICSLAB_Z")
echo "bamboo mosaic slab after the reinforcer: $converted_bamboo_mosaic_slab_id / $converted_bamboo_mosaic_slab_state"
if [ "$SELFTEST" = bamboo-mosaic-slab ]; then
    [ "$converted_bamboo_mosaic_slab_state" = "securitycraft:reinforced_bamboo_mosaic_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_bamboo_mosaic_slab_state)"
fi
[ "$converted_bamboo_mosaic_slab_id" = securitycraft:reinforced_bamboo_mosaic_slab ] \
    || fail "the bamboo mosaic slab did not convert to the reinforced counterpart ($converted_bamboo_mosaic_slab_id)"
[ "$converted_bamboo_mosaic_slab_state" = "securitycraft:reinforced_bamboo_mosaic_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_bamboo_mosaic_slab_state)"

echo "PASS-bamboo-mosaic-slab: a placed vanilla minecraft:bamboo_mosaic_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_bamboo_mosaic_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the andesite slab and all earlier pairs from the earlier phases stayed green; the bamboo mosaic slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:bamboo_mosaic_slab to securitycraft:reinforced_bamboo_mosaic_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=bamboo-mosaic-slab"

# Phase 120: the bamboo slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:bamboo_slab (gate verdict: no jar-own
# securitycraft:bamboo_slab exists; the reinforced block declares on the
# minecraft:bamboo_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-119 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=bamboo-slab inverts the
# waterlogged copy.
say "phase 120: the bamboo slab pair copies type and waterlogged"
BAMBOOSLAB_X=$TUFFCUBE_X; BAMBOOSLAB_Y=$TUFFCUBE_Y; BAMBOOSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $BAMBOOSLAB_X $((BAMBOOSLAB_Y-1)) $BAMBOOSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $BAMBOOSLAB_X $BAMBOOSLAB_Y $BAMBOOSLAB_Z minecraft:bamboo_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((BAMBOOSLAB_X-2)) $((BAMBOOSLAB_Y-1)) $BAMBOOSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((BAMBOOSLAB_X-1)) $((BAMBOOSLAB_Y-2)) $((BAMBOOSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla bamboo slab before: $(block_name "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z") / $(block_state "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")"
[ "$(block_name "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")" = minecraft:bamboo_slab ] \
    || fail "the game refused the vanilla bamboo slab: $(block_state "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")"
[ "$(block_state "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")" = "minecraft:bamboo_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla bamboo slab lost its non-default state: $(block_state "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")"
ctl tp "$((BAMBOOSLAB_X-1)).5" "$((BAMBOOSLAB_Y+1))" "$((BAMBOOSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the bamboo slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla bamboo slab: $reply"
ctl wait 6
converted_bamboo_slab_id=$(block_name "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")
converted_bamboo_slab_state=$(block_state "$BAMBOOSLAB_X" "$BAMBOOSLAB_Y" "$BAMBOOSLAB_Z")
echo "bamboo slab after the reinforcer: $converted_bamboo_slab_id / $converted_bamboo_slab_state"
if [ "$SELFTEST" = bamboo-slab ]; then
    [ "$converted_bamboo_slab_state" = "securitycraft:reinforced_bamboo_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_bamboo_slab_state)"
fi
[ "$converted_bamboo_slab_id" = securitycraft:reinforced_bamboo_slab ] \
    || fail "the bamboo slab did not convert to the reinforced counterpart ($converted_bamboo_slab_id)"
[ "$converted_bamboo_slab_state" = "securitycraft:reinforced_bamboo_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_bamboo_slab_state)"

echo "PASS-bamboo-slab: a placed vanilla minecraft:bamboo_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_bamboo_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo mosaic slab and all earlier pairs from the earlier phases stayed green; the bamboo slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:bamboo_slab to securitycraft:reinforced_bamboo_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=bamboo-slab"

# Phase 121: the birch slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:birch_slab (gate verdict: no jar-own
# securitycraft:birch_slab exists; the reinforced block declares on the
# minecraft:birch_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-120 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=birch-slab inverts the
# waterlogged copy.
say "phase 121: the birch slab pair copies type and waterlogged"
BIRCHSLAB_X=$TUFFCUBE_X; BIRCHSLAB_Y=$TUFFCUBE_Y; BIRCHSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $BIRCHSLAB_X $((BIRCHSLAB_Y-1)) $BIRCHSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $BIRCHSLAB_X $BIRCHSLAB_Y $BIRCHSLAB_Z minecraft:birch_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((BIRCHSLAB_X-2)) $((BIRCHSLAB_Y-1)) $BIRCHSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((BIRCHSLAB_X-1)) $((BIRCHSLAB_Y-2)) $((BIRCHSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla birch slab before: $(block_name "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z") / $(block_state "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")"
[ "$(block_name "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")" = minecraft:birch_slab ] \
    || fail "the game refused the vanilla birch slab: $(block_state "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")"
[ "$(block_state "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")" = "minecraft:birch_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla birch slab lost its non-default state: $(block_state "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")"
ctl tp "$((BIRCHSLAB_X-1)).5" "$((BIRCHSLAB_Y+1))" "$((BIRCHSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the birch slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla birch slab: $reply"
ctl wait 6
converted_birch_slab_id=$(block_name "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")
converted_birch_slab_state=$(block_state "$BIRCHSLAB_X" "$BIRCHSLAB_Y" "$BIRCHSLAB_Z")
echo "birch slab after the reinforcer: $converted_birch_slab_id / $converted_birch_slab_state"
if [ "$SELFTEST" = birch-slab ]; then
    [ "$converted_birch_slab_state" = "securitycraft:reinforced_birch_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_birch_slab_state)"
fi
[ "$converted_birch_slab_id" = securitycraft:reinforced_birch_slab ] \
    || fail "the birch slab did not convert to the reinforced counterpart ($converted_birch_slab_id)"
[ "$converted_birch_slab_state" = "securitycraft:reinforced_birch_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_birch_slab_state)"

echo "PASS-birch-slab: a placed vanilla minecraft:birch_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_birch_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the bamboo slab and all earlier pairs from the earlier phases stayed green; the birch slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:birch_slab to securitycraft:reinforced_birch_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=birch-slab"

# Phase 122: the blackstone slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:blackstone_slab (gate verdict: no jar-own
# securitycraft:blackstone_slab exists; the reinforced block declares on the
# minecraft:blackstone_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-121 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=blackstone-slab inverts the
# waterlogged copy.
say "phase 122: the blackstone slab pair copies type and waterlogged"
BLACKSTONESLAB_X=$TUFFCUBE_X; BLACKSTONESLAB_Y=$TUFFCUBE_Y; BLACKSTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $BLACKSTONESLAB_X $((BLACKSTONESLAB_Y-1)) $BLACKSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $BLACKSTONESLAB_X $BLACKSTONESLAB_Y $BLACKSTONESLAB_Z minecraft:blackstone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((BLACKSTONESLAB_X-2)) $((BLACKSTONESLAB_Y-1)) $BLACKSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((BLACKSTONESLAB_X-1)) $((BLACKSTONESLAB_Y-2)) $((BLACKSTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla blackstone slab before: $(block_name "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z") / $(block_state "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")"
[ "$(block_name "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")" = minecraft:blackstone_slab ] \
    || fail "the game refused the vanilla blackstone slab: $(block_state "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")"
[ "$(block_state "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")" = "minecraft:blackstone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla blackstone slab lost its non-default state: $(block_state "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")"
ctl tp "$((BLACKSTONESLAB_X-1)).5" "$((BLACKSTONESLAB_Y+1))" "$((BLACKSTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the blackstone slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla blackstone slab: $reply"
ctl wait 6
converted_blackstone_slab_id=$(block_name "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")
converted_blackstone_slab_state=$(block_state "$BLACKSTONESLAB_X" "$BLACKSTONESLAB_Y" "$BLACKSTONESLAB_Z")
echo "blackstone slab after the reinforcer: $converted_blackstone_slab_id / $converted_blackstone_slab_state"
if [ "$SELFTEST" = blackstone-slab ]; then
    [ "$converted_blackstone_slab_state" = "securitycraft:reinforced_blackstone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_blackstone_slab_state)"
fi
[ "$converted_blackstone_slab_id" = securitycraft:reinforced_blackstone_slab ] \
    || fail "the blackstone slab did not convert to the reinforced counterpart ($converted_blackstone_slab_id)"
[ "$converted_blackstone_slab_state" = "securitycraft:reinforced_blackstone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_blackstone_slab_state)"

echo "PASS-blackstone-slab: a placed vanilla minecraft:blackstone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_blackstone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the birch slab and all earlier pairs from the earlier phases stayed green; the blackstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:blackstone_slab to securitycraft:reinforced_blackstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=blackstone-slab"

# Phase 123: the brick slab pair copies type and waterlogged.
# The counterpart is vanilla minecraft:brick_slab (gate verdict: no jar-own
# securitycraft:brick_slab exists; the reinforced block declares on the
# minecraft:brick_slab template); its schema is type x waterlogged (6 states),
# and ReinforcedSlabBlock declares WATERLOGGED+SLAB_TYPE+SimpleWaterloggedBlock,
# so both are copied. The rig reuses phase 55's cell verbatim and the owner
# gameplay interact path of phases 24/25/27/55/57-122 (menu closed first; not
# the phase-56 op-gated harness commands). SELFTEST=brick-slab inverts the
# waterlogged copy.
say "phase 123: the brick slab pair copies type and waterlogged"
BRICKSLAB_X=$TUFFCUBE_X; BRICKSLAB_Y=$TUFFCUBE_Y; BRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $BRICKSLAB_X $((BRICKSLAB_Y-1)) $BRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $BRICKSLAB_X $BRICKSLAB_Y $BRICKSLAB_Z minecraft:brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((BRICKSLAB_X-2)) $((BRICKSLAB_Y-1)) $BRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((BRICKSLAB_X-1)) $((BRICKSLAB_Y-2)) $((BRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla brick slab before: $(block_name "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z") / $(block_state "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")"
[ "$(block_name "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")" = minecraft:brick_slab ] \
    || fail "the game refused the vanilla brick slab: $(block_state "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")"
[ "$(block_state "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")" = "minecraft:brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla brick slab lost its non-default state: $(block_state "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")"
ctl tp "$((BRICKSLAB_X-1)).5" "$((BRICKSLAB_Y+1))" "$((BRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla brick slab: $reply"
ctl wait 6
converted_brick_slab_id=$(block_name "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")
converted_brick_slab_state=$(block_state "$BRICKSLAB_X" "$BRICKSLAB_Y" "$BRICKSLAB_Z")
echo "brick slab after the reinforcer: $converted_brick_slab_id / $converted_brick_slab_state"
if [ "$SELFTEST" = brick-slab ]; then
    [ "$converted_brick_slab_state" = "securitycraft:reinforced_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_brick_slab_state)"
fi
[ "$converted_brick_slab_id" = securitycraft:reinforced_brick_slab ] \
    || fail "the brick slab did not convert to the reinforced counterpart ($converted_brick_slab_id)"
[ "$converted_brick_slab_state" = "securitycraft:reinforced_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_brick_slab_state)"

echo "PASS-brick-slab: a placed vanilla minecraft:brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the blackstone slab and all earlier pairs from the earlier phases stayed green; the brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:brick_slab to securitycraft:reinforced_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=brick-slab"

# Phase 124: the cherry slab pair. The jar's reinforced_cherry_slab blockstate
# varies only on type (bottom/top/double), its slab/slab-top models hang off the
# carried reinforced slab parents with the cherry planks texture, and its
# ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cherry_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 123's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-123 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cherry-slab inverts the
# waterlogged copy.
say "phase 124: the cherry slab pair copies type and waterlogged"
CHERRYSLAB_X=$TUFFCUBE_X; CHERRYSLAB_Y=$TUFFCUBE_Y; CHERRYSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CHERRYSLAB_X $((CHERRYSLAB_Y-1)) $CHERRYSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CHERRYSLAB_X $CHERRYSLAB_Y $CHERRYSLAB_Z minecraft:cherry_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CHERRYSLAB_X-2)) $((CHERRYSLAB_Y-1)) $CHERRYSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CHERRYSLAB_X-1)) $((CHERRYSLAB_Y-2)) $((CHERRYSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cherry slab before: $(block_name "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z") / $(block_state "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")"
[ "$(block_name "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")" = minecraft:cherry_slab ] \
    || fail "the game refused the vanilla cherry slab: $(block_state "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")"
[ "$(block_state "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")" = "minecraft:cherry_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cherry slab lost its non-default state: $(block_state "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")"
ctl tp "$((CHERRYSLAB_X-1)).5" "$((CHERRYSLAB_Y+1))" "$((CHERRYSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cherry slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cherry slab: $reply"
ctl wait 6
converted_cherry_slab_id=$(block_name "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")
converted_cherry_slab_state=$(block_state "$CHERRYSLAB_X" "$CHERRYSLAB_Y" "$CHERRYSLAB_Z")
echo "cherry slab after the reinforcer: $converted_cherry_slab_id / $converted_cherry_slab_state"
if [ "$SELFTEST" = cherry-slab ]; then
    [ "$converted_cherry_slab_state" = "securitycraft:reinforced_cherry_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cherry_slab_state)"
fi
[ "$converted_cherry_slab_id" = securitycraft:reinforced_cherry_slab ] \
    || fail "the cherry slab did not convert to the reinforced counterpart ($converted_cherry_slab_id)"
[ "$converted_cherry_slab_state" = "securitycraft:reinforced_cherry_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cherry_slab_state)"

echo "PASS-cherry-slab: a placed vanilla minecraft:cherry_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cherry_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the brick slab and all earlier pairs from the earlier phases stayed green; the cherry slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cherry_slab to securitycraft:reinforced_cherry_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cherry-slab"

# Phase 125: the cobbled deepslate slab pair. The jar's reinforced_cobbled_deepslate_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the cobbled deepslate texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cobbled_deepslate_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 124's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-124 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cobbled-deepslate-slab inverts the
# waterlogged copy.
say "phase 125: the cobbled deepslate slab pair copies type and waterlogged"
COBBLEDDEEPSLATESLAB_X=$TUFFCUBE_X; COBBLEDDEEPSLATESLAB_Y=$TUFFCUBE_Y; COBBLEDDEEPSLATESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $COBBLEDDEEPSLATESLAB_X $((COBBLEDDEEPSLATESLAB_Y-1)) $COBBLEDDEEPSLATESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $COBBLEDDEEPSLATESLAB_X $COBBLEDDEEPSLATESLAB_Y $COBBLEDDEEPSLATESLAB_Z minecraft:cobbled_deepslate_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((COBBLEDDEEPSLATESLAB_X-2)) $((COBBLEDDEEPSLATESLAB_Y-1)) $COBBLEDDEEPSLATESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((COBBLEDDEEPSLATESLAB_X-1)) $((COBBLEDDEEPSLATESLAB_Y-2)) $((COBBLEDDEEPSLATESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cobbled deepslate slab before: $(block_name "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z") / $(block_state "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")"
[ "$(block_name "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")" = minecraft:cobbled_deepslate_slab ] \
    || fail "the game refused the vanilla cobbled deepslate slab: $(block_state "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")"
[ "$(block_state "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")" = "minecraft:cobbled_deepslate_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cobbled deepslate slab lost its non-default state: $(block_state "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")"
ctl tp "$((COBBLEDDEEPSLATESLAB_X-1)).5" "$((COBBLEDDEEPSLATESLAB_Y+1))" "$((COBBLEDDEEPSLATESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cobbled deepslate slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cobbled deepslate slab: $reply"
ctl wait 6
converted_cobbled_deepslate_slab_id=$(block_name "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")
converted_cobbled_deepslate_slab_state=$(block_state "$COBBLEDDEEPSLATESLAB_X" "$COBBLEDDEEPSLATESLAB_Y" "$COBBLEDDEEPSLATESLAB_Z")
echo "cobbled deepslate slab after the reinforcer: $converted_cobbled_deepslate_slab_id / $converted_cobbled_deepslate_slab_state"
if [ "$SELFTEST" = cobbled-deepslate-slab ]; then
    [ "$converted_cobbled_deepslate_slab_state" = "securitycraft:reinforced_cobbled_deepslate_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cobbled_deepslate_slab_state)"
fi
[ "$converted_cobbled_deepslate_slab_id" = securitycraft:reinforced_cobbled_deepslate_slab ] \
    || fail "the cobbled deepslate slab did not convert to the reinforced counterpart ($converted_cobbled_deepslate_slab_id)"
[ "$converted_cobbled_deepslate_slab_state" = "securitycraft:reinforced_cobbled_deepslate_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cobbled_deepslate_slab_state)"

echo "PASS-cobbled-deepslate-slab: a placed vanilla minecraft:cobbled_deepslate_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cobbled_deepslate_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cherry slab and all earlier pairs from the earlier phases stayed green; the cobbled deepslate slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cobbled_deepslate_slab to securitycraft:reinforced_cobbled_deepslate_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cobbled-deepslate-slab"

# Phase 126: the cobblestone slab pair. The jar's reinforced_cobblestone_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the cobblestone texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cobblestone_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 125's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-125 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cobblestone-slab inverts the
# waterlogged copy.
say "phase 126: the cobblestone slab pair copies type and waterlogged"
COBBLESTONESLAB_X=$TUFFCUBE_X; COBBLESTONESLAB_Y=$TUFFCUBE_Y; COBBLESTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $COBBLESTONESLAB_X $((COBBLESTONESLAB_Y-1)) $COBBLESTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $COBBLESTONESLAB_X $COBBLESTONESLAB_Y $COBBLESTONESLAB_Z minecraft:cobblestone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((COBBLESTONESLAB_X-2)) $((COBBLESTONESLAB_Y-1)) $COBBLESTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((COBBLESTONESLAB_X-1)) $((COBBLESTONESLAB_Y-2)) $((COBBLESTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cobblestone slab before: $(block_name "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z") / $(block_state "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")"
[ "$(block_name "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")" = minecraft:cobblestone_slab ] \
    || fail "the game refused the vanilla cobblestone slab: $(block_state "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")"
[ "$(block_state "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")" = "minecraft:cobblestone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cobblestone slab lost its non-default state: $(block_state "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")"
ctl tp "$((COBBLESTONESLAB_X-1)).5" "$((COBBLESTONESLAB_Y+1))" "$((COBBLESTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cobblestone slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cobblestone slab: $reply"
ctl wait 6
converted_cobblestone_slab_id=$(block_name "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")
converted_cobblestone_slab_state=$(block_state "$COBBLESTONESLAB_X" "$COBBLESTONESLAB_Y" "$COBBLESTONESLAB_Z")
echo "cobblestone slab after the reinforcer: $converted_cobblestone_slab_id / $converted_cobblestone_slab_state"
if [ "$SELFTEST" = cobblestone-slab ]; then
    [ "$converted_cobblestone_slab_state" = "securitycraft:reinforced_cobblestone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cobblestone_slab_state)"
fi
[ "$converted_cobblestone_slab_id" = securitycraft:reinforced_cobblestone_slab ] \
    || fail "the cobblestone slab did not convert to the reinforced counterpart ($converted_cobblestone_slab_id)"
[ "$converted_cobblestone_slab_state" = "securitycraft:reinforced_cobblestone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cobblestone_slab_state)"

echo "PASS-cobblestone-slab: a placed vanilla minecraft:cobblestone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cobblestone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cobbled deepslate slab and all earlier pairs from the earlier phases stayed green; the cobblestone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cobblestone_slab to securitycraft:reinforced_cobblestone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cobblestone-slab"

# Phase 127: the crimson slab pair. The jar's reinforced_crimson_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the crimson planks texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:crimson_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 126's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-126 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=crimson-slab inverts the
# waterlogged copy.
say "phase 127: the crimson slab pair copies type and waterlogged"
CRIMSONSLAB_X=$TUFFCUBE_X; CRIMSONSLAB_Y=$TUFFCUBE_Y; CRIMSONSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CRIMSONSLAB_X $((CRIMSONSLAB_Y-1)) $CRIMSONSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CRIMSONSLAB_X $CRIMSONSLAB_Y $CRIMSONSLAB_Z minecraft:crimson_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CRIMSONSLAB_X-2)) $((CRIMSONSLAB_Y-1)) $CRIMSONSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CRIMSONSLAB_X-1)) $((CRIMSONSLAB_Y-2)) $((CRIMSONSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla crimson slab before: $(block_name "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z") / $(block_state "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")"
[ "$(block_name "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")" = minecraft:crimson_slab ] \
    || fail "the game refused the vanilla crimson slab: $(block_state "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")"
[ "$(block_state "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")" = "minecraft:crimson_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla crimson slab lost its non-default state: $(block_state "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")"
ctl tp "$((CRIMSONSLAB_X-1)).5" "$((CRIMSONSLAB_Y+1))" "$((CRIMSONSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the crimson slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla crimson slab: $reply"
ctl wait 6
converted_crimson_slab_id=$(block_name "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")
converted_crimson_slab_state=$(block_state "$CRIMSONSLAB_X" "$CRIMSONSLAB_Y" "$CRIMSONSLAB_Z")
echo "crimson slab after the reinforcer: $converted_crimson_slab_id / $converted_crimson_slab_state"
if [ "$SELFTEST" = crimson-slab ]; then
    [ "$converted_crimson_slab_state" = "securitycraft:reinforced_crimson_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_crimson_slab_state)"
fi
[ "$converted_crimson_slab_id" = securitycraft:reinforced_crimson_slab ] \
    || fail "the crimson slab did not convert to the reinforced counterpart ($converted_crimson_slab_id)"
[ "$converted_crimson_slab_state" = "securitycraft:reinforced_crimson_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_crimson_slab_state)"

echo "PASS-crimson-slab: a placed vanilla minecraft:crimson_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_crimson_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cobblestone slab and all earlier pairs from the earlier phases stayed green; the crimson slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:crimson_slab to securitycraft:reinforced_crimson_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=crimson-slab"


# Phase 128: the crystal quartz slab pair. The jar's crystal_quartz_slab and
# reinforced_crystal_quartz_slab blockstates vary only on type (bottom/top/double),
# their slab/slab-top models hang off the carried reinforced slab parents with the
# quartz texture, and its ReinforcedSlabBlock class declares TYPE and WATERLOGGED
# (SimpleWaterloggedBlock); 26.3's minecraft:quartz_slab template declares
# type x waterlogged (6 states), so both are copied. This is the first slab pair
# whose counterpart is the jar's own block (securitycraft:crystal_quartz_slab),
# exactly as the crystal quartz stairs pair already is. The rig reuses phase
# 127's cell verbatim and the owner gameplay interact path of phases
# 24/25/27/55/57-127 (menu closed first; not the phase-56 op-gated harness
# commands). SELFTEST=crystal-quartz-slab inverts the waterlogged copy.
say "phase 128: the crystal quartz slab pair copies type and waterlogged"
CRYSTALQUARTZSLAB_X=$TUFFCUBE_X; CRYSTALQUARTZSLAB_Y=$TUFFCUBE_Y; CRYSTALQUARTZSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CRYSTALQUARTZSLAB_X $((CRYSTALQUARTZSLAB_Y-1)) $CRYSTALQUARTZSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CRYSTALQUARTZSLAB_X $CRYSTALQUARTZSLAB_Y $CRYSTALQUARTZSLAB_Z securitycraft:crystal_quartz_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CRYSTALQUARTZSLAB_X-2)) $((CRYSTALQUARTZSLAB_Y-1)) $CRYSTALQUARTZSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CRYSTALQUARTZSLAB_X-1)) $((CRYSTALQUARTZSLAB_Y-2)) $((CRYSTALQUARTZSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "counterpart crystal quartz slab before: $(block_name "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z") / $(block_state "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")"
[ "$(block_name "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")" = securitycraft:crystal_quartz_slab ] \
    || fail "the game refused the counterpart crystal quartz slab: $(block_state "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")"
[ "$(block_state "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")" = "securitycraft:crystal_quartz_slab[type=top,waterlogged=true]" ] \
    || fail "the placed counterpart crystal quartz slab lost its non-default state: $(block_state "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")"
ctl tp "$((CRYSTALQUARTZSLAB_X-1)).5" "$((CRYSTALQUARTZSLAB_Y+1))" "$((CRYSTALQUARTZSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the crystal quartz slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z" 2>&1 || true)
echo "reinforcer on the counterpart crystal quartz slab: $reply"
ctl wait 6
converted_crystal_quartz_slab_id=$(block_name "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")
converted_crystal_quartz_slab_state=$(block_state "$CRYSTALQUARTZSLAB_X" "$CRYSTALQUARTZSLAB_Y" "$CRYSTALQUARTZSLAB_Z")
echo "crystal quartz slab after the reinforcer: $converted_crystal_quartz_slab_id / $converted_crystal_quartz_slab_state"
if [ "$SELFTEST" = crystal-quartz-slab ]; then
    [ "$converted_crystal_quartz_slab_state" = "securitycraft:reinforced_crystal_quartz_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_crystal_quartz_slab_state)"
fi
[ "$converted_crystal_quartz_slab_id" = securitycraft:reinforced_crystal_quartz_slab ] \
    || fail "the crystal quartz slab did not convert to the reinforced counterpart ($converted_crystal_quartz_slab_id)"
[ "$converted_crystal_quartz_slab_state" = "securitycraft:reinforced_crystal_quartz_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_crystal_quartz_slab_state)"

echo "PASS-crystal-quartz-slab: a placed counterpart securitycraft:crystal_quartz_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_crystal_quartz_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the crimson slab and all earlier pairs from the earlier phases stayed green; the crystal quartz slab pair copied type=top and waterlogged=true from a placed securitycraft:crystal_quartz_slab to securitycraft:reinforced_crystal_quartz_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=crystal-quartz-slab"

# Phase 129: the cut copper slab pair. The jar's reinforced_cut_copper_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the cut copper texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cut_copper_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 128's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-128 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cut-copper-slab inverts the
# waterlogged copy.
say "phase 129: the cut copper slab pair copies type and waterlogged"
CUTCOPPERSLAB_X=$TUFFCUBE_X; CUTCOPPERSLAB_Y=$TUFFCUBE_Y; CUTCOPPERSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CUTCOPPERSLAB_X $((CUTCOPPERSLAB_Y-1)) $CUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CUTCOPPERSLAB_X $CUTCOPPERSLAB_Y $CUTCOPPERSLAB_Z minecraft:cut_copper_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTCOPPERSLAB_X-2)) $((CUTCOPPERSLAB_Y-1)) $CUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CUTCOPPERSLAB_X-1)) $((CUTCOPPERSLAB_Y-2)) $((CUTCOPPERSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cut copper slab before: $(block_name "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z") / $(block_state "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")"
[ "$(block_name "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")" = minecraft:cut_copper_slab ] \
    || fail "the game refused the vanilla cut copper slab: $(block_state "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")"
[ "$(block_state "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")" = "minecraft:cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cut copper slab lost its non-default state: $(block_state "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")"
ctl tp "$((CUTCOPPERSLAB_X-1)).5" "$((CUTCOPPERSLAB_Y+1))" "$((CUTCOPPERSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cut copper slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cut copper slab: $reply"
ctl wait 6
converted_cut_copper_slab_id=$(block_name "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")
converted_cut_copper_slab_state=$(block_state "$CUTCOPPERSLAB_X" "$CUTCOPPERSLAB_Y" "$CUTCOPPERSLAB_Z")
echo "cut copper slab after the reinforcer: $converted_cut_copper_slab_id / $converted_cut_copper_slab_state"
if [ "$SELFTEST" = cut-copper-slab ]; then
    [ "$converted_cut_copper_slab_state" = "securitycraft:reinforced_cut_copper_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_copper_slab_state)"
fi
[ "$converted_cut_copper_slab_id" = securitycraft:reinforced_cut_copper_slab ] \
    || fail "the cut copper slab did not convert to the reinforced counterpart ($converted_cut_copper_slab_id)"
[ "$converted_cut_copper_slab_state" = "securitycraft:reinforced_cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cut_copper_slab_state)"

echo "PASS-cut-copper-slab: a placed vanilla minecraft:cut_copper_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cut_copper_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the crystal quartz slab and all earlier pairs from the earlier phases stayed green; the cut copper slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_copper_slab to securitycraft:reinforced_cut_copper_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-copper-slab"

# Phase 130: the cut red sandstone slab pair. The jar's reinforced_cut_red_sandstone_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the cut red sandstone texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cut_red_sandstone_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 129's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-129 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cut-red-sandstone-slab inverts the
# waterlogged copy.
say "phase 130: the cut red sandstone slab pair copies type and waterlogged"
CUTREDSANDSTONESLAB_X=$TUFFCUBE_X; CUTREDSANDSTONESLAB_Y=$TUFFCUBE_Y; CUTREDSANDSTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CUTREDSANDSTONESLAB_X $((CUTREDSANDSTONESLAB_Y-1)) $CUTREDSANDSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CUTREDSANDSTONESLAB_X $CUTREDSANDSTONESLAB_Y $CUTREDSANDSTONESLAB_Z minecraft:cut_red_sandstone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTREDSANDSTONESLAB_X-2)) $((CUTREDSANDSTONESLAB_Y-1)) $CUTREDSANDSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CUTREDSANDSTONESLAB_X-1)) $((CUTREDSANDSTONESLAB_Y-2)) $((CUTREDSANDSTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cut red sandstone slab before: $(block_name "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z") / $(block_state "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")"
[ "$(block_name "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")" = minecraft:cut_red_sandstone_slab ] \
    || fail "the game refused the vanilla cut red sandstone slab: $(block_state "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")"
[ "$(block_state "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")" = "minecraft:cut_red_sandstone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cut red sandstone slab lost its non-default state: $(block_state "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")"
ctl tp "$((CUTREDSANDSTONESLAB_X-1)).5" "$((CUTREDSANDSTONESLAB_Y+1))" "$((CUTREDSANDSTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cut red sandstone slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cut red sandstone slab: $reply"
ctl wait 6
converted_cut_red_sandstone_slab_id=$(block_name "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")
converted_cut_red_sandstone_slab_state=$(block_state "$CUTREDSANDSTONESLAB_X" "$CUTREDSANDSTONESLAB_Y" "$CUTREDSANDSTONESLAB_Z")
echo "cut red sandstone slab after the reinforcer: $converted_cut_red_sandstone_slab_id / $converted_cut_red_sandstone_slab_state"
if [ "$SELFTEST" = cut-red-sandstone-slab ]; then
    [ "$converted_cut_red_sandstone_slab_state" = "securitycraft:reinforced_cut_red_sandstone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_red_sandstone_slab_state)"
fi
[ "$converted_cut_red_sandstone_slab_id" = securitycraft:reinforced_cut_red_sandstone_slab ] \
    || fail "the cut red sandstone slab did not convert to the reinforced counterpart ($converted_cut_red_sandstone_slab_id)"
[ "$converted_cut_red_sandstone_slab_state" = "securitycraft:reinforced_cut_red_sandstone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cut_red_sandstone_slab_state)"

echo "PASS-cut-red-sandstone-slab: a placed vanilla minecraft:cut_red_sandstone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cut_red_sandstone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cut copper slab and all earlier pairs from the earlier phases stayed green; the cut red sandstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_red_sandstone_slab to securitycraft:reinforced_cut_red_sandstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-red-sandstone-slab"

# Phase 131: the cut sandstone slab pair. The jar's reinforced_cut_sandstone_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the cut sandstone texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:cut_sandstone_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 130's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-130 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=cut-sandstone-slab inverts the
# waterlogged copy.
say "phase 131: the cut sandstone slab pair copies type and waterlogged"
CUTSANDSTONESLAB_X=$TUFFCUBE_X; CUTSANDSTONESLAB_Y=$TUFFCUBE_Y; CUTSANDSTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $CUTSANDSTONESLAB_X $((CUTSANDSTONESLAB_Y-1)) $CUTSANDSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $CUTSANDSTONESLAB_X $CUTSANDSTONESLAB_Y $CUTSANDSTONESLAB_Z minecraft:cut_sandstone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((CUTSANDSTONESLAB_X-2)) $((CUTSANDSTONESLAB_Y-1)) $CUTSANDSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((CUTSANDSTONESLAB_X-1)) $((CUTSANDSTONESLAB_Y-2)) $((CUTSANDSTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla cut sandstone slab before: $(block_name "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z") / $(block_state "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")"
[ "$(block_name "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")" = minecraft:cut_sandstone_slab ] \
    || fail "the game refused the vanilla cut sandstone slab: $(block_state "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")"
[ "$(block_state "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")" = "minecraft:cut_sandstone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla cut sandstone slab lost its non-default state: $(block_state "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")"
ctl tp "$((CUTSANDSTONESLAB_X-1)).5" "$((CUTSANDSTONESLAB_Y+1))" "$((CUTSANDSTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the cut sandstone slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla cut sandstone slab: $reply"
ctl wait 6
converted_cut_sandstone_slab_id=$(block_name "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")
converted_cut_sandstone_slab_state=$(block_state "$CUTSANDSTONESLAB_X" "$CUTSANDSTONESLAB_Y" "$CUTSANDSTONESLAB_Z")
echo "cut sandstone slab after the reinforcer: $converted_cut_sandstone_slab_id / $converted_cut_sandstone_slab_state"
if [ "$SELFTEST" = cut-sandstone-slab ]; then
    [ "$converted_cut_sandstone_slab_state" = "securitycraft:reinforced_cut_sandstone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_cut_sandstone_slab_state)"
fi
[ "$converted_cut_sandstone_slab_id" = securitycraft:reinforced_cut_sandstone_slab ] \
    || fail "the cut sandstone slab did not convert to the reinforced counterpart ($converted_cut_sandstone_slab_id)"
[ "$converted_cut_sandstone_slab_state" = "securitycraft:reinforced_cut_sandstone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_cut_sandstone_slab_state)"

echo "PASS-cut-sandstone-slab: a placed vanilla minecraft:cut_sandstone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_cut_sandstone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cut red sandstone slab and all earlier pairs from the earlier phases stayed green; the cut sandstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_sandstone_slab to securitycraft:reinforced_cut_sandstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-sandstone-slab"

# Phase 132: the dark oak slab pair. The jar's reinforced_dark_oak_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the dark oak planks texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:dark_oak_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 131's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-131 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=dark-oak-slab inverts the
# waterlogged copy.
say "phase 132: the dark oak slab pair copies type and waterlogged"
DARKOAKSLAB_X=$TUFFCUBE_X; DARKOAKSLAB_Y=$TUFFCUBE_Y; DARKOAKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $DARKOAKSLAB_X $((DARKOAKSLAB_Y-1)) $DARKOAKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $DARKOAKSLAB_X $DARKOAKSLAB_Y $DARKOAKSLAB_Z minecraft:dark_oak_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((DARKOAKSLAB_X-2)) $((DARKOAKSLAB_Y-1)) $DARKOAKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((DARKOAKSLAB_X-1)) $((DARKOAKSLAB_Y-2)) $((DARKOAKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla dark oak slab before: $(block_name "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z") / $(block_state "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")"
[ "$(block_name "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")" = minecraft:dark_oak_slab ] \
    || fail "the game refused the vanilla dark oak slab: $(block_state "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")"
[ "$(block_state "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")" = "minecraft:dark_oak_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla dark oak slab lost its non-default state: $(block_state "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")"
ctl tp "$((DARKOAKSLAB_X-1)).5" "$((DARKOAKSLAB_Y+1))" "$((DARKOAKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the dark oak slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla dark oak slab: $reply"
ctl wait 6
converted_dark_oak_slab_id=$(block_name "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")
converted_dark_oak_slab_state=$(block_state "$DARKOAKSLAB_X" "$DARKOAKSLAB_Y" "$DARKOAKSLAB_Z")
echo "dark oak slab after the reinforcer: $converted_dark_oak_slab_id / $converted_dark_oak_slab_state"
if [ "$SELFTEST" = dark-oak-slab ]; then
    [ "$converted_dark_oak_slab_state" = "securitycraft:reinforced_dark_oak_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_dark_oak_slab_state)"
fi
[ "$converted_dark_oak_slab_id" = securitycraft:reinforced_dark_oak_slab ] \
    || fail "the dark oak slab did not convert to the reinforced counterpart ($converted_dark_oak_slab_id)"
[ "$converted_dark_oak_slab_state" = "securitycraft:reinforced_dark_oak_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_dark_oak_slab_state)"

echo "PASS-dark-oak-slab: a placed vanilla minecraft:dark_oak_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_dark_oak_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the cut sandstone slab and all earlier pairs from the earlier phases stayed green; the dark oak slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:dark_oak_slab to securitycraft:reinforced_dark_oak_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-oak-slab"

# Phase 133: the dark prismarine slab pair. The jar's reinforced_dark_prismarine_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the dark prismarine texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:dark_prismarine_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 132's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-132 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=dark-prismarine-slab inverts the
# waterlogged copy.
say "phase 133: the dark prismarine slab pair copies type and waterlogged"
DARKPRISMARINESLAB_X=$TUFFCUBE_X; DARKPRISMARINESLAB_Y=$TUFFCUBE_Y; DARKPRISMARINESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $DARKPRISMARINESLAB_X $((DARKPRISMARINESLAB_Y-1)) $DARKPRISMARINESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $DARKPRISMARINESLAB_X $DARKPRISMARINESLAB_Y $DARKPRISMARINESLAB_Z minecraft:dark_prismarine_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((DARKPRISMARINESLAB_X-2)) $((DARKPRISMARINESLAB_Y-1)) $DARKPRISMARINESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((DARKPRISMARINESLAB_X-1)) $((DARKPRISMARINESLAB_Y-2)) $((DARKPRISMARINESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla dark prismarine slab before: $(block_name "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z") / $(block_state "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")"
[ "$(block_name "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")" = minecraft:dark_prismarine_slab ] \
    || fail "the game refused the vanilla dark prismarine slab: $(block_state "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")"
[ "$(block_state "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")" = "minecraft:dark_prismarine_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla dark prismarine slab lost its non-default state: $(block_state "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")"
ctl tp "$((DARKPRISMARINESLAB_X-1)).5" "$((DARKPRISMARINESLAB_Y+1))" "$((DARKPRISMARINESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the dark prismarine slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla dark prismarine slab: $reply"
ctl wait 6
converted_dark_prismarine_slab_id=$(block_name "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")
converted_dark_prismarine_slab_state=$(block_state "$DARKPRISMARINESLAB_X" "$DARKPRISMARINESLAB_Y" "$DARKPRISMARINESLAB_Z")
echo "dark prismarine slab after the reinforcer: $converted_dark_prismarine_slab_id / $converted_dark_prismarine_slab_state"
if [ "$SELFTEST" = dark-prismarine-slab ]; then
    [ "$converted_dark_prismarine_slab_state" = "securitycraft:reinforced_dark_prismarine_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_dark_prismarine_slab_state)"
fi
[ "$converted_dark_prismarine_slab_id" = securitycraft:reinforced_dark_prismarine_slab ] \
    || fail "the dark prismarine slab did not convert to the reinforced counterpart ($converted_dark_prismarine_slab_id)"
[ "$converted_dark_prismarine_slab_state" = "securitycraft:reinforced_dark_prismarine_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_dark_prismarine_slab_state)"

echo "PASS-dark-prismarine-slab: a placed vanilla minecraft:dark_prismarine_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_dark_prismarine_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the dark oak slab and all earlier pairs from the earlier phases stayed green; the dark prismarine slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:dark_prismarine_slab to securitycraft:reinforced_dark_prismarine_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-prismarine-slab"

# Phase 134: the deepslate brick slab pair. The jar's reinforced_deepslate_brick_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the deepslate bricks texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:deepslate_brick_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 133's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-133 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=deepslate-brick-slab inverts the
# waterlogged copy.
say "phase 134: the deepslate brick slab pair copies type and waterlogged"
DEEPSLATEBRICKSLAB_X=$TUFFCUBE_X; DEEPSLATEBRICKSLAB_Y=$TUFFCUBE_Y; DEEPSLATEBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $DEEPSLATEBRICKSLAB_X $((DEEPSLATEBRICKSLAB_Y-1)) $DEEPSLATEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $DEEPSLATEBRICKSLAB_X $DEEPSLATEBRICKSLAB_Y $DEEPSLATEBRICKSLAB_Z minecraft:deepslate_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((DEEPSLATEBRICKSLAB_X-2)) $((DEEPSLATEBRICKSLAB_Y-1)) $DEEPSLATEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((DEEPSLATEBRICKSLAB_X-1)) $((DEEPSLATEBRICKSLAB_Y-2)) $((DEEPSLATEBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate brick slab before: $(block_name "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z") / $(block_state "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")"
[ "$(block_name "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")" = minecraft:deepslate_brick_slab ] \
    || fail "the game refused the vanilla deepslate brick slab: $(block_state "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")"
[ "$(block_state "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")" = "minecraft:deepslate_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla deepslate brick slab lost its non-default state: $(block_state "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")"
ctl tp "$((DEEPSLATEBRICKSLAB_X-1)).5" "$((DEEPSLATEBRICKSLAB_Y+1))" "$((DEEPSLATEBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla deepslate brick slab: $reply"
ctl wait 6
converted_deepslate_brick_slab_id=$(block_name "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")
converted_deepslate_brick_slab_state=$(block_state "$DEEPSLATEBRICKSLAB_X" "$DEEPSLATEBRICKSLAB_Y" "$DEEPSLATEBRICKSLAB_Z")
echo "deepslate brick slab after the reinforcer: $converted_deepslate_brick_slab_id / $converted_deepslate_brick_slab_state"
if [ "$SELFTEST" = deepslate-brick-slab ]; then
    [ "$converted_deepslate_brick_slab_state" = "securitycraft:reinforced_deepslate_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_deepslate_brick_slab_state)"
fi
[ "$converted_deepslate_brick_slab_id" = securitycraft:reinforced_deepslate_brick_slab ] \
    || fail "the deepslate brick slab did not convert to the reinforced counterpart ($converted_deepslate_brick_slab_id)"
[ "$converted_deepslate_brick_slab_state" = "securitycraft:reinforced_deepslate_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_deepslate_brick_slab_state)"

echo "PASS-deepslate-brick-slab: a placed vanilla minecraft:deepslate_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_deepslate_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the dark prismarine slab and all earlier pairs from the earlier phases stayed green; the deepslate brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:deepslate_brick_slab to securitycraft:reinforced_deepslate_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-brick-slab"

# Phase 135: the deepslate tile slab pair. The jar's reinforced_deepslate_tile_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the deepslate tiles texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:deepslate_tile_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 134's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-134 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=deepslate-tile-slab inverts the
# waterlogged copy.
say "phase 135: the deepslate tile slab pair copies type and waterlogged"
DEEPSLATETILESLAB_X=$TUFFCUBE_X; DEEPSLATETILESLAB_Y=$TUFFCUBE_Y; DEEPSLATETILESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $DEEPSLATETILESLAB_X $((DEEPSLATETILESLAB_Y-1)) $DEEPSLATETILESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $DEEPSLATETILESLAB_X $DEEPSLATETILESLAB_Y $DEEPSLATETILESLAB_Z minecraft:deepslate_tile_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((DEEPSLATETILESLAB_X-2)) $((DEEPSLATETILESLAB_Y-1)) $DEEPSLATETILESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((DEEPSLATETILESLAB_X-1)) $((DEEPSLATETILESLAB_Y-2)) $((DEEPSLATETILESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla deepslate tile slab before: $(block_name "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z") / $(block_state "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")"
[ "$(block_name "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")" = minecraft:deepslate_tile_slab ] \
    || fail "the game refused the vanilla deepslate tile slab: $(block_state "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")"
[ "$(block_state "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")" = "minecraft:deepslate_tile_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla deepslate tile slab lost its non-default state: $(block_state "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")"
ctl tp "$((DEEPSLATETILESLAB_X-1)).5" "$((DEEPSLATETILESLAB_Y+1))" "$((DEEPSLATETILESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the deepslate tile slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla deepslate tile slab: $reply"
ctl wait 6
converted_deepslate_tile_slab_id=$(block_name "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")
converted_deepslate_tile_slab_state=$(block_state "$DEEPSLATETILESLAB_X" "$DEEPSLATETILESLAB_Y" "$DEEPSLATETILESLAB_Z")
echo "deepslate tile slab after the reinforcer: $converted_deepslate_tile_slab_id / $converted_deepslate_tile_slab_state"
if [ "$SELFTEST" = deepslate-tile-slab ]; then
    [ "$converted_deepslate_tile_slab_state" = "securitycraft:reinforced_deepslate_tile_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_deepslate_tile_slab_state)"
fi
[ "$converted_deepslate_tile_slab_id" = securitycraft:reinforced_deepslate_tile_slab ] \
    || fail "the deepslate tile slab did not convert to the reinforced counterpart ($converted_deepslate_tile_slab_id)"
[ "$converted_deepslate_tile_slab_state" = "securitycraft:reinforced_deepslate_tile_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_deepslate_tile_slab_state)"

echo "PASS-deepslate-tile-slab: a placed vanilla minecraft:deepslate_tile_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_deepslate_tile_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the deepslate brick slab and all earlier pairs from the earlier phases stayed green; the deepslate tile slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:deepslate_tile_slab to securitycraft:reinforced_deepslate_tile_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-tile-slab"

# Phase 136: the diorite slab pair. The jar's reinforced_diorite_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the diorite texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:diorite_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 135's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-135 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=diorite-slab inverts the
# waterlogged copy.
say "phase 136: the diorite slab pair copies type and waterlogged"
DIORITESLAB_X=$TUFFCUBE_X; DIORITESLAB_Y=$TUFFCUBE_Y; DIORITESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $DIORITESLAB_X $((DIORITESLAB_Y-1)) $DIORITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $DIORITESLAB_X $DIORITESLAB_Y $DIORITESLAB_Z minecraft:diorite_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((DIORITESLAB_X-2)) $((DIORITESLAB_Y-1)) $DIORITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((DIORITESLAB_X-1)) $((DIORITESLAB_Y-2)) $((DIORITESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla diorite slab before: $(block_name "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z") / $(block_state "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")"
[ "$(block_name "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")" = minecraft:diorite_slab ] \
    || fail "the game refused the vanilla diorite slab: $(block_state "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")"
[ "$(block_state "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")" = "minecraft:diorite_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla diorite slab lost its non-default state: $(block_state "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")"
ctl tp "$((DIORITESLAB_X-1)).5" "$((DIORITESLAB_Y+1))" "$((DIORITESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the diorite slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla diorite slab: $reply"
ctl wait 6
converted_diorite_slab_id=$(block_name "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")
converted_diorite_slab_state=$(block_state "$DIORITESLAB_X" "$DIORITESLAB_Y" "$DIORITESLAB_Z")
echo "diorite slab after the reinforcer: $converted_diorite_slab_id / $converted_diorite_slab_state"
if [ "$SELFTEST" = diorite-slab ]; then
    [ "$converted_diorite_slab_state" = "securitycraft:reinforced_diorite_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_diorite_slab_state)"
fi
[ "$converted_diorite_slab_id" = securitycraft:reinforced_diorite_slab ] \
    || fail "the diorite slab did not convert to the reinforced counterpart ($converted_diorite_slab_id)"
[ "$converted_diorite_slab_state" = "securitycraft:reinforced_diorite_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_diorite_slab_state)"

# Phase 137: the end stone brick slab pair. The jar's reinforced_end_stone_brick_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the end stone bricks texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:end_stone_brick_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 136's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-136 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=end-stone-brick-slab inverts the
# waterlogged copy.
say "phase 137: the end stone brick slab pair copies type and waterlogged"
ENDSTONEBRICKSLAB_X=$TUFFCUBE_X; ENDSTONEBRICKSLAB_Y=$TUFFCUBE_Y; ENDSTONEBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $ENDSTONEBRICKSLAB_X $((ENDSTONEBRICKSLAB_Y-1)) $ENDSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $ENDSTONEBRICKSLAB_X $ENDSTONEBRICKSLAB_Y $ENDSTONEBRICKSLAB_Z minecraft:end_stone_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((ENDSTONEBRICKSLAB_X-2)) $((ENDSTONEBRICKSLAB_Y-1)) $ENDSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((ENDSTONEBRICKSLAB_X-1)) $((ENDSTONEBRICKSLAB_Y-2)) $((ENDSTONEBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla end stone brick slab before: $(block_name "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z") / $(block_state "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")"
[ "$(block_name "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")" = minecraft:end_stone_brick_slab ] \
    || fail "the game refused the vanilla end stone brick slab: $(block_state "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")"
[ "$(block_state "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")" = "minecraft:end_stone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla end stone brick slab lost its non-default state: $(block_state "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")"
ctl tp "$((ENDSTONEBRICKSLAB_X-1)).5" "$((ENDSTONEBRICKSLAB_Y+1))" "$((ENDSTONEBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the end stone brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla end stone brick slab: $reply"
ctl wait 6
converted_end_stone_brick_slab_id=$(block_name "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")
converted_end_stone_brick_slab_state=$(block_state "$ENDSTONEBRICKSLAB_X" "$ENDSTONEBRICKSLAB_Y" "$ENDSTONEBRICKSLAB_Z")
echo "end stone brick slab after the reinforcer: $converted_end_stone_brick_slab_id / $converted_end_stone_brick_slab_state"
if [ "$SELFTEST" = end-stone-brick-slab ]; then
    [ "$converted_end_stone_brick_slab_state" = "securitycraft:reinforced_end_stone_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_end_stone_brick_slab_state)"
fi
[ "$converted_end_stone_brick_slab_id" = securitycraft:reinforced_end_stone_brick_slab ] \
    || fail "the end stone brick slab did not convert to the reinforced counterpart ($converted_end_stone_brick_slab_id)"
[ "$converted_end_stone_brick_slab_state" = "securitycraft:reinforced_end_stone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_end_stone_brick_slab_state)"

# Phase 138: the exposed cut copper slab pair. The jar's reinforced_exposed_cut_copper_slab
# blockstate varies only on type (bottom/top/double), its slab/slab-top models hang
# off the carried reinforced slab parents with the exposed cut copper texture, and
# its ReinforcedSlabBlock class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock);
# 26.3's minecraft:exposed_cut_copper_slab declares type x waterlogged (6 states), so both
# are copied. The rig reuses phase 137's cell verbatim and the owner gameplay
# interact path of phases 24/25/27/55/57-137 (menu closed first; not the
# phase-56 op-gated harness commands). SELFTEST=exposed-cut-copper-slab inverts the
# waterlogged copy.
say "phase 138: the exposed cut copper slab pair copies type and waterlogged"
EXPOSEDCUTCOPPERSLAB_X=$TUFFCUBE_X; EXPOSEDCUTCOPPERSLAB_Y=$TUFFCUBE_Y; EXPOSEDCUTCOPPERSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $EXPOSEDCUTCOPPERSLAB_X $((EXPOSEDCUTCOPPERSLAB_Y-1)) $EXPOSEDCUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $EXPOSEDCUTCOPPERSLAB_X $EXPOSEDCUTCOPPERSLAB_Y $EXPOSEDCUTCOPPERSLAB_Z minecraft:exposed_cut_copper_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((EXPOSEDCUTCOPPERSLAB_X-2)) $((EXPOSEDCUTCOPPERSLAB_Y-1)) $EXPOSEDCUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((EXPOSEDCUTCOPPERSLAB_X-1)) $((EXPOSEDCUTCOPPERSLAB_Y-2)) $((EXPOSEDCUTCOPPERSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla exposed cut copper slab before: $(block_name "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z") / $(block_state "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")"
[ "$(block_name "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")" = minecraft:exposed_cut_copper_slab ] \
    || fail "the game refused the vanilla exposed cut copper slab: $(block_state "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")"
[ "$(block_state "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")" = "minecraft:exposed_cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla exposed cut copper slab lost its non-default state: $(block_state "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")"
ctl tp "$((EXPOSEDCUTCOPPERSLAB_X-1)).5" "$((EXPOSEDCUTCOPPERSLAB_Y+1))" "$((EXPOSEDCUTCOPPERSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the exposed cut copper slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla exposed cut copper slab: $reply"
ctl wait 6
converted_exposed_cut_copper_slab_id=$(block_name "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")
converted_exposed_cut_copper_slab_state=$(block_state "$EXPOSEDCUTCOPPERSLAB_X" "$EXPOSEDCUTCOPPERSLAB_Y" "$EXPOSEDCUTCOPPERSLAB_Z")
echo "exposed cut copper slab after the reinforcer: $converted_exposed_cut_copper_slab_id / $converted_exposed_cut_copper_slab_state"
if [ "$SELFTEST" = exposed-cut-copper-slab ]; then
    [ "$converted_exposed_cut_copper_slab_state" = "securitycraft:reinforced_exposed_cut_copper_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_exposed_cut_copper_slab_state)"
fi
[ "$converted_exposed_cut_copper_slab_id" = securitycraft:reinforced_exposed_cut_copper_slab ] \
    || fail "the exposed cut copper slab did not convert to the reinforced counterpart ($converted_exposed_cut_copper_slab_id)"
[ "$converted_exposed_cut_copper_slab_state" = "securitycraft:reinforced_exposed_cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_exposed_cut_copper_slab_state)"

# Phase 139: the granite slab pair. The jar's reinforced_granite_slab blockstate varies
# only on type (bottom/top/double), its slab/slab-top models hang off the carried
# reinforced slab parents with the granite texture, and its ReinforcedSlabBlock class
# declares TYPE and WATERLOGGED (SimpleWaterloggedBlock); 26.3's minecraft:granite_slab
# declares type x waterlogged (6 states), so both are copied. The rig reuses phase 138's
# cell verbatim and the owner gameplay interact path of the earlier pairs (menu closed
# first; not the phase-56 op-gated harness commands). SELFTEST=granite-slab inverts the
# waterlogged copy.
say "phase 139: the granite slab pair copies type and waterlogged"
GRANITESLAB_X=$TUFFCUBE_X; GRANITESLAB_Y=$TUFFCUBE_Y; GRANITESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $GRANITESLAB_X $((GRANITESLAB_Y-1)) $GRANITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $GRANITESLAB_X $GRANITESLAB_Y $GRANITESLAB_Z minecraft:granite_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((GRANITESLAB_X-2)) $((GRANITESLAB_Y-1)) $GRANITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((GRANITESLAB_X-1)) $((GRANITESLAB_Y-2)) $((GRANITESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla granite slab before: $(block_name "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z") / $(block_state "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")"
[ "$(block_name "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")" = minecraft:granite_slab ] \
    || fail "the game refused the vanilla granite slab: $(block_state "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")"
[ "$(block_state "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")" = "minecraft:granite_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla granite slab lost its non-default state: $(block_state "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")"
ctl tp "$((GRANITESLAB_X-1)).5" "$((GRANITESLAB_Y+1))" "$((GRANITESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the granite slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla granite slab: $reply"
ctl wait 6
converted_granite_slab_id=$(block_name "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")
converted_granite_slab_state=$(block_state "$GRANITESLAB_X" "$GRANITESLAB_Y" "$GRANITESLAB_Z")
echo "granite slab after the reinforcer: $converted_granite_slab_id / $converted_granite_slab_state"
if [ "$SELFTEST" = granite-slab ]; then
    [ "$converted_granite_slab_state" = "securitycraft:reinforced_granite_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_granite_slab_state)"
fi
[ "$converted_granite_slab_id" = securitycraft:reinforced_granite_slab ] \
    || fail "the granite slab did not convert to the reinforced counterpart ($converted_granite_slab_id)"
[ "$converted_granite_slab_state" = "securitycraft:reinforced_granite_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_granite_slab_state)"

# Phase 140: the jungle slab pair. The jar's reinforced_jungle_slab blockstate varies
# only on type (bottom/top/double), its slab/slab-top models hang off the carried
# reinforced slab parents with the jungle planks texture, and its ReinforcedSlabBlock
# class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock); 26.3's minecraft:jungle_slab
# declares type x waterlogged (6 states), so both are copied. The double variant names
# reinforced_jungle_planks (carried for the mesh only). The rig reuses phase 139's cell
# verbatim and the owner gameplay interact path of the earlier pairs (menu closed first;
# not the phase-56 op-gated harness commands). SELFTEST=jungle-slab inverts the
# waterlogged copy.
say "phase 140: the jungle slab pair copies type and waterlogged"
JUNGLESLAB_X=$TUFFCUBE_X; JUNGLESLAB_Y=$TUFFCUBE_Y; JUNGLESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $JUNGLESLAB_X $((JUNGLESLAB_Y-1)) $JUNGLESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $JUNGLESLAB_X $JUNGLESLAB_Y $JUNGLESLAB_Z minecraft:jungle_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((JUNGLESLAB_X-2)) $((JUNGLESLAB_Y-1)) $JUNGLESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((JUNGLESLAB_X-1)) $((JUNGLESLAB_Y-2)) $((JUNGLESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla jungle slab before: $(block_name "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z") / $(block_state "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")"
[ "$(block_name "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")" = minecraft:jungle_slab ] \
    || fail "the game refused the vanilla jungle slab: $(block_state "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")"
[ "$(block_state "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")" = "minecraft:jungle_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla jungle slab lost its non-default state: $(block_state "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")"
ctl tp "$((JUNGLESLAB_X-1)).5" "$((JUNGLESLAB_Y+1))" "$((JUNGLESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the jungle slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla jungle slab: $reply"
ctl wait 6
converted_jungle_slab_id=$(block_name "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")
converted_jungle_slab_state=$(block_state "$JUNGLESLAB_X" "$JUNGLESLAB_Y" "$JUNGLESLAB_Z")
echo "jungle slab after the reinforcer: $converted_jungle_slab_id / $converted_jungle_slab_state"
if [ "$SELFTEST" = jungle-slab ]; then
    [ "$converted_jungle_slab_state" = "securitycraft:reinforced_jungle_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_jungle_slab_state)"
fi
[ "$converted_jungle_slab_id" = securitycraft:reinforced_jungle_slab ] \
    || fail "the jungle slab did not convert to the reinforced counterpart ($converted_jungle_slab_id)"
[ "$converted_jungle_slab_state" = "securitycraft:reinforced_jungle_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_jungle_slab_state)"

# Phase 141: the mangrove slab pair. The jar's reinforced_mangrove_slab blockstate varies
# only on type (bottom/top/double), its slab/slab-top models hang off the carried
# reinforced slab parents with the mangrove planks texture, and its ReinforcedSlabBlock
# class declares TYPE and WATERLOGGED (SimpleWaterloggedBlock); 26.3's minecraft:mangrove_slab
# declares type x waterlogged (6 states), so both are copied. The double variant names
# reinforced_mangrove_planks (carried for the mesh only). The rig reuses phase 139's cell
# verbatim and the owner gameplay interact path of the earlier pairs (menu closed first;
# not the phase-56 op-gated harness commands). SELFTEST=mangrove-slab inverts the
# waterlogged copy.
say "phase 141: the mangrove slab pair copies type and waterlogged"
MANGROVESLAB_X=$TUFFCUBE_X; MANGROVESLAB_Y=$TUFFCUBE_Y; MANGROVESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $MANGROVESLAB_X $((MANGROVESLAB_Y-1)) $MANGROVESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $MANGROVESLAB_X $MANGROVESLAB_Y $MANGROVESLAB_Z minecraft:mangrove_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((MANGROVESLAB_X-2)) $((MANGROVESLAB_Y-1)) $MANGROVESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((MANGROVESLAB_X-1)) $((MANGROVESLAB_Y-2)) $((MANGROVESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mangrove slab before: $(block_name "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z") / $(block_state "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")"
[ "$(block_name "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")" = minecraft:mangrove_slab ] \
    || fail "the game refused the vanilla mangrove slab: $(block_state "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")"
[ "$(block_state "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")" = "minecraft:mangrove_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla mangrove slab lost its non-default state: $(block_state "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")"
ctl tp "$((MANGROVESLAB_X-1)).5" "$((MANGROVESLAB_Y+1))" "$((MANGROVESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mangrove slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla mangrove slab: $reply"
ctl wait 6
converted_mangrove_slab_id=$(block_name "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")
converted_mangrove_slab_state=$(block_state "$MANGROVESLAB_X" "$MANGROVESLAB_Y" "$MANGROVESLAB_Z")
echo "mangrove slab after the reinforcer: $converted_mangrove_slab_id / $converted_mangrove_slab_state"
if [ "$SELFTEST" = mangrove-slab ]; then
    [ "$converted_mangrove_slab_state" = "securitycraft:reinforced_mangrove_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_mangrove_slab_state)"
fi
[ "$converted_mangrove_slab_id" = securitycraft:reinforced_mangrove_slab ] \
    || fail "the mangrove slab did not convert to the reinforced counterpart ($converted_mangrove_slab_id)"
[ "$converted_mangrove_slab_state" = "securitycraft:reinforced_mangrove_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_mangrove_slab_state)"

say "phase 142: the mossy cobblestone slab pair copies type and waterlogged"
MOSSYCOBBLESLAB_X=$TUFFCUBE_X; MOSSYCOBBLESLAB_Y=$TUFFCUBE_Y; MOSSYCOBBLESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $MOSSYCOBBLESLAB_X $((MOSSYCOBBLESLAB_Y-1)) $MOSSYCOBBLESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $MOSSYCOBBLESLAB_X $MOSSYCOBBLESLAB_Y $MOSSYCOBBLESLAB_Z minecraft:mossy_cobblestone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((MOSSYCOBBLESLAB_X-2)) $((MOSSYCOBBLESLAB_Y-1)) $MOSSYCOBBLESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((MOSSYCOBBLESLAB_X-1)) $((MOSSYCOBBLESLAB_Y-2)) $((MOSSYCOBBLESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy cobblestone slab before: $(block_name "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z") / $(block_state "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")"
[ "$(block_name "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")" = minecraft:mossy_cobblestone_slab ] \
    || fail "the game refused the vanilla mossy cobblestone slab: $(block_state "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")"
[ "$(block_state "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")" = "minecraft:mossy_cobblestone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla mossy cobblestone slab lost its non-default state: $(block_state "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")"
ctl tp "$((MOSSYCOBBLESLAB_X-1)).5" "$((MOSSYCOBBLESLAB_Y+1))" "$((MOSSYCOBBLESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy cobblestone slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla mossy cobblestone slab: $reply"
ctl wait 6
converted_mossy_cobblestone_slab_id=$(block_name "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")
converted_mossy_cobblestone_slab_state=$(block_state "$MOSSYCOBBLESLAB_X" "$MOSSYCOBBLESLAB_Y" "$MOSSYCOBBLESLAB_Z")
echo "mossy cobblestone slab after the reinforcer: $converted_mossy_cobblestone_slab_id / $converted_mossy_cobblestone_slab_state"
if [ "$SELFTEST" = mossy-cobblestone-slab ]; then
    [ "$converted_mossy_cobblestone_slab_state" = "securitycraft:reinforced_mossy_cobblestone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_mossy_cobblestone_slab_state)"
fi
[ "$converted_mossy_cobblestone_slab_id" = securitycraft:reinforced_mossy_cobblestone_slab ] \
    || fail "the mossy cobblestone slab did not convert to the reinforced counterpart ($converted_mossy_cobblestone_slab_id)"
[ "$converted_mossy_cobblestone_slab_state" = "securitycraft:reinforced_mossy_cobblestone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_mossy_cobblestone_slab_state)"

say "phase 143: the mossy stone brick slab pair copies type and waterlogged"
MOSSYSTONEBRICKSLAB_X=$TUFFCUBE_X; MOSSYSTONEBRICKSLAB_Y=$TUFFCUBE_Y; MOSSYSTONEBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $MOSSYSTONEBRICKSLAB_X $((MOSSYSTONEBRICKSLAB_Y-1)) $MOSSYSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $MOSSYSTONEBRICKSLAB_X $MOSSYSTONEBRICKSLAB_Y $MOSSYSTONEBRICKSLAB_Z minecraft:mossy_stone_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((MOSSYSTONEBRICKSLAB_X-2)) $((MOSSYSTONEBRICKSLAB_Y-1)) $MOSSYSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((MOSSYSTONEBRICKSLAB_X-1)) $((MOSSYSTONEBRICKSLAB_Y-2)) $((MOSSYSTONEBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mossy stone brick slab before: $(block_name "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z") / $(block_state "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")"
[ "$(block_name "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")" = minecraft:mossy_stone_brick_slab ] \
    || fail "the game refused the vanilla mossy stone brick slab: $(block_state "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")"
[ "$(block_state "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")" = "minecraft:mossy_stone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla mossy stone brick slab lost its non-default state: $(block_state "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")"
ctl tp "$((MOSSYSTONEBRICKSLAB_X-1)).5" "$((MOSSYSTONEBRICKSLAB_Y+1))" "$((MOSSYSTONEBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mossy stone brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla mossy stone brick slab: $reply"
ctl wait 6
converted_mossy_stone_brick_slab_id=$(block_name "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")
converted_mossy_stone_brick_slab_state=$(block_state "$MOSSYSTONEBRICKSLAB_X" "$MOSSYSTONEBRICKSLAB_Y" "$MOSSYSTONEBRICKSLAB_Z")
echo "mossy stone brick slab after the reinforcer: $converted_mossy_stone_brick_slab_id / $converted_mossy_stone_brick_slab_state"
if [ "$SELFTEST" = mossy-stone-brick-slab ]; then
    [ "$converted_mossy_stone_brick_slab_state" = "securitycraft:reinforced_mossy_stone_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_mossy_stone_brick_slab_state)"
fi
[ "$converted_mossy_stone_brick_slab_id" = securitycraft:reinforced_mossy_stone_brick_slab ] \
    || fail "the mossy stone brick slab did not convert to the reinforced counterpart ($converted_mossy_stone_brick_slab_id)"
[ "$converted_mossy_stone_brick_slab_state" = "securitycraft:reinforced_mossy_stone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_mossy_stone_brick_slab_state)"

say "phase 144: the mud brick slab pair copies type and waterlogged"
MUDBRICKSLAB_X=$TUFFCUBE_X; MUDBRICKSLAB_Y=$TUFFCUBE_Y; MUDBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $MUDBRICKSLAB_X $((MUDBRICKSLAB_Y-1)) $MUDBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $MUDBRICKSLAB_X $MUDBRICKSLAB_Y $MUDBRICKSLAB_Z minecraft:mud_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((MUDBRICKSLAB_X-2)) $((MUDBRICKSLAB_Y-1)) $MUDBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((MUDBRICKSLAB_X-1)) $((MUDBRICKSLAB_Y-2)) $((MUDBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla mud brick slab before: $(block_name "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z") / $(block_state "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")"
[ "$(block_name "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")" = minecraft:mud_brick_slab ] \
    || fail "the game refused the vanilla mud brick slab: $(block_state "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")"
[ "$(block_state "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")" = "minecraft:mud_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla mud brick slab lost its non-default state: $(block_state "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")"
ctl tp "$((MUDBRICKSLAB_X-1)).5" "$((MUDBRICKSLAB_Y+1))" "$((MUDBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the mud brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla mud brick slab: $reply"
ctl wait 6
converted_mud_brick_slab_id=$(block_name "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")
converted_mud_brick_slab_state=$(block_state "$MUDBRICKSLAB_X" "$MUDBRICKSLAB_Y" "$MUDBRICKSLAB_Z")
echo "mud brick slab after the reinforcer: $converted_mud_brick_slab_id / $converted_mud_brick_slab_state"
if [ "$SELFTEST" = mud-brick-slab ]; then
    [ "$converted_mud_brick_slab_state" = "securitycraft:reinforced_mud_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_mud_brick_slab_state)"
fi
[ "$converted_mud_brick_slab_id" = securitycraft:reinforced_mud_brick_slab ] \
    || fail "the mud brick slab did not convert to the reinforced counterpart ($converted_mud_brick_slab_id)"
[ "$converted_mud_brick_slab_state" = "securitycraft:reinforced_mud_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_mud_brick_slab_state)"

say "phase 145: the nether brick slab pair copies type and waterlogged"
NETHERBRICKSLAB_X=$TUFFCUBE_X; NETHERBRICKSLAB_Y=$TUFFCUBE_Y; NETHERBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $NETHERBRICKSLAB_X $((NETHERBRICKSLAB_Y-1)) $NETHERBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $NETHERBRICKSLAB_X $NETHERBRICKSLAB_Y $NETHERBRICKSLAB_Z minecraft:nether_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((NETHERBRICKSLAB_X-2)) $((NETHERBRICKSLAB_Y-1)) $NETHERBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((NETHERBRICKSLAB_X-1)) $((NETHERBRICKSLAB_Y-2)) $((NETHERBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla nether brick slab before: $(block_name "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z") / $(block_state "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")"
[ "$(block_name "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")" = minecraft:nether_brick_slab ] \
    || fail "the game refused the vanilla nether brick slab: $(block_state "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")"
[ "$(block_state "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")" = "minecraft:nether_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla nether brick slab lost its non-default state: $(block_state "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")"
ctl tp "$((NETHERBRICKSLAB_X-1)).5" "$((NETHERBRICKSLAB_Y+1))" "$((NETHERBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
echo "screen before the nether brick slab conversion: $(ctl screen | jq -r '.screen // "?"')"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla nether brick slab: $reply"
ctl wait 6
converted_nether_brick_slab_id=$(block_name "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")
converted_nether_brick_slab_state=$(block_state "$NETHERBRICKSLAB_X" "$NETHERBRICKSLAB_Y" "$NETHERBRICKSLAB_Z")
echo "nether brick slab after the reinforcer: $converted_nether_brick_slab_id / $converted_nether_brick_slab_state"
if [ "$SELFTEST" = nether-brick-slab ]; then
    [ "$converted_nether_brick_slab_state" = "securitycraft:reinforced_nether_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_nether_brick_slab_state)"
fi
[ "$converted_nether_brick_slab_id" = securitycraft:reinforced_nether_brick_slab ] \
    || fail "the nether brick slab did not convert to the reinforced counterpart ($converted_nether_brick_slab_id)"
[ "$converted_nether_brick_slab_state" = "securitycraft:reinforced_nether_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_nether_brick_slab_state)"

say "phase 146: the normal stone slab pair copies type and waterlogged"
NORMALSTONESLAB_X=$TUFFCUBE_X; NORMALSTONESLAB_Y=$TUFFCUBE_Y; NORMALSTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $NORMALSTONESLAB_X $((NORMALSTONESLAB_Y-1)) $NORMALSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $NORMALSTONESLAB_X $NORMALSTONESLAB_Y $NORMALSTONESLAB_Z minecraft:stone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((NORMALSTONESLAB_X-2)) $((NORMALSTONESLAB_Y-1)) $NORMALSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((NORMALSTONESLAB_X-1)) $((NORMALSTONESLAB_Y-2)) $((NORMALSTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla normal stone slab before: $(block_name "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z") / $(block_state "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")"
[ "$(block_name "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")" = minecraft:stone_slab ] \
    || fail "the game refused the vanilla normal stone slab: $(block_state "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")"
[ "$(block_state "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")" = "minecraft:stone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla normal stone slab lost its non-default state: $(block_state "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")"
ctl tp "$((NORMALSTONESLAB_X-1)).5" "$((NORMALSTONESLAB_Y+1))" "$((NORMALSTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_normal_stone_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the normal stone slab conversion: $screen_before_normal_stone_slab"
[ "$screen_before_normal_stone_slab" = playing ] \
    || fail "a menu was still open before the normal stone slab conversion ($screen_before_normal_stone_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla normal stone slab: $reply"
ctl wait 6
converted_normal_stone_slab_id=$(block_name "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")
converted_normal_stone_slab_state=$(block_state "$NORMALSTONESLAB_X" "$NORMALSTONESLAB_Y" "$NORMALSTONESLAB_Z")
echo "normal stone slab after the reinforcer: $converted_normal_stone_slab_id / $converted_normal_stone_slab_state"
if [ "$SELFTEST" = normal-stone-slab ]; then
    [ "$converted_normal_stone_slab_state" = "securitycraft:reinforced_normal_stone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_normal_stone_slab_state)"
fi
[ "$converted_normal_stone_slab_id" = securitycraft:reinforced_normal_stone_slab ] \
    || fail "the normal stone slab did not convert to the reinforced counterpart ($converted_normal_stone_slab_id)"
[ "$converted_normal_stone_slab_state" = "securitycraft:reinforced_normal_stone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_normal_stone_slab_state)"

say "phase 147: the oxidized cut copper slab pair copies type and waterlogged"
OXIDIZEDCUTCOPPERSLAB_X=$TUFFCUBE_X; OXIDIZEDCUTCOPPERSLAB_Y=$TUFFCUBE_Y; OXIDIZEDCUTCOPPERSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $OXIDIZEDCUTCOPPERSLAB_X $((OXIDIZEDCUTCOPPERSLAB_Y-1)) $OXIDIZEDCUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $OXIDIZEDCUTCOPPERSLAB_X $OXIDIZEDCUTCOPPERSLAB_Y $OXIDIZEDCUTCOPPERSLAB_Z minecraft:oxidized_cut_copper_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((OXIDIZEDCUTCOPPERSLAB_X-2)) $((OXIDIZEDCUTCOPPERSLAB_Y-1)) $OXIDIZEDCUTCOPPERSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((OXIDIZEDCUTCOPPERSLAB_X-1)) $((OXIDIZEDCUTCOPPERSLAB_Y-2)) $((OXIDIZEDCUTCOPPERSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla oxidized cut copper slab before: $(block_name "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z") / $(block_state "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")"
[ "$(block_name "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")" = minecraft:oxidized_cut_copper_slab ] \
    || fail "the game refused the vanilla oxidized cut copper slab: $(block_state "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")"
[ "$(block_state "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")" = "minecraft:oxidized_cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla oxidized cut copper slab lost its non-default state: $(block_state "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")"
ctl tp "$((OXIDIZEDCUTCOPPERSLAB_X-1)).5" "$((OXIDIZEDCUTCOPPERSLAB_Y+1))" "$((OXIDIZEDCUTCOPPERSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_oxidized_cut_copper_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the oxidized cut copper slab conversion: $screen_before_oxidized_cut_copper_slab"
[ "$screen_before_oxidized_cut_copper_slab" = playing ] \
    || fail "a menu was still open before the oxidized cut copper slab conversion ($screen_before_oxidized_cut_copper_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla oxidized cut copper slab: $reply"
ctl wait 6
converted_oxidized_cut_copper_slab_id=$(block_name "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")
converted_oxidized_cut_copper_slab_state=$(block_state "$OXIDIZEDCUTCOPPERSLAB_X" "$OXIDIZEDCUTCOPPERSLAB_Y" "$OXIDIZEDCUTCOPPERSLAB_Z")
echo "oxidized cut copper slab after the reinforcer: $converted_oxidized_cut_copper_slab_id / $converted_oxidized_cut_copper_slab_state"
if [ "$SELFTEST" = oxidized-cut-copper-slab ]; then
    [ "$converted_oxidized_cut_copper_slab_state" = "securitycraft:reinforced_oxidized_cut_copper_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_oxidized_cut_copper_slab_state)"
fi
[ "$converted_oxidized_cut_copper_slab_id" = securitycraft:reinforced_oxidized_cut_copper_slab ] \
    || fail "the oxidized cut copper slab did not convert to the reinforced counterpart ($converted_oxidized_cut_copper_slab_id)"
[ "$converted_oxidized_cut_copper_slab_state" = "securitycraft:reinforced_oxidized_cut_copper_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_oxidized_cut_copper_slab_state)"

say "phase 148: the polished andesite slab pair copies type and waterlogged"
POLISHEDANDESITESLAB_X=$TUFFCUBE_X; POLISHEDANDESITESLAB_Y=$TUFFCUBE_Y; POLISHEDANDESITESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDANDESITESLAB_X $((POLISHEDANDESITESLAB_Y-1)) $POLISHEDANDESITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDANDESITESLAB_X $POLISHEDANDESITESLAB_Y $POLISHEDANDESITESLAB_Z minecraft:polished_andesite_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDANDESITESLAB_X-2)) $((POLISHEDANDESITESLAB_Y-1)) $POLISHEDANDESITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDANDESITESLAB_X-1)) $((POLISHEDANDESITESLAB_Y-2)) $((POLISHEDANDESITESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished andesite slab before: $(block_name "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z") / $(block_state "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")"
[ "$(block_name "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")" = minecraft:polished_andesite_slab ] \
    || fail "the game refused the vanilla polished andesite slab: $(block_state "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")"
[ "$(block_state "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")" = "minecraft:polished_andesite_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished andesite slab lost its non-default state: $(block_state "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")"
ctl tp "$((POLISHEDANDESITESLAB_X-1)).5" "$((POLISHEDANDESITESLAB_Y+1))" "$((POLISHEDANDESITESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_polished_andesite_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the polished andesite slab conversion: $screen_before_polished_andesite_slab"
[ "$screen_before_polished_andesite_slab" = playing ] \
    || fail "a menu was still open before the polished andesite slab conversion ($screen_before_polished_andesite_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished andesite slab: $reply"
ctl wait 6
converted_polished_andesite_slab_id=$(block_name "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")
converted_polished_andesite_slab_state=$(block_state "$POLISHEDANDESITESLAB_X" "$POLISHEDANDESITESLAB_Y" "$POLISHEDANDESITESLAB_Z")
echo "polished andesite slab after the reinforcer: $converted_polished_andesite_slab_id / $converted_polished_andesite_slab_state"
if [ "$SELFTEST" = polished-andesite-slab ]; then
    [ "$converted_polished_andesite_slab_state" = "securitycraft:reinforced_polished_andesite_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_andesite_slab_state)"
fi
[ "$converted_polished_andesite_slab_id" = securitycraft:reinforced_polished_andesite_slab ] \
    || fail "the polished andesite slab did not convert to the reinforced counterpart ($converted_polished_andesite_slab_id)"
[ "$converted_polished_andesite_slab_state" = "securitycraft:reinforced_polished_andesite_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_andesite_slab_state)"

say "phase 149: the polished blackstone slab pair copies type and waterlogged"
POLISHEDBLACKSTONESLAB_X=$TUFFCUBE_X; POLISHEDBLACKSTONESLAB_Y=$TUFFCUBE_Y; POLISHEDBLACKSTONESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDBLACKSTONESLAB_X $((POLISHEDBLACKSTONESLAB_Y-1)) $POLISHEDBLACKSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDBLACKSTONESLAB_X $POLISHEDBLACKSTONESLAB_Y $POLISHEDBLACKSTONESLAB_Z minecraft:polished_blackstone_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDBLACKSTONESLAB_X-2)) $((POLISHEDBLACKSTONESLAB_Y-1)) $POLISHEDBLACKSTONESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDBLACKSTONESLAB_X-1)) $((POLISHEDBLACKSTONESLAB_Y-2)) $((POLISHEDBLACKSTONESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone slab before: $(block_name "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z") / $(block_state "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")"
[ "$(block_name "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")" = minecraft:polished_blackstone_slab ] \
    || fail "the game refused the vanilla polished blackstone slab: $(block_state "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")"
[ "$(block_state "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")" = "minecraft:polished_blackstone_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished blackstone slab lost its non-default state: $(block_state "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")"
ctl tp "$((POLISHEDBLACKSTONESLAB_X-1)).5" "$((POLISHEDBLACKSTONESLAB_Y+1))" "$((POLISHEDBLACKSTONESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_polished_blackstone_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the polished blackstone slab conversion: $screen_before_polished_blackstone_slab"
[ "$screen_before_polished_blackstone_slab" = playing ] \
    || fail "a menu was still open before the polished blackstone slab conversion ($screen_before_polished_blackstone_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone slab: $reply"
ctl wait 6
converted_polished_blackstone_slab_id=$(block_name "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")
converted_polished_blackstone_slab_state=$(block_state "$POLISHEDBLACKSTONESLAB_X" "$POLISHEDBLACKSTONESLAB_Y" "$POLISHEDBLACKSTONESLAB_Z")
echo "polished blackstone slab after the reinforcer: $converted_polished_blackstone_slab_id / $converted_polished_blackstone_slab_state"
if [ "$SELFTEST" = polished-blackstone-slab ]; then
    [ "$converted_polished_blackstone_slab_state" = "securitycraft:reinforced_polished_blackstone_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_blackstone_slab_state)"
fi
[ "$converted_polished_blackstone_slab_id" = securitycraft:reinforced_polished_blackstone_slab ] \
    || fail "the polished blackstone slab did not convert to the reinforced counterpart ($converted_polished_blackstone_slab_id)"
[ "$converted_polished_blackstone_slab_state" = "securitycraft:reinforced_polished_blackstone_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_blackstone_slab_state)"

say "phase 150: the polished blackstone brick slab pair copies type and waterlogged"
POLISHEDBLACKSTONEBRICKSLAB_X=$TUFFCUBE_X; POLISHEDBLACKSTONEBRICKSLAB_Y=$TUFFCUBE_Y; POLISHEDBLACKSTONEBRICKSLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDBLACKSTONEBRICKSLAB_X $((POLISHEDBLACKSTONEBRICKSLAB_Y-1)) $POLISHEDBLACKSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDBLACKSTONEBRICKSLAB_X $POLISHEDBLACKSTONEBRICKSLAB_Y $POLISHEDBLACKSTONEBRICKSLAB_Z minecraft:polished_blackstone_brick_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDBLACKSTONEBRICKSLAB_X-2)) $((POLISHEDBLACKSTONEBRICKSLAB_Y-1)) $POLISHEDBLACKSTONEBRICKSLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDBLACKSTONEBRICKSLAB_X-1)) $((POLISHEDBLACKSTONEBRICKSLAB_Y-2)) $((POLISHEDBLACKSTONEBRICKSLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished blackstone brick slab before: $(block_name "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z") / $(block_state "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")"
[ "$(block_name "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")" = minecraft:polished_blackstone_brick_slab ] \
    || fail "the game refused the vanilla polished blackstone brick slab: $(block_state "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")"
[ "$(block_state "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")" = "minecraft:polished_blackstone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished blackstone brick slab lost its non-default state: $(block_state "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")"
ctl tp "$((POLISHEDBLACKSTONEBRICKSLAB_X-1)).5" "$((POLISHEDBLACKSTONEBRICKSLAB_Y+1))" "$((POLISHEDBLACKSTONEBRICKSLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_polished_blackstone_brick_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the polished blackstone brick slab conversion: $screen_before_polished_blackstone_brick_slab"
[ "$screen_before_polished_blackstone_brick_slab" = playing ] \
    || fail "a menu was still open before the polished blackstone brick slab conversion ($screen_before_polished_blackstone_brick_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished blackstone brick slab: $reply"
ctl wait 6
converted_polished_blackstone_brick_slab_id=$(block_name "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")
converted_polished_blackstone_brick_slab_state=$(block_state "$POLISHEDBLACKSTONEBRICKSLAB_X" "$POLISHEDBLACKSTONEBRICKSLAB_Y" "$POLISHEDBLACKSTONEBRICKSLAB_Z")
echo "polished blackstone brick slab after the reinforcer: $converted_polished_blackstone_brick_slab_id / $converted_polished_blackstone_brick_slab_state"
if [ "$SELFTEST" = polished-blackstone-brick-slab ]; then
    [ "$converted_polished_blackstone_brick_slab_state" = "securitycraft:reinforced_polished_blackstone_brick_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_blackstone_brick_slab_state)"
fi
[ "$converted_polished_blackstone_brick_slab_id" = securitycraft:reinforced_polished_blackstone_brick_slab ] \
    || fail "the polished blackstone brick slab did not convert to the reinforced counterpart ($converted_polished_blackstone_brick_slab_id)"
[ "$converted_polished_blackstone_brick_slab_state" = "securitycraft:reinforced_polished_blackstone_brick_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_blackstone_brick_slab_state)"

say "phase 151: the polished deepslate slab pair copies type and waterlogged"
POLISHEDDEEPSLATESLAB_X=$TUFFCUBE_X; POLISHEDDEEPSLATESLAB_Y=$TUFFCUBE_Y; POLISHEDDEEPSLATESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDDEEPSLATESLAB_X $((POLISHEDDEEPSLATESLAB_Y-1)) $POLISHEDDEEPSLATESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDDEEPSLATESLAB_X $POLISHEDDEEPSLATESLAB_Y $POLISHEDDEEPSLATESLAB_Z minecraft:polished_deepslate_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDDEEPSLATESLAB_X-2)) $((POLISHEDDEEPSLATESLAB_Y-1)) $POLISHEDDEEPSLATESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDDEEPSLATESLAB_X-1)) $((POLISHEDDEEPSLATESLAB_Y-2)) $((POLISHEDDEEPSLATESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished deepslate slab before: $(block_name "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z") / $(block_state "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")"
[ "$(block_name "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")" = minecraft:polished_deepslate_slab ] \
    || fail "the game refused the vanilla polished deepslate slab: $(block_state "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")"
[ "$(block_state "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")" = "minecraft:polished_deepslate_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished deepslate slab lost its non-default state: $(block_state "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")"
ctl tp "$((POLISHEDDEEPSLATESLAB_X-1)).5" "$((POLISHEDDEEPSLATESLAB_Y+1))" "$((POLISHEDDEEPSLATESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_polished_deepslate_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the polished deepslate slab conversion: $screen_before_polished_deepslate_slab"
[ "$screen_before_polished_deepslate_slab" = playing ] \
    || fail "a menu was still open before the polished deepslate slab conversion ($screen_before_polished_deepslate_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished deepslate slab: $reply"
ctl wait 6
converted_polished_deepslate_slab_id=$(block_name "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")
converted_polished_deepslate_slab_state=$(block_state "$POLISHEDDEEPSLATESLAB_X" "$POLISHEDDEEPSLATESLAB_Y" "$POLISHEDDEEPSLATESLAB_Z")
echo "polished deepslate slab after the reinforcer: $converted_polished_deepslate_slab_id / $converted_polished_deepslate_slab_state"
if [ "$SELFTEST" = polished-deepslate-slab ]; then
    [ "$converted_polished_deepslate_slab_state" = "securitycraft:reinforced_polished_deepslate_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_deepslate_slab_state)"
fi
[ "$converted_polished_deepslate_slab_id" = securitycraft:reinforced_polished_deepslate_slab ] \
    || fail "the polished deepslate slab did not convert to the reinforced counterpart ($converted_polished_deepslate_slab_id)"
[ "$converted_polished_deepslate_slab_state" = "securitycraft:reinforced_polished_deepslate_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_deepslate_slab_state)"

say "phase 152: the polished diorite slab pair copies type and waterlogged"
POLISHEDDIORITESLAB_X=$TUFFCUBE_X; POLISHEDDIORITESLAB_Y=$TUFFCUBE_Y; POLISHEDDIORITESLAB_Z=$TUFFCUBE_Z
ctl command "setblock $POLISHEDDIORITESLAB_X $((POLISHEDDIORITESLAB_Y-1)) $POLISHEDDIORITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $POLISHEDDIORITESLAB_X $POLISHEDDIORITESLAB_Y $POLISHEDDIORITESLAB_Z minecraft:polished_diorite_slab[type=top,waterlogged=true]" >/dev/null
ctl command "setblock $((POLISHEDDIORITESLAB_X-2)) $((POLISHEDDIORITESLAB_Y-1)) $POLISHEDDIORITESLAB_Z minecraft:stone" >/dev/null
ctl command "setblock $((POLISHEDDIORITESLAB_X-1)) $((POLISHEDDIORITESLAB_Y-2)) $((POLISHEDDIORITESLAB_Z+1)) minecraft:stone" >/dev/null
ctl wait 4
echo "vanilla polished diorite slab before: $(block_name "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z") / $(block_state "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")"
[ "$(block_name "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")" = minecraft:polished_diorite_slab ] \
    || fail "the game refused the vanilla polished diorite slab: $(block_state "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")"
[ "$(block_state "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")" = "minecraft:polished_diorite_slab[type=top,waterlogged=true]" ] \
    || fail "the placed vanilla polished diorite slab lost its non-default state: $(block_state "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")"
ctl tp "$((POLISHEDDIORITESLAB_X-1)).5" "$((POLISHEDDIORITESLAB_Y+1))" "$((POLISHEDDIORITESLAB_Z+1)).5" >/dev/null
ctl wait 3
ctl look-at block "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
ctl close >/dev/null 2>&1 || true
ctl wait 3
screen_before_polished_diorite_slab=$(ctl screen | jq -r '.screen // "?"')
echo "screen before the polished diorite slab conversion: $screen_before_polished_diorite_slab"
[ "$screen_before_polished_diorite_slab" = playing ] \
    || fail "a menu was still open before the polished diorite slab conversion ($screen_before_polished_diorite_slab)"
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
ctl look-at block "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 2
reply=$(ctl interact "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z" 2>&1 || true)
echo "reinforcer on the vanilla polished diorite slab: $reply"
ctl wait 6
converted_polished_diorite_slab_id=$(block_name "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")
converted_polished_diorite_slab_state=$(block_state "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z")
echo "polished diorite slab after the reinforcer: $converted_polished_diorite_slab_id / $converted_polished_diorite_slab_state"
if [ "$SELFTEST" = polished-diorite-slab ]; then
    [ "$converted_polished_diorite_slab_state" = "securitycraft:reinforced_polished_diorite_slab[type=top,waterlogged=false]" ] \
        || fail_selftest "SELFTEST: expected waterlogged NOT to be copied ($converted_polished_diorite_slab_state)"
fi
[ "$converted_polished_diorite_slab_id" = securitycraft:reinforced_polished_diorite_slab ] \
    || fail "the polished diorite slab did not convert to the reinforced counterpart ($converted_polished_diorite_slab_id)"
[ "$converted_polished_diorite_slab_state" = "securitycraft:reinforced_polished_diorite_slab[type=top,waterlogged=true]" ] \
    || fail "the copied state lost type=top,waterlogged=true ($converted_polished_diorite_slab_state)"
# A frame of the converted block from the same vantage, in this same default leg
# (owner ruling 2026-12-19): the PNG travels the e2e-shots artifact and is
# read-open against the parsed assertions before it is deleted.
ctl look-at block "$POLISHEDDIORITESLAB_X" "$POLISHEDDIORITESLAB_Y" "$POLISHEDDIORITESLAB_Z" up >/dev/null 2>&1 || true
ctl wait 6
shot="$SHOT_DIR/phase152-polished-diorite-slab.png"
ctl screenshot "$shot" >/dev/null || fail "screenshot failed: $shot"
echo "phase 152 screenshot: $shot"

echo "PASS-polished-diorite-slab: a placed vanilla minecraft:polished_diorite_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_diorite_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished deepslate slab and all earlier pairs from the earlier phases stayed green; the polished diorite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_diorite_slab to securitycraft:reinforced_polished_diorite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-diorite-slab"

echo "PASS-polished-deepslate-slab: a placed vanilla minecraft:polished_deepslate_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_deepslate_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished blackstone brick slab and all earlier pairs from the earlier phases stayed green; the polished deepslate slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_deepslate_slab to securitycraft:reinforced_polished_deepslate_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-deepslate-slab"

echo "PASS-polished-blackstone-brick-slab: a placed vanilla minecraft:polished_blackstone_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_blackstone_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished blackstone slab and all earlier pairs from the earlier phases stayed green; the polished blackstone brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_blackstone_brick_slab to securitycraft:reinforced_polished_blackstone_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-blackstone-brick-slab"

echo "PASS-polished-blackstone-slab: a placed vanilla minecraft:polished_blackstone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_blackstone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the polished andesite slab and all earlier pairs from the earlier phases stayed green; the polished blackstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_blackstone_slab to securitycraft:reinforced_polished_blackstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-blackstone-slab"

echo "PASS-polished-andesite-slab: a placed vanilla minecraft:polished_andesite_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_polished_andesite_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the oxidized cut copper slab and all earlier pairs from the earlier phases stayed green; the polished andesite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_andesite_slab to securitycraft:reinforced_polished_andesite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-andesite-slab"

echo "PASS-oxidized-cut-copper-slab: a placed vanilla minecraft:oxidized_cut_copper_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_oxidized_cut_copper_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the normal stone slab and all earlier pairs from the earlier phases stayed green; the oxidized cut copper slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:oxidized_cut_copper_slab to securitycraft:reinforced_oxidized_cut_copper_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=oxidized-cut-copper-slab"

echo "PASS-normal-stone-slab: a placed vanilla minecraft:stone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_normal_stone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the nether brick slab and all earlier pairs from the earlier phases stayed green; the normal stone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:stone_slab to securitycraft:reinforced_normal_stone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=normal-stone-slab"

echo "PASS-nether-brick-slab: a placed vanilla minecraft:nether_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_nether_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mud brick slab and all earlier pairs from the earlier phases stayed green; the nether brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:nether_brick_slab to securitycraft:reinforced_nether_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=nether-brick-slab"

echo "PASS-mud-brick-slab: a placed vanilla minecraft:mud_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_mud_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mossy stone brick slab and all earlier pairs from the earlier phases stayed green; the mud brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mud_brick_slab to securitycraft:reinforced_mud_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mud-brick-slab"

echo "PASS-mossy-stone-brick-slab: a placed vanilla minecraft:mossy_stone_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_mossy_stone_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mossy cobblestone slab and all earlier pairs from the earlier phases stayed green; the mossy stone brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mossy_stone_brick_slab to securitycraft:reinforced_mossy_stone_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mossy-stone-brick-slab"

echo "PASS-mossy-cobblestone-slab: a placed vanilla minecraft:mossy_cobblestone_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_mossy_cobblestone_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the mangrove slab and all earlier pairs from the earlier phases stayed green; the mossy cobblestone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mossy_cobblestone_slab to securitycraft:reinforced_mossy_cobblestone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mossy-cobblestone-slab"

echo "PASS-jungle-slab: a placed vanilla minecraft:jungle_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_jungle_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the granite slab and all earlier pairs from the earlier phases stayed green; the jungle slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:jungle_slab to securitycraft:reinforced_jungle_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=jungle-slab"

echo "PASS-mangrove-slab: a placed vanilla minecraft:mangrove_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_mangrove_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the jungle slab and all earlier pairs from the earlier phases stayed green; the mangrove slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mangrove_slab to securitycraft:reinforced_mangrove_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mangrove-slab"

echo "PASS-granite-slab: a placed vanilla minecraft:granite_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_granite_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the exposed cut copper slab and all earlier pairs from the earlier phases stayed green; the granite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:granite_slab to securitycraft:reinforced_granite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=granite-slab"

echo "PASS-exposed-cut-copper-slab: a placed vanilla minecraft:exposed_cut_copper_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_exposed_cut_copper_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the end stone brick slab and all earlier pairs from the earlier phases stayed green; the exposed cut copper slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:exposed_cut_copper_slab to securitycraft:reinforced_exposed_cut_copper_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=exposed-cut-copper-slab"

echo "PASS-end-stone-brick-slab: a placed vanilla minecraft:end_stone_brick_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_end_stone_brick_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the diorite slab and all earlier pairs from the earlier phases stayed green; the end stone brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:end_stone_brick_slab to securitycraft:reinforced_end_stone_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=end-stone-brick-slab"

echo "PASS-diorite-slab: a placed vanilla minecraft:diorite_slab[type=top,waterlogged=true] converted to securitycraft:reinforced_diorite_slab with type=top and waterlogged=true both copied (read from parsed ctl block), called by the owner via gameplay interact after closing any menu (not the op-gated harness commands of phase 56, which stay green in the same leg); the deepslate tile slab and all earlier pairs from the earlier phases stayed green; the diorite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:diorite_slab to securitycraft:reinforced_diorite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=diorite-slab"

echo "PASS-universal: the carried remover converted a placed reinforced iron block to minecraft:iron_block while its owner and code survived, the reinforcer converted it back with the same state, and a plain vanilla stone under the same tool stayed minecraft:stone"

echo "PASS-keypad-door: the passcode door saved its owner and code, a wrong code left both halves open=false, the owner's right code flipped both halves to open=true, and its scheduled tick closed them both; a vanilla iron door beside it opened on redstone with no code"

echo "PASS-smoker: the passcode smoker saved its owner and code, a wrong code left no menu and no slots, the right code opened its three-slot block-backed menu, raw iron did not cook while beef smoked into one cooked_beef with the input consumed and lit=true, and the code and output survived a relaunch; an unprotected vanilla smoker opened with no code"

echo "PASS-furnace: the passcode furnace saved its owner and code, a wrong code left no menu and no slots, the right code opened its three-slot block-backed menu, raw iron and coal cooked into one iron ingot with the input consumed and lit=true, and the code and output survived a relaunch; an unprotected vanilla furnace opened with no code"

echo "PASS: the key panel placed a keypad and the reinforced door item placed both halves; a fresh keypad set a code without opening anything (a three-digit code refused); a wrong code left the reinforced door closed; a reopened screen started empty and five wrong codes did NOT rate-limit a correct one without the smart module; the right code then powered the keypad and opened the door beside it; the door closed when the signal ran out; a second keypad with the same code but no door powered on and opened nothing; an empty submit stored nothing; and a hand click cannot open the reinforced door; the harming module recipe crafted from seven iron, paper and an arrow and consumed them; the placer became the keypad's owner, the owner installed the module, a wrong code took two hearts and a right code none, and the module dropped when the keypad broke — and survived a level-side /setblock removal as a dropped item; a keypad without the module did not hurt a wrong code; and only the owner may set a keypad's first code — a stranger's click opened no set screen, a set screen that outlived an owner change stored nothing, the owner set it, and a stranger's /securitycraft code was refused; the allowlist module crafted from seven iron and two paper was installed on a coded keypad and an allowed click with nothing typed powered it and opened its door without a code screen, while swapping the player for a stranger restored the code screen and left the door closed; the denylist module crafted from seven iron, paper and an ink sac was installed on a coded keypad and a listed player's click opened nothing, powered nothing and left the door closed, while swapping the list to a stranger restored the code screen with the door still closed; the smart module crafted from seven iron, paper and an ender pearl was installed on a second coded keypad and five wrong codes then made the right one read status=6 with the keypad unpowered and the door closed, while the same five wrong codes on a keypad without the module still opened it; the disguise module crafted from seven iron, paper and a painting was installed on a fresh keypad and an --offscreen screenshot of that very keypad changed from its own texture to the fixed green tint (a parsed pixel difference, inverted by SELFTEST=disguise); and after quitting and relaunching the same world the code stored before the restart still opens the keypad and a wrong code is still refused; the passcode barrel saved its owner and code, a wrong code left it closed with no container slots (inverted by SELFTEST=container), the right code opened its 27 vanilla slots, eight ingots deposited there and survived a restart, an unknown id was refused, and an unprotected vanilla barrel opened without any code; the passcode furnace cooked raw iron and coal into one iron ingot while an unprotected vanilla furnace opened with no code; the passcode smoker cooked beef into one cooked_beef with its code while raw iron did not cook and an unprotected vanilla smoker opened with no code; the wider reinforced family converted a rotated vanilla oak_log[axis=x] into securitycraft:reinforced_oak_log with axis copied, inverted by SELFTEST=oak-log; the reinforced-oak-fence-gate pair copied facing, in_wall, open and powered from an open vanilla gate into securitycraft:reinforced_oak_fence_gate, inverted by SELFTEST=oak-fence-gate; and the reinforcer harness commands rinfo/rmenu/ropen/rput/rtake are operator-only — a level-0 LAN guest was refused all five with no readout, no menu and nothing conjured, while the owner's op path still answered (inverted by SELFTEST=commandauthz); the polished tuff cube pair converted a placed vanilla minecraft:polished_tuff to securitycraft:reinforced_polished_tuff via the owner's gameplay interact, inverted by SELFTEST=polished-tuff-cube; the chiseled tuff cube pair converted a placed vanilla minecraft:chiseled_tuff to securitycraft:reinforced_chiseled_tuff via the owner's gameplay interact, inverted by SELFTEST=chiseled-tuff-cube; the chiseled tuff bricks cube pair converted a placed vanilla minecraft:chiseled_tuff_bricks to securitycraft:reinforced_chiseled_tuff_bricks via the owner's gameplay interact, inverted by SELFTEST=chiseled-tuff-bricks-cube; the polished tuff slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:polished_tuff_slab to securitycraft:reinforced_polished_tuff_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-tuff-slab; the polished tuff stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_tuff_stairs to securitycraft:reinforced_polished_tuff_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-tuff-stairs; the tuff brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:tuff_brick_slab to securitycraft:reinforced_tuff_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=tuff-brick-slab; the tuff brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:tuff_brick_stairs to securitycraft:reinforced_tuff_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=tuff-brick-stairs; the tuff bricks cube pair converted a placed vanilla minecraft:tuff_bricks to securitycraft:reinforced_tuff_bricks via the owner's gameplay interact after closing any menu, inverted by SELFTEST=tuff-bricks-cube; the tuff slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:tuff_slab to securitycraft:reinforced_tuff_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=tuff-slab; the tuff stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:tuff_stairs to securitycraft:reinforced_tuff_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=tuff-stairs; the acacia stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:acacia_stairs to securitycraft:reinforced_acacia_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=acacia-stairs; the andesite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:andesite_stairs to securitycraft:reinforced_andesite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=andesite-stairs; the bamboo mosaic stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:bamboo_mosaic_stairs to securitycraft:reinforced_bamboo_mosaic_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=bamboo-mosaic-stairs; the bamboo stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:bamboo_stairs to securitycraft:reinforced_bamboo_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=bamboo-stairs; the birch stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:birch_stairs to securitycraft:reinforced_birch_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=birch-stairs; the blackstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:blackstone_stairs to securitycraft:reinforced_blackstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=blackstone-stairs; the brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:brick_stairs to securitycraft:reinforced_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=brick-stairs; the cherry stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:cherry_stairs to securitycraft:reinforced_cherry_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cherry-stairs; the cobbled deepslate stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:cobbled_deepslate_stairs to securitycraft:reinforced_cobbled_deepslate_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cobbled-deepslate-stairs; the cobblestone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:cobblestone_stairs to securitycraft:reinforced_cobblestone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cobblestone-stairs; the crimson stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:crimson_stairs to securitycraft:reinforced_crimson_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=crimson-stairs; the crystal quartz stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed counterpart securitycraft:crystal_quartz_stairs to securitycraft:reinforced_crystal_quartz_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=crystal-quartz-stairs; the cut copper stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:cut_copper_stairs to securitycraft:reinforced_cut_copper_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-copper-stairs; the dark oak stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:dark_oak_stairs to securitycraft:reinforced_dark_oak_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-oak-stairs; the dark prismarine stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:dark_prismarine_stairs to securitycraft:reinforced_dark_prismarine_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-prismarine-stairs; the deepslate brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:deepslate_brick_stairs to securitycraft:reinforced_deepslate_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-brick-stairs; the deepslate tile stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:deepslate_tile_stairs to securitycraft:reinforced_deepslate_tile_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-tile-stairs; the diorite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:diorite_stairs to securitycraft:reinforced_diorite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=diorite-stairs; the end stone brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:end_stone_brick_stairs to securitycraft:reinforced_end_stone_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=end-stone-brick-stairs; the exposed cut copper stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:exposed_cut_copper_stairs to securitycraft:reinforced_exposed_cut_copper_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=exposed-cut-copper-stairs; the granite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:granite_stairs to securitycraft:reinforced_granite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=granite-stairs; the jungle stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:jungle_stairs to securitycraft:reinforced_jungle_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=jungle-stairs; the mangrove stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:mangrove_stairs to securitycraft:reinforced_mangrove_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mangrove-stairs; the mossy cobblestone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:mossy_cobblestone_stairs to securitycraft:reinforced_mossy_cobblestone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mossy-cobblestone-stairs; the mossy stone brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:mossy_stone_brick_stairs to securitycraft:reinforced_mossy_stone_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mossy-stone-brick-stairs; the mud brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:mud_brick_stairs to securitycraft:reinforced_mud_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mud-brick-stairs; the nether brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:nether_brick_stairs to securitycraft:reinforced_nether_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=nether-brick-stairs; the oxidized cut copper stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:oxidized_cut_copper_stairs to securitycraft:reinforced_oxidized_cut_copper_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=oxidized-cut-copper-stairs; the polished andesite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_andesite_stairs to securitycraft:reinforced_polished_andesite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-andesite-stairs; the polished blackstone brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_blackstone_brick_stairs to securitycraft:reinforced_polished_blackstone_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-blackstone-brick-stairs; the polished blackstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_blackstone_stairs to securitycraft:reinforced_polished_blackstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-blackstone-stairs; the polished deepslate stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_deepslate_stairs to securitycraft:reinforced_polished_deepslate_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-deepslate-stairs; the polished diorite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_diorite_stairs to securitycraft:reinforced_polished_diorite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-diorite-stairs; the polished granite stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:polished_granite_stairs to securitycraft:reinforced_polished_granite_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=polished-granite-stairs; the prismarine brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:prismarine_brick_stairs to securitycraft:reinforced_prismarine_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=prismarine-brick-stairs; the prismarine stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:prismarine_stairs to securitycraft:reinforced_prismarine_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=prismarine-stairs; the purpur stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:purpur_stairs to securitycraft:reinforced_purpur_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=purpur-stairs; the quartz stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:quartz_stairs to securitycraft:reinforced_quartz_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=quartz-stairs; the red nether brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:red_nether_brick_stairs to securitycraft:reinforced_red_nether_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=red-nether-brick-stairs; the red sandstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:red_sandstone_stairs to securitycraft:reinforced_red_sandstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=red-sandstone-stairs; the sandstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:sandstone_stairs to securitycraft:reinforced_sandstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=sandstone-stairs; the smooth crystal quartz stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed securitycraft:smooth_crystal_quartz_stairs to securitycraft:reinforced_smooth_crystal_quartz_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=smooth-crystal-quartz-stairs; the smooth quartz stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:smooth_quartz_stairs to securitycraft:reinforced_smooth_quartz_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=smooth-quartz-stairs; the smooth red sandstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:smooth_red_sandstone_stairs to securitycraft:reinforced_smooth_red_sandstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=smooth-red-sandstone-stairs; the smooth sandstone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:smooth_sandstone_stairs to securitycraft:reinforced_smooth_sandstone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=smooth-sandstone-stairs; the spruce stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:spruce_stairs to securitycraft:reinforced_spruce_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=spruce-stairs; the stone brick stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:stone_brick_stairs to securitycraft:reinforced_stone_brick_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=stone-brick-stairs; the stone stairs pair copied facing=east, half=top, shape=inner_left and waterlogged=true from a placed vanilla minecraft:stone_stairs to securitycraft:reinforced_stone_stairs via the owner's gameplay interact after closing any menu, inverted by SELFTEST=stone-stairs; the crystal quartz slab pair copied type=top and waterlogged=true from a placed securitycraft:crystal_quartz_slab to securitycraft:reinforced_crystal_quartz_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=crystal-quartz-slab; the cut copper slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_copper_slab to securitycraft:reinforced_cut_copper_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-copper-slab; the cut red sandstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_red_sandstone_slab to securitycraft:reinforced_cut_red_sandstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-red-sandstone-slab; the cut sandstone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:cut_sandstone_slab to securitycraft:reinforced_cut_sandstone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=cut-sandstone-slab; the dark oak slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:dark_oak_slab to securitycraft:reinforced_dark_oak_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-oak-slab; the dark prismarine slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:dark_prismarine_slab to securitycraft:reinforced_dark_prismarine_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=dark-prismarine-slab; the deepslate brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:deepslate_brick_slab to securitycraft:reinforced_deepslate_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-brick-slab; the deepslate tile slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:deepslate_tile_slab to securitycraft:reinforced_deepslate_tile_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=deepslate-tile-slab; the diorite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:diorite_slab to securitycraft:reinforced_diorite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=diorite-slab; the end stone brick slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:end_stone_brick_slab to securitycraft:reinforced_end_stone_brick_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=end-stone-brick-slab; the exposed cut copper slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:exposed_cut_copper_slab to securitycraft:reinforced_exposed_cut_copper_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=exposed-cut-copper-slab; the granite slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:granite_slab to securitycraft:reinforced_granite_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=granite-slab; the jungle slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:jungle_slab to securitycraft:reinforced_jungle_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=jungle-slab; the mangrove slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mangrove_slab to securitycraft:reinforced_mangrove_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mangrove-slab; the mossy cobblestone slab pair copied type=top and waterlogged=true from a placed vanilla minecraft:mossy_cobblestone_slab to securitycraft:reinforced_mossy_cobblestone_slab via the owner's gameplay interact after closing any menu, inverted by SELFTEST=mossy-cobblestone-slab"
# The cleanup trap prints the run's exit status as the last line.
