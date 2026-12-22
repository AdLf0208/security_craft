// Game-side glue for the SecurityCraft slice: the keypad's block-entity payload,
// the screen's key rectangles, its drawn panel, the redstone it gives, and the
// harness commands.
//
// The rules live in `crate::runtime`, which knows nothing about the game; this
// module only reads the game, calls the rules and writes the answer back.
//
// What a keypad saves is its `code` (a salted digest), `salt`, `mode`, `status`
// and `signal`. The digits a player has typed but not submitted are **never**
// written there: they live in memory only (`TYPED`), because the compound is
// saved to disk and a passcode must not be recoverable from a save. A key
// written by the retired `.hnmod` build (`entry`) is scrubbed, never read.
//
// A correct code sets the block's `powered` state for `DEFAULT_SIGNAL_TICKS`;
// the `block_signal` hook answers 15 while it is set, which is the whole
// "link": a reinforced door beside the keypad is a vanilla iron door whose own
// neighbour update reads that signal, exactly as upstream's
// `BlockUtils.hasActiveSCBlockNextTo` reads a powered keypad or a 15 signal
// beside the door. The reinforced door itself has no code: it is the carried
// `minecraft:iron_door` template with the jar's textures and loot.

use std::collections::BTreeMap;
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};

use mod_api::{
    BlockChangedEvent, BlockEntitySubmitEvent, BlockEntityTickEvent, BlockEntityUpdateTagEvent,
    BlockUpdateFlags, ClientHost, Compound, DrawContext, Host, HostSide, HostTransaction,
    Identifier, InteractionResult, ItemKey, ItemPlace, ItemResource, ItemStack, LevelHost,
    LevelRef, LevelTickPostEvent, MenuButtonEvent, MenuClickedEvent, MenuReplace, ModContainer,
    OnBlockPlacedByEvent, RandomSource, RecipeInput, RecipeMatch, Screen, ScreenClickEvent,
    ScreenDrawEvent, ServerHost, StateForPlacementEvent, Tag, Text, UseItemEvent, UseOnEvent,
};

use crate::runtime::{
    Action, Button, CookKind, DEFAULT_SIGNAL_TICKS, Entry, FURNACE_FUEL, FURNACE_INPUT,
    FURNACE_OUTPUT, FURNACE_SLOTS, FurnaceState, FurnaceTick, ListData, Mode, Throttle,
    TrapdoorChange, after_submit, button, container_access, converted_state, cooldown_allows,
    cooldown_failed, disguise_tint, door_access, door_halves, door_tick, facing_from_yaw,
    furnace_access, furnace_tick, hash_code, is_allowed, is_denied, may_convert, may_install,
    may_set_code, menu_result_count, menu_take, new_salt, tick_signal, trapdoor_access,
    trapdoor_tick, valid_code, wrong_code_damage,
};

/// The keypad block; its item (`securitycraft:keypad_item`) places it.
pub(crate) const KEYPAD: &str = "securitycraft:keypad";
/// The key panel item: the item part that records the keypad's owner.
pub(crate) const KEYPAD_ITEM: &str = "securitycraft:keypad_item";
/// The passcode barrel: the jar's `keypad_barrel`, carried as a `minecraft:barrel`
/// template with a 27-slot container and a saved code.
pub(crate) const CONTAINER: &str = "securitycraft:keypad_barrel";
/// The block entity type of the passcode barrel.
pub(crate) const CONTAINER_ENTITY: &str = "keypad_barrel";
/// The passcode furnace (`securitycraft:keypad_furnace`), carried as a `minecraft:furnace`
/// template with a three-slot input/fuel/output container and the matched smelting recipe.
pub(crate) const FURNACE: &str = "securitycraft:keypad_furnace";
/// The block entity type of the passcode furnace.
pub(crate) const FURNACE_ENTITY: &str = "keypad_furnace";
/// The furnace's three-slot content menu.
pub(crate) const FURNACE_MENU: &str = "securitycraft:keypad_furnace";
/// The passcode smoker (`securitycraft:keypad_smoker`), carried as a `minecraft:smoker`
/// template with the same three slots but the game's `minecraft:smoking` recipe table.
pub(crate) const SMOKER: &str = "securitycraft:keypad_smoker";
/// The block entity type of the passcode smoker.
pub(crate) const SMOKER_ENTITY: &str = "keypad_smoker";
/// The smoker's three-slot content menu.
pub(crate) const SMOKER_MENU: &str = "securitycraft:keypad_smoker";
/// The passcode trapdoor (`securitycraft:keypad_trapdoor`), carried as a
/// `minecraft:iron_trapdoor` template with a saved owner/code and an `open` flip.
pub(crate) const TRAPDOOR: &str = "securitycraft:keypad_trapdoor";
/// The block entity type of the passcode trapdoor.
pub(crate) const TRAPDOOR_ENTITY: &str = "keypad_trapdoor";
/// The passcode door (`securitycraft:keypad_door`), carried as a
/// `minecraft:iron_door` template with a saved owner/code and a two-half `open` flip.
pub(crate) const KEYPAD_DOOR: &str = "securitycraft:keypad_door";
/// The block entity type of the passcode door.
pub(crate) const KEYPAD_DOOR_ENTITY: &str = "keypad_door";
/// The vanilla 9×3 menu the barrel's 27 slots open, so hoppers, comparators,
/// shift-clicks and a relaunch use the game's own container paths.
pub(crate) const CONTAINER_MENU: &str = "securitycraft:keypad_barrel";
/// A vanilla barrel holds 27 items.
const CONTAINER_SLOTS: usize = 27;
/// The reinforced door block, whose item is the block's own (the double-high
/// placement of `minecraft:iron_door`).
pub(crate) const DOOR: &str = "securitycraft:iron_door_reinforced";
/// The keypad's menu type (`data/securitycraft/horizon/menu/keypad.json`): one
/// hidden slot and six data slots.
pub(crate) const KEYPAD_MENU: &str = "securitycraft:keypad";
/// The panel the keypad screen draws, and where the player's inventory starts.
pub(crate) const SCREEN_WIDTH: f32 = 176.0;
pub(crate) const SCREEN_HEIGHT: f32 = 226.0;
pub(crate) const INVENTORY_Y: f32 = 140.0;

/// The saved keys, named after the mod's own fields.
const KEY_CODE: &str = "code";
const KEY_SALT: &str = "salt";
const KEY_MODE: &str = "mode";
/// The key the retired build stored the typed digits under. Nothing writes it
/// any more; a loaded keypad that still carries one has it scrubbed on its
/// first tick.
const KEY_ENTRY: &str = "entry";
const KEY_STATUS: &str = "status";
const KEY_SIGNAL: &str = "signal";
/// The passcode barrel's one-shot permission to open: set by a correct code,
/// spent by the right-click that opens the container's menu. It is saved so a
/// code entered just before a relaunch still opens the barrel, but never holds
/// the digits themselves.
const KEY_OPEN: &str = "open";
/// The UUID (32 lowercase hex digits, no dashes) of the player who placed the keypad.
const KEY_OWNER: &str = "owner";
/// The module ids installed in the keypad, as a list of strings.
const KEY_MODULES: &str = "modules";
/// The players on the allowlist module, as 32-hex UUIDs (a harness spelling of
/// upstream's case-insensitive player names — see the deviation in `notes.md`).
const KEY_ALLOWLIST: &str = "allowlist";
/// The players on the denylist module, as 32-hex UUIDs (same harness spelling).
const KEY_DENYLIST: &str = "denylist";
/// The other half of a double-high passcode door, saved as `x,y,z` when a right
/// code opens it so the scheduled tick can close both halves without a level
/// lookup (`block_entity_tick` has no read-only level in its event).
const KEY_OTHER_HALF: &str = "other_half";

/// The harming module's item id.
pub(crate) const HARMING_MODULE: &str = "securitycraft:harming_module";
/// The allowlist module's item id. Upstream's jar registers this item as
/// `whitelist_module` (`ModuleType.ALLOWLIST`); the port uses the module's current
/// name, recorded as a deviation in `notes.md`.
pub(crate) const ALLOWLIST_MODULE: &str = "securitycraft:allowlist_module";
/// The denylist module's item id. Upstream's jar registers this item as
/// `blacklist_module` (`ModuleType.DENYLIST`); the port uses the module's current
/// name, as it did for the allowlist (recorded as a deviation in `notes.md`).
pub(crate) const DENYLIST_MODULE: &str = "securitycraft:denylist_module";
/// The smart module's item id, as the jar registers it (`smart_module`). Upstream's
/// `IPasscodeProtected.onIncorrectPasscodeEntered` starts the keypad's cooldown only
/// when this module is installed.
pub(crate) const SMART_MODULE: &str = "securitycraft:smart_module";
/// The disguise module's item id. The jar registers it as `disguise_module`; the artefact's id wins.
pub(crate) const DISGUISE_MODULE: &str = crate::runtime::DISGUISE_MODULE;
/// The damage type a wrong code uses (`data/securitycraft/damage_type/incorrect_passcode.json`),
/// upstream's `CustomDamageSources.INCORRECT_PASSCODE`.
pub(crate) const INCORRECT_PASSCODE: &str = "securitycraft:incorrect_passcode";

/// The resolved item identities of the modules a removed keypad drops. A `LevelHost`
/// cannot resolve an id, so the keys are stored once at registration instead.
struct ModuleItems {
    harming: ItemKey,
    allowlist: ItemKey,
    denylist: ItemKey,
    smart: ItemKey,
    disguise: ItemKey,
}

static MODULE_ITEMS: OnceLock<ModuleItems> = OnceLock::new();

/// Store all five module keys at registration.
pub(crate) fn set_module_items(
    harming: ItemKey,
    allowlist: ItemKey,
    denylist: ItemKey,
    smart: ItemKey,
    disguise: ItemKey,
) {
    let _ = MODULE_ITEMS.set(ModuleItems {
        harming,
        allowlist,
        denylist,
        smart,
        disguise,
    });
}

fn module_item(module: &str) -> Option<ItemKey> {
    let items = MODULE_ITEMS.get()?;
    match module {
        HARMING_MODULE => Some(items.harming),
        ALLOWLIST_MODULE => Some(items.allowlist),
        DENYLIST_MODULE => Some(items.denylist),
        SMART_MODULE => Some(items.smart),
        DISGUISE_MODULE => Some(items.disguise),
        _ => None,
    }
}

/// The block property the keypad's redstone and its "powered" look read.
const POWERED: &str = "powered";

/// What the screen shows after the last key press (`status`).
const STATUS_NONE: i32 = 0;
const STATUS_WRONG: i32 = 1;
const STATUS_SET: i32 = 2;
const STATUS_OPENED: i32 = 3;
const STATUS_EMPTY: i32 = 4;
/// The screen's "too short / locked out" answers.
const STATUS_TOO_SHORT: i32 = 5;
const STATUS_LOCKED: i32 = 6;
/// The screen's "not your keypad" answer. A stranger's set screen never opens
/// (`may_set_code`), so this status is read from `/securitycraft info`, not drawn.
const STATUS_NOT_OWNER: i32 = 7;
/// A denied click's status in `/securitycraft info`. Upstream sends a deny chat
/// message; the drawn panel has one failure line, so the refusal is read here.
const STATUS_DENIED: i32 = 8;

/// The screen's button grid: 1-9, then backspace, 0 and submit. The same
/// rectangles are hit-tested by `screen_click` and drawn by `screen_draw`, both
/// relative to the panel's top left.
const GRID_X: f32 = 52.0;
const GRID_Y: f32 = 46.0;
const BUTTON_W: f32 = 20.0;
const BUTTON_H: f32 = 18.0;
const GAP_X: f32 = 26.0;
const GAP_Y: f32 = 22.0;

/// The rectangle of key `id` relative to the panel's top left, `None` for an id
/// the screen has no key for.
pub(crate) fn key_rect(id: i32) -> Option<[f32; 4]> {
    let (row, column) = match id {
        1..=9 => {
            let index = u32::try_from(id).ok()? - 1;
            (
                f32::from(i16::try_from(index / 3).ok()?),
                f32::from(i16::try_from(index % 3).ok()?),
            )
        }
        // The bottom row: backspace, 0, submit.
        10 => (3.0, 0.0),
        0 => (3.0, 1.0),
        11 => (3.0, 2.0),
        _ => return None,
    };
    Some([
        GRID_X + column * GAP_X,
        GRID_Y + row * GAP_Y,
        BUTTON_W,
        BUTTON_H,
    ])
}

// --- saved data -----------------------------------------------------------
//
// A compound's key type is UTF-16 and the API does not export it, so a key is
// taken from `Tag::String`'s own payload: the same conversion a mod's NBT
// string uses, with no name needed.

fn key_tag(name: &str) -> Tag {
    Tag::String(name.into())
}

fn tag<'a>(nbt: &'a Compound, name: &str) -> Option<&'a Tag> {
    let Tag::String(utf16) = key_tag(name) else {
        return None;
    };
    nbt.get(&utf16)
}

fn put(nbt: &mut Compound, name: &str, value: Tag) {
    if let Tag::String(utf16) = key_tag(name) {
        nbt.insert(utf16, value);
    }
}

fn drop_key(nbt: &mut Compound, name: &str) {
    if let Tag::String(utf16) = key_tag(name) {
        nbt.remove(&utf16);
    }
}

fn int(nbt: &Compound, name: &str) -> i32 {
    match tag(nbt, name) {
        Some(Tag::Int(value)) => *value,
        _ => 0,
    }
}

fn set_int(nbt: &mut Compound, name: &str, value: i32) {
    put(nbt, name, Tag::Int(value));
}

fn string(nbt: &Compound, name: &str) -> Option<String> {
    match tag(nbt, name) {
        Some(Tag::String(value)) => Some(value.to_string_lossy()),
        _ => None,
    }
}

fn set_string(nbt: &mut Compound, name: &str, value: &str) {
    put(nbt, name, Tag::String(value.into()));
}

fn has(nbt: &Compound, name: &str) -> bool {
    tag(nbt, name).is_some()
}

/// The owner a keypad saved, `None` for an unowned one (an old save, or a
/// dispenser place). The UUID is 32 lowercase hex digits, the same spelling
/// `format!("{uuid:032x}")` writes.
fn owner_of(nbt: &Compound) -> Option<u128> {
    let hex = string(nbt, KEY_OWNER)?;
    if hex.len() != 32 {
        return None;
    }
    u128::from_str_radix(&hex, 16).ok()
}

/// The modules a keypad saved, in install order.
fn modules(nbt: &Compound) -> Vec<String> {
    match tag(nbt, KEY_MODULES) {
        Some(Tag::List(values)) => values
            .iter()
            .filter_map(|value| match value {
                Tag::String(text) => Some(text.to_string_lossy()),
                _ => None,
            })
            .collect(),
        _ => Vec::new(),
    }
}

/// Whether `module` is installed. Upstream's `IModuleInventory.hasModule`.
fn has_module(nbt: &Compound, module: &str) -> bool {
    modules(nbt).iter().any(|installed| installed == module)
}

/// Installs `module`, once: upstream's `insertModule` refuses a second module of
/// a type the block already has.
fn add_module(nbt: &mut Compound, module: &str) {
    let mut installed = modules(nbt);
    if !installed.iter().any(|existing| existing == module) {
        installed.push(module.to_owned());
    }
    put(
        nbt,
        KEY_MODULES,
        Tag::List(
            installed
                .into_iter()
                .map(|id| Tag::String(id.as_str().into()))
                .collect(),
        ),
    );
}

/// The players on the allowlist module, in insertion order.
fn allowlist(nbt: &Compound) -> Vec<String> {
    match tag(nbt, KEY_ALLOWLIST) {
        Some(Tag::List(values)) => values
            .iter()
            .filter_map(|value| match value {
                Tag::String(text) => Some(text.to_string_lossy()),
                _ => None,
            })
            .collect(),
        _ => Vec::new(),
    }
}

fn set_allowlist(nbt: &mut Compound, players: &[String]) {
    put(
        nbt,
        KEY_ALLOWLIST,
        Tag::List(
            players
                .iter()
                .map(|player| Tag::String(player.as_str().into()))
                .collect(),
        ),
    );
}

/// The pure rules' view of the saved allowlist (bounded, case-insensitive).
fn allow_data(nbt: &Compound) -> ListData {
    allowlist(nbt)
        .into_iter()
        .fold(ListData::new(), |data, player| data.with_player(&player))
}

/// The players on the denylist module, in insertion order.
fn denylist(nbt: &Compound) -> Vec<String> {
    match tag(nbt, KEY_DENYLIST) {
        Some(Tag::List(values)) => values
            .iter()
            .filter_map(|value| match value {
                Tag::String(text) => Some(text.to_string_lossy()),
                _ => None,
            })
            .collect(),
        _ => Vec::new(),
    }
}

fn set_denylist(nbt: &mut Compound, players: &[String]) {
    put(
        nbt,
        KEY_DENYLIST,
        Tag::List(
            players
                .iter()
                .map(|player| Tag::String(player.as_str().into()))
                .collect(),
        ),
    );
}

/// The pure rules' view of the saved denylist (bounded, case-insensitive).
fn deny_data(nbt: &Compound) -> ListData {
    denylist(nbt)
        .into_iter()
        .fold(ListData::new(), |data, player| data.with_player(&player))
}

