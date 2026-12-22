//! SecurityCraft for Horizon: the keypad, the reinforced door and the harming module.
//!
//! The rules — the code's shape, the salted digest, the verdict of a submitted entry, the
//! screen mode, the key-to-button map, the signal countdown, who owns the keypad (and so who
//! may set its code or install a module), the allowlist's and denylist's listed players and the
//! damage a wrong code deals — live in
//! [`runtime`], which knows nothing about the game and carries its own tests. [`support`] is
//! the game glue, and this file is the one `impl Hooks`: the keypad's
//! [Parts](mod_api::BlockEntityPart), the key panel item's part, the module drop, and the
//! `/securitycraft` harness commands.
//!
//! A keypad is a mod block entity with a menu; a reinforced door beside it is carried content
//! (a vanilla iron door) that opens on the keypad's redstone signal and closes when the signal
//! runs out. The player who places the keypad owns it, and the owner may install the harming
//! module, which hurts a player who enters a wrong code.
pub mod runtime;
mod support;

use mod_api::{
    self, BlockChangedEvent, BlockEntityEvent, BlockEntityPart, BlockEntityTickEvent,
    BlockEntityTicksEvent, BlockPart, Flow, Hooks, HostSide, InteractionResult,
    IsSignalSourceEvent, ItemPart, LevelHost, LevelSide, LevelTickPostEvent, MenuButtonEvent,
    MenuClickedEvent, MenuClosedEvent, OnBlockPlacedByEvent, PlayerContainerCloseEvent,
    RegisterCommandsEvent, Registrar, RegistrationContext, RunModCommandEvent, Screen,
    ScreenClickEvent, ScreenDrawEvent, ServerHost, StateForPlacementEvent, UseItemEvent,
    UseItemOnEvent, UseOnEvent, UseWithoutItemEvent,
};

/// The keypad: its block entity (screen, menu, signal) and its block (placement, redstone).
struct Keypad;

#[mod_api::horizon_part]
impl BlockPart for Keypad {
    /// `BlockBehaviour.useItemOn`: a powered keypad does nothing, an unpowered one starts the
    /// check or set screen and lets the content block's own use open the menu.
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_use(host, event.click)
    }

    /// `BlockBehaviour.useWithoutItem`: the same, with an empty hand.
    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_use(host, event.click)
    }

    /// `BlockState.isSignalSource`: every keypad state is one.
    fn is_signal_source(&self, level: &dyn LevelHost, event: &mut IsSignalSourceEvent) {
        support::on_is_signal_source(level, event);
    }

    /// `BlockState.getSignal`: 15 on every face while powered.
    fn block_signal(&self, level: &dyn LevelHost, event: &mut mod_api::BlockSignalEvent) {
        support::on_block_signal(level, event);
    }

    /// `BlockBehaviour.getStateForPlacement`: the keypad faces the player who placed it.
    fn state_for_placement(
        &self,
        level: &dyn LevelHost,
        event: &mut StateForPlacementEvent<'_>,
    ) -> Option<Option<mod_api::BlockState>> {
        support::on_state_for_placement(level, event)
    }
}

#[mod_api::horizon_part]
impl BlockEntityPart for Keypad {
    /// `EntityBlock.newBlockEntity`: a fresh keypad saves nothing.
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    /// `BlockEntity.getUpdateTag`: send only the installed module ids to clients, so the
    /// disguise render can read them without the salted passcode digest leaving the server.
    fn block_entity_update_tag(
        &self,
        event: &mut mod_api::BlockEntityUpdateTagEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::update_tag(event)
    }

    /// `BlockEntityRenderer.submit`: draw the disguised keypad's tinted block on the client.
    fn block_entity_submit(
        &self,
        host: &dyn mod_api::ClientHost,
        event: &mut mod_api::BlockEntitySubmitEvent<'_>,
    ) {
        support::submit(host, event);
    }

    /// `EntityBlock.getTicker`: the keypad's signal counts down on the server.
    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_tick(host, event);
    }

    /// The panel's layout: one hidden container slot and the player's inventory below it.
    fn screen(
        &self,
        _host: &dyn mod_api::Host,
        _event: &mut mod_api::ScreenEvent<'_>,
    ) -> Option<Screen> {
        Some(support::screen())
    }

    /// The code display and the twelve keys.
    fn screen_draw(&self, host: &dyn mod_api::ClientHost, event: &mut ScreenDrawEvent<'_>) {
        support::on_screen_draw(host, event);
    }

    /// A press on a drawn key names the menu button the server applies.
    fn screen_click(
        &self,
        _host: &dyn mod_api::ClientHost,
        event: &mut ScreenClickEvent<'_>,
    ) -> Option<i32> {
        support::on_screen_click(event)
    }

    /// The server applies that press to the block entity.
    fn menu_button(&self, host: &mut dyn ServerHost, event: &mut MenuButtonEvent<'_>) {
        support::on_menu_button(host, event);
    }
}

/// The key panel item: placing it makes the player who placed it the keypad's owner.
struct KeyPanel;

#[mod_api::horizon_part]
impl ItemPart for KeyPanel {
    /// `BlockItemExtension.onBlockPlacedBy`: the placer becomes the keypad's owner, and the
    /// owner is who may install modules on it (`on_use`) and open a fresh keypad's set screen.
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode barrel: a block with a saved code and a one-shot open gate in front of its
/// 27-slot container. Its block item records the placer as the owner, as the key panel does.
struct ContainerItem;

#[mod_api::horizon_part]
impl ItemPart for ContainerItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode barrel's block. It gates the click that would open the container menu.
struct ContainerBlock;

#[mod_api::horizon_part]
impl BlockPart for ContainerBlock {
    /// A click with an item: no code-verified open permission means the container's own use
    /// (which would open its menu) must not run.
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_container_use(host, event.click)
    }

    /// The same, with an empty hand.
    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_container_use(host, event.click)
    }
}

/// The passcode furnace's block item: placing it records the placer as the owner, as the
/// barrel's item does.
struct FurnaceItem;

#[mod_api::horizon_part]
impl ItemPart for FurnaceItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode furnace's block: the same one-shot open gate as the barrel, in front of
/// the container's menu.
struct FurnaceBlock;

#[mod_api::horizon_part]
impl BlockPart for FurnaceBlock {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_furnace_use(host, event.click)
    }

    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_furnace_use(host, event.click)
    }
}

/// The passcode furnace's block entity: saved owner/code, four furnace timing ints and the
/// three input/fuel/output slots the game backs.
struct FurnaceEntity;

#[mod_api::horizon_part]
impl BlockPart for FurnaceEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for FurnaceEntity {
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_furnace_tick(host, event);
    }

    fn screen(
        &self,
        _host: &dyn mod_api::Host,
        _event: &mut mod_api::ScreenEvent<'_>,
    ) -> Option<Screen> {
        Some(support::furnace_screen())
    }
}

/// The passcode smoker's block item: placing it records the placer as the owner.
struct SmokerItem;

