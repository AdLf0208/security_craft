#!/usr/bin/env bash
# Temporary in-game diagnostic: which step of the conversion hook bails.
set -uo pipefail
CTL=${CTL:?}; GAME=${GAME:?}; RES=${RES:?}
SOCK=${SOCK:-/tmp/opencode/securitycraft-fence-probe.sock}
SCRATCH=$(mktemp -d "${E2E_TMP:-/tmp/opencode}"/securitycraft-fence-probe.XXXXXX)
export HORIZON_HOME=$SCRATCH/game HORIZON_LAUNCHER_HOME=$SCRATCH/launcher
export XDG_DATA_HOME=$SCRATCH/data XDG_CONFIG_HOME=$SCRATCH/config HORIZON_NO_AUDIO=1
ctl() { "$CTL" --socket "$SOCK" "$@"; }
cleanup() { ctl quit >/dev/null 2>&1 || true; sleep 1; rm -rf "$SCRATCH"; echo "EXIT:$?"; }
trap cleanup EXIT
rm -f "$SOCK"
"$CTL" --socket "$SOCK" launch --game "$GAME" --world fenceprobe --seed 20261105 \
    --creative --offscreen --wait --game-dir "$SCRATCH/game" --resources "$RES" || exit 1
ctl wait-ready 180
ctl give securitycraft:universal_block_reinforcer_lvl1 1 >/dev/null
ctl wait 2
ctl select securitycraft:universal_block_reinforcer_lvl1 >/dev/null
px=10; py=101; pz=10
ctl command "setblock $px $((py-1)) $pz minecraft:stone" >/dev/null
ctl command "setblock $px $py $pz minecraft:oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]" >/dev/null
ctl wait 2
ctl tp "$((px+1)).5" "$((py+1))" "$((pz+1)).5" >/dev/null
ctl wait 2
echo "interact: $(ctl interact $px $py $pz 2>&1)"
ctl wait 3
echo "after: $(ctl block $px $py $pz | jq -c '{block,state}')"
echo "diagnostics: $(ctl messages 8 | jq -r '.chat[]' | grep 'SC-DIAG' | tr '\n' '|')"