// --- the world ------------------------------------------------------------

/// The authoritative level the server acts in now: the one a block entity's
/// tick belongs to (a parked level's block entities are not ticked, and a
/// client of a server ticks no level).
pub(crate) fn in_place_level(host: &mut dyn ServerHost) -> Option<LevelRef> {
    host.levels()
        .list_levels()
        .into_iter()
        .find(|level| level.in_place(host))
}

/// The block name at `pos`, empty when the level has nothing there.
fn block_at(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> String {
    level
        .block(host, pos)
        .map(|block| block.id(host))
        .unwrap_or_default()
}

/// The `powered` state of the block at `pos`.
fn powered_at(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> bool {
    level.block_property(host, pos, POWERED).as_deref() == Some("true")
}

/// The block a state belongs to is the keypad (`BlockState.is`).
fn is_keypad(level: &dyn LevelHost, state: mod_api::BlockState) -> bool {
    level.state_block(state) == Some(KEYPAD)
}

/// Whether a keypad state is `powered=true`, read from the state's own
/// serialised form: a `&dyn LevelHost` has no metadata table to ask a property
/// of (see the gap in `notes.md`).
fn state_powered(level: &dyn LevelHost, state: mod_api::BlockState) -> bool {
    level
        .state_string(state)
        .is_some_and(|text| text.contains("powered=true"))
}

// --- the block entity -----------------------------------------------------

/// A keypad block entity starts empty (`EntityBlock.newBlockEntity`).
pub(crate) fn on_block_entity() -> Option<Compound> {
    Some(Compound::new())
}

/// What clients get of the keypad for the disguise render: only the installed module ids.
/// The rest of the saved compound — the salted digest above all — stays on the server.
pub(crate) fn update_tag(event: &mut BlockEntityUpdateTagEvent<'_>) -> Option<Compound> {
    let installed = modules(&event.entity.nbt);
    if installed.is_empty() {
        return None;
    }
    let mut out = Compound::new();
    put(
        &mut out,
        KEY_MODULES,
        Tag::List(
            installed
                .into_iter()
                .map(|id| Tag::String(id.as_str().into()))
                .collect(),
        ),
    );
    Some(out)
}

/// Draw a disguised keypad as its fixed tinted block. The keypad's own model still meshes
/// underneath; a block entity's geometry is drawn after terrain, so the expanded cube covers it.
pub(crate) fn submit(host: &dyn ClientHost, event: &mut BlockEntitySubmitEvent<'_>) {
    if disguise_tint(&modules(&event.entity.nbt)).is_none() {
        return;
    }
    // This engine build does not multiply a colour into a cube's faces from its `tint`
    // argument (measured: a white sprite tinted green rendered grey). Drawing a real
    // lime-concrete block by key is the robust path: its own texels are green. The pure rule
    // above still gates the render on the installed module.
    let Some(block) = host.block_key("minecraft:lime_concrete") else {
        return;
    };
    let _ = event.draw.block(block, &[]);
}

/// The keypad item placed its block: the placer becomes the keypad's owner.
///
/// Upstream's `Block.setPlacedBy` gives an `IOwnable` block its owner, and the owner is
/// who may install modules (`ModuleItem.useOn`) and open a fresh keypad's set screen.
/// A dispenser place has no placer and leaves the keypad unowned.
pub(crate) fn on_block_placed_by(host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
    let Some(placer) = event.placer else {
        return;
    };
    let Some(level) = in_place_level(host) else {
        return;
    };
    let Some(entity) = host.block_entity(level, event.pos) else {
        return;
    };
    let Some(mut data) = entity.data(&*host) else {
        return;
    };
    set_string(&mut data, KEY_OWNER, &format!("{:032x}", placer.uuid()));
    let _ = entity.replace_data(host, data);
    // A fresh block owns this position: no earlier keypad's modules are dropped
    // if this one is removed before its first tick.
    if let Some(dimension) = level.dimension().id(&*host) {
        forget_modules(&dimension, event.pos);
    }
}

/// A keypad block entity ticks: the signal countdown and the menu's data slots
/// (`EntityBlock.getTicker`).
pub(crate) fn on_ticks(event: &mut mod_api::BlockEntityTicksEvent<'_>) {
    event.ticks = true;
}

/// The data slots the screen reads: mode, typed length, status, code-set flag,
/// powered flag and the signal left.
fn data_slots(
    host: &dyn Host,
    level: LevelRef,
    pos: [i32; 3],
    nbt: &Compound,
    typed: usize,
) -> Vec<i32> {
    vec![
        int(nbt, KEY_MODE),
        i32::try_from(typed).unwrap_or(i32::MAX),
        int(nbt, KEY_STATUS),
        i32::from(has(nbt, KEY_CODE)),
        i32::from(powered_at(host, level, pos)),
        int(nbt, KEY_SIGNAL),
    ]
}

/// One keypad tick: count the signal down and turn it off when it reaches zero,
/// then keep the menu's data slots current.
pub(crate) fn on_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    let pos = event.pos;
    let Some(level) = in_place_level(host) else {
        return;
    };
    let fields = &mut *event.entity;
    // A key written by the retired build is scrubbed, never read.
    scrub_legacy_entry(&mut fields.nbt);
    // The removal a level-side write makes is heard after this entity is gone,
    // so what it holds has to be known before that: refresh it every tick.
    let dimension = level.dimension().id(&*host);
    if let Some(dimension) = dimension.as_deref() {
        remember_modules(dimension, pos, modules(&fields.nbt));
    }
    let signal = int(&fields.nbt, KEY_SIGNAL);
    if signal > 0 {
        let (next, turns_off) = tick_signal(signal);
        set_int(&mut fields.nbt, KEY_SIGNAL, next);
        if turns_off {
            host.set_block_property(pos, POWERED, "false");
        }
    }
    let typed = dimension.map_or(0, |dimension| typed_at_keypad(&dimension, pos));
    let slots = data_slots(&*host, level, pos, &fields.nbt, typed);
    if fields.data != slots {
        fields.data = slots;
    }
}

/// One passcode-trapdoor tick: upstream's `KeypadTrapDoorBlock.tick` clears
/// `open` when the scheduled `signalLength` (default 60) elapses. The countdown
/// is saved, so a trapdoor opened just before a relaunch still closes on time.
pub(crate) fn on_trapdoor_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    let pos = event.pos;
    let fields = &mut *event.entity;
    let signal = int(&fields.nbt, KEY_SIGNAL);
    if signal <= 0 {
        return;
    }
    let (next, closes) = trapdoor_tick(signal);
    set_int(&mut fields.nbt, KEY_SIGNAL, next);
    if closes {
        set_int(&mut fields.nbt, KEY_OPEN, 0);
        host.set_block_property(pos, "open", "false");
    }
}

/// A right click on the passcode trapdoor. Upstream's `useWithoutItem` answers
/// `PASS` for an already-open trapdoor with a signal length; an iron trapdoor
/// never opens by hand, and the port's code entry is the harness command
/// `/securitycraft cset|copen` (a headless harness cannot type into a second
/// drawn panel). Letting the carried template handle the click is faithful:
/// a vanilla iron trapdoor also ignores a hand click.
pub(crate) fn on_trapdoor_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    let level = in_place_level(host)?;
    if level.block_property(&*host, click.pos, "open").as_deref() == Some("true") {
        return Some(InteractionResult::Pass);
    }
    None
}

/// One passcode-door tick: the saved countdown reaches zero and both halves of
/// the double-high block are closed. The other half's position was saved when the
/// right code opened it (`block_entity_tick` has no level to read `half` from).
pub(crate) fn on_door_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    let pos = event.pos;
    let fields = &mut *event.entity;
    let signal = int(&fields.nbt, KEY_SIGNAL);
    if signal <= 0 {
        return;
    }
    let other = string(&fields.nbt, KEY_OTHER_HALF);
    let (next, closes) = door_tick(signal);
    set_int(&mut fields.nbt, KEY_SIGNAL, next);
    if closes {
        set_int(&mut fields.nbt, KEY_OPEN, 0);
        host.set_block_property(pos, "open", "false");
        if let Some(parts) = other
            && let [x, y, z] = parts
                .split(',')
                .filter_map(|n| n.parse::<i32>().ok())
                .collect::<Vec<_>>()[..]
        {
            host.set_block_property([x, y, z], "open", "false");
        }
    }
}

/// A right click on the passcode door. An already-open door answers `PASS`
/// (upstream's `useWithoutItem`); an iron door never opens by hand, so letting
/// the carried template handle the rest is faithful.
pub(crate) fn on_door_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    let level = in_place_level(host)?;
    if level.block_property(&*host, click.pos, "open").as_deref() == Some("true") {
        return Some(InteractionResult::Pass);
    }
    None
}

/// A player uses the keypad: a powered keypad does nothing (upstream's
/// `POWERED` check, which cancels the click); an unpowered one starts the check
/// or set screen, and the content block's own use opens the menu beside it.
/// Answers `None` — the vanilla use still runs — so the menu opens; see
/// `notes.md` for why this replaces the retired `right_click_block` hook.
pub(crate) fn on_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    let pos = click.pos;
    let level = in_place_level(host)?;
    let entity = host.block_entity(level, pos)?;
    let mut data = entity.data(&*host)?;
    // A module in the owner's hand is installed first, as upstream's `ModuleItem.useOn`
    // runs before the block's own use. A stranger's module, a second one of a type the
    // keypad already has and any other held item all fall through to the menu below.
    let module = click
        .stack
        .and_then(|stack| match stack.item().id(&*host).as_str() {
            HARMING_MODULE => Some(HARMING_MODULE),
            ALLOWLIST_MODULE => Some(ALLOWLIST_MODULE),
            DENYLIST_MODULE => Some(DENYLIST_MODULE),
            SMART_MODULE => Some(SMART_MODULE),
            DISGUISE_MODULE => Some(DISGUISE_MODULE),
            _ => None,
        });
    if let Some(module) = module
        && let Some(stack) = click.stack
        && may_install(owner_of(&data), click.player)
        && !has_module(&data, module)
    {
        add_module(&mut data, module);
        // The removal that follows a level-side write hears this entity gone,
        // so the list it drops from is recorded here, not read at removal.
        let installed = modules(&data);
        if entity.replace_data(host, data).is_err() {
            return None;
        }
        if let Some(dimension) = level.dimension().id(&*host) {
            remember_modules(&dimension, pos, installed);
        }
        // The disguise render reads the installed modules from this block entity's client
        // copy. An install is an in-place write with no block-state change, so push the
        // update tag explicitly (as vanilla's `sendBlockUpdated` does).
        if module == DISGUISE_MODULE {
            host.block_entity_sync(pos);
        }
        let resource = ItemResource::of(stack);
        let hand = ItemPlace::PlayerHand {
            player: click.player,
            hand: click.hand,
        };
        let _ = host.transaction(|host, tx| {
            // A creative player's hand gives without losing any, as vanilla's creative use does.
            hand.extract(host, tx, &resource, 1);
            Ok::<(), ()>(())
        });
        return Some(InteractionResult::SuccessServer);
    }
    if powered_at(&*host, level, pos) {
        return Some(InteractionResult::Fail);
    }
    let mode = if has(&data, KEY_CODE) {
        Mode::Check
    } else {
        Mode::Set
    };
    // A keypad without a code shows its set screen to its owner alone: upstream's
    // `verifyPasscodeSet` answers a stranger with "not set up" and opens nothing. The
    // content block opens the menu itself, so the refusal has to end the click.
    if mode == Mode::Set && !may_set_code(owner_of(&data), click.player) {
        set_int(&mut data, KEY_STATUS, STATUS_NOT_OWNER);
        set_int(&mut data, KEY_MODE, Mode::Check.code());
        drop_key(&mut data, KEY_ENTRY);
        let slots = data_slots(&*host, level, pos, &data, 0);
        let _ = entity.replace_data(host, data);
        let _ = entity.set_data_slots(host, slots);
        return Some(InteractionResult::Fail);
    }
    // Upstream's `KeypadBlock.useWithoutItem`, after `verifyPasscodeSet`: the deny
    // branch runs **before** allow, then an allowed player is activated without
    // typing a code, and everyone else gets the code screen. An unset keypad never
    // reaches here — `verifyPasscodeSet` opens the owner's set screen and returns
    // false — so neither list module can bypass the first code.
    if mode == Mode::Check && has_module(&data, DENYLIST_MODULE) {
        let player_key = format!("{:032x}", click.player);
        if is_denied(true, &deny_data(&data), &player_key) {
            // A denied click opens nothing, powers nothing and leaves the door shut;
            // the panel has one failure line, so the refusal reads as a status here.
            set_int(&mut data, KEY_STATUS, STATUS_DENIED);
            set_int(&mut data, KEY_MODE, Mode::Check.code());
            let slots = data_slots(&*host, level, pos, &data, 0);
            let _ = entity.replace_data(host, data);
            let _ = entity.set_data_slots(host, slots);
            if let Some(session) = session_of(&*host, level, pos, click.player) {
                clear_session(&session);
            }
            // The content block opens the menu itself, so end the click to keep the
            // player in `playing` (upstream's denied click opens no screen).
            return Some(InteractionResult::Fail);
        }
    }
    if mode == Mode::Check && has_module(&data, ALLOWLIST_MODULE) {
        let player_key = format!("{:032x}", click.player);
        if is_allowed(true, &allow_data(&data), &player_key) {
            set_int(&mut data, KEY_STATUS, STATUS_OPENED);
            set_int(&mut data, KEY_MODE, Mode::Check.code());
            set_int(&mut data, KEY_SIGNAL, DEFAULT_SIGNAL_TICKS);
            let slots = data_slots(&*host, level, pos, &data, 0);
            let _ = entity.replace_data(host, data);
            let _ = entity.set_data_slots(host, slots);
            if let Some(session) = session_of(&*host, level, pos, click.player) {
                clear_session(&session);
            }
            host.set_block_property(pos, POWERED, "true");
            return Some(InteractionResult::SuccessServer);
        }
    }
    set_int(&mut data, KEY_MODE, mode.code());
    set_int(&mut data, KEY_STATUS, STATUS_NONE);
    drop_key(&mut data, KEY_ENTRY);
    let slots = data_slots(&*host, level, pos, &data, 0);
    let _ = entity.replace_data(host, data);
    let _ = entity.set_data_slots(host, slots);
    if let Some(session) = session_of(&*host, level, pos, click.player) {
        clear_session(&session);
    }
    None
}

// --- the screen -----------------------------------------------------------

/// The keypad's screen layout: one container slot the game keeps but the panel
/// does not show (a keypad has no item view), and the player's inventory below.
pub(crate) fn screen() -> Screen {
    Screen {
        width: SCREEN_WIDTH,
        height: SCREEN_HEIGHT,
        slots: vec![None],
        inventory_y: INVENTORY_Y,
        inventory_x: 8.0,
        own_labels: false,
        own_background: false,
        ..Screen::default()
    }
}

fn centred_text(draw: &mut dyn DrawContext, origin: [f32; 2], text: &str, row: f32, argb: u32) {
    let width = draw.text_width(text);
    let x = origin[0] + (SCREEN_WIDTH - width) / 2.0;
    draw.text(text, [x, origin[1] + row], argb, false);
}

/// Draws the code display and the twelve keys (`screen_draw`).
pub(crate) fn on_screen_draw(_host: &dyn ClientHost, event: &mut ScreenDrawEvent<'_>) {
    let data = event.data;
    let origin = event.origin;
    let draw = &mut *event.draw;
    let mode = Mode::from_int(data.first().copied().unwrap_or(0));
    let typed = usize::try_from(data.get(1).copied().unwrap_or(0)).unwrap_or(0);
    let status = data.get(2).copied().unwrap_or(STATUS_NONE);
    let code_set = data.get(3).copied().unwrap_or(0) != 0;
    let (line, colour) = match status {
        STATUS_WRONG => ("Wrong code", 0xff8b_0000),
        STATUS_SET => ("Code set", 0xff00_6400),
        STATUS_OPENED => ("Door opened", 0xff00_6400),
        STATUS_EMPTY => ("Type a code first", 0xff8b_0000),
        STATUS_TOO_SHORT => ("At least 4 digits", 0xff8b_0000),
        STATUS_LOCKED => ("Wait a moment", 0xff8b_0000),
        _ if mode == Mode::Set => ("Set a code", 0xff40_4040),
        _ => ("Enter the code", 0xff40_4040),
    };
    centred_text(draw, origin, line, 8.0, colour);
    centred_text(draw, origin, &"*".repeat(typed), 24.0, 0xff20_2020);
    for id in 0..=11 {
        let Some([x, y, width, height]) = key_rect(id) else {
            continue;
        };
        let at = [origin[0] + x, origin[1] + y];
        draw.fill([at[0], at[1], width, height], 0xff9a_9a9a);
        let label = match id {
            10 => "<".to_owned(),
            11 => "OK".to_owned(),
            digit => digit.to_string(),
        };
        let text_width = draw.text_width(&label);
        draw.text(
            &label,
            [
                at[0] + (width - text_width) / 2.0,
                at[1] + (height - 8.0) / 2.0,
            ],
            0xff20_2020,
            false,
        );
    }
    centred_text(
        draw,
        origin,
        if code_set {
            "a code is set"
        } else {
            "no code set"
        },
        INVENTORY_Y - 14.0,
        0xff60_6060,
    );
}