#[mod_api::horizon_part]
impl ItemPart for SmokerItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode smoker's block: the same one-shot open gate as the furnace.
struct SmokerBlock;

#[mod_api::horizon_part]
impl BlockPart for SmokerBlock {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_smoker_use(host, event.click)
    }

    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_smoker_use(host, event.click)
    }
}

/// The passcode smoker's block entity: saved owner/code, the four cook timing ints and the
/// three input/fuel/output slots, ticked against the game's `minecraft:smoking` recipes.
struct SmokerEntity;

#[mod_api::horizon_part]
impl BlockPart for SmokerEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for SmokerEntity {
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_smoker_tick(host, event);
    }

    fn screen(
        &self,
        _host: &dyn mod_api::Host,
        _event: &mut mod_api::ScreenEvent<'_>,
    ) -> Option<Screen> {
        Some(support::smoker_screen())
    }
}

/// The passcode barrel's block entity: the code, the salt and the open gate, with the game
/// backing its 27 item slots. A separate type from the block Part — one Part type per block.
struct ContainerEntity;

#[mod_api::horizon_part]
impl BlockPart for ContainerEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for ContainerEntity {
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    /// A barrel's open/close animation and viewer count are ticked by its template; keep the
    /// block entity's ticker so carried containers behave as vanilla barrels do.
    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    /// The 27-slot chest panel shown when the content menu opens.
    fn screen(
        &self,
        _host: &dyn mod_api::Host,
        _event: &mut mod_api::ScreenEvent<'_>,
    ) -> Option<Screen> {
        Some(support::barrel_screen())
    }
}

/// The passcode trapdoor's block item: placing it records the placer as owner,
/// as the barrel, furnace and smoker items do.
struct TrapdoorItem;

#[mod_api::horizon_part]
impl ItemPart for TrapdoorItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode trapdoor's block: an already-open trapdoor answers `PASS` to a
/// right click (upstream's `useWithoutItem`); a hand click never opens an iron
/// trapdoor, so the carried template handles the rest.
struct TrapdoorBlock;

#[mod_api::horizon_part]
impl BlockPart for TrapdoorBlock {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_trapdoor_use(host, event.click)
    }

    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_trapdoor_use(host, event.click)
    }
}

/// The passcode trapdoor's block entity: saved owner/code and the countdown
/// that closes the block's `open` state after `signalLength` (default 60).
struct TrapdoorEntity;

#[mod_api::horizon_part]
impl BlockPart for TrapdoorEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for TrapdoorEntity {
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_trapdoor_tick(host, event);
    }
}

/// The passcode door's block item: placing it records the placer as the owner,
/// as the trapdoor, barrel, furnace and smoker items do.
struct DoorItem;

#[mod_api::horizon_part]
impl ItemPart for DoorItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_block_placed_by(host, event);
    }
}

/// The passcode door's block: an already-open door answers `PASS` to a right
/// click (upstream's `useWithoutItem`); an iron door never opens by hand, so the
/// carried template handles the rest.
struct DoorBlock;

#[mod_api::horizon_part]
impl BlockPart for DoorBlock {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_door_use(host, event.click)
    }

    fn use_without_item(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseWithoutItemEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_door_use(host, event.click)
    }
}

/// The passcode door's block entity: saved owner/code and the countdown that
/// closes both halves of the carried iron door after `signalLength` (default 60).
struct DoorEntity;

#[mod_api::horizon_part]
impl BlockPart for DoorEntity {}

#[mod_api::horizon_part]
impl BlockEntityPart for DoorEntity {
    fn block_entity(
        &self,
        _level: LevelSide<'_>,
        _event: &mut BlockEntityEvent<'_>,
    ) -> Option<mod_api::Compound> {
        support::on_block_entity()
    }

    fn block_entity_ticks(&self, _host: &dyn mod_api::Host, event: &mut BlockEntityTicksEvent<'_>) {
        support::on_ticks(event);
    }

    fn block_entity_tick(&self, host: &mut dyn ServerHost, event: &mut BlockEntityTickEvent<'_>) {
        support::on_door_tick(host, event);
    }
}

/// The universal block remover: a right-click on a carried reinforced block
/// returns it to its vanilla counterpart, retaining the block's owner/code state.
struct Remover;

#[mod_api::horizon_part]
impl ItemPart for Remover {
    fn use_on(&self, host: HostSide, event: &mut UseOnEvent<'_>) -> Option<InteractionResult> {
        support::on_conversion_use(host, event, false)
    }
}

/// The universal block reinforcer: the reverse conversion, vanilla → reinforced.
struct Reinforcer;

#[mod_api::horizon_part]
impl ItemPart for Reinforcer {
    fn use_on(&self, host: HostSide, event: &mut UseOnEvent<'_>) -> Option<InteractionResult> {
        support::on_conversion_use(host, event, true)
    }

    /// `Item.use` (right click in the air) opens upstream's `BlockReinforcerMenu`.
    fn use_item(&self, host: HostSide, event: &mut UseItemEvent<'_>) -> Option<InteractionResult> {
        support::on_reinforcer_use(host, event)
    }
}

/// A reinforced block's item records its placer as owner, as the keypad's does.
struct ReinforcedItem;

#[mod_api::horizon_part]
impl ItemPart for ReinforcedItem {
    fn on_block_placed_by(&self, host: &mut dyn ServerHost, event: &mut OnBlockPlacedByEvent<'_>) {
        support::on_reinforced_placed(host, event);
    }
}

/// A click-consuming block pair's scoped interception. A fence gate consumes
/// its own right click, so the tools' `ItemPart::use_on` never runs on it; the
/// fence does the same through its own connection-recalculating use. These
/// parts are attached to both ids of each pair and convert when the held tool
/// asks for it.
struct FenceGate;

#[mod_api::horizon_part]
impl BlockPart for FenceGate {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_click_consuming_block_use(host, event.click)
    }
}

struct Fence;

#[mod_api::horizon_part]
impl BlockPart for Fence {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_click_consuming_block_use(host, event.click)
    }
}

/// A wall recalculates its three-valued side connections when its neighbours
/// change, so the same block-scoped, tool-gated interception the fence needs
/// carries the conversion for both wall ids. Non-tool clicks keep vanilla use.
struct Wall;

#[mod_api::horizon_part]
impl BlockPart for Wall {
    fn use_item_on(
        &self,
        host: &mut dyn ServerHost,
        event: &mut UseItemOnEvent<'_>,
    ) -> Option<InteractionResult> {
        support::on_click_consuming_block_use(host, event.click)
    }
}

#[derive(Default)]
struct Mod;