/// A press on the keypad screen names the menu button the game sends to the
/// server (`screen_click`).
pub(crate) fn on_screen_click(event: &mut ScreenClickEvent<'_>) -> Option<i32> {
    let at = event.at;
    (0..=11).find(|id| {
        key_rect(*id).is_some_and(|[x, y, width, height]| {
            (x..x + width).contains(&at[0]) && (y..y + height).contains(&at[1])
        })
    })
}

// --- the menu -------------------------------------------------------------

/// One player's input session at one keypad in one world: the dimension's key, the block
/// position and the player. A typed digit belongs to exactly this triple, so a second player at
/// the same keypad, or a keypad at the same coordinates in another dimension, never sees or
/// submits someone else's input.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub(crate) struct Session {
    dimension: String,
    pos: [i32; 3],
    player: u128,
}

impl Session {
    fn new(dimension: impl Into<String>, pos: [i32; 3], player: u128) -> Self {
        Self {
            dimension: dimension.into(),
            pos,
            player,
        }
    }
}

/// The digits typed into each open keypad session.
///
/// In memory only, on purpose: the block entity's compound is saved to disk, and a typed
/// passcode must not be recoverable from a save. A session's digits are forgotten on **open**,
/// on **close** (the player closed the screen, walked away, died, changed level or left) and on
/// submit, so a reopened keypad always starts empty and a save/reload reloads no digits.
static TYPED: Mutex<BTreeMap<Session, Entry>> = Mutex::new(BTreeMap::new());

/// The failed-verification budget of each session. It outlives a screen close on purpose: a
/// retry limit is only a limit if closing the screen does not reset it.
static ATTEMPTS: Mutex<BTreeMap<Session, Throttle>> = Mutex::new(BTreeMap::new());

fn typed() -> MutexGuard<'static, BTreeMap<Session, Entry>> {
    TYPED.lock().unwrap_or_else(|poison| poison.into_inner())
}

fn attempts() -> MutexGuard<'static, BTreeMap<Session, Throttle>> {
    ATTEMPTS.lock().unwrap_or_else(|poison| poison.into_inner())
}

/// The session of `player` at `pos` in `level`, when the level's dimension resolves.
fn session_of(host: &dyn Host, level: LevelRef, pos: [i32; 3], player: u128) -> Option<Session> {
    Some(Session::new(level.dimension().id(host)?, pos, player))
}

/// The digits typed in `session`, empty when none.
fn entry_at(session: &Session) -> Entry {
    typed().get(session).cloned().unwrap_or_default()
}

/// Remembers the digits typed in `session`, or forgets them when the entry is empty.
fn store_entry(session: &Session, entry: &Entry) {
    let mut guard = typed();
    if entry.is_empty() {
        guard.remove(session);
    } else {
        guard.insert(session.clone(), entry.clone());
    }
}

/// Forgets one session's digits (its keypad opened, closed, or the entry was submitted).
fn clear_session(session: &Session) {
    typed().remove(session);
}

/// Forgets every session's digits a player owns: the player's menu closed, or they left.
fn clear_player(player: u128) {
    typed().retain(|session, _| session.player != player);
}

/// Forgets every session's digits at one keypad, whichever player typed them (the harness code
/// control re-sets the keypad, so no stale entry may remain).
fn clear_keypad(dimension: &str, pos: [i32; 3]) {
    typed().retain(|session, _| !(session.dimension == dimension && session.pos == pos));
}

/// The masked length the screen shows for a keypad, from the first session with digits there.
fn typed_at_keypad(dimension: &str, pos: [i32; 3]) -> usize {
    typed()
        .iter()
        .find(|(session, _)| session.dimension == dimension && session.pos == pos)
        .map_or(0, |(_, entry)| entry.len())
}

/// The wall clock in milliseconds, the time base the retry budget uses.
fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| {
            u64::try_from(elapsed.as_millis()).unwrap_or(u64::MAX)
        })
}

/// Drops a typed-digit key written by the retired build, so an existing world
/// stops leaking a PIN on its next save. Nothing reads the key any more.
fn scrub_legacy_entry(nbt: &mut Compound) {
    drop_key(nbt, KEY_ENTRY);
}

/// A fresh 16-byte salt from the level's random, as upstream's
/// `PasscodeUtils.generateSalt` draws one.
fn fresh_salt(host: &mut dyn ServerHost) -> Option<String> {
    let level = in_place_level(host)?;
    let bytes = level.with_random(host, |random| {
        let mut bytes = [0u8; 16];
        for chunk in bytes.chunks_mut(4) {
            let draw = random.next_int_bound(i32::MAX).unwrap_or(0).unsigned_abs();
            chunk.copy_from_slice(&draw.to_le_bytes());
        }
        bytes
    })?;
    Some(new_salt(&bytes))
}

/// Applies one screen key to a keypad's saved data. `None` for a digit or a
/// backspace (the entry changed), `Some(action)` when Enter was pressed.
fn apply_key(
    host: &mut dyn ServerHost,
    session: &Session,
    nbt: &mut Compound,
    key: Button,
) -> Option<Action> {
    let mut entry = entry_at(session);
    match key {
        Button::Digit(digit) => {
            entry.push(digit);
            store_entry(session, &entry);
            None
        }
        Button::Backspace => {
            entry.backspace();
            store_entry(session, &entry);
            None
        }
        Button::Submit => {
            let mode = Mode::from_int(int(nbt, KEY_MODE));
            // The retry budget is checked on the server before any digest comparison, so a
            // locked-out guess costs nothing (and cannot be distinguished from a wrong one).
            // Upstream's keypad-side cooldown exists only with the smart module: without it
            // there is no lockout, however many wrong codes were typed.
            let smart = has_module(nbt, SMART_MODULE);
            let now = now_ms();
            let allowed = {
                let mut guard = attempts();
                cooldown_allows(smart, guard.entry(session.clone()).or_default(), now)
            };
            if mode == Mode::Check && !allowed {
                entry.clear();
                store_entry(session, &entry);
                set_int(nbt, KEY_STATUS, STATUS_LOCKED);
                return None;
            }
            // A set is the owner's alone. Upstream checks ownership twice — when the set
            // screen opens (`verifyPasscodeSet`) and again on the server packet
            // (`SetPasscode.handle`), so a screen that outlived the check stores nothing.
            // Here the screen can outlive it (the owner may change under an open menu) and
            // a menu button is client-sent, so the server refuses it too. The panel has one
            // failure line, so a refused set reads as a failed attempt (status 1, "Wrong
            // code"); no code is written.
            if mode == Mode::Set && !may_set_code(owner_of(nbt), session.player) {
                entry.clear();
                store_entry(session, &entry);
                set_int(nbt, KEY_STATUS, STATUS_WRONG);
                return None;
            }
            let salt = string(nbt, KEY_SALT).unwrap_or_default();
            let stored = string(nbt, KEY_CODE);
            let action = after_submit(mode, entry.text(), &salt, stored.as_deref());
            match action {
                Action::Open => {
                    {
                        let mut guard = attempts();
                        guard.entry(session.clone()).or_default().succeeded();
                    }
                    entry.clear();
                    store_entry(session, &entry);
                    set_int(nbt, KEY_STATUS, STATUS_OPENED);
                    set_int(nbt, KEY_MODE, Mode::Check.code());
                }
                Action::Wrong => {
                    {
                        let mut guard = attempts();
                        cooldown_failed(smart, guard.entry(session.clone()).or_default(), now);
                    }
                    entry.clear();
                    store_entry(session, &entry);
                    set_int(nbt, KEY_STATUS, STATUS_WRONG);
                }
                Action::Empty => {
                    set_int(nbt, KEY_STATUS, STATUS_EMPTY);
                }
                Action::TooShort => {
                    entry.clear();
                    store_entry(session, &entry);
                    set_int(nbt, KEY_STATUS, STATUS_TOO_SHORT);
                }
                Action::Set => {
                    let salt = fresh_salt(host).unwrap_or_default();
                    let code = hash_code(entry.text(), &salt).unwrap_or_default();
                    set_string(nbt, KEY_SALT, &salt);
                    set_string(nbt, KEY_CODE, &code);
                    entry.clear();
                    store_entry(session, &entry);
                    set_int(nbt, KEY_STATUS, STATUS_SET);
                    set_int(nbt, KEY_MODE, Mode::Check.code());
                }
                Action::Check => {
                    set_int(nbt, KEY_MODE, Mode::Set.code());
                    set_int(nbt, KEY_STATUS, STATUS_NONE);
                }
            }
            Some(action)
        }
    }
}

/// The server applies a key press (`menu_button`).
pub(crate) fn on_menu_button(host: &mut dyn ServerHost, event: &mut MenuButtonEvent<'_>) {
    let pos = event.context.pos;
    let Some(level) = in_place_level(host) else {
        return;
    };
    // The press belongs to the player the game names, at this keypad in this dimension: never to
    // whoever happened to type at these coordinates first.
    let Some(session) = session_of(&*host, level, pos, event.context.player) else {
        return;
    };
    let Some(key) = button(event.context.id) else {
        return;
    };
    let fields = &mut *event.entity;
    match apply_key(host, &session, &mut fields.nbt, key) {
        Some(Action::Open) => {
            set_int(&mut fields.nbt, KEY_SIGNAL, DEFAULT_SIGNAL_TICKS);
            host.set_block_property(pos, POWERED, "true");
        }
        Some(Action::Wrong) => hurt_for_wrong_code(host, &session, &fields.nbt),
        _ => {}
    }
    fields.data = data_slots(&*host, level, pos, &fields.nbt, entry_at(&session).len());
}

/// A wrong submission with the harming module installed hurts the player who made it
/// (`IPasscodeProtected.onIncorrectPasscodeEntered`), two hearts of
/// `securitycraft:incorrect_passcode`. Without the module nothing is hurt.
fn hurt_for_wrong_code(host: &mut dyn ServerHost, session: &Session, nbt: &Compound) {
    let Some(amount) = wrong_code_damage(has_module(nbt, HARMING_MODULE)) else {
        return;
    };
    let Some(player) = host.player(session.player) else {
        return;
    };
    let _ = player
        .entity()
        .hurt(host, INCORRECT_PASSCODE, amount, None, None);
}

/// The player closed a menu (ours or anyone's): every digit that player typed is gone, so a
/// reopened keypad starts empty and no later keypress can append to an abandoned PIN.
pub(crate) fn on_menu_closed(player: u128) {
    clear_player(player);
}

/// The player's block menu closed (closed, out of reach, died, changed level or left): forget the
/// session at that block, and the rest of that player's sessions as well, since only one menu can
/// be open at a time.
pub(crate) fn on_container_closed(player: u128, dimension: &str, pos: Option<[i32; 3]>) {
    if let Some(pos) = pos {
        clear_session(&Session::new(dimension, pos, player));
    }
    clear_player(player);
}

// --- redstone and placement ----------------------------------------------

/// `BlockState.isSignalSource`: every keypad state is one, so redstone dust
/// connects to it.
pub(crate) fn on_is_signal_source(level: &dyn LevelHost, event: &mut mod_api::IsSignalSourceEvent) {
    if is_keypad(level, event.state) {
        event.source = true;
    }
}

/// `BlockState.getSignal`: 15 on every face while powered, as upstream's
/// `KeypadBlock.getSignal`.
pub(crate) fn on_block_signal(level: &dyn LevelHost, event: &mut mod_api::BlockSignalEvent) {
    if is_keypad(level, event.state) && state_powered(level, event.state) {
        event.signal = 15;
    }
}

/// The keypad is placed facing the player who placed it
/// (`getStateForPlacement`).
pub(crate) fn on_state_for_placement(
    level: &dyn LevelHost,
    event: &mut StateForPlacementEvent<'_>,
) -> Option<Option<mod_api::BlockState>> {
    if !is_keypad(level, event.state) {
        return None;
    }
    let facing = facing_from_yaw(event.context.yaw);
    level
        .state_with_property(event.state, "facing", facing)
        .map(Some)
}

// --- drops ----------------------------------------------------------------

/// The module ids an installed list contributes to a removal drop: the modules
/// this slice knows, so a corrupt saved value or a later slice's id drops
/// nothing it has no item key for.
fn dropped_module_ids(installed: &[String]) -> Vec<String> {
    installed
        .iter()
        .filter(|module| {
            matches!(
                module.as_str(),
                HARMING_MODULE
                    | ALLOWLIST_MODULE
                    | DENYLIST_MODULE
                    | SMART_MODULE
                    | DISGUISE_MODULE
            )
        })
        .cloned()
        .collect()
}

/// One keypad's installed modules, keyed by the dimension it stands in (its id,
/// which a `DimensionKey` resolves) and its position.
type KeypadKey = (String, [i32; 3]);

/// A keypad key and the module ids held there, in a store both removal paths share.
type ModuleStore = Mutex<Vec<(KeypadKey, Vec<String>)>>;

/// The modules a standing keypad holds, read before a removal can destroy the
/// block entity. A `block_changed` removal is heard after the entity is gone,
/// so the list is kept here, refreshed on install and on every tick.
static INSTALLED: OnceLock<ModuleStore> = OnceLock::new();

/// Modules whose keypad was removed and whose item entities wait for the next
/// level tick: `block_changed` sees a read-only level, and every path that
/// removes the block reaches it, so the drop is spawned one tick later.
static PENDING_DROPS: OnceLock<ModuleStore> = OnceLock::new();

fn installed() -> MutexGuard<'static, Vec<(KeypadKey, Vec<String>)>> {
    INSTALLED
        .get_or_init(|| Mutex::new(Vec::new()))
        .lock()
        .expect("the installed-module store is never poisoned")
}

fn pending_drops() -> MutexGuard<'static, Vec<(KeypadKey, Vec<String>)>> {
    PENDING_DROPS
        .get_or_init(|| Mutex::new(Vec::new()))
        .lock()
        .expect("the pending-drop store is never poisoned")
}

/// Remember what a keypad holds, replacing an older list at the same key.
fn remember_modules(dimension: &str, pos: [i32; 3], modules: Vec<String>) {
    let mut store = installed();
    store.retain(|(key, _)| !(key.0 == dimension && key.1 == pos));
    if !modules.is_empty() {
        store.push(((dimension.to_owned(), pos), modules));
    }
}

/// Forget a keypad's list: a new block occupies the position.
fn forget_modules(dimension: &str, pos: [i32; 3]) {
    installed().retain(|(key, _)| !(key.0 == dimension && key.1 == pos));
}

/// Take a removed keypad's list out of the store.
fn take_modules(dimension: &str, pos: [i32; 3]) -> Vec<String> {
    let mut store = installed();
    let found = store
        .iter()
        .position(|(key, _)| key.0 == dimension && key.1 == pos);
    found.map_or_else(Vec::new, |index| store.remove(index).1)
}

/// A state was committed: a keypad that is gone queues its modules for a drop.
///
/// Every removal path reaches this hook — a player's break, `/setblock`,
/// `/fill`, a piston pushing a block in, an explosion — while a loot roll
/// (`block_drops`) is not asked for a level-side removal, and the block entity
/// is already gone, so the list comes from the store kept while it stood.
pub(crate) fn on_block_changed(level: &dyn LevelHost, event: &mut BlockChangedEvent) {
    if !is_keypad(level, event.old) || is_keypad(level, event.new) {
        return;
    }
    let dimension = event.dimension.key().id().to_owned();
    let pos = [event.pos.x, event.pos.y, event.pos.z];
    let modules = take_modules(&dimension, pos);
    if dropped_module_ids(&modules).is_empty() {
        return;
    }
    pending_drops().push(((dimension, pos), modules));
}

/// The level ticked: spawn the items of the keypads removed during it.
pub(crate) fn on_level_tick_post(host: &mut dyn ServerHost, event: &mut LevelTickPostEvent) {
    let Some(dimension) = event.level.dimension().id(&*host) else {
        return;
    };
    let ready: Vec<(KeypadKey, Vec<String>)> = {
        let mut pending = pending_drops();
        let mut ready = Vec::new();
        let mut index = 0;
        while index < pending.len() {
            if pending[index].0.0 == dimension {
                ready.push(pending.remove(index));
            } else {
                index += 1;
            }
        }
        ready
    };
    for ((_, pos), modules) in ready {
        for module in dropped_module_ids(&modules) {
            let Some(item) = module_item(&module) else {
                continue;
            };
            let _ = event.level.spawn_item(
                host,
                f64::from(pos[0]) + 0.5,
                f64::from(pos[1]) + 0.5,
                f64::from(pos[2]) + 0.5,
                ItemStack::of(item),
                10,
            );
        }
    }
}

/// The keypad's container: one hidden slot (no face exposes it, so no hopper
/// can put anything in) and the mod menu the block's use opens.
pub(crate) fn keypad_container() -> ModContainer {
    ModContainer {
        slots: 1,
        faces: std::array::from_fn(|_| Vec::new()),
        inputs: Vec::new(),
        outputs: Vec::new(),
        menu: Some(KEYPAD_MENU.to_owned()),
    }
}

/// A keypad's readout and the reinforced door beside it, as `/securitycraft
/// info` prints it.
fn keypad_info(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    asking: Option<u128>,
) -> Option<String> {
    if block_at(&*host, level, pos) != KEYPAD {
        return None;
    }
    let entity = host.block_entity(level, pos)?;
    let data = entity.data(&*host)?;
    let mode = Mode::from_int(int(&data, KEY_MODE));
    // The readout shows the asking player's own buffer, never another session's.
    let entry = asking
        .and_then(|player| session_of(&*host, level, pos, player))
        .map(|session| entry_at(&session))
        .unwrap_or_default();
    let mut door = "none".to_owned();
    for at in [
        [pos[0] + 1, pos[1], pos[2]],
        [pos[0] - 1, pos[1], pos[2]],
        [pos[0], pos[1] + 1, pos[2]],
        [pos[0], pos[1] - 1, pos[2]],
        [pos[0], pos[1], pos[2] + 1],
        [pos[0], pos[1], pos[2] - 1],
    ] {
        if block_at(&*host, level, at) != DOOR {
            continue;
        }
        let open = level.block_property(&*host, at, "open").as_deref() == Some("true");
        door = format!(
            "{},{},{}:{}",
            at[0],
            at[1],
            at[2],
            if open { "open" } else { "closed" }
        );
        break;
    }
    let installed = {
        let mut names = Vec::new();
        if has_module(&data, HARMING_MODULE) {
            names.push("harming");
        }
        if has_module(&data, ALLOWLIST_MODULE) {
            names.push("allowlist");
        }
        if has_module(&data, DENYLIST_MODULE) {
            names.push("denylist");
        }
        if has_module(&data, SMART_MODULE) {
            names.push("smart");
        }
        if has_module(&data, DISGUISE_MODULE) {
            names.push("disguise");
        }
        if names.is_empty() {
            "none".to_owned()
        } else {
            names.join(",")
        }
    };
    Some(format!(
        "securitycraft keypad {} {} {} code={} entered={} mode={} signal={} powered={} status={} modules={} allow={} deny={} owner={} door={door}",
        pos[0],
        pos[1],
        pos[2],
        if has(&data, KEY_CODE) { "set" } else { "none" },
        entry.masked(),
        match mode {
            Mode::Check => "check",
            Mode::Set => "set",
        },
        int(&data, KEY_SIGNAL),
        if powered_at(&*host, level, pos) {
            "true"
        } else {
            "false"
        },
        int(&data, KEY_STATUS),
        installed,
        allowlist(&data).len(),
        denylist(&data).len(),
        if owner_of(&data).is_some() {
            "set"
        } else {
            "none"
        },
    ))
}

/// `/securitycraft code <pos> <digits>`: sets a code without the screen. It
/// exists because a headless harness cannot type into the screen, and is
/// recorded as a harness addition, not as gameplay. It is a *set*, so it obeys
/// the same owner rule as the set screen: upstream's `SetPasscode.handle`
/// refuses a player who does not own the block.
fn set_code(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    code: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    if !valid_code(code) {
        return Err("A code is four to twenty digits.".to_owned());
    }
    if block_at(&*host, level, pos) != KEYPAD {
        return Err("No keypad at that position.".to_owned());
    }
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    if !asking.is_some_and(|player| may_set_code(owner_of(&data), player)) {
        return Err("Only the keypad's owner can set its code.".to_owned());
    }
    let salt = fresh_salt(host).ok_or_else(|| "No keypad at that position.".to_owned())?;
    let digest = hash_code(code, &salt).unwrap_or_default();
    if let Some(dimension) = level.dimension().id(&*host) {
        clear_keypad(&dimension, pos);
    }
    set_string(&mut data, KEY_SALT, &salt);
    set_string(&mut data, KEY_CODE, &digest);
    drop_key(&mut data, KEY_ENTRY);
    set_int(&mut data, KEY_MODE, Mode::Check.code());
    set_int(&mut data, KEY_STATUS, STATUS_SET);
    set_int(&mut data, KEY_SIGNAL, 0);
    let slots = data_slots(&*host, level, pos, &data, 0);
    entity
        .replace_data(host, data)
        .map_err(|_| "No keypad at that position.".to_owned())?;
    let _ = entity.set_data_slots(host, slots);
    Ok("Code set.".to_owned())
}

// --- the passcode barrel ----------------------------------------------------

/// The barrel's screen: a vanilla-shaped 9×3 chest panel so its 27 slots are
/// visible and clickable through the game's mod-menu path.
pub(crate) fn barrel_screen() -> Screen {
    Screen {
        width: 176.0,
        height: 166.0,
        slots: (0..CONTAINER_SLOTS)
            .map(|i| Some([8.0 + (i % 9) as f32 * 18.0, 18.0 + (i / 9) as f32 * 18.0]))
            .collect(),
        inventory_y: 84.0,
        inventory_x: 8.0,
        own_labels: false,
        own_background: false,
        ..Screen::default()
    }
}

/// The barrel's container: 27 item slots exposed on every face, shown through
/// the mod's 27-slot content menu (the game's mod-menu path the keypad uses).
pub(crate) fn barrel_container() -> ModContainer {
    let all: Vec<usize> = (0..CONTAINER_SLOTS).collect();
    ModContainer {
        slots: CONTAINER_SLOTS,
        faces: std::array::from_fn(|_| all.clone()),
        inputs: all.clone(),
        outputs: all,
        menu: Some(CONTAINER_MENU.to_owned()),
    }
}

/// A right click on the passcode barrel. A correct code grants a one-shot open
/// permission (`KEY_OPEN`); without it the click is ended before the content
/// block can open its 27-slot menu, so a wrong code leaves the contents
/// unreadable. With it the click runs the barrel's own use and the vanilla
/// container menu opens, backed by the block entity's saved item slots.
pub(crate) fn on_container_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    let level = in_place_level(host)?;
    let entity = host.block_entity(level, click.pos)?;
    let data = entity.data(&*host)?;
    if int(&data, KEY_OPEN) == 0 {
        return Some(InteractionResult::Fail);
    }
    // Do not spend the grant here: `useItemOn` asks `useWithoutItem` next, and
    // the second call would then refuse the very click the first let through.
    // The one-shot permission is cleared when the container menu closes.
    // None: the carried `minecraft:barrel` block opens its own container menu.
    None
}

/// A right click on the passcode furnace uses the same one-shot gate as the barrel.
pub(crate) fn on_furnace_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    on_container_use(host, click)
}

/// A right click on the passcode smoker uses the same one-shot gate as the furnace.
pub(crate) fn on_smoker_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    on_container_use(host, click)
}

/// The barrel's menu closed: spend the one-shot permission so a later right-click
/// needs another code check (upstream closes and re-locks the container).
pub(crate) fn on_barrel_container_closed(
    host: &mut dyn ServerHost,
    player: u128,
    dimension: &str,
    pos: [i32; 3],
) {
    let _ = player;
    let Some(level) = host.level(dimension) else {
        return;
    };
    let Some(entity) = host.block_entity(level, pos) else {
        return;
    };
    let mut data = entity.data(&*host).unwrap_or_default();
    if int(&data, KEY_OPEN) != 0 {
        set_int(&mut data, KEY_OPEN, 0);
        let _ = entity.replace_data(host, data);
    }
}

/// The furnace's menu closed: spend its one-shot open permission as the barrel does.
pub(crate) fn on_furnace_container_closed(
    host: &mut dyn ServerHost,
    player: u128,
    dimension: &str,
    pos: [i32; 3],
) {
    on_barrel_container_closed(host, player, dimension, pos);
}

/// The smoker's menu closed: spend its one-shot open permission as the furnace does.
pub(crate) fn on_smoker_container_closed(
    host: &mut dyn ServerHost,
    player: u128,
    dimension: &str,
    pos: [i32; 3],
) {
    on_barrel_container_closed(host, player, dimension, pos);
}

/// The label a harness command uses for a passcode container's id.
fn passcode_label(block: &str) -> Option<&'static str> {
    match block {
        CONTAINER => Some("barrel"),
        FURNACE => Some("furnace"),
        SMOKER => Some("smoker"),
        TRAPDOOR => Some("trapdoor"),
        KEYPAD_DOOR => Some("door"),
        _ => None,
    }
}

/// `/securitycraft cset <pos> <digits>`: sets a passcode container's first code.
/// The same owner rule as a keypad's `/securitycraft code`; the digest and salt
/// are the port's own SHA-256, so a container's code survives a restart.
fn set_container_code(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    code: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    if !valid_code(code) {
        return Err("A code is four to twenty digits.".to_owned());
    }
    let label = passcode_label(&block_at(&*host, level, pos));
    let label = label.ok_or_else(|| "No passcode container at that position.".to_owned())?;
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| format!("No passcode {label} at that position."))?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| format!("No passcode {label} at that position."))?;
    if has(&data, KEY_CODE) {
        return Err(format!("That {label} already has a code."));
    }
    if !asking.is_some_and(|player| may_set_code(owner_of(&data), player)) {
        return Err(format!("Only the {label}'s owner can set its code."));
    }
    let salt = fresh_salt(host).ok_or_else(|| "No passcode barrel at that position.".to_owned())?;
    let digest = hash_code(code, &salt).unwrap_or_default();
    set_string(&mut data, KEY_SALT, &salt);
    set_string(&mut data, KEY_CODE, &digest);
    set_int(&mut data, KEY_STATUS, STATUS_SET);
    set_int(&mut data, KEY_OPEN, 0);
    entity
        .replace_data(host, data)
        .map_err(|_| format!("No passcode {label} at that position."))?;
    Ok(format!("{label} code set."))
}

/// `/securitycraft copen <pos> <digits>`: the barrel's code-check path. The
/// player must own the barrel and type its code; on a match a one-shot open
/// permission is saved. A wrong code writes nothing, so the container stays
/// closed and its contents stay unreadable.
fn unlock_container(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    code: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    let block = block_at(&*host, level, pos);
    let label = passcode_label(&block)
        .ok_or_else(|| "No passcode container at that position.".to_owned())?;
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| format!("No passcode {label} at that position."))?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| format!("No passcode {label} at that position."))?;
    let stored = string(&data, KEY_CODE);
    let salt = string(&data, KEY_SALT).unwrap_or_default();
    if block == TRAPDOOR {
        match trapdoor_access(
            owner_of(&data),
            asking.unwrap_or(0),
            stored.as_deref(),
            &salt,
            code,
            DEFAULT_SIGNAL_TICKS,
        ) {
            TrapdoorChange::Opened(ticks) => {
                set_int(&mut data, KEY_SIGNAL, ticks);
                // Upstream's `activate` cycles the OPEN state of the block; the
                // harness reads that property back with `ctl block`, never the
                // absence of an error from this command.
                host.set_block_property(pos, "open", "true");
            }
            TrapdoorChange::Unchanged => {
                return Err(if owner_of(&data) != asking {
                    format!("Only the {label}'s owner may enter its code.")
                } else if stored.is_none() {
                    format!("The {label} has no code set.")
                } else {
                    "Wrong code.".to_owned()
                });
            }
        }
    } else if block == KEYPAD_DOOR {
        match door_access(
            owner_of(&data),
            asking.unwrap_or(0),
            stored.as_deref(),
            &salt,
            code,
            DEFAULT_SIGNAL_TICKS,
        ) {
            TrapdoorChange::Opened(ticks) => {
                set_int(&mut data, KEY_SIGNAL, ticks);
                // Upstream's `activate` cycles `open` on both halves of the
                // double-high door. Save the other half so the tick closes both.
                let half = level
                    .block_property(&*host, pos, "half")
                    .unwrap_or_else(|| "lower".to_owned());
                let (lower, upper) = door_halves(pos, &half);
                let other = if lower == pos { upper } else { lower };
                set_string(
                    &mut data,
                    KEY_OTHER_HALF,
                    &format!("{},{},{}", other[0], other[1], other[2]),
                );
                host.set_block_property(lower, "open", "true");
                host.set_block_property(upper, "open", "true");
            }
            TrapdoorChange::Unchanged => {
                return Err(if owner_of(&data) != asking {
                    format!("Only the {label}'s owner may enter its code.")
                } else if stored.is_none() {
                    format!("The {label} has no code set.")
                } else {
                    "Wrong code.".to_owned()
                });
            }
        }
    } else if block == FURNACE || block == SMOKER {
        if !furnace_access(
            owner_of(&data),
            asking.unwrap_or(0),
            stored.as_deref(),
            &salt,
            code,
        ) {
            return Err(if owner_of(&data) != asking {
                format!("Only the {label}'s owner may enter its code.")
            } else if stored.is_none() {
                format!("The {label} has no code set.")
            } else {
                "Wrong code.".to_owned()
            });
        }
    } else {
        let verdict = container_access(
            owner_of(&data),
            asking.unwrap_or(0),
            stored.as_deref(),
            &salt,
            code,
        );
        match verdict {
            crate::runtime::ContainerAccess::Open => {}
            crate::runtime::ContainerAccess::NotOwner => {
                return Err(format!("Only the {label}'s owner may enter its code."));
            }
            crate::runtime::ContainerAccess::NoCode => {
                return Err(format!("The {label} has no code set."));
            }
            crate::runtime::ContainerAccess::WrongCode => {
                return Err("Wrong code.".to_owned());
            }
        }
    }
    set_int(&mut data, KEY_OPEN, 1);
    set_int(&mut data, KEY_STATUS, STATUS_OPENED);
    entity
        .replace_data(host, data)
        .map_err(|_| format!("The {label} could not open."))?;
    // The one-shot permission is consumed by the right-click that opens the container's
    // own block-backed menu (`on_container_use`). Using the game's block menu, rather
    // than a virtual menu `open_menu` would create, keeps the item slots backed by
    // this block entity: deposits and a relaunch persist.
    Ok(format!("{label} unlocked."))
}