#[mod_api::horizon_mod]
impl Hooks for Mod {
    /// Declare the keypad's block entity, its part, and its one-slot container with the mod
    /// menu the block's use opens.
    fn register(&self, r: &mut dyn Registrar, cx: &RegistrationContext) {
        let block = r.block_key(support::KEYPAD);
        let kind = r
            .block_entity_type("keypad")
            .blocks(&[support::KEYPAD])
            .build();
        // Only our own duplicate declaration can refuse here, and without the part the keypad
        // would stand inert: refuse the mod's registration rather than load a half-working
        // keypad, so the game log names it.
        if let Err(error) = r.block_entity_part(&kind, Keypad) {
            cx.refuse(&format!(
                "securitycraft: the keypad part was refused: {error}"
            ));
            return;
        }
        r.block_container(&block, support::keypad_container());
        // Bound first: `r.item_part(r.item_key(…), …)` borrows `r` twice.
        let item = r.item_key(support::KEYPAD_ITEM);
        r.item_part(item, KeyPanel);
        // The passcode barrel: its own block entity, a 27-slot container shown as the
        // vanilla 9×3 menu, and the item whose placement records its owner.
        let container = r.block_key(support::CONTAINER);
        let container_kind = r
            .block_entity_type(support::CONTAINER_ENTITY)
            .blocks(&[support::CONTAINER])
            .build();
        if let Err(error) = r.block_entity_part(&container_kind, ContainerEntity) {
            cx.refuse(&format!(
                "securitycraft: the passcode barrel part was refused: {error}"
            ));
            return;
        }
        r.block_part(container, ContainerBlock);
        r.block_container(&container, support::barrel_container());
        let container_item = r.item_key(support::CONTAINER);
        r.item_part(container_item, ContainerItem);
        // The passcode furnace: its own block entity and a three-slot input/fuel/output
        // container that cooks against the game's smelting table on every tick.
        let furnace = r.block_key(support::FURNACE);
        let furnace_kind = r
            .block_entity_type(support::FURNACE_ENTITY)
            .blocks(&[support::FURNACE])
            .build();
        if let Err(error) = r.block_entity_part(&furnace_kind, FurnaceEntity) {
            cx.refuse(&format!(
                "securitycraft: the passcode furnace part was refused: {error}"
            ));
            return;
        }
        r.block_part(furnace, FurnaceBlock);
        r.block_container(&furnace, support::furnace_container());
        let furnace_item = r.item_key(support::FURNACE);
        r.item_part(furnace_item, FurnaceItem);
        // The passcode smoker: its own block entity and three-slot container, cooked against
        // the game's smoking table on every tick (the furnace's sibling in the jar).
        let smoker = r.block_key(support::SMOKER);
        let smoker_kind = r
            .block_entity_type(support::SMOKER_ENTITY)
            .blocks(&[support::SMOKER])
            .build();
        if let Err(error) = r.block_entity_part(&smoker_kind, SmokerEntity) {
            cx.refuse(&format!(
                "securitycraft: the passcode smoker part was refused: {error}"
            ));
            return;
        }
        r.block_part(smoker, SmokerBlock);
        r.block_container(&smoker, support::smoker_container());
        let smoker_item = r.item_key(support::SMOKER);
        r.item_part(smoker_item, SmokerItem);
        // The passcode trapdoor: its own block entity closes the carried iron
        // trapdoor's `open` state after the signal, and its item records the owner.
        let trapdoor = r.block_key(support::TRAPDOOR);
        let trapdoor_kind = r
            .block_entity_type(support::TRAPDOOR_ENTITY)
            .blocks(&[support::TRAPDOOR])
            .build();
        if let Err(error) = r.block_entity_part(&trapdoor_kind, TrapdoorEntity) {
            cx.refuse(&format!(
                "securitycraft: the passcode trapdoor part was refused: {error}"
            ));
            return;
        }
        r.block_part(trapdoor, TrapdoorBlock);
        let trapdoor_item = r.item_key(support::TRAPDOOR);
        r.item_part(trapdoor_item, TrapdoorItem);
        // The passcode door: its own block entity closes both halves of the carried
        // iron door after the signal, and its item records the placer as owner.
        let keypad_door = r.block_key(support::KEYPAD_DOOR);
        let door_kind = r
            .block_entity_type(support::KEYPAD_DOOR_ENTITY)
            .blocks(&[support::KEYPAD_DOOR])
            .build();
        if let Err(error) = r.block_entity_part(&door_kind, DoorEntity) {
            cx.refuse(&format!(
                "securitycraft: the passcode door part was refused: {error}"
            ));
            return;
        }
        r.block_part(keypad_door, DoorBlock);
        let door_item = r.item_key(support::KEYPAD_DOOR);
        r.item_part(door_item, DoorItem);
        // A removal hook only has a `LevelHost`, which cannot resolve an id, so the
        // keys of all four droppable modules are stored once here.
        let harming_module = r.item_key(support::HARMING_MODULE);
        let allowlist_module = r.item_key(support::ALLOWLIST_MODULE);
        let denylist_module = r.item_key(support::DENYLIST_MODULE);
        let smart_module = r.item_key(support::SMART_MODULE);
        let disguise_module = r.item_key(support::DISGUISE_MODULE);
        support::set_module_items(
            harming_module,
            allowlist_module,
            denylist_module,
            smart_module,
            disguise_module,
        );
        // The universal block modifier: one item part per tool (the conversion
        // runs on the held item's use), and one per reinforced block item so the
        // placer becomes the owner the conversion checks and carries over.
        // Bind each key first: `r.item_part(r.item_key(…), …)` borrows `r` twice.
        let remover = r.item_key(support::REMOVER);
        r.item_part(remover, Remover);
        let reinforcer = r.item_key(support::REINFORCER);
        r.item_part(reinforcer, Reinforcer);
        let stone = r.item_key(support::REINFORCED_STONE);
        r.item_part(stone, ReinforcedItem);
        let iron = r.item_key(support::REINFORCED_IRON_BLOCK);
        r.item_part(iron, ReinforcedItem);
        let planks = r.item_key(support::REINFORCED_OAK_PLANKS);
        r.item_part(planks, ReinforcedItem);
        let stairs = r.item_key(support::REINFORCED_OAK_STAIRS);
        r.item_part(stairs, ReinforcedItem);
        let log = r.item_key(support::REINFORCED_OAK_LOG);
        r.item_part(log, ReinforcedItem);
        let slab = r.item_key(support::REINFORCED_OAK_SLAB);
        r.item_part(slab, ReinforcedItem);
        let fence_gate = r.item_key(support::REINFORCED_OAK_FENCE_GATE);
        r.item_part(fence_gate, ReinforcedItem);
        let fence = r.item_key(support::REINFORCED_OAK_FENCE);
        r.item_part(fence, ReinforcedItem);
        let wall = r.item_key(support::REINFORCED_COBBLESTONE_WALL);
        r.item_part(wall, ReinforcedItem);
        let mossy_wall = r.item_key(support::REINFORCED_MOSSY_COBBLESTONE_WALL);
        r.item_part(mossy_wall, ReinforcedItem);
        let mossy_brick_wall = r.item_key(support::REINFORCED_MOSSY_STONE_BRICK_WALL);
        r.item_part(mossy_brick_wall, ReinforcedItem);
        let stone_brick_wall = r.item_key(support::REINFORCED_STONE_BRICK_WALL);
        r.item_part(stone_brick_wall, ReinforcedItem);
        let end_stone_brick_wall = r.item_key(support::REINFORCED_END_STONE_BRICK_WALL);
        r.item_part(end_stone_brick_wall, ReinforcedItem);
        let andesite_wall = r.item_key(support::REINFORCED_ANDESITE_WALL);
        r.item_part(andesite_wall, ReinforcedItem);
        let blackstone_wall = r.item_key(support::REINFORCED_BLACKSTONE_WALL);
        r.item_part(blackstone_wall, ReinforcedItem);
        let brick_wall = r.item_key(support::REINFORCED_BRICK_WALL);
        r.item_part(brick_wall, ReinforcedItem);
        let cobbled_deepslate_wall = r.item_key(support::REINFORCED_COBBLED_DEEPSLATE_WALL);
        r.item_part(cobbled_deepslate_wall, ReinforcedItem);
        let deepslate_brick_wall = r.item_key(support::REINFORCED_DEEPSLATE_BRICK_WALL);
        r.item_part(deepslate_brick_wall, ReinforcedItem);
        let deepslate_tile_wall = r.item_key(support::REINFORCED_DEEPSLATE_TILE_WALL);
        r.item_part(deepslate_tile_wall, ReinforcedItem);
        let diorite_wall = r.item_key(support::REINFORCED_DIORITE_WALL);
        r.item_part(diorite_wall, ReinforcedItem);
        let granite_wall = r.item_key(support::REINFORCED_GRANITE_WALL);
        r.item_part(granite_wall, ReinforcedItem);
        let mud_brick_wall = r.item_key(support::REINFORCED_MUD_BRICK_WALL);
        r.item_part(mud_brick_wall, ReinforcedItem);
        let nether_brick_wall = r.item_key(support::REINFORCED_NETHER_BRICK_WALL);
        r.item_part(nether_brick_wall, ReinforcedItem);
        let polished_blackstone_brick_wall =
            r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_BRICK_WALL);
        r.item_part(polished_blackstone_brick_wall, ReinforcedItem);
        let polished_blackstone_wall = r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_WALL);
        r.item_part(polished_blackstone_wall, ReinforcedItem);
        let polished_deepslate_wall = r.item_key(support::REINFORCED_POLISHED_DEEPSLATE_WALL);
        r.item_part(polished_deepslate_wall, ReinforcedItem);
        let polished_tuff_wall = r.item_key(support::REINFORCED_POLISHED_TUFF_WALL);
        r.item_part(polished_tuff_wall, ReinforcedItem);
        let prismarine_wall = r.item_key(support::REINFORCED_PRISMARINE_WALL);
        r.item_part(prismarine_wall, ReinforcedItem);
        let red_nether_brick_wall = r.item_key(support::REINFORCED_RED_NETHER_BRICK_WALL);
        r.item_part(red_nether_brick_wall, ReinforcedItem);
        let red_sandstone_wall = r.item_key(support::REINFORCED_RED_SANDSTONE_WALL);
        r.item_part(red_sandstone_wall, ReinforcedItem);
        let sandstone_wall = r.item_key(support::REINFORCED_SANDSTONE_WALL);
        r.item_part(sandstone_wall, ReinforcedItem);
        let tuff_brick_wall = r.item_key(support::REINFORCED_TUFF_BRICK_WALL);
        r.item_part(tuff_brick_wall, ReinforcedItem);
        let tuff_wall = r.item_key(support::REINFORCED_TUFF_WALL);
        r.item_part(tuff_wall, ReinforcedItem);
        let tuff_cube = r.item_key(support::REINFORCED_TUFF);
        r.item_part(tuff_cube, ReinforcedItem);
        let polished_tuff_cube = r.item_key(support::REINFORCED_POLISHED_TUFF);
        r.item_part(polished_tuff_cube, ReinforcedItem);
        let chiseled_tuff_cube = r.item_key(support::REINFORCED_CHISELED_TUFF);
        r.item_part(chiseled_tuff_cube, ReinforcedItem);
        let chiseled_tuff_bricks_cube = r.item_key(support::REINFORCED_CHISELED_TUFF_BRICKS);
        r.item_part(chiseled_tuff_bricks_cube, ReinforcedItem);
        let polished_tuff_slab = r.item_key(support::REINFORCED_POLISHED_TUFF_SLAB);
        r.item_part(polished_tuff_slab, ReinforcedItem);
        let polished_tuff_stairs = r.item_key(support::REINFORCED_POLISHED_TUFF_STAIRS);
        r.item_part(polished_tuff_stairs, ReinforcedItem);
        let tuff_brick_slab = r.item_key(support::REINFORCED_TUFF_BRICK_SLAB);
        r.item_part(tuff_brick_slab, ReinforcedItem);
        let tuff_brick_stairs = r.item_key(support::REINFORCED_TUFF_BRICK_STAIRS);
        r.item_part(tuff_brick_stairs, ReinforcedItem);
        let tuff_bricks_cube = r.item_key(support::REINFORCED_TUFF_BRICKS);
        r.item_part(tuff_bricks_cube, ReinforcedItem);
        let tuff_slab = r.item_key(support::REINFORCED_TUFF_SLAB);
        r.item_part(tuff_slab, ReinforcedItem);
        let tuff_stairs = r.item_key(support::REINFORCED_TUFF_STAIRS);
        r.item_part(tuff_stairs, ReinforcedItem);
        let acacia_slab = r.item_key(support::REINFORCED_ACACIA_SLAB);
        r.item_part(acacia_slab, ReinforcedItem);
        let andesite_slab = r.item_key(support::REINFORCED_ANDESITE_SLAB);
        r.item_part(andesite_slab, ReinforcedItem);
        let acacia_stairs = r.item_key(support::REINFORCED_ACACIA_STAIRS);
        r.item_part(acacia_stairs, ReinforcedItem);
        let andesite_stairs = r.item_key(support::REINFORCED_ANDESITE_STAIRS);
        r.item_part(andesite_stairs, ReinforcedItem);
        let bamboo_mosaic_stairs = r.item_key(support::REINFORCED_BAMBOO_MOSAIC_STAIRS);
        r.item_part(bamboo_mosaic_stairs, ReinforcedItem);
        let bamboo_mosaic_slab = r.item_key(support::REINFORCED_BAMBOO_MOSAIC_SLAB);
        r.item_part(bamboo_mosaic_slab, ReinforcedItem);
        let bamboo_slab = r.item_key(support::REINFORCED_BAMBOO_SLAB);
        r.item_part(bamboo_slab, ReinforcedItem);
        let bamboo_stairs = r.item_key(support::REINFORCED_BAMBOO_STAIRS);
        r.item_part(bamboo_stairs, ReinforcedItem);
        let birch_slab = r.item_key(support::REINFORCED_BIRCH_SLAB);
        r.item_part(birch_slab, ReinforcedItem);
        let birch_stairs = r.item_key(support::REINFORCED_BIRCH_STAIRS);
        r.item_part(birch_stairs, ReinforcedItem);
        let blackstone_slab = r.item_key(support::REINFORCED_BLACKSTONE_SLAB);
        r.item_part(blackstone_slab, ReinforcedItem);
        let blackstone_stairs = r.item_key(support::REINFORCED_BLACKSTONE_STAIRS);
        r.item_part(blackstone_stairs, ReinforcedItem);
        let brick_slab = r.item_key(support::REINFORCED_BRICK_SLAB);
        r.item_part(brick_slab, ReinforcedItem);
        let brick_stairs = r.item_key(support::REINFORCED_BRICK_STAIRS);
        r.item_part(brick_stairs, ReinforcedItem);
        let cherry_slab = r.item_key(support::REINFORCED_CHERRY_SLAB);
        r.item_part(cherry_slab, ReinforcedItem);
        let cherry_stairs = r.item_key(support::REINFORCED_CHERRY_STAIRS);
        r.item_part(cherry_stairs, ReinforcedItem);
        let cobbled_deepslate_slab = r.item_key(support::REINFORCED_COBBLED_DEEPSLATE_SLAB);
        r.item_part(cobbled_deepslate_slab, ReinforcedItem);
        let cobbled_deepslate_stairs = r.item_key(support::REINFORCED_COBBLED_DEEPSLATE_STAIRS);
        r.item_part(cobbled_deepslate_stairs, ReinforcedItem);
        let cobblestone_slab = r.item_key(support::REINFORCED_COBBLESTONE_SLAB);
        r.item_part(cobblestone_slab, ReinforcedItem);
        let cobblestone_stairs = r.item_key(support::REINFORCED_COBBLESTONE_STAIRS);
        r.item_part(cobblestone_stairs, ReinforcedItem);
        let crimson_slab = r.item_key(support::REINFORCED_CRIMSON_SLAB);
        r.item_part(crimson_slab, ReinforcedItem);
        let crimson_stairs = r.item_key(support::REINFORCED_CRIMSON_STAIRS);
        r.item_part(crimson_stairs, ReinforcedItem);
        let crystal_quartz_slab = r.item_key(support::REINFORCED_CRYSTAL_QUARTZ_SLAB);
        r.item_part(crystal_quartz_slab, ReinforcedItem);
        let crystal_quartz_stairs = r.item_key(support::REINFORCED_CRYSTAL_QUARTZ_STAIRS);
        r.item_part(crystal_quartz_stairs, ReinforcedItem);
        let cut_copper_slab = r.item_key(support::REINFORCED_CUT_COPPER_SLAB);
        r.item_part(cut_copper_slab, ReinforcedItem);
        let cut_copper_stairs = r.item_key(support::REINFORCED_CUT_COPPER_STAIRS);
        r.item_part(cut_copper_stairs, ReinforcedItem);
        let cut_red_sandstone_slab = r.item_key(support::REINFORCED_CUT_RED_SANDSTONE_SLAB);
        r.item_part(cut_red_sandstone_slab, ReinforcedItem);
        let cut_sandstone_slab = r.item_key(support::REINFORCED_CUT_SANDSTONE_SLAB);
        r.item_part(cut_sandstone_slab, ReinforcedItem);
        let dark_oak_slab = r.item_key(support::REINFORCED_DARK_OAK_SLAB);
        r.item_part(dark_oak_slab, ReinforcedItem);
        let dark_oak_stairs = r.item_key(support::REINFORCED_DARK_OAK_STAIRS);
        r.item_part(dark_oak_stairs, ReinforcedItem);
        let dark_prismarine_stairs = r.item_key(support::REINFORCED_DARK_PRISMARINE_STAIRS);
        r.item_part(dark_prismarine_stairs, ReinforcedItem);
        let dark_prismarine_slab = r.item_key(support::REINFORCED_DARK_PRISMARINE_SLAB);
        r.item_part(dark_prismarine_slab, ReinforcedItem);
        let deepslate_brick_slab = r.item_key(support::REINFORCED_DEEPSLATE_BRICK_SLAB);
        r.item_part(deepslate_brick_slab, ReinforcedItem);
        let deepslate_brick_stairs = r.item_key(support::REINFORCED_DEEPSLATE_BRICK_STAIRS);
        r.item_part(deepslate_brick_stairs, ReinforcedItem);
        let deepslate_tile_slab = r.item_key(support::REINFORCED_DEEPSLATE_TILE_SLAB);
        r.item_part(deepslate_tile_slab, ReinforcedItem);
        let deepslate_tile_stairs = r.item_key(support::REINFORCED_DEEPSLATE_TILE_STAIRS);
        r.item_part(deepslate_tile_stairs, ReinforcedItem);
        let diorite_slab = r.item_key(support::REINFORCED_DIORITE_SLAB);
        r.item_part(diorite_slab, ReinforcedItem);
        let diorite_stairs = r.item_key(support::REINFORCED_DIORITE_STAIRS);
        r.item_part(diorite_stairs, ReinforcedItem);
        let end_stone_brick_slab = r.item_key(support::REINFORCED_END_STONE_BRICK_SLAB);
        r.item_part(end_stone_brick_slab, ReinforcedItem);
        let end_stone_brick_stairs = r.item_key(support::REINFORCED_END_STONE_BRICK_STAIRS);
        r.item_part(end_stone_brick_stairs, ReinforcedItem);
        let exposed_cut_copper_slab = r.item_key(support::REINFORCED_EXPOSED_CUT_COPPER_SLAB);
        r.item_part(exposed_cut_copper_slab, ReinforcedItem);
        let exposed_cut_copper_stairs = r.item_key(support::REINFORCED_EXPOSED_CUT_COPPER_STAIRS);
        r.item_part(exposed_cut_copper_stairs, ReinforcedItem);
        let granite_slab = r.item_key(support::REINFORCED_GRANITE_SLAB);
        r.item_part(granite_slab, ReinforcedItem);
        let granite_stairs = r.item_key(support::REINFORCED_GRANITE_STAIRS);
        r.item_part(granite_stairs, ReinforcedItem);
        let jungle_slab = r.item_key(support::REINFORCED_JUNGLE_SLAB);
        r.item_part(jungle_slab, ReinforcedItem);
        let jungle_stairs = r.item_key(support::REINFORCED_JUNGLE_STAIRS);
        r.item_part(jungle_stairs, ReinforcedItem);
        let mangrove_slab = r.item_key(support::REINFORCED_MANGROVE_SLAB);
        r.item_part(mangrove_slab, ReinforcedItem);
        let mangrove_stairs = r.item_key(support::REINFORCED_MANGROVE_STAIRS);
        r.item_part(mangrove_stairs, ReinforcedItem);
        let mossy_cobblestone_slab = r.item_key(support::REINFORCED_MOSSY_COBBLESTONE_SLAB);
        r.item_part(mossy_cobblestone_slab, ReinforcedItem);
        let mossy_cobblestone_stairs = r.item_key(support::REINFORCED_MOSSY_COBBLESTONE_STAIRS);
        r.item_part(mossy_cobblestone_stairs, ReinforcedItem);
        let mossy_stone_brick_slab = r.item_key(support::REINFORCED_MOSSY_STONE_BRICK_SLAB);
        r.item_part(mossy_stone_brick_slab, ReinforcedItem);
        let mossy_stone_brick_stairs = r.item_key(support::REINFORCED_MOSSY_STONE_BRICK_STAIRS);
        r.item_part(mossy_stone_brick_stairs, ReinforcedItem);
        let mud_brick_slab = r.item_key(support::REINFORCED_MUD_BRICK_SLAB);
        r.item_part(mud_brick_slab, ReinforcedItem);
        let mud_brick_stairs = r.item_key(support::REINFORCED_MUD_BRICK_STAIRS);
        r.item_part(mud_brick_stairs, ReinforcedItem);
        let nether_brick_slab = r.item_key(support::REINFORCED_NETHER_BRICK_SLAB);
        r.item_part(nether_brick_slab, ReinforcedItem);
        let nether_brick_stairs = r.item_key(support::REINFORCED_NETHER_BRICK_STAIRS);
        r.item_part(nether_brick_stairs, ReinforcedItem);
        let normal_stone_slab = r.item_key(support::REINFORCED_NORMAL_STONE_SLAB);
        r.item_part(normal_stone_slab, ReinforcedItem);
        let oxidized_cut_copper_slab = r.item_key(support::REINFORCED_OXIDIZED_CUT_COPPER_SLAB);
        r.item_part(oxidized_cut_copper_slab, ReinforcedItem);
        let oxidized_cut_copper_stairs = r.item_key(support::REINFORCED_OXIDIZED_CUT_COPPER_STAIRS);
        r.item_part(oxidized_cut_copper_stairs, ReinforcedItem);
        let polished_andesite_slab = r.item_key(support::REINFORCED_POLISHED_ANDESITE_SLAB);
        r.item_part(polished_andesite_slab, ReinforcedItem);
        let polished_andesite_stairs = r.item_key(support::REINFORCED_POLISHED_ANDESITE_STAIRS);
        r.item_part(polished_andesite_stairs, ReinforcedItem);
        let polished_blackstone_brick_slab =
            r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_BRICK_SLAB);
        r.item_part(polished_blackstone_brick_slab, ReinforcedItem);
        let polished_blackstone_brick_stairs =
            r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_BRICK_STAIRS);
        r.item_part(polished_blackstone_brick_stairs, ReinforcedItem);
        let polished_blackstone_slab = r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_SLAB);
        r.item_part(polished_blackstone_slab, ReinforcedItem);
        let polished_blackstone_stairs = r.item_key(support::REINFORCED_POLISHED_BLACKSTONE_STAIRS);
        r.item_part(polished_blackstone_stairs, ReinforcedItem);
        let polished_deepslate_slab = r.item_key(support::REINFORCED_POLISHED_DEEPSLATE_SLAB);
        r.item_part(polished_deepslate_slab, ReinforcedItem);
        let polished_deepslate_stairs = r.item_key(support::REINFORCED_POLISHED_DEEPSLATE_STAIRS);
        r.item_part(polished_deepslate_stairs, ReinforcedItem);
        let polished_diorite_slab = r.item_key(support::REINFORCED_POLISHED_DIORITE_SLAB);
        r.item_part(polished_diorite_slab, ReinforcedItem);
        let polished_diorite_stairs = r.item_key(support::REINFORCED_POLISHED_DIORITE_STAIRS);
        r.item_part(polished_diorite_stairs, ReinforcedItem);
        let polished_granite_stairs = r.item_key(support::REINFORCED_POLISHED_GRANITE_STAIRS);
        r.item_part(polished_granite_stairs, ReinforcedItem);
        let prismarine_brick_stairs = r.item_key(support::REINFORCED_PRISMARINE_BRICK_STAIRS);
        r.item_part(prismarine_brick_stairs, ReinforcedItem);
        let prismarine_stairs = r.item_key(support::REINFORCED_PRISMARINE_STAIRS);
        r.item_part(prismarine_stairs, ReinforcedItem);
        let purpur_stairs = r.item_key(support::REINFORCED_PURPUR_STAIRS);
        r.item_part(purpur_stairs, ReinforcedItem);
        let quartz_stairs = r.item_key(support::REINFORCED_QUARTZ_STAIRS);
        r.item_part(quartz_stairs, ReinforcedItem);
        let red_nether_brick_stairs = r.item_key(support::REINFORCED_RED_NETHER_BRICK_STAIRS);
        r.item_part(red_nether_brick_stairs, ReinforcedItem);
        let red_sandstone_stairs = r.item_key(support::REINFORCED_RED_SANDSTONE_STAIRS);
        r.item_part(red_sandstone_stairs, ReinforcedItem);
        let sandstone_stairs = r.item_key(support::REINFORCED_SANDSTONE_STAIRS);
        r.item_part(sandstone_stairs, ReinforcedItem);
        let smooth_crystal_quartz_stairs =
            r.item_key(support::REINFORCED_SMOOTH_CRYSTAL_QUARTZ_STAIRS);
        r.item_part(smooth_crystal_quartz_stairs, ReinforcedItem);
        let smooth_quartz_stairs = r.item_key(support::REINFORCED_SMOOTH_QUARTZ_STAIRS);
        r.item_part(smooth_quartz_stairs, ReinforcedItem);
        let smooth_red_sandstone_stairs =
            r.item_key(support::REINFORCED_SMOOTH_RED_SANDSTONE_STAIRS);
        r.item_part(smooth_red_sandstone_stairs, ReinforcedItem);
        let smooth_sandstone_stairs = r.item_key(support::REINFORCED_SMOOTH_SANDSTONE_STAIRS);
        r.item_part(smooth_sandstone_stairs, ReinforcedItem);
        let spruce_stairs = r.item_key(support::REINFORCED_SPRUCE_STAIRS);
        r.item_part(spruce_stairs, ReinforcedItem);
        let stone_brick_stairs = r.item_key(support::REINFORCED_STONE_BRICK_STAIRS);
        r.item_part(stone_brick_stairs, ReinforcedItem);
        let stone_stairs = r.item_key(support::REINFORCED_STONE_STAIRS);
        r.item_part(stone_stairs, ReinforcedItem);
        let warped_stairs = r.item_key(support::REINFORCED_WARPED_STAIRS);
        r.item_part(warped_stairs, ReinforcedItem);
        let weathered_cut_copper_stairs =
            r.item_key(support::REINFORCED_WEATHERED_CUT_COPPER_STAIRS);
        r.item_part(weathered_cut_copper_stairs, ReinforcedItem);
        // The block-scoped conversion for the click-consuming pairs: both ids
        // of each pair answer to the held tool before their own use consumes
        // the click (a fence or wall recalculates its connections on use).
        let vanilla_gate = r.block_key("minecraft:oak_fence_gate");
        r.block_part(vanilla_gate, FenceGate);
        let reinforced_gate = r.block_key(support::REINFORCED_OAK_FENCE_GATE);
        r.block_part(reinforced_gate, FenceGate);
        let vanilla_fence = r.block_key("minecraft:oak_fence");
        r.block_part(vanilla_fence, Fence);
        let reinforced_fence = r.block_key(support::REINFORCED_OAK_FENCE);
        r.block_part(reinforced_fence, Fence);
        let vanilla_wall = r.block_key("minecraft:cobblestone_wall");
        r.block_part(vanilla_wall, Wall);
        let reinforced_wall = r.block_key(support::REINFORCED_COBBLESTONE_WALL);
        r.block_part(reinforced_wall, Wall);
        let vanilla_mossy_wall = r.block_key("minecraft:mossy_cobblestone_wall");
        r.block_part(vanilla_mossy_wall, Wall);
        let reinforced_mossy_wall = r.block_key(support::REINFORCED_MOSSY_COBBLESTONE_WALL);
        r.block_part(reinforced_mossy_wall, Wall);
        let vanilla_mossy_brick_wall = r.block_key("minecraft:mossy_stone_brick_wall");
        r.block_part(vanilla_mossy_brick_wall, Wall);
        let reinforced_mossy_brick_wall = r.block_key(support::REINFORCED_MOSSY_STONE_BRICK_WALL);
        r.block_part(reinforced_mossy_brick_wall, Wall);
        let vanilla_stone_brick_wall = r.block_key("minecraft:stone_brick_wall");
        r.block_part(vanilla_stone_brick_wall, Wall);
        let reinforced_stone_brick_wall = r.block_key(support::REINFORCED_STONE_BRICK_WALL);
        r.block_part(reinforced_stone_brick_wall, Wall);
        let vanilla_end_stone_brick_wall = r.block_key("minecraft:end_stone_brick_wall");
        r.block_part(vanilla_end_stone_brick_wall, Wall);
        let reinforced_end_stone_brick_wall = r.block_key(support::REINFORCED_END_STONE_BRICK_WALL);
        r.block_part(reinforced_end_stone_brick_wall, Wall);
        let vanilla_andesite_wall = r.block_key("minecraft:andesite_wall");
        r.block_part(vanilla_andesite_wall, Wall);
        let reinforced_andesite_wall = r.block_key(support::REINFORCED_ANDESITE_WALL);
        r.block_part(reinforced_andesite_wall, Wall);
        let vanilla_blackstone_wall = r.block_key("minecraft:blackstone_wall");
        r.block_part(vanilla_blackstone_wall, Wall);
        let reinforced_blackstone_wall = r.block_key(support::REINFORCED_BLACKSTONE_WALL);
        r.block_part(reinforced_blackstone_wall, Wall);
        let vanilla_brick_wall = r.block_key("minecraft:brick_wall");
        r.block_part(vanilla_brick_wall, Wall);
        let reinforced_brick_wall = r.block_key(support::REINFORCED_BRICK_WALL);
        r.block_part(reinforced_brick_wall, Wall);
        let vanilla_cobbled_deepslate_wall = r.block_key("minecraft:cobbled_deepslate_wall");
        r.block_part(vanilla_cobbled_deepslate_wall, Wall);
        let reinforced_cobbled_deepslate_wall =
            r.block_key(support::REINFORCED_COBBLED_DEEPSLATE_WALL);
        r.block_part(reinforced_cobbled_deepslate_wall, Wall);
        let vanilla_deepslate_brick_wall = r.block_key("minecraft:deepslate_brick_wall");
        r.block_part(vanilla_deepslate_brick_wall, Wall);
        let reinforced_deepslate_brick_wall = r.block_key(support::REINFORCED_DEEPSLATE_BRICK_WALL);
        r.block_part(reinforced_deepslate_brick_wall, Wall);
        let vanilla_deepslate_tile_wall = r.block_key("minecraft:deepslate_tile_wall");
        r.block_part(vanilla_deepslate_tile_wall, Wall);
        let reinforced_deepslate_tile_wall = r.block_key(support::REINFORCED_DEEPSLATE_TILE_WALL);
        r.block_part(reinforced_deepslate_tile_wall, Wall);
        let vanilla_diorite_wall = r.block_key("minecraft:diorite_wall");
        r.block_part(vanilla_diorite_wall, Wall);
        let reinforced_diorite_wall = r.block_key(support::REINFORCED_DIORITE_WALL);
        r.block_part(reinforced_diorite_wall, Wall);
        let vanilla_granite_wall = r.block_key("minecraft:granite_wall");
        r.block_part(vanilla_granite_wall, Wall);
        let reinforced_granite_wall = r.block_key(support::REINFORCED_GRANITE_WALL);
        r.block_part(reinforced_granite_wall, Wall);
        let vanilla_mud_brick_wall = r.block_key("minecraft:mud_brick_wall");
        r.block_part(vanilla_mud_brick_wall, Wall);
        let reinforced_mud_brick_wall = r.block_key(support::REINFORCED_MUD_BRICK_WALL);
        r.block_part(reinforced_mud_brick_wall, Wall);
        let vanilla_nether_brick_wall = r.block_key("minecraft:nether_brick_wall");
        r.block_part(vanilla_nether_brick_wall, Wall);
        let reinforced_nether_brick_wall = r.block_key(support::REINFORCED_NETHER_BRICK_WALL);
        r.block_part(reinforced_nether_brick_wall, Wall);
        let vanilla_polished_blackstone_brick_wall =
            r.block_key("minecraft:polished_blackstone_brick_wall");
        r.block_part(vanilla_polished_blackstone_brick_wall, Wall);
        let reinforced_polished_blackstone_brick_wall =
            r.block_key(support::REINFORCED_POLISHED_BLACKSTONE_BRICK_WALL);
        r.block_part(reinforced_polished_blackstone_brick_wall, Wall);
        let vanilla_polished_blackstone_wall = r.block_key("minecraft:polished_blackstone_wall");
        r.block_part(vanilla_polished_blackstone_wall, Wall);
        let reinforced_polished_blackstone_wall =
            r.block_key(support::REINFORCED_POLISHED_BLACKSTONE_WALL);
        r.block_part(reinforced_polished_blackstone_wall, Wall);
        let vanilla_polished_deepslate_wall = r.block_key("minecraft:polished_deepslate_wall");
        r.block_part(vanilla_polished_deepslate_wall, Wall);
        let reinforced_polished_deepslate_wall =
            r.block_key(support::REINFORCED_POLISHED_DEEPSLATE_WALL);
        r.block_part(reinforced_polished_deepslate_wall, Wall);
        let vanilla_polished_tuff_wall = r.block_key("minecraft:polished_tuff_wall");
        r.block_part(vanilla_polished_tuff_wall, Wall);
        let reinforced_polished_tuff_wall = r.block_key(support::REINFORCED_POLISHED_TUFF_WALL);
        r.block_part(reinforced_polished_tuff_wall, Wall);
        let vanilla_prismarine_wall = r.block_key("minecraft:prismarine_wall");
        r.block_part(vanilla_prismarine_wall, Wall);
        let reinforced_prismarine_wall = r.block_key(support::REINFORCED_PRISMARINE_WALL);
        r.block_part(reinforced_prismarine_wall, Wall);
        let vanilla_red_nether_brick_wall = r.block_key("minecraft:red_nether_brick_wall");
        r.block_part(vanilla_red_nether_brick_wall, Wall);
        let reinforced_red_nether_brick_wall =
            r.block_key(support::REINFORCED_RED_NETHER_BRICK_WALL);
        r.block_part(reinforced_red_nether_brick_wall, Wall);
        let vanilla_red_sandstone_wall = r.block_key("minecraft:red_sandstone_wall");
        r.block_part(vanilla_red_sandstone_wall, Wall);
        let reinforced_red_sandstone_wall = r.block_key(support::REINFORCED_RED_SANDSTONE_WALL);
        r.block_part(reinforced_red_sandstone_wall, Wall);
        let vanilla_sandstone_wall = r.block_key("minecraft:sandstone_wall");
        r.block_part(vanilla_sandstone_wall, Wall);
        let reinforced_sandstone_wall = r.block_key(support::REINFORCED_SANDSTONE_WALL);
        r.block_part(reinforced_sandstone_wall, Wall);
        let vanilla_tuff_brick_wall = r.block_key("minecraft:tuff_brick_wall");
        r.block_part(vanilla_tuff_brick_wall, Wall);
        let reinforced_tuff_brick_wall = r.block_key(support::REINFORCED_TUFF_BRICK_WALL);
        r.block_part(reinforced_tuff_brick_wall, Wall);
        let vanilla_tuff_wall = r.block_key("minecraft:tuff_wall");
        r.block_part(vanilla_tuff_wall, Wall);
        let reinforced_tuff_wall = r.block_key(support::REINFORCED_TUFF_WALL);
        r.block_part(reinforced_tuff_wall, Wall);
    }

    /// `/securitycraft info|code|owner`: the harness controls this slice's e2e needs (a headless
    /// harness cannot type into the screen, and a single player cannot become a stranger).
    fn register_commands(&self, _host: &mut dyn ServerHost, event: &mut RegisterCommandsEvent<'_>) {
        event
            .commands
            .push(mod_api::Command::new("securitycraft info <pos:block_pos>"));
        event.commands.push(mod_api::Command::op(
            "securitycraft code <pos:block_pos> <code:word>",
            2,
        ));
        event.commands.push(mod_api::Command::op(
            "securitycraft owner <pos:block_pos> <who:word>",
            2,
        ));
        event.commands.push(mod_api::Command::op(
            "securitycraft allow <pos:block_pos> <who:word>",
            2,
        ));
        event.commands.push(mod_api::Command::op(
            "securitycraft deny <pos:block_pos> <who:word>",
            2,
        ));
        // The passcode barrel's harness controls: a headless harness cannot type into a
        // screen, and no second player can be driven, so the code check and its owner are
        // exercised through these commands (recorded as harness additions in notes.md).
        event.commands.push(mod_api::Command::op(
            "securitycraft cset <pos:block_pos> <code:word>",
            2,
        ));
        event.commands.push(mod_api::Command::op(
            "securitycraft copen <pos:block_pos> <code:word>",
            2,
        ));
        event
            .commands
            .push(mod_api::Command::new("securitycraft cinfo <pos:block_pos>"));
        // Harness controls for the universal block modifier: a headless harness
        // cannot type into upstream's passcode panel or drive a second player.
        event.commands.push(mod_api::Command::op(
            "securitycraft rset <pos:block_pos> <code:word>",
            2,
        ));
        // The reinforcer harness controls are operator level 2 (PR #1805 review): at level 0
        // `rinfo` was a remote block-probing oracle for any player and `ropen`/`rput` opened a
        // live reinforcer menu and conjured items into it without consuming inventory. The
        // handler re-checks the source's permission (`support::command`).
        event.commands.push(mod_api::Command::op(
            "securitycraft rinfo <pos:block_pos>",
            2,
        ));
        // The BlockReinforcerMenu readout and opener: the headless harness cannot
        // swing an item in the air reliably, so it opens the menu with a command
        // and reads its two slots from the parsed chat reply.
        event
            .commands
            .push(mod_api::Command::op("securitycraft rmenu", 2));
        event
            .commands
            .push(mod_api::Command::op("securitycraft ropen", 2));
        event.commands.push(mod_api::Command::op(
            "securitycraft rput <count:integer>",
            2,
        ));
        event
            .commands
            .push(mod_api::Command::op("securitycraft rtake", 2));
    }

    /// A click in a menu a mod opened: the reinforcer's two-slot menu mirrors its
    /// input into a result and consumes the input when the result is taken.
    fn menu_clicked(&self, host: &mut dyn ServerHost, event: &mut MenuClickedEvent) {
        support::on_reinforcer_menu_clicked(host, event);
    }

    /// A menu a mod opened closed, or its player left: every digit that player typed is gone.
    fn menu_closed(&self, _host: &mut dyn ServerHost, event: &mut MenuClosedEvent) {
        support::on_menu_closed(event.uuid);
    }

    /// The player's block menu closed (closed, out of reach, died, changed level or left): the
    /// keypad session at that block is forgotten as well.
    fn player_container_close(
        &self,
        host: &mut dyn ServerHost,
        event: &mut PlayerContainerCloseEvent<'_>,
    ) {
        if event.menu == support::KEYPAD_MENU {
            support::on_container_closed(event.player, event.dimension, event.pos);
        } else if event.menu == support::CONTAINER_MENU
            && let Some(pos) = event.pos
        {
            support::on_barrel_container_closed(host, event.player, event.dimension, pos);
        } else if event.menu == support::FURNACE_MENU
            && let Some(pos) = event.pos
        {
            support::on_furnace_container_closed(host, event.player, event.dimension, pos);
        } else if event.menu == support::SMOKER_MENU
            && let Some(pos) = event.pos
        {
            support::on_smoker_container_closed(host, event.player, event.dimension, pos);
        }
    }

    /// A state was committed. A keypad that is gone — a player's break,
    /// `/setblock`, `/fill`, a piston, an explosion — queues its installed
    /// modules for a drop; `block_drops` (a loot roll) is not asked for a
    /// level-side removal, so a module dropped only there vanishes with the
    /// block. Upstream's `IModuleInventory.dropAllModules`.
    fn block_changed(&self, level: &dyn LevelHost, event: &mut BlockChangedEvent) {
        support::on_block_changed(level, event);
    }

    /// The level ticked: the modules of a keypad removed during it are spawned
    /// as item entities (`block_changed` has a read-only level).
    fn level_tick_post(&self, host: HostSide, event: &mut LevelTickPostEvent) {
        if let HostSide::Server(host) = host {
            support::on_level_tick_post(host, event);
        }
    }

    /// Runs a `/securitycraft` usage and reports its one line.
    fn run_mod_command(
        &self,
        host: &mut dyn ServerHost,
        event: &mut RunModCommandEvent<'_>,
    ) -> Flow {
        let Some(line) = support::command(host, event) else {
            return Flow::Continue;
        };
        support::feedback(host, &line);
        Flow::Cancel
    }
}