/// `/securitycraft cinfo <pos>`: the harness readout of a passcode container's saved gate.
fn container_info(host: &dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> Option<String> {
    let label = passcode_label(&block_at(host, level, pos))?;
    let entity = host.block_entity(level, pos)?;
    let data = entity.data(host)?;
    Some(format!(
        "securitycraft {label} {} {} {} code={} open={} owner={} lit={}",
        pos[0],
        pos[1],
        pos[2],
        if has(&data, KEY_CODE) { "set" } else { "none" },
        int(&data, KEY_OPEN),
        if owner_of(&data).is_some() {
            "set"
        } else {
            "none"
        },
        if read_furnace_state(&data).is_burning() {
            "true"
        } else {
            "false"
        },
    ))
}

/// `/securitycraft cinfo <pos>` for a passcode trapdoor or door: the `open` it
/// reports is the block's own state, read back from the game, not the command's
/// answer. A harness addition, like every other passcode readout in this port.
fn gate_info(host: &dyn ServerHost, level: LevelRef, pos: [i32; 3]) -> Option<String> {
    let block = block_at(host, level, pos);
    if block != TRAPDOOR && block != KEYPAD_DOOR {
        return None;
    }
    let label = passcode_label(&block)?;
    let entity = host.block_entity(level, pos)?;
    let data = entity.data(host)?;
    let open = level
        .block_property(host, pos, "open")
        .unwrap_or_else(|| "unknown".to_owned());
    Some(format!(
        "securitycraft {label} {} {} {} code={} open={} owner={} signal={}",
        pos[0],
        pos[1],
        pos[2],
        if has(&data, KEY_CODE) { "set" } else { "none" },
        open,
        if owner_of(&data).is_some() {
            "set"
        } else {
            "none"
        },
        int(&data, KEY_SIGNAL),
    ))
}

// --- the passcode furnace --------------------------------------------------

/// The furnace's screen: input and fuel above, the take-only output below, with the
/// vanilla furnace's four data slots (flame and arrow) driven by the tick.
pub(crate) fn furnace_screen() -> Screen {
    Screen {
        width: 176.0,
        height: 166.0,
        slots: vec![
            Some([56.0, 17.0]),  // input
            Some([56.0, 53.0]),  // fuel
            Some([116.0, 35.0]), // output
        ],
        inventory_y: 84.0,
        inventory_x: 8.0,
        own_labels: false,
        own_background: false,
        ..Screen::default()
    }
}

/// The furnace's container: input, fuel and output reachable from every face; hoppers
/// feed the first two and take from the last. The game's `minecraft:furnace` menu shows it.
pub(crate) fn furnace_container() -> ModContainer {
    let all = vec![FURNACE_INPUT, FURNACE_FUEL, FURNACE_OUTPUT];
    ModContainer {
        slots: FURNACE_SLOTS,
        faces: std::array::from_fn(|_| all.clone()),
        inputs: vec![FURNACE_INPUT, FURNACE_FUEL],
        outputs: vec![FURNACE_OUTPUT],
        menu: Some(FURNACE_MENU.to_owned()),
    }
}

/// The smoker's screen: the same three input/fuel/output slots as the furnace.
pub(crate) fn smoker_screen() -> Screen {
    furnace_screen()
}

/// The smoker's container: input, fuel and output, with its own content menu so
/// hoppers and a relaunch use the game's own block-backed container paths.
pub(crate) fn smoker_container() -> ModContainer {
    let all = vec![FURNACE_INPUT, FURNACE_FUEL, FURNACE_OUTPUT];
    ModContainer {
        slots: FURNACE_SLOTS,
        faces: std::array::from_fn(|_| all.clone()),
        inputs: vec![FURNACE_INPUT, FURNACE_FUEL],
        outputs: vec![FURNACE_OUTPUT],
        menu: Some(SMOKER_MENU.to_owned()),
    }
}

/// The saved furnace timing keys, named after `AbstractFurnaceBlockEntity`'s int fields.
const FURNACE_BURN: &str = "furnace_burn";
const FURNACE_BURN_TOTAL: &str = "furnace_burn_total";
const FURNACE_COOK: &str = "furnace_cook";
const FURNACE_COOK_TOTAL: &str = "furnace_cook_total";

fn read_furnace_state(nbt: &Compound) -> FurnaceState {
    FurnaceState {
        burn: int(nbt, FURNACE_BURN),
        burn_total: int(nbt, FURNACE_BURN_TOTAL),
        progress: int(nbt, FURNACE_COOK),
        total: int(nbt, FURNACE_COOK_TOTAL),
    }
}

fn write_furnace_state(nbt: &mut Compound, state: FurnaceState) {
    set_int(nbt, FURNACE_BURN, state.burn);
    set_int(nbt, FURNACE_BURN_TOTAL, state.burn_total);
    set_int(nbt, FURNACE_COOK, state.progress);
    set_int(nbt, FURNACE_COOK_TOTAL, state.total);
}

/// The game's own cooking recipe for one input stack in the machine's table (a
/// data pack's recipe included). A smoker matches `minecraft:smoking`; a furnace
/// matches `minecraft:smelting`. The cook time and output are the recipe's own,
/// never a multiplier applied by this port.
fn cooking(
    host: &dyn Host,
    level: LevelRef,
    stack: &ItemStack,
    kind: CookKind,
) -> Option<RecipeMatch> {
    static SMELTING: OnceLock<Option<Identifier>> = OnceLock::new();
    static SMOKING: OnceLock<Option<Identifier>> = OnceLock::new();
    let cache = match kind {
        CookKind::Furnace => &SMELTING,
        CookKind::Smoker => &SMOKING,
    };
    let recipe_type = cache
        .get_or_init(|| Identifier::parse(kind.recipe_type()).ok())
        .as_ref()?;
    level
        .recipe_for(host, recipe_type, &RecipeInput::Single(stack.clone()))
        .ok()
        .flatten()
}

/// Take one fuel item, keeping its crafting remainder (a lava bucket leaves a bucket).
fn consume_furnace_fuel(host: &dyn Host, items: &mut [Option<ItemStack>]) {
    let Some(fuel) = items.get(FURNACE_FUEL).and_then(|slot| slot.clone()) else {
        return;
    };
    let remainder_stack = host.item_crafting_remainder(&fuel);
    let Some(slot) = items.get_mut(FURNACE_FUEL) else {
        return;
    };
    let left = slot
        .as_ref()
        .map_or(0, |stack| stack.count().saturating_sub(1));
    if left == 0 {
        *slot = remainder_stack;
    } else if let Some(mut stack) = slot.clone()
        && stack.set_count(left).is_ok()
    {
        *slot = Some(stack);
    }
}

/// Move one input into the output slot and consume one input item.
fn smelt_furnace_item(items: &mut [Option<ItemStack>], result: &ItemStack) {
    match items.get_mut(FURNACE_OUTPUT).and_then(|slot| slot.as_mut()) {
        Some(output) => {
            let _ = output.set_count(output.count().saturating_add(result.count()));
        }
        None => items[FURNACE_OUTPUT] = Some(result.clone()),
    }
    if let Some(Some(mut input)) = items.get(FURNACE_INPUT).cloned() {
        let left = input.count().saturating_sub(1);
        if left == 0 {
            items[FURNACE_INPUT] = None;
        } else if input.set_count(left).is_ok() {
            items[FURNACE_INPUT] = Some(input);
        }
    }
}

/// One server tick of a passcode cooker: match the machine's own recipe table, burn the fuel
/// slot, write the four saved timing ints and follow `lit` with `isBurning`. The code gate is the
/// open permission; once the menu is open the machine runs as upstream's cooker does.
fn on_cooker_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>, kind: CookKind) {
    let pos = event.pos;
    let Some(level) = in_place_level(host) else {
        return;
    };
    if event.entity.items.len() < FURNACE_SLOTS {
        event.entity.items.resize(FURNACE_SLOTS, None);
    }
    if event.entity.data.len() < 4 {
        event.entity.data.resize(4, 0);
    }
    let recipe = event
        .entity
        .items
        .get(FURNACE_INPUT)
        .and_then(|slot| slot.as_ref())
        .and_then(|stack| cooking(&*host, level, stack, kind));
    let recipe_time = recipe.as_ref().map(|matched| matched.processing_time);
    let result = recipe.as_ref().map(|matched| matched.output.clone());
    let stored = event
        .entity
        .items
        .get(FURNACE_OUTPUT)
        .and_then(|slot| slot.as_ref());
    let output_ok = match (&result, stored) {
        (Some(_), None) => true,
        (Some(result), Some(stored)) => {
            let max = host.max_stack_size(result.item()).unwrap_or(64).min(64);
            stored.same_item(result)
                && stored.same_components(result)
                && stored.count().saturating_add(result.count()) <= max
        }
        (None, _) => false,
    };
    let fuel_time = event
        .entity
        .items
        .get(FURNACE_FUEL)
        .and_then(|slot| slot.as_ref())
        .and_then(|fuel| host.item_burn_time(fuel.item()))
        .map_or(0, |ticks| ticks.max(0) as u32);
    let has_input = event
        .entity
        .items
        .get(FURNACE_INPUT)
        .is_some_and(|slot| slot.as_ref().is_some_and(|stack| stack.count() > 0));

    let mut state = read_furnace_state(&event.entity.nbt);
    let step = furnace_tick(
        &mut state,
        FurnaceTick {
            has_input,
            recipe_time,
            fuel_time,
            output_ok,
        },
    );
    if step.consume_fuel {
        consume_furnace_fuel(&*host, &mut event.entity.items);
    }
    if step.smelt
        && let Some(result) = &result
    {
        smelt_furnace_item(&mut event.entity.items, result);
    }
    write_furnace_state(&mut event.entity.nbt, state);
    event.entity.data[0] = state.burn;
    event.entity.data[1] = state.burn_total;
    event.entity.data[2] = state.progress;
    event.entity.data[3] = state.total;
    let _ = host.set_block_property(
        pos,
        "lit",
        if state.is_burning() { "true" } else { "false" },
    );
}

/// The furnace cooks against `minecraft:smelting`.
pub(crate) fn on_furnace_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    on_cooker_tick(host, event, CookKind::Furnace);
}

/// The smoker cooks against `minecraft:smoking`, whose recipes have their own
/// (shorter, in vanilla) cook time and output count.
pub(crate) fn on_smoker_tick(host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
    on_cooker_tick(host, event, CookKind::Smoker);
}

/// The UUID `/securitycraft owner … stranger` writes: no player has it, so the
/// keypad has an owner who can never act. A harness value, not gameplay.
const HARNESS_STRANGER: u128 = 0xdead_beef_dead_beef_dead_beef_dead_beef;

/// What `/securitycraft owner` says when the argument is neither a name it knows
/// nor a 32-digit UUID.
const OWNER_USAGE: &str = "Usage: /securitycraft owner <x> <y> <z> <self|stranger>";

/// The usage line of the harness's allowlist editor.
const ALLOW_USAGE: &str = "Usage: /securitycraft allow <x> <y> <z> <self|stranger|32-hex>";
/// The usage line of the harness's denylist editor.
const DENY_USAGE: &str = "Usage: /securitycraft deny <x> <y> <z> <self|stranger|32-hex>";

/// `/securitycraft owner <pos> <self|stranger>`: changes a keypad's owner.
///
/// Upstream's owner changes through the Universal Owner Changer, and the keypad's
/// `onOwnerChanged` clears the passcode and its salt with it. This command exists
/// because a single-player harness cannot drive a second player, so the owner is the
/// only way to put a stranger in front of a keypad; it is a harness addition, not
/// gameplay, and is recorded as such.
fn set_owner(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    who: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    let owner = match who {
        "self" => asking.ok_or_else(|| "No player to make the owner.".to_owned())?,
        "stranger" => HARNESS_STRANGER,
        hex if hex.len() == 32 => {
            u128::from_str_radix(hex, 16).map_err(|_| OWNER_USAGE.to_owned())?
        }
        _ => return Err(OWNER_USAGE.to_owned()),
    };
    if block_at(&*host, level, pos) != KEYPAD {
        return Err("No keypad at that position.".to_owned());
    }
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    set_string(&mut data, KEY_OWNER, &format!("{owner:032x}"));
    // The command changes the owner and nothing else: upstream's Owner Changer also
    // resets the passcode (`onOwnerChanged`), but that block is not ported, and keeping
    // the code is what makes the "a stranger stands at a keypad that has a code" state
    // reachable for this harness. The screen's `mode` is the open client's intent —
    // upstream keeps it in the packet, not the block — so it is left alone too: a set
    // screen that outlives this change is exactly what the submit check refuses.
    let slots = data_slots(&*host, level, pos, &data, 0);
    entity
        .replace_data(host, data)
        .map_err(|_| "No keypad at that position.".to_owned())?;
    let _ = entity.set_data_slots(host, slots);
    if let Some(dimension) = level.dimension().id(&*host) {
        clear_keypad(&dimension, pos);
    }
    keypad_info(host, level, pos, asking).ok_or_else(|| "No keypad at that position.".to_owned())
}

/// `/securitycraft allow <pos> <self|stranger|32-hex>`: **sets** a keypad's installed
/// allowlist module to exactly one player. Upstream edits the module's `ListModuleData`
/// component in its customize screen, which a headless harness cannot open, so this
/// harness command writes the same list into the keypad's saved data. Replacing (rather
/// than appending) is deliberate: a single-player harness must be able to swap itself
/// for a stranger and get the other side of the check with one command. Only the owner
/// may edit it (upstream's `ModuleItem.useOn` owner gate), and the module must be
/// installed first. `self` is the acting player, `stranger` the harness's fixed
/// non-player UUID.
fn set_allow(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    who: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    let player = match who {
        "self" => asking,
        "stranger" => Some(HARNESS_STRANGER),
        hex if hex.len() == 32 => u128::from_str_radix(hex, 16).ok(),
        _ => None,
    }
    .ok_or_else(|| ALLOW_USAGE.to_owned())?;
    if block_at(&*host, level, pos) != KEYPAD {
        return Err("No keypad at that position.".to_owned());
    }
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    if !asking.is_some_and(|actor| may_set_code(owner_of(&data), actor)) {
        return Err("Only the keypad's owner can change its allowlist.".to_owned());
    }
    if !has_module(&data, ALLOWLIST_MODULE) {
        return Err("Install an allowlist module first.".to_owned());
    }
    let list = ListData::new().with_player(&format!("{player:032x}"));
    set_allowlist(&mut data, list.players());
    let slots = data_slots(&*host, level, pos, &data, 0);
    entity
        .replace_data(host, data)
        .map_err(|_| "No keypad at that position.".to_owned())?;
    let _ = entity.set_data_slots(host, slots);
    Ok(format!(
        "Allowlist now has {} player(s).",
        list.players().len()
    ))
}

/// `/securitycraft deny <pos> <self|stranger|32-hex>`: **sets** a keypad's installed
/// denylist module to exactly one player. The counterpart of [`set_allow`]: upstream
/// edits the `ListModuleData` component in a customize screen a headless harness
/// cannot open, so this harness command writes the same single player into the saved
/// data. Replacing is deliberate — `self` and `stranger` are the two sides of the deny
/// check. Only the owner may edit it, and the module must be installed first.
fn set_deny(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    who: &str,
    asking: Option<u128>,
) -> Result<String, String> {
    let player = match who {
        "self" => asking,
        "stranger" => Some(HARNESS_STRANGER),
        hex if hex.len() == 32 => u128::from_str_radix(hex, 16).ok(),
        _ => None,
    }
    .ok_or_else(|| DENY_USAGE.to_owned())?;
    if block_at(&*host, level, pos) != KEYPAD {
        return Err("No keypad at that position.".to_owned());
    }
    let entity = host
        .block_entity(level, pos)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    let mut data = entity
        .data(&*host)
        .ok_or_else(|| "No keypad at that position.".to_owned())?;
    if !asking.is_some_and(|actor| may_set_code(owner_of(&data), actor)) {
        return Err("Only the keypad's owner can change its denylist.".to_owned());
    }
    if !has_module(&data, DENYLIST_MODULE) {
        return Err("Install a denylist module first.".to_owned());
    }
    let list = ListData::new().with_player(&format!("{player:032x}"));
    set_denylist(&mut data, list.players());
    let slots = data_slots(&*host, level, pos, &data, 0);
    entity
        .replace_data(host, data)
        .map_err(|_| "No keypad at that position.".to_owned())?;
    let _ = entity.set_data_slots(host, slots);
    Ok(format!(
        "Denylist now has {} player(s).",
        list.players().len()
    ))
}

// --- the universal block modifier: reinforced <-> vanilla -------------------

/// The universal block remover: right-clicking a reinforced cube returns it to
/// its vanilla counterpart, retaining the block's owner/code state.
pub(crate) const REMOVER: &str = "securitycraft:universal_block_remover";
/// The universal block reinforcer: the reverse conversion. Its own recipe needs
/// the not-yet-ported `securitycraft:laser_block`, so only the item is carried.
pub(crate) const REINFORCER: &str = "securitycraft:universal_block_reinforcer_lvl1";
pub(crate) const REINFORCED_STONE: &str = "securitycraft:reinforced_stone";
pub(crate) const REINFORCED_IRON_BLOCK: &str = "securitycraft:reinforced_iron_block";
pub(crate) const REINFORCED_OAK_PLANKS: &str = "securitycraft:reinforced_oak_planks";
pub(crate) const REINFORCED_OAK_STAIRS: &str = "securitycraft:reinforced_oak_stairs";
pub(crate) const REINFORCED_OAK_LOG: &str = "securitycraft:reinforced_oak_log";
pub(crate) const REINFORCED_OAK_SLAB: &str = "securitycraft:reinforced_oak_slab";
pub(crate) const REINFORCED_OAK_FENCE_GATE: &str = "securitycraft:reinforced_oak_fence_gate";
pub(crate) const REINFORCED_OAK_FENCE: &str = "securitycraft:reinforced_oak_fence";
pub(crate) const REINFORCED_COBBLESTONE_WALL: &str = "securitycraft:reinforced_cobblestone_wall";
pub(crate) const REINFORCED_MOSSY_COBBLESTONE_WALL: &str =
    "securitycraft:reinforced_mossy_cobblestone_wall";
pub(crate) const REINFORCED_MOSSY_STONE_BRICK_WALL: &str =
    "securitycraft:reinforced_mossy_stone_brick_wall";
pub(crate) const REINFORCED_STONE_BRICK_WALL: &str = "securitycraft:reinforced_stone_brick_wall";
pub(crate) const REINFORCED_END_STONE_BRICK_WALL: &str =
    "securitycraft:reinforced_end_stone_brick_wall";
pub(crate) const REINFORCED_ANDESITE_WALL: &str = "securitycraft:reinforced_andesite_wall";
pub(crate) const REINFORCED_BLACKSTONE_WALL: &str = "securitycraft:reinforced_blackstone_wall";
pub(crate) const REINFORCED_BRICK_WALL: &str = "securitycraft:reinforced_brick_wall";
pub(crate) const REINFORCED_COBBLED_DEEPSLATE_WALL: &str =
    "securitycraft:reinforced_cobbled_deepslate_wall";
pub(crate) const REINFORCED_DEEPSLATE_BRICK_WALL: &str =
    "securitycraft:reinforced_deepslate_brick_wall";
pub(crate) const REINFORCED_DEEPSLATE_TILE_WALL: &str =
    "securitycraft:reinforced_deepslate_tile_wall";
pub(crate) const REINFORCED_DIORITE_WALL: &str = "securitycraft:reinforced_diorite_wall";
pub(crate) const REINFORCED_GRANITE_WALL: &str = "securitycraft:reinforced_granite_wall";
pub(crate) const REINFORCED_MUD_BRICK_WALL: &str = "securitycraft:reinforced_mud_brick_wall";
pub(crate) const REINFORCED_NETHER_BRICK_WALL: &str = "securitycraft:reinforced_nether_brick_wall";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_BRICK_WALL: &str =
    "securitycraft:reinforced_polished_blackstone_brick_wall";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_WALL: &str =
    "securitycraft:reinforced_polished_blackstone_wall";
pub(crate) const REINFORCED_POLISHED_DEEPSLATE_WALL: &str =
    "securitycraft:reinforced_polished_deepslate_wall";
pub(crate) const REINFORCED_POLISHED_TUFF_WALL: &str =
    "securitycraft:reinforced_polished_tuff_wall";
pub(crate) const REINFORCED_PRISMARINE_WALL: &str = "securitycraft:reinforced_prismarine_wall";
pub(crate) const REINFORCED_RED_NETHER_BRICK_WALL: &str =
    "securitycraft:reinforced_red_nether_brick_wall";
pub(crate) const REINFORCED_RED_SANDSTONE_WALL: &str =
    "securitycraft:reinforced_red_sandstone_wall";
pub(crate) const REINFORCED_SANDSTONE_WALL: &str = "securitycraft:reinforced_sandstone_wall";
pub(crate) const REINFORCED_TUFF_BRICK_WALL: &str = "securitycraft:reinforced_tuff_brick_wall";
pub(crate) const REINFORCED_TUFF_WALL: &str = "securitycraft:reinforced_tuff_wall";
pub(crate) const REINFORCED_TUFF: &str = "securitycraft:reinforced_tuff";
pub(crate) const REINFORCED_POLISHED_TUFF: &str = "securitycraft:reinforced_polished_tuff";
pub(crate) const REINFORCED_CHISELED_TUFF: &str = "securitycraft:reinforced_chiseled_tuff";
pub(crate) const REINFORCED_CHISELED_TUFF_BRICKS: &str =
    "securitycraft:reinforced_chiseled_tuff_bricks";
pub(crate) const REINFORCED_POLISHED_TUFF_SLAB: &str =
    "securitycraft:reinforced_polished_tuff_slab";
pub(crate) const REINFORCED_POLISHED_TUFF_STAIRS: &str =
    "securitycraft:reinforced_polished_tuff_stairs";
pub(crate) const REINFORCED_TUFF_BRICK_SLAB: &str = "securitycraft:reinforced_tuff_brick_slab";
pub(crate) const REINFORCED_TUFF_BRICK_STAIRS: &str = "securitycraft:reinforced_tuff_brick_stairs";
pub(crate) const REINFORCED_TUFF_BRICKS: &str = "securitycraft:reinforced_tuff_bricks";
pub(crate) const REINFORCED_TUFF_SLAB: &str = "securitycraft:reinforced_tuff_slab";
pub(crate) const REINFORCED_TUFF_STAIRS: &str = "securitycraft:reinforced_tuff_stairs";
pub(crate) const REINFORCED_ACACIA_SLAB: &str = "securitycraft:reinforced_acacia_slab";
pub(crate) const REINFORCED_ANDESITE_SLAB: &str = "securitycraft:reinforced_andesite_slab";
pub(crate) const REINFORCED_ACACIA_STAIRS: &str = "securitycraft:reinforced_acacia_stairs";
pub(crate) const REINFORCED_ANDESITE_STAIRS: &str = "securitycraft:reinforced_andesite_stairs";
pub(crate) const REINFORCED_BAMBOO_MOSAIC_STAIRS: &str =
    "securitycraft:reinforced_bamboo_mosaic_stairs";
pub(crate) const REINFORCED_BAMBOO_MOSAIC_SLAB: &str =
    "securitycraft:reinforced_bamboo_mosaic_slab";
pub(crate) const REINFORCED_BAMBOO_SLAB: &str = "securitycraft:reinforced_bamboo_slab";
pub(crate) const REINFORCED_BAMBOO_STAIRS: &str = "securitycraft:reinforced_bamboo_stairs";
pub(crate) const REINFORCED_BIRCH_SLAB: &str = "securitycraft:reinforced_birch_slab";
pub(crate) const REINFORCED_BIRCH_STAIRS: &str = "securitycraft:reinforced_birch_stairs";
pub(crate) const REINFORCED_BLACKSTONE_SLAB: &str = "securitycraft:reinforced_blackstone_slab";
pub(crate) const REINFORCED_BLACKSTONE_STAIRS: &str = "securitycraft:reinforced_blackstone_stairs";
pub(crate) const REINFORCED_BRICK_SLAB: &str = "securitycraft:reinforced_brick_slab";
pub(crate) const REINFORCED_BRICK_STAIRS: &str = "securitycraft:reinforced_brick_stairs";
pub(crate) const REINFORCED_CHERRY_SLAB: &str = "securitycraft:reinforced_cherry_slab";
pub(crate) const REINFORCED_CHERRY_STAIRS: &str = "securitycraft:reinforced_cherry_stairs";
pub(crate) const REINFORCED_COBBLED_DEEPSLATE_SLAB: &str =
    "securitycraft:reinforced_cobbled_deepslate_slab";
pub(crate) const REINFORCED_COBBLED_DEEPSLATE_STAIRS: &str =
    "securitycraft:reinforced_cobbled_deepslate_stairs";
pub(crate) const REINFORCED_COBBLESTONE_SLAB: &str = "securitycraft:reinforced_cobblestone_slab";
pub(crate) const REINFORCED_COBBLESTONE_STAIRS: &str =
    "securitycraft:reinforced_cobblestone_stairs";
pub(crate) const REINFORCED_CRIMSON_SLAB: &str = "securitycraft:reinforced_crimson_slab";
pub(crate) const REINFORCED_CRIMSON_STAIRS: &str = "securitycraft:reinforced_crimson_stairs";
pub(crate) const REINFORCED_CRYSTAL_QUARTZ_SLAB: &str =
    "securitycraft:reinforced_crystal_quartz_slab";
pub(crate) const REINFORCED_CRYSTAL_QUARTZ_STAIRS: &str =
    "securitycraft:reinforced_crystal_quartz_stairs";
pub(crate) const REINFORCED_CUT_COPPER_SLAB: &str = "securitycraft:reinforced_cut_copper_slab";
pub(crate) const REINFORCED_CUT_COPPER_STAIRS: &str = "securitycraft:reinforced_cut_copper_stairs";
pub(crate) const REINFORCED_CUT_RED_SANDSTONE_SLAB: &str =
    "securitycraft:reinforced_cut_red_sandstone_slab";
pub(crate) const REINFORCED_CUT_SANDSTONE_SLAB: &str =
    "securitycraft:reinforced_cut_sandstone_slab";
pub(crate) const REINFORCED_DARK_OAK_SLAB: &str = "securitycraft:reinforced_dark_oak_slab";
pub(crate) const REINFORCED_DARK_OAK_STAIRS: &str = "securitycraft:reinforced_dark_oak_stairs";
pub(crate) const REINFORCED_DARK_PRISMARINE_STAIRS: &str =
    "securitycraft:reinforced_dark_prismarine_stairs";
pub(crate) const REINFORCED_DARK_PRISMARINE_SLAB: &str =
    "securitycraft:reinforced_dark_prismarine_slab";
pub(crate) const REINFORCED_DEEPSLATE_BRICK_SLAB: &str =
    "securitycraft:reinforced_deepslate_brick_slab";
pub(crate) const REINFORCED_DEEPSLATE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_deepslate_brick_stairs";
pub(crate) const REINFORCED_DEEPSLATE_TILE_SLAB: &str =
    "securitycraft:reinforced_deepslate_tile_slab";
pub(crate) const REINFORCED_DEEPSLATE_TILE_STAIRS: &str =
    "securitycraft:reinforced_deepslate_tile_stairs";
pub(crate) const REINFORCED_DIORITE_SLAB: &str = "securitycraft:reinforced_diorite_slab";
pub(crate) const REINFORCED_DIORITE_STAIRS: &str = "securitycraft:reinforced_diorite_stairs";
pub(crate) const REINFORCED_END_STONE_BRICK_SLAB: &str =
    "securitycraft:reinforced_end_stone_brick_slab";
pub(crate) const REINFORCED_END_STONE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_end_stone_brick_stairs";
pub(crate) const REINFORCED_EXPOSED_CUT_COPPER_SLAB: &str =
    "securitycraft:reinforced_exposed_cut_copper_slab";
pub(crate) const REINFORCED_EXPOSED_CUT_COPPER_STAIRS: &str =
    "securitycraft:reinforced_exposed_cut_copper_stairs";
pub(crate) const REINFORCED_GRANITE_SLAB: &str = "securitycraft:reinforced_granite_slab";
pub(crate) const REINFORCED_GRANITE_STAIRS: &str = "securitycraft:reinforced_granite_stairs";
pub(crate) const REINFORCED_JUNGLE_SLAB: &str = "securitycraft:reinforced_jungle_slab";
pub(crate) const REINFORCED_JUNGLE_STAIRS: &str = "securitycraft:reinforced_jungle_stairs";
pub(crate) const REINFORCED_MANGROVE_SLAB: &str = "securitycraft:reinforced_mangrove_slab";
pub(crate) const REINFORCED_MANGROVE_STAIRS: &str = "securitycraft:reinforced_mangrove_stairs";
pub(crate) const REINFORCED_MOSSY_COBBLESTONE_SLAB: &str =
    "securitycraft:reinforced_mossy_cobblestone_slab";
pub(crate) const REINFORCED_MOSSY_COBBLESTONE_STAIRS: &str =
    "securitycraft:reinforced_mossy_cobblestone_stairs";
pub(crate) const REINFORCED_MOSSY_STONE_BRICK_SLAB: &str =
    "securitycraft:reinforced_mossy_stone_brick_slab";
pub(crate) const REINFORCED_MOSSY_STONE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_mossy_stone_brick_stairs";
pub(crate) const REINFORCED_MUD_BRICK_SLAB: &str = "securitycraft:reinforced_mud_brick_slab";
pub(crate) const REINFORCED_MUD_BRICK_STAIRS: &str = "securitycraft:reinforced_mud_brick_stairs";
pub(crate) const REINFORCED_NETHER_BRICK_SLAB: &str = "securitycraft:reinforced_nether_brick_slab";
pub(crate) const REINFORCED_NETHER_BRICK_STAIRS: &str =
    "securitycraft:reinforced_nether_brick_stairs";
pub(crate) const REINFORCED_NORMAL_STONE_SLAB: &str = "securitycraft:reinforced_normal_stone_slab";
pub(crate) const REINFORCED_OXIDIZED_CUT_COPPER_SLAB: &str =
    "securitycraft:reinforced_oxidized_cut_copper_slab";
pub(crate) const REINFORCED_OXIDIZED_CUT_COPPER_STAIRS: &str =
    "securitycraft:reinforced_oxidized_cut_copper_stairs";
pub(crate) const REINFORCED_POLISHED_ANDESITE_SLAB: &str =
    "securitycraft:reinforced_polished_andesite_slab";
pub(crate) const REINFORCED_POLISHED_ANDESITE_STAIRS: &str =
    "securitycraft:reinforced_polished_andesite_stairs";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_BRICK_SLAB: &str =
    "securitycraft:reinforced_polished_blackstone_brick_slab";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_polished_blackstone_brick_stairs";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_SLAB: &str =
    "securitycraft:reinforced_polished_blackstone_slab";
pub(crate) const REINFORCED_POLISHED_BLACKSTONE_STAIRS: &str =
    "securitycraft:reinforced_polished_blackstone_stairs";
pub(crate) const REINFORCED_POLISHED_DEEPSLATE_SLAB: &str =
    "securitycraft:reinforced_polished_deepslate_slab";
pub(crate) const REINFORCED_POLISHED_DEEPSLATE_STAIRS: &str =
    "securitycraft:reinforced_polished_deepslate_stairs";
pub(crate) const REINFORCED_POLISHED_DIORITE_SLAB: &str =
    "securitycraft:reinforced_polished_diorite_slab";
pub(crate) const REINFORCED_POLISHED_DIORITE_STAIRS: &str =
    "securitycraft:reinforced_polished_diorite_stairs";
pub(crate) const REINFORCED_POLISHED_GRANITE_STAIRS: &str =
    "securitycraft:reinforced_polished_granite_stairs";
pub(crate) const REINFORCED_PRISMARINE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_prismarine_brick_stairs";
pub(crate) const REINFORCED_PRISMARINE_STAIRS: &str = "securitycraft:reinforced_prismarine_stairs";
pub(crate) const REINFORCED_PURPUR_STAIRS: &str = "securitycraft:reinforced_purpur_stairs";
pub(crate) const REINFORCED_QUARTZ_STAIRS: &str = "securitycraft:reinforced_quartz_stairs";
pub(crate) const REINFORCED_RED_NETHER_BRICK_STAIRS: &str =
    "securitycraft:reinforced_red_nether_brick_stairs";
pub(crate) const REINFORCED_RED_SANDSTONE_STAIRS: &str =
    "securitycraft:reinforced_red_sandstone_stairs";
pub(crate) const REINFORCED_SANDSTONE_STAIRS: &str = "securitycraft:reinforced_sandstone_stairs";
pub(crate) const REINFORCED_SMOOTH_CRYSTAL_QUARTZ_STAIRS: &str =
    "securitycraft:reinforced_smooth_crystal_quartz_stairs";
pub(crate) const REINFORCED_SMOOTH_QUARTZ_STAIRS: &str =
    "securitycraft:reinforced_smooth_quartz_stairs";
pub(crate) const REINFORCED_SMOOTH_RED_SANDSTONE_STAIRS: &str =
    "securitycraft:reinforced_smooth_red_sandstone_stairs";
pub(crate) const REINFORCED_SMOOTH_SANDSTONE_STAIRS: &str =
    "securitycraft:reinforced_smooth_sandstone_stairs";
pub(crate) const REINFORCED_SPRUCE_STAIRS: &str = "securitycraft:reinforced_spruce_stairs";
pub(crate) const REINFORCED_STONE_BRICK_STAIRS: &str =
    "securitycraft:reinforced_stone_brick_stairs";
pub(crate) const REINFORCED_STONE_STAIRS: &str = "securitycraft:reinforced_stone_stairs";
pub(crate) const REINFORCED_WARPED_STAIRS: &str = "securitycraft:reinforced_warped_stairs";
pub(crate) const REINFORCED_WEATHERED_CUT_COPPER_STAIRS: &str =
    "securitycraft:reinforced_weathered_cut_copper_stairs";

/// A fixed salt for the harness-only code readout: the state lives in process
/// memory, never in a saved compound, so no plaintext code reaches disk.
const REINFORCED_HARNESS_SALT: &str = "00112233445566778899aabbccddeeff";

/// Position of a converted block, including the level: a keypad in another
/// dimension is a different block (the same session rule the keypad uses).
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
struct ReinforcedKey {
    dimension: String,
    pos: [i32; 3],
}

/// The state a universal modifier carries across a conversion: the block's owner
/// (the placer) and a salted digest of its code. Upstream saves this in the block
/// entity's compound (`convertStateWhileRetainingData`); the simple reinforced
/// cubes have no block entity, so the port keeps it by position and restores it
/// after the swap (recorded as a deviation in `notes.md`).
#[derive(Clone, Debug, Default)]
struct ReinforcedState {
    owner: Option<u128>,
    code: Option<String>,
}

fn reinforced() -> MutexGuard<'static, BTreeMap<ReinforcedKey, ReinforcedState>> {
    static STATE: OnceLock<Mutex<BTreeMap<ReinforcedKey, ReinforcedState>>> = OnceLock::new();
    STATE
        .get_or_init(|| Mutex::new(BTreeMap::new()))
        .lock()
        .expect("reinforced state lock poisoned")
}

fn reinforced_key(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> Option<ReinforcedKey> {
    Some(ReinforcedKey {
        dimension: level.dimension().id(host)?,
        pos,
    })
}

/// A reinforced block's item records its placer as owner, as upstream's
/// `IOwnable` does on placement. This is the same write the keypad's item makes.
pub(crate) fn on_reinforced_placed(
    host: &mut dyn ServerHost,
    event: &mut OnBlockPlacedByEvent<'_>,
) {
    let Some(level) = in_place_level(host) else {
        return;
    };
    let Some(key) = reinforced_key(&*host, level, event.pos) else {
        return;
    };
    if let Some(owner) = event.placer.map(|placer| placer.uuid()) {
        reinforced().entry(key).or_default().owner = Some(owner);
    }
}

/// The conversion itself, shared by the tools' `ItemPart::use_on` and the
/// fence/fence-gate block-scoped `use_item_on`. Upstream's `convertBlock` starts
/// from the target's default state and copies every property the target also
/// has; the serialised source state and `block_state_id` reproduce that.
fn convert_at(
    host: &mut dyn ServerHost,
    pos: [i32; 3],
    player: u128,
    to_reinforced: bool,
) -> Option<InteractionResult> {
    let level = in_place_level(host)?;
    let from = block_at(&*host, level, pos);
    let target = crate::runtime::converted_block(&from, to_reinforced)?;
    let key = reinforced_key(&*host, level, pos)?;
    // Upstream refuses when an existing block is owned by neither the acting
    // player nor the dispenser's owner. The simple cubes are unowned here.
    let saved = {
        let state = reinforced();
        let entry = state.get(&key);
        if !may_convert(entry.and_then(|e| e.owner), player) {
            return Some(InteractionResult::Fail);
        }
        entry.cloned().unwrap_or_default()
    };
    let target_name = host
        .block_state_string(level.block_state(&*host, pos)?)
        .map(|source| converted_state(&source, target))
        .unwrap_or_else(|| target.to_owned());
    let state_id = host.block_state_id(&target_name)?;
    let flags = BlockUpdateFlags::NEIGHBORS | BlockUpdateFlags::CLIENTS;
    if !level.set_block(host, pos, state_id, flags).unwrap_or(false) {
        return Some(InteractionResult::Fail);
    }
    // Save → swap → load back: the state rides the position through the
    // conversion, exactly as the retained compound does upstream.
    reinforced().insert(key, saved);
    Some(InteractionResult::SuccessServer)
}

/// `ItemPart::use_on` for the two universal tools: a reinforced cube converts to
/// its vanilla counterpart under the remover, and back under the reinforcer. A
/// block with no counterpart (a plain vanilla block under the remover) answers
/// `None`, so the click passes through and the block is untouched — the
/// differential the in-game leg asserts.
pub(crate) fn on_conversion_use(
    host: HostSide,
    event: &mut UseOnEvent<'_>,
    to_reinforced: bool,
) -> Option<InteractionResult> {
    let HostSide::Server(host) = host else {
        return None;
    };
    convert_at(host, event.pos, event.player, to_reinforced)
}

/// `BlockPart::use_item_on` for a click-consuming block pair (the fence gate
/// and the fence). Such a block has its own `useItemOn`, so the tool item's
/// `use_on` is never reached (measured in game for the gate): upstream's
/// `convertBlock` still has to run, so the block-scoped hook is the supported
/// surface. Only a click holding one of the two universal tools converts;
/// every other click keeps the block's vanilla behaviour.
pub(crate) fn on_click_consuming_block_use(
    host: &mut dyn ServerHost,
    click: &mod_api::BlockClick<'_>,
) -> Option<InteractionResult> {
    let to_reinforced = match click.stack?.item().id(&*host).as_str() {
        REINFORCER => true,
        REMOVER => false,
        _ => return None,
    };
    convert_at(host, click.pos, click.player, to_reinforced)
}

// --- BlockReinforcerMenu ----------------------------------------------------

/// The reinforcer's menu is a one-row container: upstream's `BlockReinforcerMenu`
/// has a two-slot `SimpleContainer` (input at 0, read-only result at 1) in front
/// of the player's 36 inventory slots. The SDK opens a chest menu, so the first
/// two of its nine storage slots stand in for that pair and the rest stay empty.
const REINFORCER_MENU_ROWS: u8 = 1;
const REINFORCER_MENU_SLOTS: usize = 9;
const REINFORCER_MENU_TITLE: &str = "Block Reinforcer";
const REINFORCER_INPUT_SLOT: usize = 0;
const REINFORCER_RESULT_SLOT: usize = 1;

/// The reinforcer windows currently open, keyed by player and window id (the
/// same shape refinedstorage uses: `menu_clicked` swaps no acting player in).
fn reinforcer_menus() -> MutexGuard<'static, Vec<(u128, i32)>> {
    static MENUS: OnceLock<Mutex<Vec<(u128, i32)>>> = OnceLock::new();
    MENUS
        .get_or_init(|| Mutex::new(Vec::new()))
        .lock()
        .expect("reinforcer menu lock poisoned")
}

/// `ItemPart::use_item` for the lvl1 reinforcer: open its menu, as upstream's
/// `UniversalBlockReinforcerItem.use` does (`player.openMenu`). Only the lvl1
/// tool opens it here; the remover's unreinforcing conversion stays a direct
/// `use_on` (a gap recorded in `notes.md`).
pub(crate) fn on_reinforcer_use(
    host: HostSide<'_>,
    event: &mut UseItemEvent<'_>,
) -> Option<InteractionResult> {
    let HostSide::Server(host) = host else {
        return None;
    };
    let Ok(Some(window)) = host.open_menu(
        event.player,
        REINFORCER_MENU_ROWS,
        Text::literal(REINFORCER_MENU_TITLE),
        vec![None; REINFORCER_MENU_SLOTS],
        MenuReplace::InPlace,
    ) else {
        return Some(InteractionResult::Fail);
    };
    reinforcer_menus().push((event.player, window));
    Some(InteractionResult::Consume)
}

/// `Hooks::menu_clicked` for a reinforcer window. After the vanilla chest menu
/// has applied the click, keep the two-slot invariant upstream's slots enforce:
/// the result mirrors the input's converted counterpart, and taking a result
/// shrinks the input by the count taken. `menu_set_items` writes the whole
/// storage in one transaction, leaving the cursor (the taken result) alone.
/// The last written state of each open reinforcer menu, for the harness readout.
/// The headless harness cannot read a mod-opened menu with `ctl menu`, so the
/// server keeps the same two-slot state it wrote to the game (`menu_set_items`).
#[derive(Clone, Debug, Default)]
struct ReinforcerMenuState {
    input: Option<(String, u32)>,
    result: Option<(String, u32)>,
}

fn reinforcer_state() -> MutexGuard<'static, BTreeMap<(u128, i32), ReinforcerMenuState>> {
    static STATE: OnceLock<Mutex<BTreeMap<(u128, i32), ReinforcerMenuState>>> = OnceLock::new();
    STATE
        .get_or_init(|| Mutex::new(BTreeMap::new()))
        .lock()
        .expect("reinforcer state lock poisoned")
}

fn describe_slot(
    items: &[Option<ItemStack>],
    slot: usize,
    host: &dyn Host,
) -> Option<(String, u32)> {
    items
        .get(slot)
        .and_then(|stack| stack.as_ref())
        .map(|stack| (stack.item().id(host).to_owned(), stack.count()))
}

/// The one menu rule, shared by the real `menu_clicked` hook and the harness
/// controls: given the input slot and the count taken out of the result slot,
/// produce the 9 storage slots. `menu_take` shrinks the input; the result is the
/// input's converted counterpart, capped by the tool's remaining durability.
fn reinforcer_items(
    host: &dyn ServerHost,
    input: Option<ItemStack>,
    taken: u32,
) -> Vec<Option<ItemStack>> {
    let input = if taken > 0 {
        let left = menu_take(input.as_ref().map_or(0, |stack| stack.count()), taken);
        if left == 0 {
            None
        } else {
            input.and_then(|stack| ItemStack::new(stack.item(), left))
        }
    } else {
        input
    };
    let result = input
        .as_ref()
        .and_then(|stack| {
            let id = stack.item().id(host);
            crate::runtime::converted_block(&id, true).map(|target| (target, stack.count()))
        })
        .and_then(|(target, count)| {
            let key = host.item_key(&Identifier::parse(target).ok()?)?;
            ItemStack::new(key, menu_result_count(count, None))
        });

    let mut items = vec![None; REINFORCER_MENU_SLOTS];
    items[REINFORCER_INPUT_SLOT] = input;
    items[REINFORCER_RESULT_SLOT] = result;
    items
}

/// Write a computed storage to the live menu and remember its two slots for the
/// harness readout. The game gets the same bytes the readout describes.
fn apply_reinforcer_items(
    host: &mut dyn ServerHost,
    uuid: u128,
    window: i32,
    items: Vec<Option<ItemStack>>,
) {
    let state = ReinforcerMenuState {
        input: describe_slot(&items, REINFORCER_INPUT_SLOT, host),
        result: describe_slot(&items, REINFORCER_RESULT_SLOT, host),
    };
    let _ = host.menu_set_items(uuid, window, items);
    reinforcer_state().insert((uuid, window), state);
}

/// `Hooks::menu_clicked` for a reinforcer window. After the click, the result
/// mirrors the input's converted counterpart and taking a result shrinks the
/// input (upstream's two `Slot` classes). The cursor is left alone, so a taken
/// result stays in the player's hand.
pub(crate) fn on_reinforcer_menu_clicked(host: &mut dyn ServerHost, event: &MenuClickedEvent) {
    if !reinforcer_menus()
        .iter()
        .any(|&(uuid, window)| uuid == event.uuid && window == event.window)
    {
        return;
    }
    let Some(menu) = host.menu(event.uuid, event.window) else {
        return;
    };
    let input = menu.slot(host, REINFORCER_INPUT_SLOT).flatten();
    let carried = menu.carried(host).flatten();
    let target = input.as_ref().and_then(|stack| {
        let id = stack.item().id(&*host);
        crate::runtime::converted_block(&id, true)
    });
    let result_key = target.and_then(|id| host.item_key(&Identifier::parse(id).ok()?));
    let took_result = result_key.is_some()
        && menu.slot(host, REINFORCER_RESULT_SLOT).flatten().is_none()
        && carried
            .as_ref()
            .is_some_and(|stack| Some(stack.item()) == result_key);
    let taken = if took_result {
        carried.map_or(0, |stack| stack.count())
    } else {
        0
    };
    let items = reinforcer_items(host, input, taken);
    apply_reinforcer_items(host, event.uuid, event.window, items);
}

fn show(text: Option<(String, u32)>) -> String {
    text.map_or_else(|| "empty".to_owned(), |(id, count)| format!("{id}x{count}"))
}

/// Harness readout of the open reinforcer menu, as one chat line:
/// `securitycraft reinforcer window=<id> input=<id>x<count> result=<id>x<count>`.
/// A headless harness cannot type into a screen or read a mod-opened menu with
/// `ctl menu`, so this is a harness addition (precedent: `/securitycraft info`).
pub(crate) fn reinforcer_menu_info(host: &dyn ServerHost, uuid: u128) -> String {
    let Some(&(player, window)) = reinforcer_menus()
        .iter()
        .find(|&&(player, _)| player == uuid)
    else {
        return "securitycraft reinforcer no-menu".to_owned();
    };
    let _ = host;
    let state = reinforcer_state()
        .get(&(player, window))
        .cloned()
        .unwrap_or_default();
    format!(
        "securitycraft reinforcer window={window} input={} result={}",
        show(state.input),
        show(state.result)
    )
}

/// Harness control standing in for a click that puts `count` vanilla oak
/// stairs into the lvl1 menu's input slot (the headless harness cannot click a
/// mod-opened menu). Uses the same `reinforcer_items` rule as `menu_clicked`.
pub(crate) fn put_reinforcer_input(host: &mut dyn ServerHost, uuid: u128, count: u32) -> String {
    let Some(&(player, window)) = reinforcer_menus()
        .iter()
        .find(|&&(player, _)| player == uuid)
    else {
        return "Open the reinforcer menu first.".to_owned();
    };
    // Upstream's lvl1 `BlockReinforcerMenu` is the reinforcing direction: its
    // input slot accepts a vanilla block with a reinforced counterpart and its
    // result shows the reinforced block (`isReinforcing = true`).
    let Ok(id) = Identifier::parse("minecraft:oak_stairs") else {
        return "The stairs id is invalid.".to_owned();
    };
    let Some(key) = host.item_key(&id) else {
        return "The stairs item is unknown.".to_owned();
    };
    let Some(stack) = ItemStack::new(key, count) else {
        return "That count cannot be represented.".to_owned();
    };
    let items = reinforcer_items(host, Some(stack), 0);
    apply_reinforcer_items(host, player, window, items);
    format!("Put {count} vanilla stairs into the menu input.")
}

/// Harness control standing in for taking the result slot: shrinks the input by
/// the result's count through the same rule `menu_clicked` uses.
pub(crate) fn take_reinforcer_result(host: &mut dyn ServerHost, uuid: u128) -> String {
    let Some(&(player, window)) = reinforcer_menus()
        .iter()
        .find(|&&(player, _)| player == uuid)
    else {
        return "Open the reinforcer menu first.".to_owned();
    };
    let state = reinforcer_state()
        .get(&(player, window))
        .cloned()
        .unwrap_or_default();
    let taken = state.result.map_or(0, |(_, count)| count);
    // `host.menu()` cannot resolve a menu opened by `open_menu` in this harness
    // (the same reason `ctl menu` reports the inventory), so the input comes
    // from the state this server wrote when the input slot was filled. It is
    // the state the `rmenu` readout describes, so the count is not invented.
    let input = state.input.and_then(|(id, count)| {
        let parsed = Identifier::parse(&id).ok()?;
        let key = host.item_key(&parsed)?;
        ItemStack::new(key, count)
    });
    let items = reinforcer_items(host, input, taken);
    apply_reinforcer_items(host, player, window, items);
    format!("Took the result ({taken}); the input was consumed by the same count.")
}

/// Harness control: open the lvl1 reinforcer's menu directly (right-clicking it
/// in the air reaches the same `use_item` path, but the headless harness cannot
/// swing an item in the air reliably).
pub(crate) fn open_reinforcer_menu(host: &mut dyn ServerHost, uuid: u128) -> String {
    let Ok(Some(window)) = host.open_menu(
        uuid,
        REINFORCER_MENU_ROWS,
        Text::literal(REINFORCER_MENU_TITLE),
        vec![None; REINFORCER_MENU_SLOTS],
        MenuReplace::InPlace,
    ) else {
        return "The reinforcer menu could not open.".to_owned();
    };
    reinforcer_menus().push((uuid, window));
    format!("Reinforcer menu opened (window {window}).")
}

/// Harness control: set the code of a carried reinforced block. A headless
/// harness cannot type into upstream's passcode panel; the readout is a harness
/// addition, not gameplay (precedent: `/securitycraft cset`).
fn set_reinforced_code(
    host: &mut dyn ServerHost,
    level: LevelRef,
    pos: [i32; 3],
    code: &str,
    asking: Option<u128>,
) -> String {
    if !valid_code(code) {
        return "The code must be 4 to 20 ASCII digits.".to_owned();
    }
    let Some(digest) = hash_code(code, REINFORCED_HARNESS_SALT) else {
        return "The code must be 4 to 20 ASCII digits.".to_owned();
    };
    let Some(key) = reinforced_key(&*host, level, pos) else {
        return "No level at that position.".to_owned();
    };
    let mut state = reinforced();
    let entry = state.entry(key).or_default();
    if entry.owner.is_none() {
        entry.owner = asking;
    }
    entry.code = Some(digest);
    "Code stored.".to_owned()
}

/// Harness readout of the state riding a reinforced block across a conversion.
fn reinforced_info(host: &dyn Host, level: LevelRef, pos: [i32; 3]) -> Option<String> {
    let block = block_at(host, level, pos);
    let key = reinforced_key(host, level, pos)?;
    let state = reinforced().get(&key).cloned().unwrap_or_default();
    Some(format!(
        "securitycraft reinforced {block} owner={} code={}",
        if state.owner.is_some() { "set" } else { "none" },
        if state.code.is_some() { "set" } else { "none" }
    ))
}

/// The level the reinforcer harness commands (`rinfo`/`rmenu`/`ropen`/`rput`/`rtake`) are
/// registered at and gated on: 2, the game-master level `/data get block` needs (PR #1805 review:
/// level 0 let any player probe any block with `rinfo` and conjure items into a live reinforcer
/// menu with `rput`/`ropen` without consuming inventory).
pub(crate) const OPERATOR_LEVEL: u8 = 2;

/// Whether a command source may use a reinforcer harness command: an operator (level 2 or
/// above), or the console (which always carries level 4).
pub(crate) fn may_use_reinforcer_command(permission: mod_api::PermissionLevel) -> bool {
    permission.level() >= OPERATOR_LEVEL
}

/// Answers a `/securitycraft` invocation, or `None` when it is not one.
pub(crate) fn command(
    host: &mut dyn ServerHost,
    event: &mut mod_api::RunModCommandEvent<'_>,
) -> Option<String> {
    let invocation = event.command;
    let asking = match event.source {
        mod_api::CommandSource::Player { player, .. } => Some(player.uuid()),
        _ => None,
    };
    let literals: Vec<&str> = invocation.literals.iter().map(String::as_str).collect();
    // Defence in depth behind the `Command::op` registration (PR #1805): the dispatcher turns a
    // below-level player away first, and this check answers a source that reaches the handler
    // some other way (a function, a future dispatcher change) before any block is probed or any
    // item conjured into a live menu.
    if matches!(
        literals.as_slice(),
        ["securitycraft", "rinfo"]
            | ["securitycraft", "rmenu"]
            | ["securitycraft", "ropen"]
            | ["securitycraft", "rput"]
            | ["securitycraft", "rtake"]
    ) && !may_use_reinforcer_command(event.source.permission())
    {
        return Some(format!(
            "securitycraft {} needs an operator (permission level {OPERATOR_LEVEL}).",
            literals[1]
        ));
    }
    match literals.as_slice() {
        ["securitycraft", "info"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some("Usage: /securitycraft info <x> <y> <z>".to_owned());
            };
            let pos = *pos;
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(
                keypad_info(host, level, pos, asking)
                    .unwrap_or_else(|| "No keypad at that position.".to_owned()),
            )
        }
        ["securitycraft", "code"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some("Usage: /securitycraft code <x> <y> <z> <digits>".to_owned());
            };
            let pos = *pos;
            let Some(mod_api::CommandArgumentValue::String(code)) = invocation.argument("code")
            else {
                return Some("Usage: /securitycraft code <x> <y> <z> <digits>".to_owned());
            };
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(set_code(host, level, pos, code, asking).unwrap_or_else(|line| line))
        }
        ["securitycraft", "owner"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some(OWNER_USAGE.to_owned());
            };
            let pos = *pos;
            let Some(mod_api::CommandArgumentValue::String(who)) = invocation.argument("who")
            else {
                return Some(OWNER_USAGE.to_owned());
            };
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(set_owner(host, level, pos, who, asking).unwrap_or_else(|line| line))
        }
        ["securitycraft", "allow"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some(ALLOW_USAGE.to_owned());
            };
            let pos = *pos;
            let Some(mod_api::CommandArgumentValue::String(who)) = invocation.argument("who")
            else {
                return Some(ALLOW_USAGE.to_owned());
            };
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(set_allow(host, level, pos, who, asking).unwrap_or_else(|line| line))
        }
        ["securitycraft", "deny"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some(DENY_USAGE.to_owned());
            };
            let pos = *pos;
            let Some(mod_api::CommandArgumentValue::String(who)) = invocation.argument("who")
            else {
                return Some(DENY_USAGE.to_owned());
            };
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(set_deny(host, level, pos, who, asking).unwrap_or_else(|line| line))
        }
        ["securitycraft", "rset"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some("Usage: /securitycraft rset <x> <y> <z> <digits>".to_owned());
            };
            let pos = *pos;
            let Some(mod_api::CommandArgumentValue::String(code)) = invocation.argument("code")
            else {
                return Some("Usage: /securitycraft rset <x> <y> <z> <digits>".to_owned());
            };
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            Some(set_reinforced_code(host, level, pos, code, asking))
        }
        ["securitycraft", "rinfo"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some("Usage: /securitycraft rinfo <x> <y> <z>".to_owned());
            };
            let pos = *pos;
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            reinforced_info(host, level, pos)
        }
        ["securitycraft", "rmenu"] => Some(match asking {
            Some(uuid) => reinforcer_menu_info(host, uuid),
            None => "Only a player may read the reinforcer menu.".to_owned(),
        }),
        ["securitycraft", "ropen"] => Some(match asking {
            Some(uuid) => open_reinforcer_menu(host, uuid),
            None => "Only a player may open the reinforcer menu.".to_owned(),
        }),
        ["securitycraft", "rput"] => {
            let Some(mod_api::CommandArgumentValue::Integer(count)) = invocation.argument("count")
            else {
                return Some("Usage: /securitycraft rput <count>".to_owned());
            };
            Some(match (asking, u32::try_from(*count)) {
                (Some(uuid), Ok(count)) => put_reinforcer_input(host, uuid, count),
                (None, _) => "Only a player may use the reinforcer menu.".to_owned(),
                (_, Err(_)) => "The count must be positive.".to_owned(),
            })
        }
        ["securitycraft", "rtake"] => Some(match asking {
            Some(uuid) => take_reinforcer_result(host, uuid),
            None => "Only a player may take the reinforcer result.".to_owned(),
        }),
        ["securitycraft", "cset"] | ["securitycraft", "copen"] | ["securitycraft", "cinfo"] => {
            let Some(mod_api::CommandArgumentValue::BlockPos(pos)) = invocation.argument("pos")
            else {
                return Some("Usage: /securitycraft cset|copen|cinfo <x> <y> <z>".to_owned());
            };
            let pos = *pos;
            let level = host
                .levels()
                .list_levels()
                .into_iter()
                .find(|level| level.dimension() == invocation.dimension)?;
            match literals[1] {
                "cinfo" => {
                    let block = block_at(host, level, pos);
                    if block == TRAPDOOR || block == KEYPAD_DOOR {
                        gate_info(host, level, pos)
                    } else {
                        container_info(host, level, pos)
                    }
                }
                "cset" => {
                    let Some(mod_api::CommandArgumentValue::String(code)) =
                        invocation.argument("code")
                    else {
                        return Some("Usage: /securitycraft cset <x> <y> <z> <digits>".to_owned());
                    };
                    Some(set_container_code(host, level, pos, code, asking).unwrap_or_else(|e| e))
                }
                _ => {
                    let Some(mod_api::CommandArgumentValue::String(code)) =
                        invocation.argument("code")
                    else {
                        return Some("Usage: /securitycraft copen <x> <y> <z> <digits>".to_owned());
                    };
                    Some(unlock_container(host, level, pos, code, asking).unwrap_or_else(|e| e))
                }
            }
        }
        _ => None,
    }
}

/// The command's answer, routed to its originating source (the swapped-in
/// player, the console, a command block) as the command service does.
pub(crate) fn feedback(host: &mut dyn ServerHost, line: &str) {
    let _ = host.commands().feedback(Text::literal(line));
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_typed_digits_live_outside_the_saved_compound() {
        let session = Session::new("minecraft:overworld", [3, 64, 5], 71);
        // What the block entity saves starts empty and stays empty: the digits a
        // player types go to the transient store only.
        let nbt = Compound::new();
        let mut entry = Entry::new();
        for digit in [1, 2, 3, 4] {
            entry.push(digit);
        }
        store_entry(&session, &entry);
        assert_eq!(
            entry_at(&session),
            entry,
            "the screen can read what was typed"
        );
        assert_eq!(
            string(&nbt, KEY_ENTRY),
            None,
            "a typed passcode is never written to the saved block entity"
        );
        // Enter clears it, and an empty entry is forgotten rather than stored.
        store_entry(&session, &Entry::new());
        assert!(entry_at(&session).is_empty());
    }

    #[test]
    fn a_session_is_the_world_the_player_and_the_keypad() {
        let a = Session::new("minecraft:overworld", [5, 64, 5], 81);
        let b = Session::new("minecraft:overworld", [5, 64, 5], 82);
        let c = Session::new("minecraft:the_nether", [5, 64, 5], 81);
        let mut typed = Entry::new();
        for digit in [1, 2, 3, 4] {
            typed.push(digit);
        }
        store_entry(&a, &typed);
        assert_eq!(entry_at(&a).text(), "1234");
        assert!(
            entry_at(&b).is_empty(),
            "another player at the same keypad sees no digits"
        );
        assert!(
            entry_at(&c).is_empty(),
            "the same coordinates in another dimension are another keypad"
        );

        // Closing a menu (or leaving) drops only that player's sessions.
        clear_player(81);
        assert!(entry_at(&a).is_empty(), "the closed session is gone");
        assert!(entry_at(&c).is_empty(), "the other dimension's too");

        // Re-setting a keypad drops every session at it.
        let mut other = Entry::new();
        other.push(7);
        store_entry(&b, &other);
        assert_eq!(entry_at(&b).text(), "7");
        clear_keypad("minecraft:overworld", [5, 64, 5]);
        assert!(entry_at(&b).is_empty(), "no stale entry survives a re-set");
    }

    #[test]
    fn a_legacy_saved_entry_is_scrubbed_not_read() {
        let mut nbt = Compound::new();
        set_string(&mut nbt, KEY_ENTRY, "1234");
        scrub_legacy_entry(&mut nbt);
        assert_eq!(
            string(&nbt, KEY_ENTRY),
            None,
            "an older save's plaintext entry does not survive the keypad's tick"
        );
    }

    #[test]
    fn two_keypads_keep_their_own_digits() {
        let first = Session::new("minecraft:overworld", [1, 64, 1], 91);
        let second = Session::new("minecraft:overworld", [2, 64, 2], 91);
        let mut one = Entry::new();
        one.push(7);
        let mut two = Entry::new();
        two.push(9);
        two.push(9);
        store_entry(&first, &one);
        store_entry(&second, &two);
        assert_eq!(entry_at(&first).text(), "7");
        assert_eq!(entry_at(&second).text(), "99");
        store_entry(&first, &Entry::new());
        store_entry(&second, &Entry::new());
    }

    #[test]
    fn an_owner_uuid_round_trips_through_the_saved_string() {
        let uuid = 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef_u128;
        let mut nbt = Compound::new();
        set_string(&mut nbt, KEY_OWNER, &format!("{uuid:032x}"));
        assert_eq!(owner_of(&nbt), Some(uuid));
        assert_eq!(
            string(&nbt, KEY_OWNER).as_deref(),
            Some("0123456789abcdef0123456789abcdef")
        );
        // A corrupt or missing owner reads as unowned, not as a UUID that matches someone.
        set_string(&mut nbt, KEY_OWNER, "not-a-uuid");
        assert_eq!(owner_of(&nbt), None);
        assert_eq!(owner_of(&Compound::new()), None);
    }

    #[test]
    fn a_module_is_installed_once_and_read_back() {
        let mut nbt = Compound::new();
        assert!(!has_module(&nbt, HARMING_MODULE));
        add_module(&mut nbt, HARMING_MODULE);
        add_module(&mut nbt, HARMING_MODULE);
        assert_eq!(modules(&nbt), vec![HARMING_MODULE.to_owned()]);
        assert!(has_module(&nbt, HARMING_MODULE));
        // A corrupt saved value is ignored rather than read as a module.
        set_int(&mut nbt, KEY_MODULES, 1);
        assert!(!has_module(&nbt, HARMING_MODULE));
    }

    #[test]
    fn the_modules_drop_from_the_saved_list_without_a_loot_roll() {
        // A level-side removal (`/setblock`, a piston, an explosion) rolls no
        // loot and has no breaker, so the module drop cannot come from
        // `block_drops`; it is read from the block entity before the removal.
        let mut nbt = Compound::new();
        add_module(&mut nbt, HARMING_MODULE);
        assert_eq!(
            dropped_module_ids(&modules(&nbt)),
            vec![HARMING_MODULE.to_owned()],
            "an installed module is dropped by the removal itself"
        );
        // A keypad with no module drops nothing, and a corrupt saved value is
        // not read as a module.
        assert!(dropped_module_ids(&modules(&Compound::new())).is_empty());
        let mut corrupt = Compound::new();
        set_int(&mut corrupt, KEY_MODULES, 1);
        assert!(dropped_module_ids(&modules(&corrupt)).is_empty());

        // The list is kept before the removal and taken by it exactly once.
        let overworld = "minecraft:overworld";
        let nether = "minecraft:the_nether";
        remember_modules(overworld, [5, 64, 5], modules(&nbt));
        assert_eq!(
            take_modules(overworld, [5, 64, 5]),
            vec![HARMING_MODULE.to_owned()]
        );
        assert!(
            take_modules(overworld, [5, 64, 5]).is_empty(),
            "one removal drops one list"
        );
        // A new block at the position forgets an older keypad's list.
        remember_modules(overworld, [6, 64, 6], modules(&nbt));
        forget_modules(overworld, [6, 64, 6]);
        assert!(take_modules(overworld, [6, 64, 6]).is_empty());
        // The same coordinates in another dimension are another keypad.
        remember_modules(nether, [5, 64, 5], modules(&nbt));
        assert!(take_modules(overworld, [5, 64, 5]).is_empty());
        assert_eq!(
            take_modules(nether, [5, 64, 5]),
            vec![HARMING_MODULE.to_owned()]
        );
    }

    #[test]
    fn an_allowlist_round_trips_through_the_saved_compound() {
        // The harness writes player keys to the saved list; the allow branch reads
        // them back through the pure rules. A corrupt value grants nobody access.
        let mut nbt = Compound::new();
        add_module(&mut nbt, ALLOWLIST_MODULE);
        assert!(has_module(&nbt, ALLOWLIST_MODULE));
        set_allowlist(&mut nbt, &["0123456789abcdef0123456789abcdef".to_owned()]);
        let data = allow_data(&nbt);
        assert!(is_allowed(
            has_module(&nbt, ALLOWLIST_MODULE),
            &data,
            "0123456789abcdef0123456789abcdef"
        ));
        assert!(!is_allowed(
            has_module(&nbt, ALLOWLIST_MODULE),
            &data,
            "deadbeefdeadbeefdeadbeefdeadbeef"
        ));
        set_int(&mut nbt, KEY_ALLOWLIST, 1);
        assert!(allowlist(&nbt).is_empty());
    }

    #[test]
    fn both_installed_modules_drop() {
        let mut nbt = Compound::new();
        add_module(&mut nbt, HARMING_MODULE);
        add_module(&mut nbt, ALLOWLIST_MODULE);
        assert_eq!(
            dropped_module_ids(&modules(&nbt)),
            vec![HARMING_MODULE.to_owned(), ALLOWLIST_MODULE.to_owned()]
        );
    }

    #[test]
    fn a_denylist_round_trips_through_the_saved_compound() {
        let mut nbt = Compound::new();
        add_module(&mut nbt, DENYLIST_MODULE);
        assert!(has_module(&nbt, DENYLIST_MODULE));
        set_denylist(&mut nbt, &["0123456789abcdef0123456789abcdef".to_owned()]);
        let data = deny_data(&nbt);
        assert!(is_denied(
            has_module(&nbt, DENYLIST_MODULE),
            &data,
            "0123456789abcdef0123456789abcdef"
        ));
        assert!(!is_denied(
            has_module(&nbt, DENYLIST_MODULE),
            &data,
            "deadbeefdeadbeefdeadbeefdeadbeef"
        ));
        set_int(&mut nbt, KEY_DENYLIST, 1);
        assert!(denylist(&nbt).is_empty());
    }

    #[test]
    fn a_smart_module_round_trips_through_the_saved_compound() {
        let mut nbt = Compound::new();
        assert!(!has_module(&nbt, SMART_MODULE));
        add_module(&mut nbt, SMART_MODULE);
        add_module(&mut nbt, SMART_MODULE);
        assert_eq!(modules(&nbt), vec![SMART_MODULE.to_owned()]);
        assert!(has_module(&nbt, SMART_MODULE));
    }

    #[test]
    fn all_five_installed_modules_drop() {
        let mut nbt = Compound::new();
        add_module(&mut nbt, HARMING_MODULE);
        add_module(&mut nbt, ALLOWLIST_MODULE);
        add_module(&mut nbt, DENYLIST_MODULE);
        add_module(&mut nbt, SMART_MODULE);
        add_module(&mut nbt, DISGUISE_MODULE);
        assert_eq!(
            dropped_module_ids(&modules(&nbt)),
            vec![
                HARMING_MODULE.to_owned(),
                ALLOWLIST_MODULE.to_owned(),
                DENYLIST_MODULE.to_owned(),
                SMART_MODULE.to_owned(),
                DISGUISE_MODULE.to_owned()
            ],
            "the disguise module drops through the same path as the other four"
        );
    }

    #[test]
    fn the_barrel_container_uses_a_27_slot_mod_menu() {
        let container = barrel_container();
        assert_eq!(container.slots, 27, "a barrel holds 27 items");
        assert_eq!(
            container.menu.as_deref(),
            Some(CONTAINER_MENU),
            "the carried container opens through its 27-slot content menu"
        );
        assert!(
            container.faces.iter().all(|face| face.len() == 27),
            "every face reaches the whole container, as a vanilla barrel does"
        );
        assert_eq!(container.inputs.len(), 27);
        assert_eq!(container.outputs.len(), 27);
    }

    #[test]
    fn the_smoker_container_uses_a_three_slot_mod_menu() {
        let container = smoker_container();
        assert_eq!(container.slots, 3, "input, fuel and output");
        assert_eq!(
            container.menu.as_deref(),
            Some(SMOKER_MENU),
            "the carried smoker opens through its own three-slot content menu"
        );
        assert_eq!(container.inputs, vec![FURNACE_INPUT, FURNACE_FUEL]);
        assert_eq!(container.outputs, vec![FURNACE_OUTPUT]);
        assert!(
            container.faces.iter().all(|face| face.len() == 3),
            "every face reaches the three slots, as a vanilla smoker does"
        );
    }

    #[test]
    fn the_passcode_trapdoor_has_its_own_id_and_readout_label() {
        assert_eq!(TRAPDOOR, "securitycraft:keypad_trapdoor");
        assert_eq!(TRAPDOOR_ENTITY, "keypad_trapdoor");
        assert_eq!(passcode_label(TRAPDOOR), Some("trapdoor"));
        assert_eq!(
            passcode_label(CONTAINER),
            Some("barrel"),
            "the other passcode families keep their labels"
        );
    }

    #[test]
    fn the_passcode_door_has_its_own_id_and_readout_label() {
        assert_eq!(KEYPAD_DOOR, "securitycraft:keypad_door");
        assert_eq!(KEYPAD_DOOR_ENTITY, "keypad_door");
        assert_eq!(passcode_label(KEYPAD_DOOR), Some("door"));
        assert_eq!(passcode_label(TRAPDOOR), Some("trapdoor"));
    }

    #[test]
    fn the_reinforcer_harness_commands_need_an_operator() {
        use mod_api::PermissionLevel;
        assert!(
            !may_use_reinforcer_command(PermissionLevel::All),
            "every player must not probe or conjure through the reinforcer commands"
        );
        assert!(!may_use_reinforcer_command(PermissionLevel::Moderators));
        assert!(may_use_reinforcer_command(PermissionLevel::Gamemasters));
        assert!(may_use_reinforcer_command(PermissionLevel::Admins));
        assert!(may_use_reinforcer_command(PermissionLevel::Owners));
        assert_eq!(OPERATOR_LEVEL, 2);
    }

    #[test]
    fn the_keys_are_where_the_screen_draws_them() {
        // The hit test and the drawing share one rectangle per key, and the
        // bottom row is backspace, 0, submit.
        let one = key_rect(1).expect("1 is a key");
        let nine = key_rect(9).expect("9 is a key");
        assert!(one[0] < nine[0], "1 is left of 9");
        assert!(one[1] < nine[1], "1 is above 9");
        assert_eq!(key_rect(10).map(|rect| rect[0]), Some(GRID_X));
        assert_eq!(key_rect(11).map(|rect| rect[0]), Some(GRID_X + 2.0 * GAP_X));
        assert_eq!(key_rect(12), None);
        assert_eq!(key_rect(-1), None);
    }
}
