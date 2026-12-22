// The keypad's access-control rules, pure and unit-tested.
//
// Upstream (`KeypadBlock`, `KeypadBlockEntity`, `IPasscodeProtected`,
// `CheckPasscode`, `SetPasscode`, `PasscodeUtils`) keeps a salted hash of the
// typed digits, verifies a submitted entry against it, and on a match cycles
// the keypad's `POWERED` state for `signalLength` ticks, which is what opens a
// reinforced door beside it through ordinary redstone. This module holds the
// parts of that which need no game: the entry, the digest, the verdict and the
// signal countdown. The glue in `support.rs` reads and writes the world.
//
// Upstream double-hashes (SHA-512 on the client, PBKDF2-HMAC-SHA1 with 65,536
// rounds and a random 16-byte salt on the server). The port keeps a salted
// SHA-256 digest: the same shape (a random salt per keypad, a one-way digest,
// the plain digits never saved) without a key-derivation loop on the server
// thread. Recorded as a deliberate deviation.
//
// The digest is computed by [`sha256`] below, this port's own implementation:
// the registry refuses a package that declares any dependency but the SDK
// (`tools/native-subset/src/manifests.rs`, R9), so a hash crate cannot travel
// with a native `.hmod`.

/// The shortest code a keypad accepts. A one-digit PIN is a 10-value secret: five
/// guesses reach 50%, so the server refuses anything shorter than four digits (a
/// review finding of 2026-11-18). Upstream's text box filters to digits but has no
/// minimum; this port's minimum is enforced on both the set screen and the
/// `/securitycraft code` control.
pub const MIN_CODE_LEN: usize = 4;

/// The longest entry the keypad accepts. Upstream's text box has no limit, but
/// its legacy passcodes were at most 20 characters; beyond that typos are the
/// only thing a longer code buys.
pub const MAX_CODE_LEN: usize = 20;

/// Failed check attempts allowed before a lockout. Five guesses against a
/// four-digit code leave a 0.05% chance; the lockout then costs time, not guesses.
pub const MAX_FAILED_ATTEMPTS: u32 = 5;

/// How long a keypad refuses verification after [`MAX_FAILED_ATTEMPTS`] failures, in
/// milliseconds. A per-player, per-keypad lockout (ten seconds) slows guessing without
/// locking other players out of the same keypad.
pub const LOCKOUT_MS: u64 = 10_000;

/// The default time the keypad stays powered after a correct code
/// (`SignalLengthOption(60)`, 60 ticks = 3 s).
pub const DEFAULT_SIGNAL_TICKS: i32 = 60;

/// Menu-button ids the keypad screen sends. 0..=9 are the digits, so the two
/// other keys start above them.
pub const BUTTON_BACKSPACE: i32 = 10;
pub const BUTTON_SUBMIT: i32 = 11;

/// A key on the keypad screen.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Button {
    Digit(u8),
    Backspace,
    Submit,
}

/// The damage a wrong passcode deals when the keypad's harming module is installed:
/// `ConfigHandler.SERVER.incorrectPasscodeDamage`, two hearts = 4 health points.
pub const INCORRECT_PASSCODE_DAMAGE: f32 = 4.0;

/// Whether `player` may install a module on a keypad owned by `owner`.
///
/// Upstream's `ModuleItem.useOn` returns `PASS` unless `IOwnable.isOwnedBy(player)`:
/// the owner is the player who placed the block, and an unowned block (an old save,
/// a dispenser placement) installs nothing.
#[must_use]
pub fn may_install(owner: Option<u128>, player: u128) -> bool {
    owner == Some(player)
}

/// Whether `player` may set a keypad's code, first or again.
///
/// Upstream gates every set on ownership twice: `IPasscodeProtected.verifyPasscodeSet` opens
/// the set screen only for the block's owner (a stranger is told the block is "not set up"),
/// and `SetPasscode.handle` refuses the hashed code unless `IOwnable.isOwnedBy(player)` — so a
/// client-sent set from a screen that outlived the check stores nothing either. An unowned
/// keypad (a dispenser placement, an old save) is nobody's to set.
#[must_use]
pub fn may_set_code(owner: Option<u128>, player: u128) -> bool {
    owner == Some(player)
}

/// The damage a wrong submission deals, `None` without the harming module.
///
/// Upstream's `IPasscodeProtected.onIncorrectPasscodeEntered`: with the harming module
/// installed a wrong code hurts the player; a keypad without it only reports the failure.
#[must_use]
pub fn wrong_code_damage(harming: bool) -> Option<f32> {
    harming.then_some(INCORRECT_PASSCODE_DAMAGE)
}

/// The id the jar ships for its disguise module (`data/securitycraft/recipe/disguise_module.json`,
/// `assets/securitycraft/models/item/disguise_module.json`). The artefact's id wins over any name
/// the brief guessed from the mod's marketing.
pub const DISGUISE_MODULE: &str = "securitycraft:disguise_module";

/// The fixed tint (0xRRGGBB) a disguised keypad renders with in this port. Upstream's disguise
/// module carries a GUI-chosen block state (`DisguiseModuleScreen`, `SetStateOnDisguiseModule`);
/// the pin stamps no module screen, so the port fixes one distinctive appearance instead. The
/// simplification is recorded as a deviation in `notes.md`.
pub const DISGUISE_TINT: u32 = 0x00_FF_00;

/// The tint a keypad carrying `modules` renders with, or `None` for its own look.
///
/// Upstream's `IModuleInventory.isModuleEnabled(ModuleType.DISGUISE)` gates the disguised render;
/// the check is by id so it is order-independent and survives other modules being installed.
#[must_use]
pub fn disguise_tint(modules: &[String]) -> Option<u32> {
    modules
        .iter()
        .any(|module| module == DISGUISE_MODULE)
        .then_some(DISGUISE_TINT)
}

/// The most players a list module carries (upstream `ListModuleData.MAX_PLAYERS`).
pub const MAX_LIST_PLAYERS: usize = 50;

/// The customizable data of a list module: the players on it and whether it affects
/// everyone. Upstream's `ListModuleData` also carries a team list; this slice has no
/// team surface in the SDK, so that field is not carried (recorded as a deviation).
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ListData {
    players: Vec<String>,
    affect_everyone: bool,
}

impl ListData {
    /// An empty list, as a freshly crafted module carries.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Adds a player, up to [`MAX_LIST_PLAYERS`], without duplicating a name.
    #[must_use]
    pub fn with_player(mut self, player: &str) -> Self {
        if self.players.len() >= MAX_LIST_PLAYERS || self.contains(player) {
            return self;
        }
        self.players.push(player.to_owned());
        self
    }

    /// Sets whether everyone is affected, as upstream's `updateAffectEveryone`.
    #[must_use]
    pub fn affecting_everyone(mut self, affects: bool) -> Self {
        self.affect_everyone = affects;
        self
    }

    /// The players on the list, in insertion order.
    #[must_use]
    pub fn players(&self) -> &[String] {
        &self.players
    }

    /// Whether this list affects everyone rather than just the named players.
    #[must_use]
    pub fn affects_everyone(&self) -> bool {
        self.affect_everyone
    }

    /// Whether `player` is on the list, compared case-insensitively as upstream's
    /// `ListModuleData.isPlayerOnList` does.
    #[must_use]
    pub fn contains(&self, player: &str) -> bool {
        self.players
            .iter()
            .any(|listed| listed.eq_ignore_ascii_case(player))
    }
}

/// Whether an allowlist module opens the keypad for `player` without a code.
///
/// Upstream's `IModuleInventory.isAllowed`: a keypad without the module allows
/// nobody; with one, a listed player (or everyone, when the list is set that way)
/// is allowed and `KeypadBlock.useWithoutItem` calls `activate` without a code.
#[must_use]
pub fn is_allowed(installed: bool, data: &ListData, player: &str) -> bool {
    installed && (data.affects_everyone() || data.contains(player))
}

/// Whether a denylist module refuses `player` any interaction with the keypad.
///
/// Upstream's `IModuleInventory.isDenied`: a keypad without the module denies
/// nobody; with one, `affectEveryone` denies everyone except the owner, otherwise
/// the team/player lists deny. `KeypadBlock.useWithoutItem` checks deny **before**
/// allow, so a listed player on both lists is refused. The owner exception is the
/// glue's (the pure rule receives only the acting player's key).
#[must_use]
pub fn is_denied(installed: bool, data: &ListData, player: &str) -> bool {
    installed && (data.affects_everyone() || data.contains(player))
}

/// The key a menu-button id stands for, `None` for an id the screen never
/// sends.
#[must_use]
pub fn button(id: i32) -> Option<Button> {
    match id {
        0..=9 => Some(Button::Digit(u8::try_from(id).ok()?)),
        BUTTON_BACKSPACE => Some(Button::Backspace),
        BUTTON_SUBMIT => Some(Button::Submit),
        _ => None,
    }
}

/// Whether `code` is something a player could set: [`MIN_CODE_LEN`] to
/// [`MAX_CODE_LEN`] ASCII digits. Upstream's text box filters to `\d*`, so letters
/// never reach the server; the minimum is this port's (see [`MIN_CODE_LEN`]).
#[must_use]
pub fn valid_code(code: &str) -> bool {
    (MIN_CODE_LEN..=MAX_CODE_LEN).contains(&code.len())
        && code.bytes().all(|byte| byte.is_ascii_digit())
}

/// The hex digest a keypad stores: SHA-256 over the salt's bytes followed by
/// the code's digits. `None` when the code or the salt is malformed, so a
/// corrupt save cannot become a code that matches everything.
#[must_use]
pub fn hash_code(code: &str, salt_hex: &str) -> Option<String> {
    if !valid_code(code) {
        return None;
    }
    let mut message = decode_hex(salt_hex)?;
    message.extend_from_slice(code.as_bytes());
    Some(encode_hex(&sha256(&message)))
}

/// A salt as the hex a keypad saves, from the bytes the level's random gave.
#[must_use]
pub fn new_salt(bytes: &[u8]) -> String {
    encode_hex(bytes)
}

/// What a submitted entry means.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Verdict {
    /// No code has been set on this keypad yet (`getPasscode() == null`).
    NotSet,
    /// Nothing was typed; upstream's check screen sends it and the server's
    /// comparison fails.
    Empty,
    /// The digest matches the stored one.
    Correct,
    /// Anything else.
    Incorrect,
}

/// Compares the typed `entry` with the keypad's stored digest.
#[must_use]
pub fn submit(entry: &str, salt_hex: &str, stored: Option<&str>) -> Verdict {
    let Some(stored) = stored else {
        return Verdict::NotSet;
    };
    if entry.is_empty() {
        return Verdict::Empty;
    }
    match hash_code(entry, salt_hex) {
        Some(digest) if digest == stored => Verdict::Correct,
        _ => Verdict::Incorrect,
    }
}

/// The digits typed into an open keypad screen since it opened.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct Entry {
    text: String,
}

impl Entry {
    /// An empty entry.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// The digits typed so far.
    #[must_use]
    pub fn text(&self) -> &str {
        &self.text
    }

    /// How many digits were typed.
    #[must_use]
    pub fn len(&self) -> usize {
        self.text.len()
    }

    /// Whether no digit was typed.
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.text.is_empty()
    }

    /// Adds one digit, refusing a tenth-plus digit and a non-digit.
    pub fn push(&mut self, digit: u8) -> bool {
        if digit > 9 || self.len() >= MAX_CODE_LEN {
            return false;
        }
        self.text.push(char::from(b'0' + digit));
        true
    }

    /// Removes the last digit; false when there was none.
    pub fn backspace(&mut self) -> bool {
        self.text.pop().is_some()
    }

    /// Forgets every digit, as opening the screen or submitting does.
    pub fn clear(&mut self) {
        self.text.clear();
    }

    /// The code display: one `*` per typed digit, never the digits themselves
    /// (upstream's censoring text box unless "show passcode" is ticked).
    #[must_use]
    pub fn masked(&self) -> String {
        "*".repeat(self.len())
    }
}

/// The direction the keypad's face points when a player with `yaw` places it:
/// the opposite of the way they look, as upstream's
/// `getNearestLookingDirection().getOpposite()` does. Vanilla's quarter turns
/// are `floor(yaw / 90 + 0.5) mod 4` = south, west, north, east.
#[must_use]
pub fn facing_from_yaw(yaw: f32) -> &'static str {
    let quarter = ((yaw / 90.0 + 0.5).floor() as i64).rem_euclid(4);
    ["north", "east", "south", "west"][usize::try_from(quarter).unwrap_or_default()]
}

/// Whether the open keypad screen checks an entered code or sets the first one
/// (`openPasscodeGUI` vs `openSetPasscodeScreen`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Mode {
    /// Ask for the code (a code is set).
    Check,
    /// Ask for a code to store (the keypad has none).
    Set,
}

impl Mode {
    /// The mode a saved `mode` field names; anything but `1` is check.
    #[must_use]
    pub fn from_int(value: i32) -> Self {
        if value == 1 { Self::Set } else { Self::Check }
    }

    /// The mode as the block entity saves it.
    #[must_use]
    pub fn code(self) -> i32 {
        match self {
            Self::Check => 0,
            Self::Set => 1,
        }
    }
}

/// What the keypad does with a submitted entry.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Action {
    /// The code matched: power the keypad.
    Open,
    /// The code did not match.
    Wrong,
    /// A valid new code was typed in set mode; store its digest.
    Set,
    /// Enter was pressed with nothing typed.
    Empty,
    /// Enter was pressed with a code shorter than [`MIN_CODE_LEN`] (or longer than
    /// [`MAX_CODE_LEN`]): refused before any comparison.
    TooShort,
    /// A check on a keypad with no code becomes a set.
    Check,
}

/// Decides what Enter means, from the screen's mode, the typed entry, the
/// keypad's salt and its stored digest. Upstream: the set screen saves any
/// non-empty digit string, and the check screen compares the digest.
#[must_use]
pub fn after_submit(mode: Mode, entry: &str, salt_hex: &str, stored: Option<&str>) -> Action {
    if entry.is_empty() {
        return Action::Empty;
    }
    if !valid_code(entry) {
        return Action::TooShort;
    }
    match mode {
        Mode::Set => Action::Set,
        Mode::Check => match submit(entry, salt_hex, stored) {
            Verdict::Correct => Action::Open,
            Verdict::Incorrect | Verdict::Empty => Action::Wrong,
            Verdict::NotSet => Action::Check,
        },
    }
}

/// A per-keypad, per-player verification budget: [`MAX_FAILED_ATTEMPTS`] wrong
/// codes, then a [`LOCKOUT_MS`] pause. Kept beside the session rather than in the
/// block entity, so it is not saved and cannot be reset by reopening the screen.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct Throttle {
    failures: u32,
    locked_until_ms: u64,
}

impl Throttle {
    /// Whether this session may verify a code at `now_ms` (a monotonic clock in
    /// milliseconds; the glue passes the system clock).
    #[must_use]
    pub fn allows(&self, now_ms: u64) -> bool {
        now_ms >= self.locked_until_ms
    }

    /// Record a wrong code. The fifth failure starts a lockout; a later failure after
    /// the lockout starts another.
    pub fn failed(&mut self, now_ms: u64) {
        self.failures = self.failures.saturating_add(1);
        if self.failures >= MAX_FAILED_ATTEMPTS {
            self.failures = 0;
            self.locked_until_ms = now_ms.saturating_add(LOCKOUT_MS);
        }
    }

    /// Record a correct code: the budget resets.
    pub fn succeeded(&mut self) {
        self.failures = 0;
        self.locked_until_ms = 0;
    }
}

/// Whether a verification may go ahead on a keypad that may carry the smart module.
///
/// Upstream's keypad-side cooldown exists only with that module: `IPasscodeProtected`
/// `onIncorrectPasscodeEntered` calls `startCooldown()` under
/// `isModuleEnabled(ModuleType.SMART)`, and `CheckPasscode.handle` refuses a
/// verification while `isOnCooldown()` holds. Without the module only the separate
/// per-player 250 ms spam guard remains (not modelled in this port). The retry
/// budget below is this port's form of that cooldown.
#[must_use]
pub fn cooldown_allows(smart: bool, throttle: &Throttle, now_ms: u64) -> bool {
    !smart || throttle.allows(now_ms)
}

/// Records a wrong code against the smart-module cooldown budget.
///
/// Without the module upstream records nothing on the keypad, so no later install
/// can inherit a lockout earned before it was there.
pub fn cooldown_failed(smart: bool, throttle: &mut Throttle, now_ms: u64) {
    if smart {
        throttle.failed(now_ms);
    }
}

/// One tick of the keypad's power countdown: the ticks left and whether the
/// keypad turns its signal off now. Upstream schedules a block tick at
/// `signalLength` when it powers on and clears `POWERED` there.
#[must_use]
pub fn tick_signal(remaining: i32) -> (i32, bool) {
    if remaining <= 0 {
        return (0, false);
    }
    let next = remaining - 1;
    (next, next == 0)
}

/// Whether a passcode container opened, and if not, why.
///
/// Upstream's `IPasscodeProtected` blocks (`keypad_barrel`, `keypad_chest`,
/// `keypad_furnace`, `keypad_smoker`) reuse the keypad's code check before the
/// block's own container menu may open. The owner check is the same
/// `IOwnable.isOwnedBy` the set and module paths already use; the digest is the
/// same salted SHA-256, so a saved container's code still opens it after a
/// restart.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ContainerAccess {
    /// The owner typed the right code: open the container's menu.
    Open,
    /// The player is not the container's owner.
    NotOwner,
    /// The container has no stored code yet.
    NoCode,
    /// A code was stored, but the entry did not match it.
    WrongCode,
}

/// The pure access rule of a carried passcode container.
#[must_use]
pub fn container_access(
    owner: Option<u128>,
    player: u128,
    stored: Option<&str>,
    salt_hex: &str,
    entered: &str,
) -> ContainerAccess {
    if !may_set_code(owner, player) {
        return ContainerAccess::NotOwner;
    }
    let Some(stored) = stored else {
        return ContainerAccess::NoCode;
    };
    match submit(entered, salt_hex, Some(stored)) {
        Verdict::Correct => ContainerAccess::Open,
        _ => ContainerAccess::WrongCode,
    }
}

/// What a submitted code does to a passcode trapdoor.
///
/// Upstream's `KeypadTrapDoorBlock.activate` cycles the `open` state and schedules
/// an off tick after `signalLength` (default 60); an incorrect entry changes
/// nothing. The door family shares the same rule.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TrapdoorChange {
    /// No verdict: `open` is left as it is.
    Unchanged,
    /// The owner typed the right code: flip `open` and count down these ticks.
    Opened(i32),
}

/// The pure access-and-flip rule of a carried passcode trapdoor (or door).
#[must_use]
pub fn trapdoor_access(
    owner: Option<u128>,
    player: u128,
    stored: Option<&str>,
    salt_hex: &str,
    entered: &str,
    signal_ticks: i32,
) -> TrapdoorChange {
    match container_access(owner, player, stored, salt_hex, entered) {
        ContainerAccess::Open => TrapdoorChange::Opened(signal_ticks),
        _ => TrapdoorChange::Unchanged,
    }
}

/// One tick of a trapdoor's open countdown, upstream's `tick` clearing `open`.
#[must_use]
pub fn trapdoor_tick(remaining: i32) -> (i32, bool) {
    tick_signal(remaining)
}

/// The two block positions of a double-high passcode door, given the half that was
/// acted on. Upstream's `KeypadDoorBlock.activate` cycles `open` on both halves;
/// the harness acts on the lower half, but the rule is symmetric so an upper-half
/// click closes both too.
#[must_use]
pub fn door_halves(pos: [i32; 3], half: &str) -> ([i32; 3], [i32; 3]) {
    // Normalised to (lower, upper) whichever half was acted on.
    if half == "upper" {
        ([pos[0], pos[1] - 1, pos[2]], pos)
    } else {
        (pos, [pos[0], pos[1] + 1, pos[2]])
    }
}

/// A passcode door's access verdict. Upstream's `KeypadDoorBlock` is the
/// passcode gate on a carried iron door; its verdict has the same shape as the
/// trapdoor's (owner first, then the salted digest, then the open countdown).
#[must_use]
pub fn door_access(
    owner: Option<u128>,
    player: u128,
    stored: Option<&str>,
    salt_hex: &str,
    entered: &str,
    signal_ticks: i32,
) -> TrapdoorChange {
    trapdoor_access(owner, player, stored, salt_hex, entered, signal_ticks)
}

/// One tick of a passcode door's open countdown, clearing `open` on the last tick.
#[must_use]
pub fn door_tick(remaining: i32) -> (i32, bool) {
    trapdoor_tick(remaining)
}

fn encode_hex(bytes: &[u8]) -> String {
    let mut hex = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        use std::fmt::Write as _;
        let _ = write!(hex, "{byte:02x}");
    }
    hex
}

fn decode_hex(text: &str) -> Option<Vec<u8>> {
    if !text.len().is_multiple_of(2) {
        return None;
    }
    let mut bytes = Vec::with_capacity(text.len() / 2);
    for pair in text.as_bytes().as_chunks::<2>().0 {
        let high = hex_digit(pair[0])?;
        let low = hex_digit(pair[1])?;
        bytes.push(high << 4 | low);
    }
    Some(bytes)
}

fn hex_digit(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

/// SHA-256 of `message` (FIPS 180-4), this port's own code.
///
/// The keypad's digest used to come from the `sha2` crate; the registry refuses
/// any package that declares a dependency other than the SDK
/// (`tools/native-subset/src/manifests.rs`, R9), so the hash lives here instead.
/// It is written from the standard — the round constants, the compression
/// function and the padding — not translated from a crate.
///
/// Padding: one `0x80` byte, zeros until the length is 56 modulo 64, then the
/// message's length in bits as a big-endian `u64` — so a message of 55 bytes
/// still fits one block and 56 bytes takes two.
fn sha256(message: &[u8]) -> [u8; 32] {
    let mut state = SHA256_INITIAL;
    let bit_length = (message.len() as u64).wrapping_mul(8);
    let mut padded = Vec::with_capacity(message.len() + 72);
    padded.extend_from_slice(message);
    padded.push(0x80);
    while padded.len() % 64 != 56 {
        padded.push(0);
    }
    padded.extend_from_slice(&bit_length.to_be_bytes());
    for block in padded.as_chunks::<64>().0 {
        sha256_compress(&mut state, block);
    }
    let mut digest = [0u8; 32];
    for (word, chunk) in state.iter().zip(digest.as_chunks_mut::<4>().0) {
        chunk[..].copy_from_slice(&word.to_be_bytes());
    }
    digest
}

/// The SHA-256 round constants: the first 32 bits of the fractional parts of the
/// cube roots of the first 64 primes (FIPS 180-4, §4.2.2).
const SHA256_K: [u32; 64] = [
    0x428a_2f98,
    0x7137_4491,
    0xb5c0_fbcf,
    0xe9b5_dba5,
    0x3956_c25b,
    0x59f1_11f1,
    0x923f_82a4,
    0xab1c_5ed5,
    0xd807_aa98,
    0x1283_5b01,
    0x2431_85be,
    0x550c_7dc3,
    0x72be_5d74,
    0x80de_b1fe,
    0x9bdc_06a7,
    0xc19b_f174,
    0xe49b_69c1,
    0xefbe_4786,
    0x0fc1_9dc6,
    0x240c_a1cc,
    0x2de9_2c6f,
    0x4a74_84aa,
    0x5cb0_a9dc,
    0x76f9_88da,
    0x983e_5152,
    0xa831_c66d,
    0xb003_27c8,
    0xbf59_7fc7,
    0xc6e0_0bf3,
    0xd5a7_9147,
    0x06ca_6351,
    0x1429_2967,
    0x27b7_0a85,
    0x2e1b_2138,
    0x4d2c_6dfc,
    0x5338_0d13,
    0x650a_7354,
    0x766a_0abb,
    0x81c2_c92e,
    0x9272_2c85,
    0xa2bf_e8a1,
    0xa81a_664b,
    0xc24b_8b70,
    0xc76c_51a3,
    0xd192_e819,
    0xd699_0624,
    0xf40e_3585,
    0x106a_a070,
    0x19a4_c116,
    0x1e37_6c08,
    0x2748_774c,
    0x34b0_bcb5,
    0x391c_0cb3,
    0x4ed8_aa4a,
    0x5b9c_ca4f,
    0x682e_6ff3,
    0x748f_82ee,
    0x78a5_636f,
    0x84c8_7814,
    0x8cc7_0208,
    0x90be_fffa,
    0xa450_6ceb,
    0xbef9_a3f7,
    0xc671_78f2,
];

/// The SHA-256 initial hash value: the first 32 bits of the fractional parts of
/// the square roots of the first 8 primes (FIPS 180-4, §5.3.3).
const SHA256_INITIAL: [u32; 8] = [
    0x6a09_e667,
    0xbb67_ae85,
    0x3c6e_f372,
    0xa54f_f53a,
    0x510e_527f,
    0x9b05_688c,
    0x1f83_d9ab,
    0x5be0_cd19,
];

/// One SHA-256 block: extend its sixteen words to sixty-four, then run the
/// sixty-four rounds over the working variables.
fn sha256_compress(state: &mut [u32; 8], block: &[u8]) {
    let mut schedule = [0u32; 64];
    for (word, chunk) in schedule.iter_mut().zip(block.as_chunks::<4>().0) {
        *word = u32::from_be_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]);
    }
    for index in 16..64 {
        let thirteen_back = schedule[index - 15];
        let two_back = schedule[index - 2];
        let sigma0 =
            thirteen_back.rotate_right(7) ^ thirteen_back.rotate_right(18) ^ (thirteen_back >> 3);
        let sigma1 = two_back.rotate_right(17) ^ two_back.rotate_right(19) ^ (two_back >> 10);
        schedule[index] = schedule[index - 16]
            .wrapping_add(sigma0)
            .wrapping_add(schedule[index - 7])
            .wrapping_add(sigma1);
    }
    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = *state;
    for (&constant, &word) in SHA256_K.iter().zip(schedule.iter()) {
        let sigma1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
        let choose = (e & f) ^ (!e & g);
        let temp1 = h
            .wrapping_add(sigma1)
            .wrapping_add(choose)
            .wrapping_add(constant)
            .wrapping_add(word);
        let sigma0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
        let majority = (a & b) ^ (a & c) ^ (b & c);
        let temp2 = sigma0.wrapping_add(majority);
        h = g;
        g = f;
        f = e;
        e = d.wrapping_add(temp1);
        d = c;
        c = b;
        b = a;
        a = temp1.wrapping_add(temp2);
    }
    for (slot, value) in state.iter_mut().zip([a, b, c, d, e, f, g, h]) {
        *slot = slot.wrapping_add(value);
    }
}

// --- the passcode furnace (slice 10) ---------------------------------------

/// Which cooking table a passcode machine matches. Upstream's `FurnaceType`:
/// a furnace smelts, a smoker smokes, a blast furnace blasts. The smoker's
/// shorter cook time is a property of the recipes in that table, read from the
/// game at tick time, not a multiplier applied here.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CookKind {
    Furnace,
    Smoker,
}

impl CookKind {
    /// The recipe type id whose table this cooker matches — the pin's
    /// `FurnaceKind::recipe_type()`: a smoker smokes, a furnace smelts.
    pub fn recipe_type(self) -> &'static str {
        match self {
            Self::Furnace => "minecraft:smelting",
            Self::Smoker => "minecraft:smoking",
        }
    }
}

/// The passcode furnace's three slots: input, fuel and output.
pub const FURNACE_INPUT: usize = 0;
pub const FURNACE_FUEL: usize = 1;
pub const FURNACE_OUTPUT: usize = 2;
pub const FURNACE_SLOTS: usize = 3;

/// The saved furnace timing, as `AbstractFurnaceBlockEntity`'s four int fields.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FurnaceState {
    pub burn: i32,
    pub burn_total: i32,
    pub progress: i32,
    pub total: i32,
}

impl FurnaceState {
    /// A furnace is lit only while fuel is burning.
    pub fn is_burning(self) -> bool {
        self.burn > 0
    }
}

/// What one tick asks the glue to do besides advancing the saved state.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct FurnaceStep {
    pub consume_fuel: bool,
    pub smelt: bool,
}

/// The world facts one passcode-furnace tick reads.
#[derive(Clone, Copy, Debug)]
pub struct FurnaceTick {
    pub has_input: bool,
    pub recipe_time: Option<u32>,
    pub fuel_time: u32,
    pub output_ok: bool,
}

/// The owner-and-code verdict for a passcode container's new id. Upstream's
/// `IPasscodeProtected.verifyPasscodeSet` and `CheckPasscode.handle` check the owner first, then
/// the salted digest; this is that rule for the furnace id, kept as its own symbol so the two
/// passcode families' call sites cannot drift apart silently.
pub fn furnace_access(
    owner: Option<u128>,
    player: u128,
    stored: Option<&str>,
    salt: &str,
    code: &str,
) -> bool {
    // Upstream checks ownership before it compares a digest; the passcode container rule already
    // models both gates, so this id uses the same verdict (Open is the only grant).
    container_access(owner, player, stored, salt, code) == ContainerAccess::Open
}

/// `AbstractFurnaceBlockEntity.serverTick`'s furnace branch, in the pure form: burn fuel, advance
/// the cook timer against the matched recipe's time and smelt one input when it completes.
pub fn furnace_tick(state: &mut FurnaceState, input: FurnaceTick) -> FurnaceStep {
    let mut step = FurnaceStep::default();
    if state.burn > 0 {
        state.burn -= 1;
    }
    // The furnace cooks at the recipe's own speed (no tier scaling here).
    if let Some(recipe_time) = input.recipe_time {
        state.total = recipe_time.max(1) as i32;
    }
    let burning = state.burn > 0;
    let valid = input.has_input && input.recipe_time.is_some() && input.output_ok;
    if burning || (input.fuel_time > 0 && input.has_input) {
        if !burning && valid {
            let burn = input.fuel_time;
            if burn > 0 {
                state.burn = burn as i32;
                state.burn_total = burn as i32;
                step.consume_fuel = true;
            }
        }
        if state.burn > 0 && valid {
            state.progress += 1;
            if state.progress >= state.total.max(1) {
                state.progress = 0;
                if let Some(recipe_time) = input.recipe_time {
                    state.total = recipe_time.max(1) as i32;
                }
                step.smelt = true;
            }
        } else {
            state.progress = 0;
        }
    } else if state.burn <= 0 && state.progress > 0 {
        state.progress = (state.progress - 2).clamp(0, state.total.max(0));
    }
    step
}

// --- the universal block modifier: reinforced <-> vanilla --------------------

/// The counterpart of a block under the universal block remover/reinforcer.
///
/// Upstream's `IReinforcedBlock` keeps two `Map<Block, Block>` tables,
/// `VANILLA_TO_SECURITYCRAFT` and `SECURITYCRAFT_TO_VANILLA`. The reinforcer walks
/// the first (`to_reinforced = true`), the remover walks the second. The carried
/// family is the three simple cube blocks, the oak stairs, the oak log, the oak
/// slab, the oak fence gate, the oak fence and the cobblestone wall whose 26.3
/// templates exist; a block outside the table has no conversion (upstream's
/// `get(...)` returns `null`, so `convertBlock` returns `false` and the click
/// passes through). The property-bearing pairs are the oak stairs, the oak log,
/// the oak slab, the oak fence gate, the oak fence, the cobblestone wall and
/// the mossy cobblestone wall, the mossy stone-brick wall, the stone-brick
/// wall and the end stone-brick wall; each pair's copied set is declared below.
#[must_use]
pub fn converted_block(id: &str, to_reinforced: bool) -> Option<&'static str> {
    // Upstream's two maps are inverses over the same `(reinforced, vanilla)` pairs.
    const PAIRS: [(&str, &str); 130] = [
        ("securitycraft:reinforced_stone", "minecraft:stone"),
        (
            "securitycraft:reinforced_iron_block",
            "minecraft:iron_block",
        ),
        (
            "securitycraft:reinforced_oak_planks",
            "minecraft:oak_planks",
        ),
        (
            "securitycraft:reinforced_oak_stairs",
            "minecraft:oak_stairs",
        ),
        ("securitycraft:reinforced_oak_log", "minecraft:oak_log"),
        ("securitycraft:reinforced_oak_slab", "minecraft:oak_slab"),
        (
            "securitycraft:reinforced_oak_fence_gate",
            "minecraft:oak_fence_gate",
        ),
        ("securitycraft:reinforced_oak_fence", "minecraft:oak_fence"),
        (
            "securitycraft:reinforced_cobblestone_wall",
            "minecraft:cobblestone_wall",
        ),
        (
            "securitycraft:reinforced_mossy_cobblestone_wall",
            "minecraft:mossy_cobblestone_wall",
        ),
        (
            "securitycraft:reinforced_mossy_stone_brick_wall",
            "minecraft:mossy_stone_brick_wall",
        ),
        (
            "securitycraft:reinforced_stone_brick_wall",
            "minecraft:stone_brick_wall",
        ),
        (
            "securitycraft:reinforced_end_stone_brick_wall",
            "minecraft:end_stone_brick_wall",
        ),
        (
            "securitycraft:reinforced_andesite_wall",
            "minecraft:andesite_wall",
        ),
        (
            "securitycraft:reinforced_blackstone_wall",
            "minecraft:blackstone_wall",
        ),
        (
            "securitycraft:reinforced_brick_wall",
            "minecraft:brick_wall",
        ),
        (
            "securitycraft:reinforced_cobbled_deepslate_wall",
            "minecraft:cobbled_deepslate_wall",
        ),
        (
            "securitycraft:reinforced_deepslate_brick_wall",
            "minecraft:deepslate_brick_wall",
        ),
        (
            "securitycraft:reinforced_deepslate_tile_wall",
            "minecraft:deepslate_tile_wall",
        ),
        (
            "securitycraft:reinforced_diorite_wall",
            "minecraft:diorite_wall",
        ),
        (
            "securitycraft:reinforced_granite_wall",
            "minecraft:granite_wall",
        ),
        (
            "securitycraft:reinforced_mud_brick_wall",
            "minecraft:mud_brick_wall",
        ),
        (
            "securitycraft:reinforced_nether_brick_wall",
            "minecraft:nether_brick_wall",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_brick_wall",
            "minecraft:polished_blackstone_brick_wall",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_wall",
            "minecraft:polished_blackstone_wall",
        ),
        (
            "securitycraft:reinforced_polished_deepslate_wall",
            "minecraft:polished_deepslate_wall",
        ),
        (
            "securitycraft:reinforced_polished_tuff_wall",
            "minecraft:polished_tuff_wall",
        ),
        (
            "securitycraft:reinforced_prismarine_wall",
            "minecraft:prismarine_wall",
        ),
        (
            "securitycraft:reinforced_red_nether_brick_wall",
            "minecraft:red_nether_brick_wall",
        ),
        (
            "securitycraft:reinforced_red_sandstone_wall",
            "minecraft:red_sandstone_wall",
        ),
        (
            "securitycraft:reinforced_sandstone_wall",
            "minecraft:sandstone_wall",
        ),
        (
            "securitycraft:reinforced_tuff_brick_wall",
            "minecraft:tuff_brick_wall",
        ),
        ("securitycraft:reinforced_tuff_wall", "minecraft:tuff_wall"),
        ("securitycraft:reinforced_tuff", "minecraft:tuff"),
        (
            "securitycraft:reinforced_polished_tuff",
            "minecraft:polished_tuff",
        ),
        (
            "securitycraft:reinforced_chiseled_tuff",
            "minecraft:chiseled_tuff",
        ),
        (
            "securitycraft:reinforced_chiseled_tuff_bricks",
            "minecraft:chiseled_tuff_bricks",
        ),
        (
            "securitycraft:reinforced_polished_tuff_slab",
            "minecraft:polished_tuff_slab",
        ),
        (
            "securitycraft:reinforced_polished_tuff_stairs",
            "minecraft:polished_tuff_stairs",
        ),
        (
            "securitycraft:reinforced_tuff_brick_slab",
            "minecraft:tuff_brick_slab",
        ),
        (
            "securitycraft:reinforced_tuff_brick_stairs",
            "minecraft:tuff_brick_stairs",
        ),
        (
            "securitycraft:reinforced_tuff_bricks",
            "minecraft:tuff_bricks",
        ),
        ("securitycraft:reinforced_tuff_slab", "minecraft:tuff_slab"),
        (
            "securitycraft:reinforced_tuff_stairs",
            "minecraft:tuff_stairs",
        ),
        (
            "securitycraft:reinforced_acacia_slab",
            "minecraft:acacia_slab",
        ),
        (
            "securitycraft:reinforced_acacia_stairs",
            "minecraft:acacia_stairs",
        ),
        (
            "securitycraft:reinforced_andesite_slab",
            "minecraft:andesite_slab",
        ),
        (
            "securitycraft:reinforced_andesite_stairs",
            "minecraft:andesite_stairs",
        ),
        (
            "securitycraft:reinforced_bamboo_mosaic_slab",
            "minecraft:bamboo_mosaic_slab",
        ),
        (
            "securitycraft:reinforced_bamboo_mosaic_stairs",
            "minecraft:bamboo_mosaic_stairs",
        ),
        (
            "securitycraft:reinforced_bamboo_slab",
            "minecraft:bamboo_slab",
        ),
        (
            "securitycraft:reinforced_birch_slab",
            "minecraft:birch_slab",
        ),
        (
            "securitycraft:reinforced_bamboo_stairs",
            "minecraft:bamboo_stairs",
        ),
        (
            "securitycraft:reinforced_birch_stairs",
            "minecraft:birch_stairs",
        ),
        (
            "securitycraft:reinforced_blackstone_slab",
            "minecraft:blackstone_slab",
        ),
        (
            "securitycraft:reinforced_blackstone_stairs",
            "minecraft:blackstone_stairs",
        ),
        (
            "securitycraft:reinforced_brick_slab",
            "minecraft:brick_slab",
        ),
        (
            "securitycraft:reinforced_brick_stairs",
            "minecraft:brick_stairs",
        ),
        (
            "securitycraft:reinforced_cherry_slab",
            "minecraft:cherry_slab",
        ),
        (
            "securitycraft:reinforced_cherry_stairs",
            "minecraft:cherry_stairs",
        ),
        (
            "securitycraft:reinforced_cobbled_deepslate_slab",
            "minecraft:cobbled_deepslate_slab",
        ),
        (
            "securitycraft:reinforced_cobbled_deepslate_stairs",
            "minecraft:cobbled_deepslate_stairs",
        ),
        (
            "securitycraft:reinforced_cobblestone_slab",
            "minecraft:cobblestone_slab",
        ),
        (
            "securitycraft:reinforced_cobblestone_stairs",
            "minecraft:cobblestone_stairs",
        ),
        (
            "securitycraft:reinforced_crimson_slab",
            "minecraft:crimson_slab",
        ),
        (
            "securitycraft:reinforced_crimson_stairs",
            "minecraft:crimson_stairs",
        ),
        (
            "securitycraft:reinforced_crystal_quartz_stairs",
            "securitycraft:crystal_quartz_stairs",
        ),
        (
            "securitycraft:reinforced_cut_copper_stairs",
            "minecraft:cut_copper_stairs",
        ),
        (
            "securitycraft:reinforced_dark_oak_stairs",
            "minecraft:dark_oak_stairs",
        ),
        (
            "securitycraft:reinforced_dark_prismarine_stairs",
            "minecraft:dark_prismarine_stairs",
        ),
        (
            "securitycraft:reinforced_deepslate_brick_stairs",
            "minecraft:deepslate_brick_stairs",
        ),
        (
            "securitycraft:reinforced_deepslate_tile_stairs",
            "minecraft:deepslate_tile_stairs",
        ),
        (
            "securitycraft:reinforced_diorite_stairs",
            "minecraft:diorite_stairs",
        ),
        (
            "securitycraft:reinforced_end_stone_brick_stairs",
            "minecraft:end_stone_brick_stairs",
        ),
        (
            "securitycraft:reinforced_exposed_cut_copper_stairs",
            "minecraft:exposed_cut_copper_stairs",
        ),
        (
            "securitycraft:reinforced_granite_stairs",
            "minecraft:granite_stairs",
        ),
        (
            "securitycraft:reinforced_jungle_stairs",
            "minecraft:jungle_stairs",
        ),
        (
            "securitycraft:reinforced_mangrove_stairs",
            "minecraft:mangrove_stairs",
        ),
        (
            "securitycraft:reinforced_mossy_cobblestone_stairs",
            "minecraft:mossy_cobblestone_stairs",
        ),
        (
            "securitycraft:reinforced_mossy_stone_brick_stairs",
            "minecraft:mossy_stone_brick_stairs",
        ),
        (
            "securitycraft:reinforced_mud_brick_stairs",
            "minecraft:mud_brick_stairs",
        ),
        (
            "securitycraft:reinforced_nether_brick_stairs",
            "minecraft:nether_brick_stairs",
        ),
        (
            "securitycraft:reinforced_oxidized_cut_copper_stairs",
            "minecraft:oxidized_cut_copper_stairs",
        ),
        (
            "securitycraft:reinforced_polished_andesite_stairs",
            "minecraft:polished_andesite_stairs",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_brick_stairs",
            "minecraft:polished_blackstone_brick_stairs",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_stairs",
            "minecraft:polished_blackstone_stairs",
        ),
        (
            "securitycraft:reinforced_polished_deepslate_stairs",
            "minecraft:polished_deepslate_stairs",
        ),
        (
            "securitycraft:reinforced_polished_diorite_stairs",
            "minecraft:polished_diorite_stairs",
        ),
        (
            "securitycraft:reinforced_polished_granite_stairs",
            "minecraft:polished_granite_stairs",
        ),
        (
            "securitycraft:reinforced_prismarine_brick_stairs",
            "minecraft:prismarine_brick_stairs",
        ),
        (
            "securitycraft:reinforced_prismarine_stairs",
            "minecraft:prismarine_stairs",
        ),
        (
            "securitycraft:reinforced_purpur_stairs",
            "minecraft:purpur_stairs",
        ),
        (
            "securitycraft:reinforced_quartz_stairs",
            "minecraft:quartz_stairs",
        ),
        (
            "securitycraft:reinforced_red_nether_brick_stairs",
            "minecraft:red_nether_brick_stairs",
        ),
        (
            "securitycraft:reinforced_red_sandstone_stairs",
            "minecraft:red_sandstone_stairs",
        ),
        (
            "securitycraft:reinforced_sandstone_stairs",
            "minecraft:sandstone_stairs",
        ),
        (
            "securitycraft:reinforced_smooth_crystal_quartz_stairs",
            "securitycraft:smooth_crystal_quartz_stairs",
        ),
        (
            "securitycraft:reinforced_smooth_quartz_stairs",
            "minecraft:smooth_quartz_stairs",
        ),
        (
            "securitycraft:reinforced_smooth_red_sandstone_stairs",
            "minecraft:smooth_red_sandstone_stairs",
        ),
        (
            "securitycraft:reinforced_smooth_sandstone_stairs",
            "minecraft:smooth_sandstone_stairs",
        ),
        (
            "securitycraft:reinforced_spruce_stairs",
            "minecraft:spruce_stairs",
        ),
        (
            "securitycraft:reinforced_stone_brick_stairs",
            "minecraft:stone_brick_stairs",
        ),
        (
            "securitycraft:reinforced_stone_stairs",
            "minecraft:stone_stairs",
        ),
        (
            "securitycraft:reinforced_warped_stairs",
            "minecraft:warped_stairs",
        ),
        (
            "securitycraft:reinforced_weathered_cut_copper_stairs",
            "minecraft:weathered_cut_copper_stairs",
        ),
        (
            "securitycraft:reinforced_crystal_quartz_slab",
            "securitycraft:crystal_quartz_slab",
        ),
        (
            "securitycraft:reinforced_cut_copper_slab",
            "minecraft:cut_copper_slab",
        ),
        (
            "securitycraft:reinforced_cut_red_sandstone_slab",
            "minecraft:cut_red_sandstone_slab",
        ),
        (
            "securitycraft:reinforced_cut_sandstone_slab",
            "minecraft:cut_sandstone_slab",
        ),
        (
            "securitycraft:reinforced_dark_oak_slab",
            "minecraft:dark_oak_slab",
        ),
        (
            "securitycraft:reinforced_dark_prismarine_slab",
            "minecraft:dark_prismarine_slab",
        ),
        (
            "securitycraft:reinforced_deepslate_brick_slab",
            "minecraft:deepslate_brick_slab",
        ),
        (
            "securitycraft:reinforced_deepslate_tile_slab",
            "minecraft:deepslate_tile_slab",
        ),
        (
            "securitycraft:reinforced_diorite_slab",
            "minecraft:diorite_slab",
        ),
        (
            "securitycraft:reinforced_end_stone_brick_slab",
            "minecraft:end_stone_brick_slab",
        ),
        (
            "securitycraft:reinforced_exposed_cut_copper_slab",
            "minecraft:exposed_cut_copper_slab",
        ),
        (
            "securitycraft:reinforced_granite_slab",
            "minecraft:granite_slab",
        ),
        (
            "securitycraft:reinforced_jungle_slab",
            "minecraft:jungle_slab",
        ),
        (
            "securitycraft:reinforced_mangrove_slab",
            "minecraft:mangrove_slab",
        ),
        (
            "securitycraft:reinforced_mossy_cobblestone_slab",
            "minecraft:mossy_cobblestone_slab",
        ),
        (
            "securitycraft:reinforced_mossy_stone_brick_slab",
            "minecraft:mossy_stone_brick_slab",
        ),
        (
            "securitycraft:reinforced_mud_brick_slab",
            "minecraft:mud_brick_slab",
        ),
        (
            "securitycraft:reinforced_nether_brick_slab",
            "minecraft:nether_brick_slab",
        ),
        (
            "securitycraft:reinforced_normal_stone_slab",
            "minecraft:stone_slab",
        ),
        (
            "securitycraft:reinforced_oxidized_cut_copper_slab",
            "minecraft:oxidized_cut_copper_slab",
        ),
        (
            "securitycraft:reinforced_polished_andesite_slab",
            "minecraft:polished_andesite_slab",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_slab",
            "minecraft:polished_blackstone_slab",
        ),
        (
            "securitycraft:reinforced_polished_blackstone_brick_slab",
            "minecraft:polished_blackstone_brick_slab",
        ),
        (
            "securitycraft:reinforced_polished_deepslate_slab",
            "minecraft:polished_deepslate_slab",
        ),
        (
            "securitycraft:reinforced_polished_diorite_slab",
            "minecraft:polished_diorite_slab",
        ),
    ];
    PAIRS.iter().find_map(|&(reinforced, vanilla)| {
        if to_reinforced {
            (id == vanilla).then_some(reinforced)
        } else {
            (id == reinforced).then_some(vanilla)
        }
    })
}

/// Whether `player` may run a conversion that touches an owned block.
///
/// Upstream's `UniversalBlockReinforcerItem.convertBlock` refuses when the block
/// entity is `IOwnable` and is owned by neither the acting player nor the
/// dispenser's owner. Unowned blocks (the simple reinforced cube family here)
/// convert for anyone.
#[must_use]
pub fn may_convert(owner: Option<u128>, player: u128) -> bool {
    owner.is_none_or(|owner| owner == player)
}

/// The blockstate properties the stair pairs and their vanilla counterparts
/// share. Upstream's `IReinforcedBlock.convertTo*` copies every property of the
/// source state the target also declares; the artefact's
/// `ReinforcedStairsBlock` declares FACING, HALF, SHAPE and its own
/// WATERLOGGED (it implements `SimpleWaterloggedBlock`; default
/// facing=north, half=bottom, shape=straight, waterlogged=false), and 26.3's
/// stair schemas declare the same four (80 states). The jar blockstates
/// (40 variants) omit waterlogged only because the meshes do not vary by
/// it, as the wall/fence blockstates do; slice 16's three-property set
/// followed the blockstate and dropped it, corrected here for both stair
/// pairs (the oak slice's in-game leg used waterlogged=false, the default,
/// so its state is unchanged).
pub const CONVERTED_PROPERTIES: [&str; 4] = ["facing", "half", "shape", "waterlogged"];

/// The single property the oak-log pair declares, in both the jar's blockstate
/// and the 26.3 `minecraft:oak_log` schema.
pub const LOG_PROPERTIES: [&str; 1] = ["axis"];

/// The two properties the oak-slab pair declares. The artefact's
/// `ReinforcedSlabBlock` implements `SimpleWaterloggedBlock` (its class constant
/// pool names `WATERLOGGED` and `SLAB_TYPE`), and 26.3's `minecraft:oak_slab`
/// schema declares the same two (`type` bottom/double/top, `waterlogged`
/// false/true — six states). Unlike the stair pair, both are copied, so the
/// ruling is explicit rather than the earlier "waterlogged is not copied"
/// simplification: the artefact declares it on this block.
pub const SLAB_PROPERTIES: [&str; 2] = ["type", "waterlogged"];

/// The four properties the oak-fence-gate pair declares. The jar's
/// `reinforced_oak_fence_gate.json` varies `facing`/`in_wall`/`open` (its
/// blockstate omits `powered` and wildcards it), and 26.3's
/// `minecraft:oak_fence_gate` declares all four (32 states). Upstream's
/// `convertTo*` copies every source property the target declares, so the gate
/// copies all four; the order is the canonical alphabetical serialisation order.
pub const FENCE_GATE_PROPERTIES: [&str; 4] = ["facing", "in_wall", "open", "powered"];

/// The five properties the oak-fence pair declares. The jar's
/// `reinforced_oak_fence.json` is a five-way multipart over the four connection
/// flags (`east`/`north`/`south`/`west`) with no `waterlogged` variant (a
/// predicate may omit a property), but 26.3's `minecraft:oak_fence` declares all
/// five (`waterlogged` included, 32 states). Upstream's `convertTo*` copies
/// every source property the target declares, so all five are copied; the order
/// is the canonical alphabetical serialisation order.
pub const FENCE_PROPERTIES: [&str; 5] = ["east", "north", "south", "waterlogged", "west"];

/// The six properties all twenty-five wall pairs declare. The jar's
/// `reinforced_cobblestone_wall.json`, `reinforced_mossy_cobblestone_wall.json`,
/// `reinforced_mossy_stone_brick_wall.json`, `reinforced_stone_brick_wall.json`,
/// `reinforced_end_stone_brick_wall.json`, `reinforced_andesite_wall.json`,
/// `reinforced_blackstone_wall.json`, `reinforced_brick_wall.json`,
/// `reinforced_cobbled_deepslate_wall.json`, `reinforced_deepslate_brick_wall.json`,
/// `reinforced_deepslate_tile_wall.json`, `reinforced_diorite_wall.json` and
/// `reinforced_granite_wall.json`, `reinforced_mud_brick_wall.json`,
/// `reinforced_nether_brick_wall.json`, `reinforced_polished_blackstone_brick_wall.json`,
/// `reinforced_polished_blackstone_wall.json`, `reinforced_polished_deepslate_wall.json`,
/// `reinforced_polished_tuff_wall.json`, `reinforced_prismarine_wall.json`,
/// `reinforced_red_nether_brick_wall.json`, `reinforced_red_sandstone_wall.json`,
/// `reinforced_sandstone_wall.json`, `reinforced_tuff_brick_wall.json`,
/// `reinforced_tuff_wall.json`
/// are nine-way multiparts over `up` and the four connection flags (only `low`
/// and `tall` are named; a predicate may omit a value), but 26.3's
/// `minecraft:cobblestone_wall`, `minecraft:mossy_cobblestone_wall`,
/// `minecraft:mossy_stone_brick_wall`, `minecraft:stone_brick_wall`,
/// `minecraft:end_stone_brick_wall`, `minecraft:andesite_wall`,
/// `minecraft:blackstone_wall`, `minecraft:brick_wall`,
/// `minecraft:cobbled_deepslate_wall`, `minecraft:deepslate_brick_wall`,
/// `minecraft:deepslate_tile_wall`, `minecraft:diorite_wall` and
/// `minecraft:granite_wall`, `minecraft:mud_brick_wall`,
/// `minecraft:nether_brick_wall`, `minecraft:polished_blackstone_brick_wall`,
/// `minecraft:polished_blackstone_wall`, `minecraft:polished_deepslate_wall`,
/// `minecraft:polished_tuff_wall`, `minecraft:prismarine_wall`,
/// `minecraft:red_nether_brick_wall`, `minecraft:red_sandstone_wall`,
/// `minecraft:sandstone_wall`, `minecraft:tuff_brick_wall` and
/// `minecraft:tuff_wall` each
/// declare all six (324 states): the side flags `east`/`north`/`south`/`west`
/// are three-valued (`low`/`none`/`tall`) and `up`/`waterlogged` are booleans.
/// Upstream's `convertTo*` copies every source property the target declares, so
/// all six are copied, in the canonical alphabetical serialisation order.
pub const WALL_PROPERTIES: [&str; 6] = ["east", "north", "south", "up", "waterlogged", "west"];

/// The properties a conversion copies for one target id. Upstream filters the
/// source's properties by `defaultBlockState.hasProperty(property)`; here each
/// carried pair's declared set is listed explicitly, in the canonical order its
/// serialised state uses (alphabetical).
#[must_use]
pub fn converted_properties(target: &str) -> &'static [&'static str] {
    match target {
        "minecraft:oak_stairs" | "securitycraft:reinforced_oak_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_tuff_stairs" | "securitycraft:reinforced_polished_tuff_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:oak_log" | "securitycraft:reinforced_oak_log" => &LOG_PROPERTIES,
        "minecraft:oak_slab" | "securitycraft:reinforced_oak_slab" => &SLAB_PROPERTIES,
        "minecraft:polished_tuff_slab" | "securitycraft:reinforced_polished_tuff_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:tuff_brick_slab" | "securitycraft:reinforced_tuff_brick_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:tuff_slab" | "securitycraft:reinforced_tuff_slab" => &SLAB_PROPERTIES,
        "minecraft:tuff_brick_stairs" | "securitycraft:reinforced_tuff_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:tuff_stairs" | "securitycraft:reinforced_tuff_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:acacia_slab" | "securitycraft:reinforced_acacia_slab" => &SLAB_PROPERTIES,
        "minecraft:andesite_slab" | "securitycraft:reinforced_andesite_slab" => &SLAB_PROPERTIES,
        "minecraft:bamboo_mosaic_slab" | "securitycraft:reinforced_bamboo_mosaic_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:bamboo_slab" | "securitycraft:reinforced_bamboo_slab" => &SLAB_PROPERTIES,
        "minecraft:birch_slab" | "securitycraft:reinforced_birch_slab" => &SLAB_PROPERTIES,
        "minecraft:acacia_stairs" | "securitycraft:reinforced_acacia_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:andesite_stairs" | "securitycraft:reinforced_andesite_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:bamboo_mosaic_stairs" | "securitycraft:reinforced_bamboo_mosaic_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:bamboo_stairs" | "securitycraft:reinforced_bamboo_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:birch_stairs" | "securitycraft:reinforced_birch_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:blackstone_slab" | "securitycraft:reinforced_blackstone_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:blackstone_stairs" | "securitycraft:reinforced_blackstone_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:brick_slab" | "securitycraft:reinforced_brick_slab" => &SLAB_PROPERTIES,
        "minecraft:cherry_slab" | "securitycraft:reinforced_cherry_slab" => &SLAB_PROPERTIES,
        "minecraft:brick_stairs" | "securitycraft:reinforced_brick_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:cherry_stairs" | "securitycraft:reinforced_cherry_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:cobbled_deepslate_slab" | "securitycraft:reinforced_cobbled_deepslate_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:cobbled_deepslate_stairs"
        | "securitycraft:reinforced_cobbled_deepslate_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:cobblestone_slab" | "securitycraft:reinforced_cobblestone_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:cobblestone_stairs" | "securitycraft:reinforced_cobblestone_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:crimson_slab" | "securitycraft:reinforced_crimson_slab" => &SLAB_PROPERTIES,
        "minecraft:crimson_stairs" | "securitycraft:reinforced_crimson_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "securitycraft:crystal_quartz_slab" | "securitycraft:reinforced_crystal_quartz_slab" => {
            &SLAB_PROPERTIES
        }
        "securitycraft:crystal_quartz_stairs"
        | "securitycraft:reinforced_crystal_quartz_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:cut_copper_slab" | "securitycraft:reinforced_cut_copper_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:cut_red_sandstone_slab" | "securitycraft:reinforced_cut_red_sandstone_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:cut_sandstone_slab" | "securitycraft:reinforced_cut_sandstone_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:cut_copper_stairs" | "securitycraft:reinforced_cut_copper_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:dark_oak_slab" | "securitycraft:reinforced_dark_oak_slab" => &SLAB_PROPERTIES,
        "minecraft:dark_prismarine_slab" | "securitycraft:reinforced_dark_prismarine_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:deepslate_brick_slab" | "securitycraft:reinforced_deepslate_brick_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:deepslate_tile_slab" | "securitycraft:reinforced_deepslate_tile_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:diorite_slab" | "securitycraft:reinforced_diorite_slab" => &SLAB_PROPERTIES,
        "minecraft:end_stone_brick_slab" | "securitycraft:reinforced_end_stone_brick_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:exposed_cut_copper_slab"
        | "securitycraft:reinforced_exposed_cut_copper_slab" => &SLAB_PROPERTIES,
        "minecraft:granite_slab" | "securitycraft:reinforced_granite_slab" => &SLAB_PROPERTIES,
        "minecraft:jungle_slab" | "securitycraft:reinforced_jungle_slab" => &SLAB_PROPERTIES,
        "minecraft:mangrove_slab" | "securitycraft:reinforced_mangrove_slab" => &SLAB_PROPERTIES,
        "minecraft:mossy_cobblestone_slab" | "securitycraft:reinforced_mossy_cobblestone_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:mossy_stone_brick_slab" | "securitycraft:reinforced_mossy_stone_brick_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:mud_brick_slab" | "securitycraft:reinforced_mud_brick_slab" => &SLAB_PROPERTIES,
        "minecraft:nether_brick_slab" | "securitycraft:reinforced_nether_brick_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:stone_slab" | "securitycraft:reinforced_normal_stone_slab" => &SLAB_PROPERTIES,
        "minecraft:oxidized_cut_copper_slab"
        | "securitycraft:reinforced_oxidized_cut_copper_slab" => &SLAB_PROPERTIES,
        "minecraft:polished_andesite_slab" | "securitycraft:reinforced_polished_andesite_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:dark_oak_stairs" | "securitycraft:reinforced_dark_oak_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:dark_prismarine_stairs" | "securitycraft:reinforced_dark_prismarine_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:deepslate_brick_stairs" | "securitycraft:reinforced_deepslate_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:deepslate_tile_stairs" | "securitycraft:reinforced_deepslate_tile_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:diorite_stairs" | "securitycraft:reinforced_diorite_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:end_stone_brick_stairs" | "securitycraft:reinforced_end_stone_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:exposed_cut_copper_stairs"
        | "securitycraft:reinforced_exposed_cut_copper_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:granite_stairs" | "securitycraft:reinforced_granite_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:jungle_stairs" | "securitycraft:reinforced_jungle_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:mangrove_stairs" | "securitycraft:reinforced_mangrove_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:mossy_cobblestone_stairs"
        | "securitycraft:reinforced_mossy_cobblestone_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:mossy_stone_brick_stairs"
        | "securitycraft:reinforced_mossy_stone_brick_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:mud_brick_stairs" | "securitycraft:reinforced_mud_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:nether_brick_stairs" | "securitycraft:reinforced_nether_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:oxidized_cut_copper_stairs"
        | "securitycraft:reinforced_oxidized_cut_copper_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_andesite_stairs"
        | "securitycraft:reinforced_polished_andesite_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_blackstone_brick_slab"
        | "securitycraft:reinforced_polished_blackstone_brick_slab" => &SLAB_PROPERTIES,
        "minecraft:polished_blackstone_brick_stairs"
        | "securitycraft:reinforced_polished_blackstone_brick_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_blackstone_stairs"
        | "securitycraft:reinforced_polished_blackstone_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_blackstone_slab"
        | "securitycraft:reinforced_polished_blackstone_slab" => &SLAB_PROPERTIES,
        "minecraft:polished_deepslate_slab"
        | "securitycraft:reinforced_polished_deepslate_slab" => &SLAB_PROPERTIES,
        "minecraft:polished_diorite_slab" | "securitycraft:reinforced_polished_diorite_slab" => {
            &SLAB_PROPERTIES
        }
        "minecraft:polished_deepslate_stairs"
        | "securitycraft:reinforced_polished_deepslate_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_diorite_stairs"
        | "securitycraft:reinforced_polished_diorite_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:polished_granite_stairs"
        | "securitycraft:reinforced_polished_granite_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:prismarine_brick_stairs"
        | "securitycraft:reinforced_prismarine_brick_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:prismarine_stairs" | "securitycraft:reinforced_prismarine_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:purpur_stairs" | "securitycraft:reinforced_purpur_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:quartz_stairs" | "securitycraft:reinforced_quartz_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:red_nether_brick_stairs"
        | "securitycraft:reinforced_red_nether_brick_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:red_sandstone_stairs" | "securitycraft:reinforced_red_sandstone_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:sandstone_stairs" | "securitycraft:reinforced_sandstone_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "securitycraft:smooth_crystal_quartz_stairs"
        | "securitycraft:reinforced_smooth_crystal_quartz_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:smooth_quartz_stairs" | "securitycraft:reinforced_smooth_quartz_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:smooth_red_sandstone_stairs"
        | "securitycraft:reinforced_smooth_red_sandstone_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:smooth_sandstone_stairs"
        | "securitycraft:reinforced_smooth_sandstone_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:spruce_stairs" | "securitycraft:reinforced_spruce_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:stone_brick_stairs" | "securitycraft:reinforced_stone_brick_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:stone_stairs" | "securitycraft:reinforced_stone_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:warped_stairs" | "securitycraft:reinforced_warped_stairs" => {
            &CONVERTED_PROPERTIES
        }
        "minecraft:weathered_cut_copper_stairs"
        | "securitycraft:reinforced_weathered_cut_copper_stairs" => &CONVERTED_PROPERTIES,
        "minecraft:oak_fence_gate" | "securitycraft:reinforced_oak_fence_gate" => {
            &FENCE_GATE_PROPERTIES
        }
        "minecraft:oak_fence" | "securitycraft:reinforced_oak_fence" => &FENCE_PROPERTIES,
        "minecraft:cobblestone_wall"
        | "securitycraft:reinforced_cobblestone_wall"
        | "minecraft:mossy_cobblestone_wall"
        | "securitycraft:reinforced_mossy_cobblestone_wall"
        | "minecraft:mossy_stone_brick_wall"
        | "securitycraft:reinforced_mossy_stone_brick_wall"
        | "minecraft:stone_brick_wall"
        | "securitycraft:reinforced_stone_brick_wall"
        | "minecraft:end_stone_brick_wall"
        | "securitycraft:reinforced_end_stone_brick_wall"
        | "minecraft:andesite_wall"
        | "securitycraft:reinforced_andesite_wall"
        | "minecraft:blackstone_wall"
        | "securitycraft:reinforced_blackstone_wall"
        | "minecraft:brick_wall"
        | "securitycraft:reinforced_brick_wall"
        | "minecraft:cobbled_deepslate_wall"
        | "securitycraft:reinforced_cobbled_deepslate_wall"
        | "minecraft:deepslate_brick_wall"
        | "securitycraft:reinforced_deepslate_brick_wall"
        | "minecraft:deepslate_tile_wall"
        | "securitycraft:reinforced_deepslate_tile_wall"
        | "minecraft:diorite_wall"
        | "securitycraft:reinforced_diorite_wall"
        | "minecraft:granite_wall"
        | "securitycraft:reinforced_granite_wall"
        | "minecraft:mud_brick_wall"
        | "securitycraft:reinforced_mud_brick_wall"
        | "minecraft:nether_brick_wall"
        | "securitycraft:reinforced_nether_brick_wall"
        | "minecraft:polished_blackstone_brick_wall"
        | "securitycraft:reinforced_polished_blackstone_brick_wall"
        | "minecraft:polished_blackstone_wall"
        | "securitycraft:reinforced_polished_blackstone_wall"
        | "minecraft:polished_deepslate_wall"
        | "securitycraft:reinforced_polished_deepslate_wall"
        | "minecraft:polished_tuff_wall"
        | "securitycraft:reinforced_polished_tuff_wall"
        | "minecraft:prismarine_wall"
        | "securitycraft:reinforced_prismarine_wall"
        | "minecraft:red_nether_brick_wall"
        | "securitycraft:reinforced_red_nether_brick_wall"
        | "minecraft:red_sandstone_wall"
        | "securitycraft:reinforced_red_sandstone_wall"
        | "minecraft:sandstone_wall"
        | "securitycraft:reinforced_sandstone_wall"
        | "minecraft:tuff_brick_wall"
        | "securitycraft:reinforced_tuff_brick_wall"
        | "minecraft:tuff_wall"
        | "securitycraft:reinforced_tuff_wall" => &WALL_PROPERTIES,
        _ => &[],
    }
}

/// Build the target state's `/setblock` name from a source state, copying the
/// properties the pair shares (upstream's `convertTo*`: start from the target's
/// default state and copy each property the target also has). `source` is a
/// serialised state — `id[facing=east,half=top,shape=inner_left]` — and `target`
/// the plain target block id.
#[must_use]
pub fn converted_state(source: &str, target: &str) -> String {
    let properties = converted_properties(target);
    // Serialised states are `id[prop=value,...]`; a block with no properties is
    // just the id. Only the properties the pair shares are carried over: a
    // property the target does not declare is dropped (the stair, slab, gate,
    // fence and wall pairs declare and copy `waterlogged` among their sets),
    // exactly as `defaultBlockState.hasProperty(property)` filters it upstream.
    let Some((_, rest)) = source.split_once('[') else {
        return target.to_owned();
    };
    let Some((props, _)) = rest.split_once(']') else {
        return target.to_owned();
    };
    let copied: Vec<&str> = properties
        .iter()
        .filter_map(|key| {
            props
                .split(',')
                .filter_map(|entry| entry.split_once('='))
                .find(|(name, _)| name == key)
                .map(|(_, value)| value)
        })
        .collect();
    if copied.is_empty() {
        return target.to_owned();
    }
    // `properties` is in the canonical alphabetical order the target state's
    // serialisation uses (facing/half/shape/waterlogged, or axis).
    let names = properties
        .iter()
        .zip(copied.iter())
        .map(|(name, value)| format!("{name}={value}"))
        .collect::<Vec<_>>();
    format!("{}[{}]", target, names.join(","))
}

/// The count a `BlockReinforcerMenu` result slot shows for `input_count` input
/// blocks. Upstream caps the result at the tool's remaining durability when it
/// is damageable (`min(count, max_damage - damage)`) and uses the whole count
/// otherwise. The port's lvl1 reinforcer has no durability, so `None` means
/// uncapped.
#[must_use]
pub fn menu_result_count(input_count: u32, durability_left: Option<u32>) -> u32 {
    durability_left.map_or(input_count, |left| input_count.min(left))
}

/// How many input blocks remain after `taken` results are picked up. Upstream's
/// `ReinforcerResultSlot.onTake` shrinks the input slot by the count taken.
#[must_use]
pub fn menu_take(input_count: u32, taken: u32) -> u32 {
    input_count.saturating_sub(taken)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The salt the in-game path draws is 16 bytes; tests use a fixed one.
    const SALT: &str = "000102030405060708090a0b0c0d0e0f";
    const OTHER_SALT: &str = "ffeeddccbbaa99887766554433221100";
    const OWNER: u128 = 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef;
    const STRANGER: u128 = 0xdead_beef_dead_beef_dead_beef_dead_beef;

    #[test]
    fn a_right_code_flips_a_trapdoor_and_a_wrong_one_changes_nothing() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(
            trapdoor_access(
                Some(OWNER),
                OWNER,
                Some(&stored),
                SALT,
                "1234",
                DEFAULT_SIGNAL_TICKS,
            ),
            TrapdoorChange::Opened(DEFAULT_SIGNAL_TICKS),
            "the owner's right code opens the trapdoor for signalLength ticks"
        );
        assert_eq!(
            trapdoor_access(
                Some(OWNER),
                OWNER,
                Some(&stored),
                SALT,
                "9999",
                DEFAULT_SIGNAL_TICKS,
            ),
            TrapdoorChange::Unchanged,
            "a wrong code leaves the trapdoor closed"
        );
        assert_eq!(
            trapdoor_access(
                Some(OWNER),
                STRANGER,
                Some(&stored),
                SALT,
                "1234",
                DEFAULT_SIGNAL_TICKS,
            ),
            TrapdoorChange::Unchanged,
            "a stranger cannot open it even with the right digits"
        );
        assert_eq!(
            trapdoor_access(Some(OWNER), OWNER, None, SALT, "1234", DEFAULT_SIGNAL_TICKS),
            TrapdoorChange::Unchanged,
            "an unset trapdoor cannot be opened"
        );
    }

    #[test]
    fn a_trapdoor_closes_when_its_signal_length_elapses() {
        assert_eq!(trapdoor_tick(2), (1, false));
        assert_eq!(trapdoor_tick(1), (0, true), "the last tick clears `open`");
        assert_eq!(
            trapdoor_tick(0),
            (0, false),
            "a closed trapdoor stays closed"
        );
    }

    #[test]
    fn a_right_code_opens_both_halves_of_a_passcode_door() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(
            door_access(
                Some(OWNER),
                OWNER,
                Some(&stored),
                SALT,
                "1234",
                DEFAULT_SIGNAL_TICKS,
            ),
            TrapdoorChange::Opened(DEFAULT_SIGNAL_TICKS),
            "the owner's right code opens the double-high door for signalLength ticks"
        );
        assert_eq!(
            door_access(
                Some(OWNER),
                OWNER,
                Some(&stored),
                SALT,
                "9999",
                DEFAULT_SIGNAL_TICKS,
            ),
            TrapdoorChange::Unchanged,
            "a wrong code leaves both halves closed"
        );
        assert_eq!(
            door_halves([12, 101, -3], "lower"),
            ([12, 101, -3], [12, 102, -3]),
            "a lower-half click reaches the upper half one block above"
        );
        assert_eq!(
            door_halves([12, 102, -3], "upper"),
            ([12, 101, -3], [12, 102, -3]),
            "an upper-half click reaches the lower half one block below"
        );
    }

    #[test]
    fn a_door_closes_when_its_signal_elapses() {
        assert_eq!(door_tick(2), (1, false));
        assert_eq!(door_tick(1), (0, true), "the last tick clears `open`");
        assert_eq!(door_tick(0), (0, false), "a closed door stays closed");
    }

    #[test]
    fn a_smoker_cooks_against_the_smoking_recipe_table() {
        assert_eq!(CookKind::Furnace.recipe_type(), "minecraft:smelting");
        assert_eq!(CookKind::Smoker.recipe_type(), "minecraft:smoking");
    }

    #[test]
    fn a_code_is_four_to_twenty_ascii_digits() {
        assert!(valid_code("1234"));
        assert!(valid_code("0123"));
        assert!(valid_code(&"9".repeat(MAX_CODE_LEN)));
        assert!(!valid_code(""));
        assert!(!valid_code("0"), "a one-digit code is a ten-value secret");
        assert!(!valid_code("123"), "three digits are still too few");
        assert!(!valid_code(&"9".repeat(MAX_CODE_LEN + 1)));
        assert!(!valid_code("12a4"));
        assert!(!valid_code("12 4"));
        assert!(!valid_code("-123"));
    }

    #[test]
    fn a_too_short_code_is_refused_before_any_comparison() {
        let stored = hash_code("1234", SALT).unwrap();
        for short in ["1", "12", "123"] {
            assert_eq!(
                after_submit(Mode::Set, short, SALT, None),
                Action::TooShort,
                "set mode must refuse {short}"
            );
            assert_eq!(
                after_submit(Mode::Check, short, SALT, Some(&stored)),
                Action::TooShort,
                "check mode must refuse {short} without looking at the digest"
            );
        }
    }

    #[test]
    fn five_wrong_codes_lock_the_session_out_for_ten_seconds() {
        let mut throttle = Throttle::default();
        assert!(throttle.allows(0));
        for attempt in 0..MAX_FAILED_ATTEMPTS {
            assert!(
                throttle.allows(u64::from(attempt)),
                "attempt {attempt} is allowed"
            );
            throttle.failed(u64::from(attempt));
        }
        let locked_at = u64::from(MAX_FAILED_ATTEMPTS - 1);
        assert!(!throttle.allows(locked_at + 1), "the budget is spent");
        assert!(!throttle.allows(locked_at + LOCKOUT_MS - 1));
        assert!(
            throttle.allows(locked_at + LOCKOUT_MS),
            "the pause ends after LOCKOUT_MS"
        );
        // The next five failures after the pause start another lockout.
        for _ in 0..MAX_FAILED_ATTEMPTS {
            throttle.failed(locked_at + LOCKOUT_MS);
        }
        assert!(!throttle.allows(locked_at + LOCKOUT_MS + 1));
    }

    #[test]
    fn a_correct_code_clears_the_budget() {
        let mut throttle = Throttle::default();
        for _ in 0..MAX_FAILED_ATTEMPTS - 1 {
            throttle.failed(0);
        }
        throttle.succeeded();
        for attempt in 0..MAX_FAILED_ATTEMPTS - 1 {
            throttle.failed(u64::from(attempt));
        }
        assert!(
            throttle.allows(100),
            "four failures after a success do not lock"
        );
    }

    #[test]
    fn a_keypad_without_the_smart_module_has_no_cooldown() {
        // Upstream applies a keypad cooldown only when the smart module is installed:
        // `onIncorrectPasscodeEntered` calls `startCooldown()` under `isModuleEnabled(SMART)`.
        let mut throttle = Throttle::default();
        for attempt in 0..MAX_FAILED_ATTEMPTS {
            assert!(
                cooldown_allows(false, &throttle, u64::from(attempt)),
                "attempt {attempt} on a keypad without the module is allowed"
            );
            cooldown_failed(false, &mut throttle, u64::from(attempt));
        }
        assert!(
            cooldown_allows(false, &throttle, u64::from(MAX_FAILED_ATTEMPTS)),
            "five wrong codes must not rate-limit a keypad without the smart module"
        );
        assert_eq!(
            throttle,
            Throttle::default(),
            "no budget is recorded without the module"
        );
    }

    #[test]
    fn the_smart_module_gates_the_existing_retry_budget() {
        let mut throttle = Throttle::default();
        for attempt in 0..MAX_FAILED_ATTEMPTS {
            cooldown_failed(true, &mut throttle, u64::from(attempt));
        }
        let locked = u64::from(MAX_FAILED_ATTEMPTS);
        assert!(
            !cooldown_allows(true, &throttle, locked),
            "the module's fifth wrong code locks the session out"
        );
        assert!(
            cooldown_allows(false, &throttle, locked),
            "the same budget is ignored without the module"
        );
        throttle.succeeded();
        assert!(
            cooldown_allows(true, &throttle, locked),
            "a correct code clears the module's budget"
        );
    }

    #[test]
    fn the_digest_is_sha256_of_the_salt_then_the_code() {
        // sha256(bytes.fromhex(SALT) + b"1234")
        assert_eq!(
            hash_code("1234", SALT).as_deref(),
            Some("bad0b4f7cae08eb7c1b5acc763a8ed25242e2c9173e81f3f624b1fa5303cf6ce")
        );
    }

    #[test]
    fn the_hash_matches_the_standard_vectors() {
        // The empty message and the 55/56-byte padding boundary: 55 bytes leave
        // room for the `0x80` and the 8-byte bit length in one block, 56 do not,
        // so a padding bug shows up on exactly one of them.
        assert_eq!(
            encode_hex(&sha256(b"")),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            "the empty message"
        );
        assert_eq!(
            encode_hex(&sha256(&[b'a'; 55])),
            "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318",
            "55 bytes: one padded block"
        );
        assert_eq!(
            encode_hex(&sha256(&[b'a'; 56])),
            "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a",
            "56 bytes: the bit length does not fit the first block"
        );
        assert_eq!(
            encode_hex(&sha256(&[b'a'; 1000])),
            "41edece42d63e8d9bf515a9ba6932e1c20cbc9f5a5d134645adb5db1b9737ea3",
            "1000 bytes: many blocks"
        );
    }

    #[test]
    fn the_same_code_under_another_salt_has_another_digest() {
        assert_ne!(hash_code("1234", SALT), hash_code("1234", OTHER_SALT));
        assert_eq!(
            hash_code("1234", OTHER_SALT).as_deref(),
            Some("3c98a0ee8cde8b39aca8950f017c0e607e1c274706e665c492b6e903f886cf43")
        );
    }

    #[test]
    fn a_different_code_under_the_same_salt_has_another_digest() {
        assert_ne!(hash_code("1234", SALT), hash_code("4321", SALT));
    }

    #[test]
    fn an_empty_code_has_no_digest() {
        assert_eq!(hash_code("", SALT), None);
    }

    #[test]
    fn a_malformed_salt_has_no_digest() {
        assert_eq!(hash_code("1234", "abc"), None);
        assert_eq!(hash_code("1234", "zz"), None);
        assert_eq!(hash_code("1234", ""), Some(hash_code("1234", "").unwrap()));
    }

    #[test]
    fn a_keypad_without_a_code_says_so() {
        assert_eq!(submit("1234", SALT, None), Verdict::NotSet);
    }

    #[test]
    fn an_empty_entry_is_never_correct() {
        assert_eq!(
            submit("", SALT, hash_code("1234", SALT).as_deref()),
            Verdict::Empty
        );
    }

    #[test]
    fn the_right_code_matches() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(submit("1234", SALT, Some(&stored)), Verdict::Correct);
    }

    #[test]
    fn any_other_code_is_incorrect() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(submit("4321", SALT, Some(&stored)), Verdict::Incorrect);
        assert_eq!(submit("123", SALT, Some(&stored)), Verdict::Incorrect);
        assert_eq!(submit("12345", SALT, Some(&stored)), Verdict::Incorrect);
    }

    #[test]
    fn a_digest_from_another_salt_does_not_match() {
        let stored = hash_code("1234", OTHER_SALT).unwrap();
        assert_eq!(submit("1234", SALT, Some(&stored)), Verdict::Incorrect);
    }

    #[test]
    fn entry_collects_digits_in_order() {
        let mut entry = Entry::new();
        assert!(entry.push(1));
        assert!(entry.push(2));
        assert_eq!(entry.text(), "12");
        assert_eq!(entry.len(), 2);
        assert!(!entry.is_empty());
    }

    #[test]
    fn entry_stops_at_the_code_limit() {
        let mut entry = Entry::new();
        for digit in 0..MAX_CODE_LEN {
            assert!(entry.push(u8::try_from(digit % 10).unwrap()));
        }
        assert!(!entry.push(7));
        assert_eq!(entry.len(), MAX_CODE_LEN);
    }

    #[test]
    fn entry_refuses_a_non_digit() {
        let mut entry = Entry::new();
        assert!(!entry.push(10));
        assert!(entry.is_empty());
    }

    #[test]
    fn backspace_removes_the_last_digit_only() {
        let mut entry = Entry::new();
        entry.push(1);
        entry.push(2);
        assert!(entry.backspace());
        assert_eq!(entry.text(), "1");
        assert!(entry.backspace());
        assert!(!entry.backspace());
        assert!(entry.is_empty());
    }

    #[test]
    fn clear_forgets_everything() {
        let mut entry = Entry::new();
        entry.push(4);
        entry.push(2);
        entry.clear();
        assert!(entry.is_empty());
    }

    #[test]
    fn the_display_hides_the_digits() {
        let mut entry = Entry::new();
        entry.push(9);
        entry.push(1);
        entry.push(2);
        assert_eq!(entry.masked(), "***");
        assert_eq!(Entry::new().masked(), "");
    }

    #[test]
    fn the_signal_counts_down_and_turns_off_once() {
        assert_eq!(tick_signal(3), (2, false));
        assert_eq!(tick_signal(2), (1, false));
        assert_eq!(tick_signal(1), (0, true));
        assert_eq!(tick_signal(0), (0, false));
        assert_eq!(tick_signal(-4), (0, false));
    }

    #[test]
    fn the_screen_keys_map_to_digits_and_the_two_actions() {
        assert_eq!(button(0), Some(Button::Digit(0)));
        assert_eq!(button(9), Some(Button::Digit(9)));
        assert_eq!(button(BUTTON_BACKSPACE), Some(Button::Backspace));
        assert_eq!(button(BUTTON_SUBMIT), Some(Button::Submit));
        assert_eq!(button(12), None);
        assert_eq!(button(-1), None);
    }

    #[test]
    fn the_keypad_faces_the_player_who_places_it() {
        assert_eq!(facing_from_yaw(0.0), "north");
        assert_eq!(facing_from_yaw(90.0), "east");
        assert_eq!(facing_from_yaw(180.0), "south");
        assert_eq!(facing_from_yaw(-90.0), "west");
        assert_eq!(facing_from_yaw(360.0), "north");
    }

    #[test]
    fn modes_round_trip_through_the_saved_int() {
        assert_eq!(Mode::from_int(1), Mode::Set);
        assert_eq!(Mode::from_int(0), Mode::Check);
        assert_eq!(Mode::from_int(7), Mode::Check);
        assert_eq!(Mode::Set.code(), 1);
        assert_eq!(Mode::Check.code(), 0);
    }

    #[test]
    fn set_mode_stores_a_valid_code() {
        assert_eq!(after_submit(Mode::Set, "2468", SALT, None), Action::Set);
    }

    #[test]
    fn set_mode_with_nothing_typed_does_nothing() {
        assert_eq!(after_submit(Mode::Set, "", SALT, None), Action::Empty);
    }

    #[test]
    fn checking_an_unset_keypad_switches_to_set() {
        assert_eq!(after_submit(Mode::Check, "1234", SALT, None), Action::Check);
    }

    #[test]
    fn a_matching_code_opens_the_door() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(
            after_submit(Mode::Check, "1234", SALT, Some(&stored)),
            Action::Open
        );
    }

    #[test]
    fn a_wrong_code_does_nothing() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(
            after_submit(Mode::Check, "9999", SALT, Some(&stored)),
            Action::Wrong
        );
    }

    #[test]
    fn enter_with_nothing_typed_is_empty() {
        let stored = hash_code("1234", SALT).unwrap();
        assert_eq!(
            after_submit(Mode::Check, "", SALT, Some(&stored)),
            Action::Empty
        );
    }

    #[test]
    fn a_salt_round_trips_through_the_saved_hex() {
        let bytes = [0x00, 0x0f, 0xa5, 0xff];
        assert_eq!(new_salt(&bytes), "000fa5ff");
    }

    #[test]
    fn a_harming_module_damages_a_wrong_code() {
        assert_eq!(
            wrong_code_damage(true),
            Some(4.0),
            "two hearts, as upstream's incorrectPasscodeDamage default"
        );
        assert_eq!(
            wrong_code_damage(false),
            None,
            "a keypad without the module only reports the failure"
        );
    }

    #[test]
    fn only_the_keypad_owner_may_install_a_module() {
        let owner = Some(0x0123_4567_89ab_cdef_0123_4567_89ab_cdef_u128);
        assert!(may_install(
            owner,
            0x0123_4567_89ab_cdef_0123_4567_89ab_cdef
        ));
        assert!(
            !may_install(owner, 0xdead_beef_dead_beef_dead_beef_dead_beef),
            "a stranger installs nothing"
        );
        assert!(
            !may_install(None, 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef),
            "an unowned keypad (old save, dispenser) installs nothing"
        );
    }

    #[test]
    fn an_allowed_player_activates_without_a_code() {
        let list = ListData::new().with_player("Alice");
        assert!(
            is_allowed(true, &list, "alice"),
            "a listed player is allowed without typing a code"
        );
        assert!(
            !is_allowed(true, &list, "stranger"),
            "a player who is not on the list still needs the code"
        );
        assert!(
            !is_allowed(false, &list, "alice"),
            "without the module the list grants nothing"
        );
        assert!(
            is_allowed(true, &ListData::new().affecting_everyone(true), "anyone"),
            "a list set to affect everyone allows a player who is not named"
        );
    }

    #[test]
    fn the_allowlist_is_bounded_and_case_insensitive() {
        let mut list = ListData::new();
        for index in 0..MAX_LIST_PLAYERS {
            list = list.with_player(&format!("player{index}"));
        }
        list = list.with_player("one-too-many");
        assert!(
            !list.contains("one-too-many"),
            "the list holds at most MAX_LIST_PLAYERS players"
        );
        assert!(
            list.contains("PLAYER49"),
            "upstream compares player names case-insensitively"
        );
        assert!(
            ListData::new()
                .with_player("alice")
                .with_player("alice")
                .contains("alice"),
            "adding the same player twice keeps one entry"
        );
    }

    #[test]
    fn a_denied_player_is_refused() {
        let list = ListData::new().with_player("Alice");
        assert!(
            is_denied(true, &list, "alice"),
            "a listed player is denied, upstream's ListModuleData.isPlayerOnList"
        );
        assert!(
            !is_denied(true, &list, "stranger"),
            "a player who is not on the list may still interact"
        );
        assert!(
            !is_denied(false, &list, "alice"),
            "without the module the list denies nobody"
        );
        assert!(
            is_denied(true, &ListData::new().affecting_everyone(true), "anyone"),
            "a list set to affect everyone denies a player who is not named"
        );
    }

    #[test]
    fn the_denylist_is_bounded_and_case_insensitive() {
        let mut list = ListData::new();
        for index in 0..MAX_LIST_PLAYERS {
            list = list.with_player(&format!("banned{index}"));
        }
        list = list.with_player("one-too-many");
        assert!(
            !list.contains("one-too-many"),
            "the denylist holds at most MAX_LIST_PLAYERS players"
        );
        assert!(
            list.contains("BANNED49"),
            "denylist names compare case-insensitively like allowlist names"
        );
    }

    #[test]
    fn a_stranger_may_not_set_the_first_code() {
        let owner = Some(0x0123_4567_89ab_cdef_0123_4567_89ab_cdef_u128);
        assert!(
            may_set_code(owner, 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef),
            "the owner sets the first code"
        );
        assert!(
            !may_set_code(owner, 0xdead_beef_dead_beef_dead_beef_dead_beef),
            "a stranger sets nothing, as upstream's verifyPasscodeSet refuses it"
        );
        assert!(
            !may_set_code(None, 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef),
            "an unowned keypad (old save, dispenser) is nobody's to set"
        );
    }

    #[test]
    fn a_passcode_container_opens_for_its_owner_with_the_code() {
        let owner = 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef_u128;
        let stranger = 0xdead_beef_dead_beef_dead_beef_dead_beef_u128;
        let digest = hash_code("1234", SALT).unwrap();
        assert_eq!(
            container_access(Some(owner), owner, Some(&digest), SALT, "1234"),
            ContainerAccess::Open,
            "the owner with the right code opens the container"
        );
        assert_eq!(
            container_access(Some(owner), owner, Some(&digest), SALT, "9999"),
            ContainerAccess::WrongCode,
            "a wrong code leaves a passcode container closed and its contents unreadable"
        );
        assert_eq!(
            container_access(Some(owner), stranger, Some(&digest), SALT, "1234"),
            ContainerAccess::NotOwner,
            "the code alone does not open another player's container"
        );
        assert_eq!(
            container_access(Some(owner), owner, None, SALT, "1234"),
            ContainerAccess::NoCode,
            "a container with no stored code cannot be checked"
        );
    }

    #[test]
    fn a_disguised_keypad_tints_only_with_the_module() {
        // Upstream's disguise module makes the device render as another block. This port
        // fixes one distinctive tint; a keypad without the module keeps its own look.
        assert_eq!(disguise_tint(&[]), None);
        assert_eq!(
            disguise_tint(&["securitycraft:harming_module".to_owned()]),
            None,
            "another installed module must not disguise the keypad"
        );
        assert_eq!(
            disguise_tint(&[
                "securitycraft:harming_module".to_owned(),
                DISGUISE_MODULE.to_owned(),
            ]),
            Some(DISGUISE_TINT),
            "the disguise module tints the keypad even beside other modules"
        );
    }

    #[test]
    fn a_furnace_opens_for_its_owner_with_the_right_code() {
        let owner = 0x0123_4567_89ab_cdef_0123_4567_89ab_cdef_u128;
        let stranger = 0xdead_beef_dead_beef_dead_beef_dead_beef_u128;
        let digest = hash_code("1234", SALT).unwrap();
        assert!(
            furnace_access(Some(owner), owner, Some(&digest), SALT, "1234"),
            "the owner with the right code opens the furnace"
        );
        assert!(
            !furnace_access(Some(owner), owner, Some(&digest), SALT, "9999"),
            "a wrong code leaves the passcode furnace closed"
        );
        assert!(
            !furnace_access(Some(owner), stranger, Some(&digest), SALT, "1234"),
            "the code alone does not open another player's furnace"
        );
    }

    #[test]
    fn a_furnace_smelt_finishes_after_the_matched_recipes_time() {
        let mut state = FurnaceState {
            burn: 1600,
            burn_total: 1600,
            progress: 0,
            total: 200,
        };
        let input = FurnaceTick {
            has_input: true,
            recipe_time: Some(200),
            fuel_time: 0,
            output_ok: true,
        };
        let mut smelted = false;
        for _ in 0..200 {
            if furnace_tick(&mut state, input).smelt {
                smelted = true;
                break;
            }
        }
        assert!(
            smelted,
            "the input smelts once the matched recipe's cooking time has passed"
        );
        assert!(state.burn < 1600, "fuel is consumed as the furnace burns");
    }

    #[test]
    fn a_reinforced_block_converts_to_its_vanilla_counterpart() {
        // Upstream's SECURITYCRAFT_TO_VANILLA map: the remover turns each carried
        // reinforced block back into the vanilla block it copies.
        assert_eq!(
            converted_block("securitycraft:reinforced_stone", false),
            Some("minecraft:stone")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_iron_block", false),
            Some("minecraft:iron_block")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_planks", false),
            Some("minecraft:oak_planks")
        );
    }

    #[test]
    fn a_vanilla_block_converts_to_its_reinforced_counterpart() {
        // The reverse direction of the same map, used by the reinforcer.
        assert_eq!(
            converted_block("minecraft:stone", true),
            Some("securitycraft:reinforced_stone")
        );
        assert_eq!(
            converted_block("minecraft:iron_block", true),
            Some("securitycraft:reinforced_iron_block")
        );
        assert_eq!(
            converted_block("minecraft:oak_planks", true),
            Some("securitycraft:reinforced_oak_planks")
        );
    }

    #[test]
    fn a_block_outside_the_table_has_no_conversion() {
        // Upstream's `get` returns null for a block with no reinforced counterpart,
        // so the tool's click passes through and the block is untouched.
        assert_eq!(converted_block("minecraft:dirt", false), None);
        assert_eq!(converted_block("securitycraft:keypad", false), None);
        assert_eq!(converted_block("minecraft:dirt", true), None);
    }

    #[test]
    fn only_the_owner_may_convert_a_guarded_block() {
        // Upstream's IOwnable check in convertBlock: the acting player or the
        // dispenser's owner must own a block that carries an owner.
        assert!(may_convert(Some(OWNER), OWNER), "the owner converts");
        assert!(
            !may_convert(Some(OWNER), STRANGER),
            "a stranger cannot convert an owned block"
        );
        assert!(
            may_convert(None, STRANGER),
            "an unowned reinforced cube converts for anyone"
        );
    }

    #[test]
    fn a_property_bearing_pair_converts_both_ways() {
        // IReinforcedBlock's two maps include the stair pair.
        assert_eq!(
            converted_block("minecraft:oak_stairs", true),
            Some("securitycraft:reinforced_oak_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_stairs", false),
            Some("minecraft:oak_stairs")
        );
    }

    #[test]
    fn converting_copies_the_shared_blockstate_properties() {
        // convertToVanilla starts from the vanilla default state and copies each
        // property the source has and the target declares: facing/half/shape.
        let source = "securitycraft:reinforced_oak_stairs[facing=east,half=top,shape=inner_left]";
        assert_eq!(
            converted_state(source, "minecraft:oak_stairs"),
            "minecraft:oak_stairs[facing=east,half=top,shape=inner_left]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state("securitycraft:reinforced_stone", "minecraft:stone"),
            "minecraft:stone"
        );
        // The artefact ReinforcedStairsBlock declares its own WATERLOGGED
        // (it implements SimpleWaterloggedBlock), so waterlogged is copied
        // too; the earlier drop of it followed the model-invariant jar
        // blockstate, which omits it as the wall/fence blockstates do.
        let with_other = "securitycraft:reinforced_oak_stairs[facing=north,half=bottom,shape=straight,waterlogged=true]";
        assert_eq!(
            converted_state(with_other, "minecraft:oak_stairs"),
            "minecraft:oak_stairs[facing=north,half=bottom,shape=straight,waterlogged=true]"
        );
    }

    #[test]
    fn a_log_pair_converts_both_ways() {
        // The wider reinforced family: IReinforcedBlock's two maps also pair the
        // rotated oak log with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:oak_log", true),
            Some("securitycraft:reinforced_oak_log")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_log", false),
            Some("minecraft:oak_log")
        );
    }

    #[test]
    fn converting_a_log_copies_the_axis() {
        // convertTo* starts from the target's default (axis=y) and copies the
        // source's axis, which is the only property this pair declares.
        assert_eq!(
            converted_state(
                "minecraft:oak_log[axis=x]",
                "securitycraft:reinforced_oak_log"
            ),
            "securitycraft:reinforced_oak_log[axis=x]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oak_log[axis=z]",
                "minecraft:oak_log"
            ),
            "minecraft:oak_log[axis=z]"
        );
        // A default-axis source leaves the target at its default state.
        assert_eq!(
            converted_state("securitycraft:reinforced_oak_log", "minecraft:oak_log"),
            "minecraft:oak_log"
        );
    }

    #[test]
    fn a_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the oak slab with its vanilla
        // counterpart, as the jar's reinforced_oak_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:oak_slab", true),
            Some("securitycraft:reinforced_oak_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_slab", false),
            Some("minecraft:oak_slab")
        );
    }

    #[test]
    fn converting_a_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:oak_slab declares the same two properties, so convertTo*
        // copies both — unlike the stair pair, whose waterlogged is dropped.
        assert_eq!(
            converted_state(
                "minecraft:oak_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_oak_slab"
            ),
            "securitycraft:reinforced_oak_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oak_slab[type=double,waterlogged=false]",
                "minecraft:oak_slab"
            ),
            "minecraft:oak_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state("securitycraft:reinforced_oak_slab", "minecraft:oak_slab"),
            "minecraft:oak_slab"
        );
    }

    #[test]
    fn the_menu_result_is_capped_by_the_tools_remaining_durability() {
        // BlockReinforcerMenu.ReinforcerInputSlot.setChanged.
        assert_eq!(
            menu_result_count(5, None),
            5,
            "no durability: the whole count"
        );
        assert_eq!(
            menu_result_count(5, Some(3)),
            3,
            "a damageable tool is capped at its remaining uses"
        );
        assert_eq!(
            menu_result_count(2, Some(9)),
            2,
            "never more than the input"
        );
    }

    #[test]
    fn taking_the_result_consumes_the_input() {
        // ReinforcerResultSlot.onTake shrinks the input by the count taken.
        assert_eq!(menu_take(5, 2), 3);
        assert_eq!(menu_take(1, 5), 0, "it never underflows");
    }

    #[test]
    fn a_fence_gate_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the oak fence gate, whose jar
        // blockstate and 26.3 template both exist, with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:oak_fence_gate", true),
            Some("securitycraft:reinforced_oak_fence_gate")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_fence_gate", false),
            Some("minecraft:oak_fence_gate")
        );
    }

    #[test]
    fn converting_a_fence_gate_copies_all_four_properties() {
        // The gate declares four properties in both the jar's blockstate and
        // 26.3: facing, in_wall, open and powered. convertTo* copies all four,
        // in the canonical alphabetical order of the serialised target state.
        assert_eq!(
            converted_state(
                "minecraft:oak_fence_gate[facing=east,open=true,powered=false,in_wall=false]",
                "securitycraft:reinforced_oak_fence_gate"
            ),
            "securitycraft:reinforced_oak_fence_gate[facing=east,in_wall=false,open=true,powered=false]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oak_fence_gate[facing=west,in_wall=true,open=false,powered=true]",
                "minecraft:oak_fence_gate"
            ),
            "minecraft:oak_fence_gate[facing=west,in_wall=true,open=false,powered=true]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oak_fence_gate",
                "minecraft:oak_fence_gate"
            ),
            "minecraft:oak_fence_gate"
        );
    }

    #[test]
    fn a_fence_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the oak fence, whose jar
        // blockstate and 26.3 template both exist, with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:oak_fence", true),
            Some("securitycraft:reinforced_oak_fence")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oak_fence", false),
            Some("minecraft:oak_fence")
        );
    }

    #[test]
    fn converting_a_fence_copies_all_five_properties() {
        // The fence declares five properties in 26.3: east, north, south,
        // waterlogged and west. convertTo* copies all five, in the canonical
        // alphabetical order of the serialised target state.
        assert_eq!(
            converted_state(
                "minecraft:oak_fence[east=true,north=false,south=true,west=false,waterlogged=false]",
                "securitycraft:reinforced_oak_fence"
            ),
            "securitycraft:reinforced_oak_fence[east=true,north=false,south=true,waterlogged=false,west=false]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oak_fence[east=false,north=true,south=false,west=true,waterlogged=true]",
                "minecraft:oak_fence"
            ),
            "minecraft:oak_fence[east=false,north=true,south=false,waterlogged=true,west=true]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state("securitycraft:reinforced_oak_fence", "minecraft:oak_fence"),
            "minecraft:oak_fence"
        );
    }

    #[test]
    fn a_wall_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the cobblestone wall, whose jar
        // blockstate and 26.3 template both exist, with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:cobblestone_wall", true),
            Some("securitycraft:reinforced_cobblestone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobblestone_wall", false),
            Some("minecraft:cobblestone_wall")
        );
    }

    #[test]
    fn converting_a_wall_copies_all_six_properties() {
        // 26.3's cobblestone wall declares six properties (324 states): the
        // three-valued sides east/north/south/west (low/none/tall), plus `up`
        // and `waterlogged`. convertTo* copies all six in canonical order.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_cobblestone_wall"
            ),
            "securitycraft:reinforced_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:cobblestone_wall[east=tall,north=none,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_cobblestone_wall"
            ),
            "securitycraft:reinforced_cobblestone_wall[east=tall,north=none,south=low,up=false,waterlogged=true,west=none]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobblestone_wall",
                "minecraft:cobblestone_wall"
            ),
            "minecraft:cobblestone_wall"
        );
    }

    #[test]
    fn a_mossy_wall_pair_converts_both_ways() {
        // The next wall in IReinforcedBlock's two maps: its jar blockstate and
        // leaf meshes exist and parent to the already-carried wall template chain.
        assert_eq!(
            converted_block("minecraft:mossy_cobblestone_wall", true),
            Some("securitycraft:reinforced_mossy_cobblestone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_cobblestone_wall", false),
            Some("minecraft:mossy_cobblestone_wall")
        );
    }

    #[test]
    fn converting_a_mossy_wall_copies_all_six_properties() {
        // 26.3's mossy cobblestone wall declares the same six properties (324
        // states) as the plain cobblestone wall: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_mossy_cobblestone_wall"
            ),
            "securitycraft:reinforced_mossy_cobblestone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:mossy_cobblestone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_mossy_cobblestone_wall"
            ),
            "securitycraft:reinforced_mossy_cobblestone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_cobblestone_wall",
                "minecraft:mossy_cobblestone_wall"
            ),
            "minecraft:mossy_cobblestone_wall"
        );
    }

    #[test]
    fn a_mossy_stone_brick_wall_pair_converts_both_ways() {
        // The next wall in IReinforcedBlock's two maps: its jar blockstate and
        // leaf meshes exist and parent to the already-carried wall template chain.
        assert_eq!(
            converted_block("minecraft:mossy_stone_brick_wall", true),
            Some("securitycraft:reinforced_mossy_stone_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_stone_brick_wall", false),
            Some("minecraft:mossy_stone_brick_wall")
        );
    }

    #[test]
    fn converting_a_mossy_stone_brick_wall_copies_all_six_properties() {
        // 26.3's mossy stone-brick wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_mossy_stone_brick_wall"
            ),
            "securitycraft:reinforced_mossy_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:mossy_stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_mossy_stone_brick_wall"
            ),
            "securitycraft:reinforced_mossy_stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_stone_brick_wall",
                "minecraft:mossy_stone_brick_wall"
            ),
            "minecraft:mossy_stone_brick_wall"
        );
    }

    #[test]
    fn a_stone_brick_wall_pair_converts_both_ways() {
        // The un-mossy sibling wall in IReinforcedBlock's two maps: its jar
        // blockstate and leaf meshes exist and parent to the already-carried
        // wall template chain (stone-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:stone_brick_wall", true),
            Some("securitycraft:reinforced_stone_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_stone_brick_wall", false),
            Some("minecraft:stone_brick_wall")
        );
    }

    #[test]
    fn converting_a_stone_brick_wall_copies_all_six_properties() {
        // 26.3's stone-brick wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_stone_brick_wall"
            ),
            "securitycraft:reinforced_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_stone_brick_wall"
            ),
            "securitycraft:reinforced_stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_stone_brick_wall",
                "minecraft:stone_brick_wall"
            ),
            "minecraft:stone_brick_wall"
        );
    }

    #[test]
    fn an_end_stone_brick_wall_pair_converts_both_ways() {
        // The end stone-brick sibling wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the already-carried
        // wall template chain (end-stone-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:end_stone_brick_wall", true),
            Some("securitycraft:reinforced_end_stone_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_end_stone_brick_wall", false),
            Some("minecraft:end_stone_brick_wall")
        );
    }

    #[test]
    fn converting_an_end_stone_brick_wall_copies_all_six_properties() {
        // 26.3's end stone-brick wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_end_stone_brick_wall"
            ),
            "securitycraft:reinforced_end_stone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:end_stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_end_stone_brick_wall"
            ),
            "securitycraft:reinforced_end_stone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_end_stone_brick_wall",
                "minecraft:end_stone_brick_wall"
            ),
            "minecraft:end_stone_brick_wall"
        );
    }

    #[test]
    fn an_andesite_wall_pair_converts_both_ways() {
        // The andesite wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall template
        // chain (andesite-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:andesite_wall", true),
            Some("securitycraft:reinforced_andesite_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_andesite_wall", false),
            Some("minecraft:andesite_wall")
        );
    }

    #[test]
    fn converting_an_andesite_wall_copies_all_six_properties() {
        // 26.3's andesite wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_andesite_wall"
            ),
            "securitycraft:reinforced_andesite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:andesite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_andesite_wall"
            ),
            "securitycraft:reinforced_andesite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_andesite_wall",
                "minecraft:andesite_wall"
            ),
            "minecraft:andesite_wall"
        );
    }

    #[test]
    fn a_blackstone_wall_pair_converts_both_ways() {
        // The blackstone wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall template
        // chain (blackstone-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:blackstone_wall", true),
            Some("securitycraft:reinforced_blackstone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_blackstone_wall", false),
            Some("minecraft:blackstone_wall")
        );
    }

    #[test]
    fn converting_a_blackstone_wall_copies_all_six_properties() {
        // 26.3's blackstone wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_blackstone_wall"
            ),
            "securitycraft:reinforced_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:blackstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_blackstone_wall"
            ),
            "securitycraft:reinforced_blackstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_blackstone_wall",
                "minecraft:blackstone_wall"
            ),
            "minecraft:blackstone_wall"
        );
    }

    #[test]
    fn a_brick_wall_pair_converts_both_ways() {
        // The brick wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall template
        // chain (brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:brick_wall", true),
            Some("securitycraft:reinforced_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_brick_wall", false),
            Some("minecraft:brick_wall")
        );
    }

    #[test]
    fn converting_a_brick_wall_copies_all_six_properties() {
        // 26.3's brick wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_brick_wall"
            ),
            "securitycraft:reinforced_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_brick_wall"
            ),
            "securitycraft:reinforced_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_brick_wall",
                "minecraft:brick_wall"
            ),
            "minecraft:brick_wall"
        );
    }

    #[test]
    fn a_cobbled_deepslate_wall_pair_converts_both_ways() {
        // The cobbled deepslate wall in IReinforcedBlock's two maps: its jar
        // blockstate and leaf meshes exist and parent to the already-carried
        // wall template chain (cobbled-deepslate-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:cobbled_deepslate_wall", true),
            Some("securitycraft:reinforced_cobbled_deepslate_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobbled_deepslate_wall", false),
            Some("minecraft:cobbled_deepslate_wall")
        );
    }

    #[test]
    fn converting_a_cobbled_deepslate_wall_copies_all_six_properties() {
        // 26.3's cobbled deepslate wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_cobbled_deepslate_wall"
            ),
            "securitycraft:reinforced_cobbled_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:cobbled_deepslate_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_cobbled_deepslate_wall"
            ),
            "securitycraft:reinforced_cobbled_deepslate_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobbled_deepslate_wall",
                "minecraft:cobbled_deepslate_wall"
            ),
            "minecraft:cobbled_deepslate_wall"
        );
    }

    #[test]
    fn a_deepslate_brick_wall_pair_converts_both_ways() {
        // The deepslate brick wall in IReinforcedBlock's two maps: its jar
        // blockstate and leaf meshes exist and parent to the already-carried
        // wall template chain (deepslate-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:deepslate_brick_wall", true),
            Some("securitycraft:reinforced_deepslate_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_brick_wall", false),
            Some("minecraft:deepslate_brick_wall")
        );
    }

    #[test]
    fn converting_a_deepslate_brick_wall_copies_all_six_properties() {
        // 26.3's deepslate brick wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_deepslate_brick_wall"
            ),
            "securitycraft:reinforced_deepslate_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:deepslate_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_deepslate_brick_wall"
            ),
            "securitycraft:reinforced_deepslate_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_brick_wall",
                "minecraft:deepslate_brick_wall"
            ),
            "minecraft:deepslate_brick_wall"
        );
    }

    #[test]
    fn a_deepslate_tile_wall_pair_converts_both_ways() {
        // The deepslate tile wall in IReinforcedBlock's two maps: its jar
        // blockstate and leaf meshes exist and parent to the already-carried
        // wall template chain (deepslate-tile-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:deepslate_tile_wall", true),
            Some("securitycraft:reinforced_deepslate_tile_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_tile_wall", false),
            Some("minecraft:deepslate_tile_wall")
        );
    }

    #[test]
    fn converting_a_deepslate_tile_wall_copies_all_six_properties() {
        // 26.3's deepslate tile wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_deepslate_tile_wall"
            ),
            "securitycraft:reinforced_deepslate_tile_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:deepslate_tile_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_deepslate_tile_wall"
            ),
            "securitycraft:reinforced_deepslate_tile_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_tile_wall",
                "minecraft:deepslate_tile_wall"
            ),
            "minecraft:deepslate_tile_wall"
        );
    }

    #[test]
    fn a_diorite_wall_pair_converts_both_ways() {
        // The diorite wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall
        // template chain (diorite-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:diorite_wall", true),
            Some("securitycraft:reinforced_diorite_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_diorite_wall", false),
            Some("minecraft:diorite_wall")
        );
    }

    #[test]
    fn converting_a_diorite_wall_copies_all_six_properties() {
        // 26.3's diorite wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_diorite_wall"
            ),
            "securitycraft:reinforced_diorite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:diorite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_diorite_wall"
            ),
            "securitycraft:reinforced_diorite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_diorite_wall",
                "minecraft:diorite_wall"
            ),
            "minecraft:diorite_wall"
        );
    }

    #[test]
    fn a_granite_wall_pair_converts_both_ways() {
        // The granite wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall
        // template chain (granite-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:granite_wall", true),
            Some("securitycraft:reinforced_granite_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_granite_wall", false),
            Some("minecraft:granite_wall")
        );
    }

    #[test]
    fn a_mud_brick_wall_pair_converts_both_ways() {
        // The mud brick wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall
        // template chain (mud-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:mud_brick_wall", true),
            Some("securitycraft:reinforced_mud_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mud_brick_wall", false),
            Some("minecraft:mud_brick_wall")
        );
    }

    #[test]
    fn converting_a_mud_brick_wall_copies_all_six_properties() {
        // 26.3's mud brick wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_mud_brick_wall"
            ),
            "securitycraft:reinforced_mud_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:mud_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_mud_brick_wall"
            ),
            "securitycraft:reinforced_mud_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mud_brick_wall",
                "minecraft:mud_brick_wall"
            ),
            "minecraft:mud_brick_wall"
        );
    }

    #[test]
    fn a_nether_brick_wall_pair_converts_both_ways() {
        // The nether brick wall in IReinforcedBlock's two maps: its jar blockstate
        // and leaf meshes exist and parent to the already-carried wall
        // template chain (nether-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:nether_brick_wall", true),
            Some("securitycraft:reinforced_nether_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_nether_brick_wall", false),
            Some("minecraft:nether_brick_wall")
        );
    }

    #[test]
    fn converting_a_nether_brick_wall_copies_all_six_properties() {
        // 26.3's nether brick wall declares the same six properties (324
        // states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_nether_brick_wall"
            ),
            "securitycraft:reinforced_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:nether_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_nether_brick_wall"
            ),
            "securitycraft:reinforced_nether_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_nether_brick_wall",
                "minecraft:nether_brick_wall"
            ),
            "minecraft:nether_brick_wall"
        );
    }

    #[test]
    fn a_polished_blackstone_brick_wall_pair_converts_both_ways() {
        // The polished blackstone brick wall in IReinforcedBlock's two maps:
        // its jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (polished-blackstone-brick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:polished_blackstone_brick_wall", true),
            Some("securitycraft:reinforced_polished_blackstone_brick_wall")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_polished_blackstone_brick_wall",
                false
            ),
            Some("minecraft:polished_blackstone_brick_wall")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_brick_wall_copies_all_six_properties() {
        // 26.3's polished blackstone brick wall declares the same six
        // properties (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_polished_blackstone_brick_wall"
            ),
            "securitycraft:reinforced_polished_blackstone_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_polished_blackstone_brick_wall"
            ),
            "securitycraft:reinforced_polished_blackstone_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_brick_wall",
                "minecraft:polished_blackstone_brick_wall"
            ),
            "minecraft:polished_blackstone_brick_wall"
        );
    }

    #[test]
    fn a_polished_blackstone_wall_pair_converts_both_ways() {
        // The polished blackstone wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (polished-blackstone-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:polished_blackstone_wall", true),
            Some("securitycraft:reinforced_polished_blackstone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_blackstone_wall", false),
            Some("minecraft:polished_blackstone_wall")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_wall_copies_all_six_properties() {
        // 26.3's polished blackstone wall declares the same six properties
        // (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_polished_blackstone_wall"
            ),
            "securitycraft:reinforced_polished_blackstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_polished_blackstone_wall"
            ),
            "securitycraft:reinforced_polished_blackstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_wall",
                "minecraft:polished_blackstone_wall"
            ),
            "minecraft:polished_blackstone_wall"
        );
    }

    #[test]
    fn a_polished_deepslate_wall_pair_converts_both_ways() {
        // The polished deepslate wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (polished-deepslate-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:polished_deepslate_wall", true),
            Some("securitycraft:reinforced_polished_deepslate_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_deepslate_wall", false),
            Some("minecraft:polished_deepslate_wall")
        );
    }

    #[test]
    fn converting_a_polished_deepslate_wall_copies_all_six_properties() {
        // 26.3's polished deepslate wall declares the same six properties
        // (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_polished_deepslate_wall"
            ),
            "securitycraft:reinforced_polished_deepslate_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:polished_deepslate_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_polished_deepslate_wall"
            ),
            "securitycraft:reinforced_polished_deepslate_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_deepslate_wall",
                "minecraft:polished_deepslate_wall"
            ),
            "minecraft:polished_deepslate_wall"
        );
    }

    #[test]
    fn a_polished_tuff_wall_pair_converts_both_ways() {
        // The polished tuff wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (polished-tuff-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:polished_tuff_wall", true),
            Some("securitycraft:reinforced_polished_tuff_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_tuff_wall", false),
            Some("minecraft:polished_tuff_wall")
        );
    }

    #[test]
    fn converting_a_polished_tuff_wall_copies_all_six_properties() {
        // 26.3's polished tuff wall declares the same six properties
        // (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_polished_tuff_wall"
            ),
            "securitycraft:reinforced_polished_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:polished_tuff_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_polished_tuff_wall"
            ),
            "securitycraft:reinforced_polished_tuff_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff_wall",
                "minecraft:polished_tuff_wall"
            ),
            "minecraft:polished_tuff_wall"
        );
    }

    #[test]
    fn a_prismarine_wall_pair_converts_both_ways() {
        // The prismarine wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (prismarine-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:prismarine_wall", true),
            Some("securitycraft:reinforced_prismarine_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_prismarine_wall", false),
            Some("minecraft:prismarine_wall")
        );
    }

    #[test]
    fn converting_a_prismarine_wall_copies_all_six_properties() {
        // 26.3's prismarine wall declares the same six properties
        // (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_prismarine_wall"
            ),
            "securitycraft:reinforced_prismarine_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:prismarine_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_prismarine_wall"
            ),
            "securitycraft:reinforced_prismarine_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_prismarine_wall",
                "minecraft:prismarine_wall"
            ),
            "minecraft:prismarine_wall"
        );
    }

    #[test]
    fn a_red_nether_brick_wall_pair_converts_both_ways() {
        // The red nether brick wall in IReinforcedBlock's two maps: its
        // jar blockstate and leaf meshes exist and parent to the
        // already-carried wall template chain
        // (rednetherbrick-wall-inventory.log).
        assert_eq!(
            converted_block("minecraft:red_nether_brick_wall", true),
            Some("securitycraft:reinforced_red_nether_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_red_nether_brick_wall", false),
            Some("minecraft:red_nether_brick_wall")
        );
    }

    #[test]
    fn converting_a_red_nether_brick_wall_copies_all_six_properties() {
        // 26.3's red nether brick wall declares the same six properties
        // (324 states) as the other walls: the three-valued sides
        // east/north/south/west (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_red_nether_brick_wall"
            ),
            "securitycraft:reinforced_red_nether_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:red_nether_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_red_nether_brick_wall"
            ),
            "securitycraft:reinforced_red_nether_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_nether_brick_wall",
                "minecraft:red_nether_brick_wall"
            ),
            "minecraft:red_nether_brick_wall"
        );
    }

    #[test]
    fn a_red_sandstone_wall_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:red_sandstone_wall", true),
            Some("securitycraft:reinforced_red_sandstone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_red_sandstone_wall", false),
            Some("minecraft:red_sandstone_wall")
        );
    }

    #[test]
    fn converting_a_red_sandstone_wall_copies_all_six_properties() {
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_red_sandstone_wall"
            ),
            "securitycraft:reinforced_red_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:red_sandstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_red_sandstone_wall"
            ),
            "securitycraft:reinforced_red_sandstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_sandstone_wall",
                "minecraft:red_sandstone_wall"
            ),
            "minecraft:red_sandstone_wall"
        );
    }

    #[test]
    fn a_sandstone_wall_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:sandstone_wall", true),
            Some("securitycraft:reinforced_sandstone_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_sandstone_wall", false),
            Some("minecraft:sandstone_wall")
        );
    }

    #[test]
    fn converting_a_sandstone_wall_copies_all_six_properties() {
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_sandstone_wall"
            ),
            "securitycraft:reinforced_sandstone_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:sandstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_sandstone_wall"
            ),
            "securitycraft:reinforced_sandstone_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_sandstone_wall",
                "minecraft:sandstone_wall"
            ),
            "minecraft:sandstone_wall"
        );
    }

    #[test]
    fn a_tuff_brick_wall_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:tuff_brick_wall", true),
            Some("securitycraft:reinforced_tuff_brick_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_brick_wall", false),
            Some("minecraft:tuff_brick_wall")
        );
    }

    #[test]
    fn converting_a_tuff_brick_wall_copies_all_six_properties() {
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_tuff_brick_wall"
            ),
            "securitycraft:reinforced_tuff_brick_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:tuff_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_tuff_brick_wall"
            ),
            "securitycraft:reinforced_tuff_brick_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_brick_wall",
                "minecraft:tuff_brick_wall"
            ),
            "minecraft:tuff_brick_wall"
        );
    }

    #[test]
    fn a_tuff_wall_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:tuff_wall", true),
            Some("securitycraft:reinforced_tuff_wall")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_wall", false),
            Some("minecraft:tuff_wall")
        );
    }

    #[test]
    fn converting_a_tuff_wall_copies_all_six_properties() {
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_tuff_wall"
            ),
            "securitycraft:reinforced_tuff_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:tuff_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_tuff_wall"
            ),
            "securitycraft:reinforced_tuff_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state("securitycraft:reinforced_tuff_wall", "minecraft:tuff_wall"),
            "minecraft:tuff_wall"
        );
    }

    #[test]
    fn converting_a_granite_wall_copies_all_six_properties() {
        // 26.3's granite wall declares the same six properties (324 states)
        // as the other walls: the three-valued sides east/north/south/west
        // (low/none/tall), plus `up` and `waterlogged`.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]",
                "securitycraft:reinforced_granite_wall"
            ),
            "securitycraft:reinforced_granite_wall[east=low,north=low,south=low,up=true,waterlogged=false,west=low]"
        );
        assert_eq!(
            converted_state(
                "minecraft:granite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]",
                "securitycraft:reinforced_granite_wall"
            ),
            "securitycraft:reinforced_granite_wall[east=none,north=tall,south=low,up=false,waterlogged=true,west=none]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_granite_wall",
                "minecraft:granite_wall"
            ),
            "minecraft:granite_wall"
        );
    }

    #[test]
    fn a_reinforced_tuff_cube_converts_to_its_vanilla_counterpart() {
        // Upstream's SECURITYCRAFT_TO_VANILLA map: the remover turns the
        // propertyless reinforced tuff cube back into vanilla tuff.
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff", false),
            Some("minecraft:tuff")
        );
        assert_eq!(
            converted_state("securitycraft:reinforced_tuff", "minecraft:tuff"),
            "minecraft:tuff"
        );
    }

    #[test]
    fn a_vanilla_tuff_converts_to_its_reinforced_counterpart() {
        // The reverse direction of the same map, used by the reinforcer. The
        // cube declares no blockstate properties (26.3 `minecraft:tuff` has
        // an empty schema, one state), so the conversion is the bare id.
        assert_eq!(
            converted_block("minecraft:tuff", true),
            Some("securitycraft:reinforced_tuff")
        );
        assert_eq!(
            converted_state("minecraft:tuff", "securitycraft:reinforced_tuff"),
            "securitycraft:reinforced_tuff"
        );
        assert!(
            converted_properties("securitycraft:reinforced_tuff").is_empty(),
            "the tuff cube pair copies no properties"
        );
    }

    #[test]
    fn a_reinforced_polished_tuff_cube_converts_to_its_vanilla_counterpart() {
        // Upstream's SECURITYCRAFT_TO_VANILLA map: the remover turns the
        // propertyless reinforced polished tuff cube back into vanilla
        // polished tuff.
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_tuff", false),
            Some("minecraft:polished_tuff")
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff",
                "minecraft:polished_tuff"
            ),
            "minecraft:polished_tuff"
        );
    }

    #[test]
    fn a_vanilla_polished_tuff_converts_to_its_reinforced_counterpart() {
        // The reverse direction of the same map, used by the reinforcer. The
        // cube declares no blockstate properties (26.3 `minecraft:polished_tuff`
        // has an empty schema, one state), so the conversion is the bare id.
        assert_eq!(
            converted_block("minecraft:polished_tuff", true),
            Some("securitycraft:reinforced_polished_tuff")
        );
        assert_eq!(
            converted_state(
                "minecraft:polished_tuff",
                "securitycraft:reinforced_polished_tuff"
            ),
            "securitycraft:reinforced_polished_tuff"
        );
        assert!(
            converted_properties("securitycraft:reinforced_polished_tuff").is_empty(),
            "the polished tuff cube pair copies no properties"
        );
    }

    #[test]
    fn a_reinforced_chiseled_tuff_cube_converts_to_its_vanilla_counterpart() {
        assert_eq!(
            converted_block("securitycraft:reinforced_chiseled_tuff", false),
            Some("minecraft:chiseled_tuff")
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_chiseled_tuff",
                "minecraft:chiseled_tuff"
            ),
            "minecraft:chiseled_tuff"
        );
    }

    #[test]
    fn a_vanilla_chiseled_tuff_converts_to_its_reinforced_counterpart() {
        assert_eq!(
            converted_block("minecraft:chiseled_tuff", true),
            Some("securitycraft:reinforced_chiseled_tuff")
        );
        assert_eq!(
            converted_state(
                "minecraft:chiseled_tuff",
                "securitycraft:reinforced_chiseled_tuff"
            ),
            "securitycraft:reinforced_chiseled_tuff"
        );
        assert!(
            converted_properties("securitycraft:reinforced_chiseled_tuff").is_empty(),
            "the chiseled tuff cube pair copies no properties"
        );
    }

    #[test]
    fn a_reinforced_chiseled_tuff_bricks_cube_converts_to_its_vanilla_counterpart() {
        assert_eq!(
            converted_block("securitycraft:reinforced_chiseled_tuff_bricks", false),
            Some("minecraft:chiseled_tuff_bricks")
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_chiseled_tuff_bricks",
                "minecraft:chiseled_tuff_bricks"
            ),
            "minecraft:chiseled_tuff_bricks"
        );
    }

    #[test]
    fn a_vanilla_chiseled_tuff_bricks_converts_to_its_reinforced_counterpart() {
        assert_eq!(
            converted_block("minecraft:chiseled_tuff_bricks", true),
            Some("securitycraft:reinforced_chiseled_tuff_bricks")
        );
        assert_eq!(
            converted_state(
                "minecraft:chiseled_tuff_bricks",
                "securitycraft:reinforced_chiseled_tuff_bricks"
            ),
            "securitycraft:reinforced_chiseled_tuff_bricks"
        );
        assert!(
            converted_properties("securitycraft:reinforced_chiseled_tuff_bricks").is_empty(),
            "the chiseled tuff bricks cube pair copies no properties"
        );
    }

    #[test]
    fn a_polished_tuff_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the polished tuff slab with
        // its vanilla counterpart, as the jar's
        // reinforced_polished_tuff_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:polished_tuff_slab", true),
            Some("securitycraft:reinforced_polished_tuff_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_tuff_slab", false),
            Some("minecraft:polished_tuff_slab")
        );
    }

    #[test]
    fn converting_a_polished_tuff_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_tuff_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak slab pair does.
        assert_eq!(
            converted_state(
                "minecraft:polished_tuff_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_tuff_slab"
            ),
            "securitycraft:reinforced_polished_tuff_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff_slab[type=double,waterlogged=false]",
                "minecraft:polished_tuff_slab"
            ),
            "minecraft:polished_tuff_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff_slab",
                "minecraft:polished_tuff_slab"
            ),
            "minecraft:polished_tuff_slab"
        );
    }

    #[test]
    fn a_polished_tuff_stairs_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the polished tuff stairs
        // with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:polished_tuff_stairs", true),
            Some("securitycraft:reinforced_polished_tuff_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_tuff_stairs", false),
            Some("minecraft:polished_tuff_stairs")
        );
    }

    #[test]
    fn converting_a_polished_tuff_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock; default
        // north/bottom/straight/false), and 26.3's
        // minecraft:polished_tuff_stairs declares the same four (80
        // states), so convertTo* copies all four.
        assert_eq!(
            converted_state(
                "minecraft:polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_tuff_stairs"
            ),
            "securitycraft:reinforced_polished_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_tuff_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_tuff_stairs"
            ),
            "minecraft:polished_tuff_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_tuff_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_tuff_brick_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the tuff brick slab with
        // its vanilla counterpart, as the jar's
        // reinforced_tuff_brick_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:tuff_brick_slab", true),
            Some("securitycraft:reinforced_tuff_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_brick_slab", false),
            Some("minecraft:tuff_brick_slab")
        );
    }

    #[test]
    fn converting_a_tuff_brick_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:tuff_brick_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak and polished tuff slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:tuff_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_tuff_brick_slab"
            ),
            "securitycraft:reinforced_tuff_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_brick_slab[type=double,waterlogged=false]",
                "minecraft:tuff_brick_slab"
            ),
            "minecraft:tuff_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_brick_slab",
                "minecraft:tuff_brick_slab"
            ),
            "minecraft:tuff_brick_slab"
        );
    }

    #[test]
    fn a_tuff_brick_stairs_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the tuff brick stairs
        // with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:tuff_brick_stairs", true),
            Some("securitycraft:reinforced_tuff_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_brick_stairs", false),
            Some("minecraft:tuff_brick_stairs")
        );
    }

    #[test]
    fn converting_a_tuff_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock; default
        // north/bottom/straight/false), and 26.3's
        // minecraft:tuff_brick_stairs declares the same four (80
        // states), so convertTo* copies all four.
        assert_eq!(
            converted_state(
                "minecraft:tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_tuff_brick_stairs"
            ),
            "securitycraft:reinforced_tuff_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:tuff_brick_stairs"
            ),
            "minecraft:tuff_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_tuff_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_tuff_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the tuff slab with
        // its vanilla counterpart, as the jar's
        // reinforced_tuff_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:tuff_slab", true),
            Some("securitycraft:reinforced_tuff_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_slab", false),
            Some("minecraft:tuff_slab")
        );
    }

    #[test]
    fn converting_a_tuff_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:tuff_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff and tuff brick
        // slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:tuff_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_tuff_slab"
            ),
            "securitycraft:reinforced_tuff_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_slab[type=double,waterlogged=false]",
                "minecraft:tuff_slab"
            ),
            "minecraft:tuff_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state("securitycraft:reinforced_tuff_slab", "minecraft:tuff_slab"),
            "minecraft:tuff_slab"
        );
    }

    #[test]
    fn a_tuff_stairs_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the tuff stairs
        // with its vanilla counterpart.
        assert_eq!(
            converted_block("minecraft:tuff_stairs", true),
            Some("securitycraft:reinforced_tuff_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_stairs", false),
            Some("minecraft:tuff_stairs")
        );
    }

    #[test]
    fn converting_a_tuff_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock; default
        // north/bottom/straight/false), and 26.3's
        // minecraft:tuff_stairs declares the same four (80
        // states), so convertTo* copies all four.
        assert_eq!(
            converted_state(
                "minecraft:tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_tuff_stairs"
            ),
            "securitycraft:reinforced_tuff_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:tuff_stairs"
            ),
            "minecraft:tuff_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_tuff_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_acacia_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:acacia_stairs", true),
            Some("securitycraft:reinforced_acacia_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_acacia_stairs", false),
            Some("minecraft:acacia_stairs")
        );
    }

    #[test]
    fn converting_an_acacia_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:acacia_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_acacia_stairs"
            ),
            "securitycraft:reinforced_acacia_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_acacia_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:acacia_stairs"
            ),
            "minecraft:acacia_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_acacia_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_acacia_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the acacia slab with
        // its vanilla counterpart, as the jar's
        // reinforced_acacia_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:acacia_slab", true),
            Some("securitycraft:reinforced_acacia_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_acacia_slab", false),
            Some("minecraft:acacia_slab")
        );
    }

    #[test]
    fn converting_an_acacia_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:acacia_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick and
        // tuff slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:acacia_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_acacia_slab"
            ),
            "securitycraft:reinforced_acacia_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_acacia_slab[type=double,waterlogged=false]",
                "minecraft:acacia_slab"
            ),
            "minecraft:acacia_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_acacia_slab",
                "minecraft:acacia_slab"
            ),
            "minecraft:acacia_slab"
        );
    }

    #[test]
    fn an_andesite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:andesite_stairs", true),
            Some("securitycraft:reinforced_andesite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_andesite_stairs", false),
            Some("minecraft:andesite_stairs")
        );
    }

    #[test]
    fn converting_an_andesite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:andesite_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_andesite_stairs"
            ),
            "securitycraft:reinforced_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_andesite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:andesite_stairs"
            ),
            "minecraft:andesite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_andesite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_andesite_slab_pair_converts_both_ways() {
        // IReinforcedBlock's two maps also pair the andesite slab with
        // its vanilla counterpart, as the jar's
        // reinforced_andesite_slab model chain shows.
        assert_eq!(
            converted_block("minecraft:andesite_slab", true),
            Some("securitycraft:reinforced_andesite_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_andesite_slab", false),
            Some("minecraft:andesite_slab")
        );
    }

    #[test]
    fn converting_an_andesite_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:andesite_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff and acacia slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:andesite_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_andesite_slab"
            ),
            "securitycraft:reinforced_andesite_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_andesite_slab[type=double,waterlogged=false]",
                "minecraft:andesite_slab"
            ),
            "minecraft:andesite_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_andesite_slab",
                "minecraft:andesite_slab"
            ),
            "minecraft:andesite_slab"
        );
    }

    #[test]
    fn a_bamboo_mosaic_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_bamboo_mosaic_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:bamboo_mosaic_slab", true),
            Some("securitycraft:reinforced_bamboo_mosaic_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_bamboo_mosaic_slab", false),
            Some("minecraft:bamboo_mosaic_slab")
        );
    }

    #[test]
    fn converting_a_bamboo_mosaic_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:bamboo_mosaic_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia and andesite slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:bamboo_mosaic_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_bamboo_mosaic_slab"
            ),
            "securitycraft:reinforced_bamboo_mosaic_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_mosaic_slab[type=double,waterlogged=false]",
                "minecraft:bamboo_mosaic_slab"
            ),
            "minecraft:bamboo_mosaic_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_mosaic_slab",
                "minecraft:bamboo_mosaic_slab"
            ),
            "minecraft:bamboo_mosaic_slab"
        );
    }

    #[test]
    fn a_bamboo_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_bamboo_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:bamboo_slab", true),
            Some("securitycraft:reinforced_bamboo_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_bamboo_slab", false),
            Some("minecraft:bamboo_slab")
        );
    }

    #[test]
    fn converting_a_bamboo_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:bamboo_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite and bamboo mosaic slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:bamboo_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_bamboo_slab"
            ),
            "securitycraft:reinforced_bamboo_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_slab[type=double,waterlogged=false]",
                "minecraft:bamboo_slab"
            ),
            "minecraft:bamboo_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_slab",
                "minecraft:bamboo_slab"
            ),
            "minecraft:bamboo_slab"
        );
    }

    #[test]
    fn a_birch_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_birch_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:birch_slab", true),
            Some("securitycraft:reinforced_birch_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_birch_slab", false),
            Some("minecraft:birch_slab")
        );
    }

    #[test]
    fn converting_a_birch_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:birch_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic and bamboo slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:birch_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_birch_slab"
            ),
            "securitycraft:reinforced_birch_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_birch_slab[type=double,waterlogged=false]",
                "minecraft:birch_slab"
            ),
            "minecraft:birch_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_birch_slab",
                "minecraft:birch_slab"
            ),
            "minecraft:birch_slab"
        );
    }

    #[test]
    fn a_blackstone_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_blackstone_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:blackstone_slab", true),
            Some("securitycraft:reinforced_blackstone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_blackstone_slab", false),
            Some("minecraft:blackstone_slab")
        );
    }

    #[test]
    fn converting_a_blackstone_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:blackstone_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo and birch slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:blackstone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_blackstone_slab"
            ),
            "securitycraft:reinforced_blackstone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_blackstone_slab[type=double,waterlogged=false]",
                "minecraft:blackstone_slab"
            ),
            "minecraft:blackstone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_blackstone_slab",
                "minecraft:blackstone_slab"
            ),
            "minecraft:blackstone_slab"
        );
    }

    #[test]
    fn a_brick_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_brick_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:brick_slab", true),
            Some("securitycraft:reinforced_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_brick_slab", false),
            Some("minecraft:brick_slab")
        );
    }

    #[test]
    fn converting_a_brick_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:brick_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo, birch and blackstone
        // slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_brick_slab"
            ),
            "securitycraft:reinforced_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_brick_slab[type=double,waterlogged=false]",
                "minecraft:brick_slab"
            ),
            "minecraft:brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_brick_slab",
                "minecraft:brick_slab"
            ),
            "minecraft:brick_slab"
        );
    }

    #[test]
    fn a_cherry_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_cherry_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:cherry_slab", true),
            Some("securitycraft:reinforced_cherry_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cherry_slab", false),
            Some("minecraft:cherry_slab")
        );
    }

    #[test]
    fn converting_a_cherry_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:cherry_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo, birch, blackstone
        // and brick slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cherry_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cherry_slab"
            ),
            "securitycraft:reinforced_cherry_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cherry_slab[type=double,waterlogged=false]",
                "minecraft:cherry_slab"
            ),
            "minecraft:cherry_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cherry_slab",
                "minecraft:cherry_slab"
            ),
            "minecraft:cherry_slab"
        );
    }

    #[test]
    fn a_cobbled_deepslate_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_cobbled_deepslate_slab whose
        // blockstate, slab/slab-top models and loot all hang off the
        // reinforced slab parents, so IReinforcedBlock pairs it with the
        // vanilla slab.
        assert_eq!(
            converted_block("minecraft:cobbled_deepslate_slab", true),
            Some("securitycraft:reinforced_cobbled_deepslate_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobbled_deepslate_slab", false),
            Some("minecraft:cobbled_deepslate_slab")
        );
    }

    #[test]
    fn converting_a_cobbled_deepslate_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:cobbled_deepslate_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo, birch, blackstone,
        // brick and cherry slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cobbled_deepslate_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cobbled_deepslate_slab"
            ),
            "securitycraft:reinforced_cobbled_deepslate_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobbled_deepslate_slab[type=double,waterlogged=false]",
                "minecraft:cobbled_deepslate_slab"
            ),
            "minecraft:cobbled_deepslate_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobbled_deepslate_slab",
                "minecraft:cobbled_deepslate_slab"
            ),
            "minecraft:cobbled_deepslate_slab"
        );
    }

    #[test]
    fn a_cobblestone_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_cobblestone_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:cobblestone_slab", true),
            Some("securitycraft:reinforced_cobblestone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobblestone_slab", false),
            Some("minecraft:cobblestone_slab")
        );
    }

    #[test]
    fn converting_a_cobblestone_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:cobblestone_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo, birch, blackstone,
        // brick, cherry and cobbled deepslate slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cobblestone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cobblestone_slab"
            ),
            "securitycraft:reinforced_cobblestone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobblestone_slab[type=double,waterlogged=false]",
                "minecraft:cobblestone_slab"
            ),
            "minecraft:cobblestone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobblestone_slab",
                "minecraft:cobblestone_slab"
            ),
            "minecraft:cobblestone_slab"
        );
    }

    #[test]
    fn a_crimson_slab_pair_converts_both_ways() {
        // The jar carries a reinforced_crimson_slab whose blockstate,
        // slab/slab-top models and loot all hang off the reinforced slab
        // parents, so IReinforcedBlock pairs it with the vanilla slab.
        assert_eq!(
            converted_block("minecraft:crimson_slab", true),
            Some("securitycraft:reinforced_crimson_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_crimson_slab", false),
            Some("minecraft:crimson_slab")
        );
    }

    #[test]
    fn converting_a_crimson_slab_copies_type_and_waterlogged() {
        // The artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock), and 26.3's
        // minecraft:crimson_slab declares the same two properties
        // (type bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the oak, polished tuff, tuff brick,
        // tuff, acacia, andesite, bamboo mosaic, bamboo, birch, blackstone,
        // brick, cherry, cobbled deepslate and cobblestone slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:crimson_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_crimson_slab"
            ),
            "securitycraft:reinforced_crimson_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crimson_slab[type=double,waterlogged=false]",
                "minecraft:crimson_slab"
            ),
            "minecraft:crimson_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crimson_slab",
                "minecraft:crimson_slab"
            ),
            "minecraft:crimson_slab"
        );
    }

    #[test]
    fn a_crystal_quartz_slab_pair_converts_both_ways() {
        // The jar carries both crystal_quartz_slab and
        // reinforced_crystal_quartz_slab (blockstate, slab/slab-top models,
        // item model and loot), so IReinforcedBlock pairs them. This is the
        // first slab pair whose counterpart is the jar's own block, exactly
        // as the crystal quartz stairs pair already is.
        assert_eq!(
            converted_block("securitycraft:crystal_quartz_slab", true),
            Some("securitycraft:reinforced_crystal_quartz_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_crystal_quartz_slab", false),
            Some("securitycraft:crystal_quartz_slab")
        );
    }

    #[test]
    fn converting_a_crystal_quartz_slab_copies_type_and_waterlogged() {
        // Both slabs hang off the carried reinforced slab parents, and the
        // artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED (its
        // class implements SimpleWaterloggedBlock); 26.3's quartz slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the crimson, cobblestone and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "securitycraft:crystal_quartz_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_crystal_quartz_slab"
            ),
            "securitycraft:reinforced_crystal_quartz_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crystal_quartz_slab[type=double,waterlogged=false]",
                "securitycraft:crystal_quartz_slab"
            ),
            "securitycraft:crystal_quartz_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crystal_quartz_slab",
                "securitycraft:crystal_quartz_slab"
            ),
            "securitycraft:crystal_quartz_slab"
        );
    }

    #[test]
    fn a_cut_copper_slab_pair_converts_both_ways() {
        // The jar carries reinforced_cut_copper_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:cut_copper_slab.
        assert_eq!(
            converted_block("minecraft:cut_copper_slab", true),
            Some("securitycraft:reinforced_cut_copper_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cut_copper_slab", false),
            Some("minecraft:cut_copper_slab")
        );
    }

    #[test]
    fn converting_a_cut_copper_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's cut copper
        // slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the crystal quartz, crimson, cobblestone
        // and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cut_copper_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cut_copper_slab"
            ),
            "securitycraft:reinforced_cut_copper_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_copper_slab[type=double,waterlogged=false]",
                "minecraft:cut_copper_slab"
            ),
            "minecraft:cut_copper_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_copper_slab",
                "minecraft:cut_copper_slab"
            ),
            "minecraft:cut_copper_slab"
        );
    }

    #[test]
    fn a_cut_red_sandstone_slab_pair_converts_both_ways() {
        // The jar carries reinforced_cut_red_sandstone_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:cut_red_sandstone_slab.
        assert_eq!(
            converted_block("minecraft:cut_red_sandstone_slab", true),
            Some("securitycraft:reinforced_cut_red_sandstone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cut_red_sandstone_slab", false),
            Some("minecraft:cut_red_sandstone_slab")
        );
    }

    #[test]
    fn converting_a_cut_red_sandstone_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's cut red
        // sandstone slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the cut copper and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cut_red_sandstone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cut_red_sandstone_slab"
            ),
            "securitycraft:reinforced_cut_red_sandstone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_red_sandstone_slab[type=double,waterlogged=false]",
                "minecraft:cut_red_sandstone_slab"
            ),
            "minecraft:cut_red_sandstone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_red_sandstone_slab",
                "minecraft:cut_red_sandstone_slab"
            ),
            "minecraft:cut_red_sandstone_slab"
        );
    }

    #[test]
    fn a_cut_sandstone_slab_pair_converts_both_ways() {
        // The jar carries reinforced_cut_sandstone_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:cut_sandstone_slab.
        assert_eq!(
            converted_block("minecraft:cut_sandstone_slab", true),
            Some("securitycraft:reinforced_cut_sandstone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cut_sandstone_slab", false),
            Some("minecraft:cut_sandstone_slab")
        );
    }

    #[test]
    fn converting_a_cut_sandstone_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's cut sandstone
        // slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the cut red sandstone and earlier slab
        // pairs do.
        assert_eq!(
            converted_state(
                "minecraft:cut_sandstone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_cut_sandstone_slab"
            ),
            "securitycraft:reinforced_cut_sandstone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_sandstone_slab[type=double,waterlogged=false]",
                "minecraft:cut_sandstone_slab"
            ),
            "minecraft:cut_sandstone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_sandstone_slab",
                "minecraft:cut_sandstone_slab"
            ),
            "minecraft:cut_sandstone_slab"
        );
    }

    #[test]
    fn a_dark_oak_slab_pair_converts_both_ways() {
        // The jar carries reinforced_dark_oak_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:dark_oak_slab.
        assert_eq!(
            converted_block("minecraft:dark_oak_slab", true),
            Some("securitycraft:reinforced_dark_oak_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_dark_oak_slab", false),
            Some("minecraft:dark_oak_slab")
        );
    }

    #[test]
    fn converting_a_dark_oak_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's dark oak slab
        // template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the cut sandstone and earlier slab
        // pairs do.
        assert_eq!(
            converted_state(
                "minecraft:dark_oak_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_dark_oak_slab"
            ),
            "securitycraft:reinforced_dark_oak_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_oak_slab[type=double,waterlogged=false]",
                "minecraft:dark_oak_slab"
            ),
            "minecraft:dark_oak_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_oak_slab",
                "minecraft:dark_oak_slab"
            ),
            "minecraft:dark_oak_slab"
        );
    }

    #[test]
    fn a_dark_prismarine_slab_pair_converts_both_ways() {
        // The jar carries reinforced_dark_prismarine_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:dark_prismarine_slab.
        assert_eq!(
            converted_block("minecraft:dark_prismarine_slab", true),
            Some("securitycraft:reinforced_dark_prismarine_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_dark_prismarine_slab", false),
            Some("minecraft:dark_prismarine_slab")
        );
    }

    #[test]
    fn converting_a_dark_prismarine_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's dark
        // prismarine slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the dark oak and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:dark_prismarine_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_dark_prismarine_slab"
            ),
            "securitycraft:reinforced_dark_prismarine_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_prismarine_slab[type=double,waterlogged=false]",
                "minecraft:dark_prismarine_slab"
            ),
            "minecraft:dark_prismarine_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_prismarine_slab",
                "minecraft:dark_prismarine_slab"
            ),
            "minecraft:dark_prismarine_slab"
        );
    }

    #[test]
    fn a_deepslate_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_deepslate_brick_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:deepslate_brick_slab.
        assert_eq!(
            converted_block("minecraft:deepslate_brick_slab", true),
            Some("securitycraft:reinforced_deepslate_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_brick_slab", false),
            Some("minecraft:deepslate_brick_slab")
        );
    }

    #[test]
    fn converting_a_deepslate_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's deepslate
        // brick slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the dark prismarine and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:deepslate_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_deepslate_brick_slab"
            ),
            "securitycraft:reinforced_deepslate_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_brick_slab[type=double,waterlogged=false]",
                "minecraft:deepslate_brick_slab"
            ),
            "minecraft:deepslate_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_brick_slab",
                "minecraft:deepslate_brick_slab"
            ),
            "minecraft:deepslate_brick_slab"
        );
    }

    #[test]
    fn a_deepslate_tile_slab_pair_converts_both_ways() {
        // The jar carries reinforced_deepslate_tile_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:deepslate_tile_slab.
        assert_eq!(
            converted_block("minecraft:deepslate_tile_slab", true),
            Some("securitycraft:reinforced_deepslate_tile_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_tile_slab", false),
            Some("minecraft:deepslate_tile_slab")
        );
    }

    #[test]
    fn converting_a_deepslate_tile_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's deepslate
        // tile slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the deepslate brick and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:deepslate_tile_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_deepslate_tile_slab"
            ),
            "securitycraft:reinforced_deepslate_tile_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_tile_slab[type=double,waterlogged=false]",
                "minecraft:deepslate_tile_slab"
            ),
            "minecraft:deepslate_tile_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_tile_slab",
                "minecraft:deepslate_tile_slab"
            ),
            "minecraft:deepslate_tile_slab"
        );
    }

    #[test]
    fn a_diorite_slab_pair_converts_both_ways() {
        // The jar carries reinforced_diorite_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:diorite_slab.
        assert_eq!(
            converted_block("minecraft:diorite_slab", true),
            Some("securitycraft:reinforced_diorite_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_diorite_slab", false),
            Some("minecraft:diorite_slab")
        );
    }

    #[test]
    fn converting_a_diorite_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's diorite slab
        // template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the deepslate tile and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:diorite_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_diorite_slab"
            ),
            "securitycraft:reinforced_diorite_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_diorite_slab[type=double,waterlogged=false]",
                "minecraft:diorite_slab"
            ),
            "minecraft:diorite_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_diorite_slab",
                "minecraft:diorite_slab"
            ),
            "minecraft:diorite_slab"
        );
    }

    #[test]
    fn an_end_stone_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_end_stone_brick_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:end_stone_brick_slab.
        assert_eq!(
            converted_block("minecraft:end_stone_brick_slab", true),
            Some("securitycraft:reinforced_end_stone_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_end_stone_brick_slab", false),
            Some("minecraft:end_stone_brick_slab")
        );
    }

    #[test]
    fn converting_an_end_stone_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's end stone brick
        // slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the diorite and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:end_stone_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_end_stone_brick_slab"
            ),
            "securitycraft:reinforced_end_stone_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_end_stone_brick_slab[type=double,waterlogged=false]",
                "minecraft:end_stone_brick_slab"
            ),
            "minecraft:end_stone_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_end_stone_brick_slab",
                "minecraft:end_stone_brick_slab"
            ),
            "minecraft:end_stone_brick_slab"
        );
    }

    #[test]
    fn an_exposed_cut_copper_slab_pair_converts_both_ways() {
        // The jar carries reinforced_exposed_cut_copper_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:exposed_cut_copper_slab.
        assert_eq!(
            converted_block("minecraft:exposed_cut_copper_slab", true),
            Some("securitycraft:reinforced_exposed_cut_copper_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_exposed_cut_copper_slab", false),
            Some("minecraft:exposed_cut_copper_slab")
        );
    }

    #[test]
    fn converting_an_exposed_cut_copper_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's exposed cut
        // copper slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the end stone brick and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:exposed_cut_copper_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_exposed_cut_copper_slab"
            ),
            "securitycraft:reinforced_exposed_cut_copper_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_exposed_cut_copper_slab[type=double,waterlogged=false]",
                "minecraft:exposed_cut_copper_slab"
            ),
            "minecraft:exposed_cut_copper_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_exposed_cut_copper_slab",
                "minecraft:exposed_cut_copper_slab"
            ),
            "minecraft:exposed_cut_copper_slab"
        );
    }

    #[test]
    fn a_granite_slab_pair_converts_both_ways() {
        // The jar carries reinforced_granite_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:granite_slab.
        assert_eq!(
            converted_block("minecraft:granite_slab", true),
            Some("securitycraft:reinforced_granite_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_granite_slab", false),
            Some("minecraft:granite_slab")
        );
    }

    #[test]
    fn converting_a_granite_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's granite slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the exposed cut copper and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:granite_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_granite_slab"
            ),
            "securitycraft:reinforced_granite_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_granite_slab[type=double,waterlogged=false]",
                "minecraft:granite_slab"
            ),
            "minecraft:granite_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_granite_slab",
                "minecraft:granite_slab"
            ),
            "minecraft:granite_slab"
        );
    }

    #[test]
    fn a_jungle_slab_pair_converts_both_ways() {
        // The jar carries reinforced_jungle_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:jungle_slab.
        assert_eq!(
            converted_block("minecraft:jungle_slab", true),
            Some("securitycraft:reinforced_jungle_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_jungle_slab", false),
            Some("minecraft:jungle_slab")
        );
    }

    #[test]
    fn converting_a_jungle_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's jungle slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the granite and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:jungle_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_jungle_slab"
            ),
            "securitycraft:reinforced_jungle_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_jungle_slab[type=double,waterlogged=false]",
                "minecraft:jungle_slab"
            ),
            "minecraft:jungle_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_jungle_slab",
                "minecraft:jungle_slab"
            ),
            "minecraft:jungle_slab"
        );
    }

    #[test]
    fn a_mangrove_slab_pair_converts_both_ways() {
        // The jar carries reinforced_mangrove_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:mangrove_slab.
        assert_eq!(
            converted_block("minecraft:mangrove_slab", true),
            Some("securitycraft:reinforced_mangrove_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mangrove_slab", false),
            Some("minecraft:mangrove_slab")
        );
    }

    #[test]
    fn converting_a_mangrove_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's mangrove slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the jungle and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:mangrove_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_mangrove_slab"
            ),
            "securitycraft:reinforced_mangrove_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mangrove_slab[type=double,waterlogged=false]",
                "minecraft:mangrove_slab"
            ),
            "minecraft:mangrove_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mangrove_slab",
                "minecraft:mangrove_slab"
            ),
            "minecraft:mangrove_slab"
        );
    }

    #[test]
    fn a_mossy_cobblestone_slab_pair_converts_both_ways() {
        // The jar carries reinforced_mossy_cobblestone_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:mossy_cobblestone_slab.
        assert_eq!(
            converted_block("minecraft:mossy_cobblestone_slab", true),
            Some("securitycraft:reinforced_mossy_cobblestone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_cobblestone_slab", false),
            Some("minecraft:mossy_cobblestone_slab")
        );
    }

    #[test]
    fn converting_a_mossy_cobblestone_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's mossy cobblestone slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the mangrove and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:mossy_cobblestone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_mossy_cobblestone_slab"
            ),
            "securitycraft:reinforced_mossy_cobblestone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_cobblestone_slab[type=double,waterlogged=false]",
                "minecraft:mossy_cobblestone_slab"
            ),
            "minecraft:mossy_cobblestone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_cobblestone_slab",
                "minecraft:mossy_cobblestone_slab"
            ),
            "minecraft:mossy_cobblestone_slab"
        );
    }

    #[test]
    fn a_mossy_stone_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_mossy_stone_brick_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:mossy_stone_brick_slab.
        assert_eq!(
            converted_block("minecraft:mossy_stone_brick_slab", true),
            Some("securitycraft:reinforced_mossy_stone_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_stone_brick_slab", false),
            Some("minecraft:mossy_stone_brick_slab")
        );
    }

    #[test]
    fn converting_a_mossy_stone_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's mossy stone brick slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the mossy cobblestone and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:mossy_stone_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_mossy_stone_brick_slab"
            ),
            "securitycraft:reinforced_mossy_stone_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_stone_brick_slab[type=double,waterlogged=false]",
                "minecraft:mossy_stone_brick_slab"
            ),
            "minecraft:mossy_stone_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_stone_brick_slab",
                "minecraft:mossy_stone_brick_slab"
            ),
            "minecraft:mossy_stone_brick_slab"
        );
    }

    #[test]
    fn a_mud_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_mud_brick_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:mud_brick_slab.
        assert_eq!(
            converted_block("minecraft:mud_brick_slab", true),
            Some("securitycraft:reinforced_mud_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mud_brick_slab", false),
            Some("minecraft:mud_brick_slab")
        );
    }

    #[test]
    fn converting_a_mud_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's mud brick slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the mossy stone brick and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:mud_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_mud_brick_slab"
            ),
            "securitycraft:reinforced_mud_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mud_brick_slab[type=double,waterlogged=false]",
                "minecraft:mud_brick_slab"
            ),
            "minecraft:mud_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mud_brick_slab",
                "minecraft:mud_brick_slab"
            ),
            "minecraft:mud_brick_slab"
        );
    }

    #[test]
    fn a_nether_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_nether_brick_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:nether_brick_slab.
        assert_eq!(
            converted_block("minecraft:nether_brick_slab", true),
            Some("securitycraft:reinforced_nether_brick_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_nether_brick_slab", false),
            Some("minecraft:nether_brick_slab")
        );
    }

    #[test]
    fn converting_a_nether_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's nether brick slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the mud brick and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:nether_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_nether_brick_slab"
            ),
            "securitycraft:reinforced_nether_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_nether_brick_slab[type=double,waterlogged=false]",
                "minecraft:nether_brick_slab"
            ),
            "minecraft:nether_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_nether_brick_slab",
                "minecraft:nether_brick_slab"
            ),
            "minecraft:nether_brick_slab"
        );
    }

    #[test]
    fn a_normal_stone_slab_pair_converts_both_ways() {
        // The jar carries reinforced_normal_stone_slab (blockstate, slab/slab-top
        // models, item model and loot), so IReinforcedBlock pairs it with the
        // vanilla minecraft:stone_slab.
        assert_eq!(
            converted_block("minecraft:stone_slab", true),
            Some("securitycraft:reinforced_normal_stone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_normal_stone_slab", false),
            Some("minecraft:stone_slab")
        );
    }

    #[test]
    fn converting_a_normal_stone_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's stone slab
        // template declares the same two properties (type bottom/double/top,
        // waterlogged false/true, six states), so convertTo* copies both, as
        // the mud brick and earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:stone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_normal_stone_slab"
            ),
            "securitycraft:reinforced_normal_stone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_normal_stone_slab[type=double,waterlogged=false]",
                "minecraft:stone_slab"
            ),
            "minecraft:stone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_normal_stone_slab",
                "minecraft:stone_slab"
            ),
            "minecraft:stone_slab"
        );
    }

    #[test]
    fn an_oxidized_cut_copper_slab_pair_converts_both_ways() {
        // The jar carries reinforced_oxidized_cut_copper_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:oxidized_cut_copper_slab.
        assert_eq!(
            converted_block("minecraft:oxidized_cut_copper_slab", true),
            Some("securitycraft:reinforced_oxidized_cut_copper_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oxidized_cut_copper_slab", false),
            Some("minecraft:oxidized_cut_copper_slab")
        );
    }

    #[test]
    fn converting_an_oxidized_cut_copper_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's oxidized cut
        // copper slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:oxidized_cut_copper_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_oxidized_cut_copper_slab"
            ),
            "securitycraft:reinforced_oxidized_cut_copper_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oxidized_cut_copper_slab[type=double,waterlogged=false]",
                "minecraft:oxidized_cut_copper_slab"
            ),
            "minecraft:oxidized_cut_copper_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oxidized_cut_copper_slab",
                "minecraft:oxidized_cut_copper_slab"
            ),
            "minecraft:oxidized_cut_copper_slab"
        );
    }

    #[test]
    fn a_polished_andesite_slab_pair_converts_both_ways() {
        // The jar carries reinforced_polished_andesite_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:polished_andesite_slab.
        assert_eq!(
            converted_block("minecraft:polished_andesite_slab", true),
            Some("securitycraft:reinforced_polished_andesite_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_andesite_slab", false),
            Some("minecraft:polished_andesite_slab")
        );
    }

    #[test]
    fn converting_a_polished_andesite_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's polished
        // andesite slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:polished_andesite_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_andesite_slab"
            ),
            "securitycraft:reinforced_polished_andesite_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_andesite_slab[type=double,waterlogged=false]",
                "minecraft:polished_andesite_slab"
            ),
            "minecraft:polished_andesite_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_andesite_slab",
                "minecraft:polished_andesite_slab"
            ),
            "minecraft:polished_andesite_slab"
        );
    }

    #[test]
    fn a_polished_blackstone_slab_pair_converts_both_ways() {
        // The jar carries reinforced_polished_blackstone_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:polished_blackstone_slab.
        assert_eq!(
            converted_block("minecraft:polished_blackstone_slab", true),
            Some("securitycraft:reinforced_polished_blackstone_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_blackstone_slab", false),
            Some("minecraft:polished_blackstone_slab")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's polished
        // blackstone slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_blackstone_slab"
            ),
            "securitycraft:reinforced_polished_blackstone_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_slab[type=double,waterlogged=false]",
                "minecraft:polished_blackstone_slab"
            ),
            "minecraft:polished_blackstone_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_slab",
                "minecraft:polished_blackstone_slab"
            ),
            "minecraft:polished_blackstone_slab"
        );
    }

    #[test]
    fn a_polished_blackstone_brick_slab_pair_converts_both_ways() {
        // The jar carries reinforced_polished_blackstone_brick_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:polished_blackstone_brick_slab.
        assert_eq!(
            converted_block("minecraft:polished_blackstone_brick_slab", true),
            Some("securitycraft:reinforced_polished_blackstone_brick_slab")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_polished_blackstone_brick_slab",
                false
            ),
            Some("minecraft:polished_blackstone_brick_slab")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_brick_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's polished
        // blackstone brick slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_brick_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_blackstone_brick_slab"
            ),
            "securitycraft:reinforced_polished_blackstone_brick_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_brick_slab[type=double,waterlogged=false]",
                "minecraft:polished_blackstone_brick_slab"
            ),
            "minecraft:polished_blackstone_brick_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_brick_slab",
                "minecraft:polished_blackstone_brick_slab"
            ),
            "minecraft:polished_blackstone_brick_slab"
        );
    }

    #[test]
    fn a_polished_deepslate_slab_pair_converts_both_ways() {
        // The jar carries reinforced_polished_deepslate_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:polished_deepslate_slab.
        assert_eq!(
            converted_block("minecraft:polished_deepslate_slab", true),
            Some("securitycraft:reinforced_polished_deepslate_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_deepslate_slab", false),
            Some("minecraft:polished_deepslate_slab")
        );
    }

    #[test]
    fn converting_a_polished_deepslate_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's polished
        // deepslate slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:polished_deepslate_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_deepslate_slab"
            ),
            "securitycraft:reinforced_polished_deepslate_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_deepslate_slab[type=double,waterlogged=false]",
                "minecraft:polished_deepslate_slab"
            ),
            "minecraft:polished_deepslate_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_deepslate_slab",
                "minecraft:polished_deepslate_slab"
            ),
            "minecraft:polished_deepslate_slab"
        );
    }

    #[test]
    fn a_polished_diorite_slab_pair_converts_both_ways() {
        // The jar carries reinforced_polished_diorite_slab (blockstate,
        // slab/slab-top models, item model and loot), so IReinforcedBlock pairs
        // it with the vanilla minecraft:polished_diorite_slab.
        assert_eq!(
            converted_block("minecraft:polished_diorite_slab", true),
            Some("securitycraft:reinforced_polished_diorite_slab")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_diorite_slab", false),
            Some("minecraft:polished_diorite_slab")
        );
    }

    #[test]
    fn converting_a_polished_diorite_slab_copies_type_and_waterlogged() {
        // The reinforced slab hangs off the carried reinforced slab parents,
        // and the artefact's ReinforcedSlabBlock declares TYPE and WATERLOGGED
        // (its class implements SimpleWaterloggedBlock); 26.3's polished
        // diorite slab template declares the same two properties (type
        // bottom/double/top, waterlogged false/true, six states), so
        // convertTo* copies both, as the earlier slab pairs do.
        assert_eq!(
            converted_state(
                "minecraft:polished_diorite_slab[type=top,waterlogged=true]",
                "securitycraft:reinforced_polished_diorite_slab"
            ),
            "securitycraft:reinforced_polished_diorite_slab[type=top,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_diorite_slab[type=double,waterlogged=false]",
                "minecraft:polished_diorite_slab"
            ),
            "minecraft:polished_diorite_slab[type=double,waterlogged=false]"
        );
        // A source with no properties leaves the target at its default state.
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_diorite_slab",
                "minecraft:polished_diorite_slab"
            ),
            "minecraft:polished_diorite_slab"
        );
    }

    #[test]
    fn a_bamboo_mosaic_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:bamboo_mosaic_stairs", true),
            Some("securitycraft:reinforced_bamboo_mosaic_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_bamboo_mosaic_stairs", false),
            Some("minecraft:bamboo_mosaic_stairs")
        );
    }

    #[test]
    fn converting_a_bamboo_mosaic_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:bamboo_mosaic_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_bamboo_mosaic_stairs"
            ),
            "securitycraft:reinforced_bamboo_mosaic_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_mosaic_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:bamboo_mosaic_stairs"
            ),
            "minecraft:bamboo_mosaic_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_bamboo_mosaic_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_bamboo_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:bamboo_stairs", true),
            Some("securitycraft:reinforced_bamboo_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_bamboo_stairs", false),
            Some("minecraft:bamboo_stairs")
        );
    }

    #[test]
    fn converting_a_bamboo_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:bamboo_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_bamboo_stairs"
            ),
            "securitycraft:reinforced_bamboo_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_bamboo_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:bamboo_stairs"
            ),
            "minecraft:bamboo_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_bamboo_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_birch_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:birch_stairs", true),
            Some("securitycraft:reinforced_birch_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_birch_stairs", false),
            Some("minecraft:birch_stairs")
        );
    }

    #[test]
    fn converting_a_birch_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:birch_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_birch_stairs"
            ),
            "securitycraft:reinforced_birch_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_birch_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:birch_stairs"
            ),
            "minecraft:birch_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_birch_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_blackstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:blackstone_stairs", true),
            Some("securitycraft:reinforced_blackstone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_blackstone_stairs", false),
            Some("minecraft:blackstone_stairs")
        );
    }

    #[test]
    fn converting_a_blackstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:blackstone_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_blackstone_stairs"
            ),
            "securitycraft:reinforced_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_blackstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:blackstone_stairs"
            ),
            "minecraft:blackstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_blackstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:brick_stairs", true),
            Some("securitycraft:reinforced_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_brick_stairs", false),
            Some("minecraft:brick_stairs")
        );
    }

    #[test]
    fn converting_a_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:brick_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_brick_stairs"
            ),
            "securitycraft:reinforced_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:brick_stairs"
            ),
            "minecraft:brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_cherry_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:cherry_stairs", true),
            Some("securitycraft:reinforced_cherry_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cherry_stairs", false),
            Some("minecraft:cherry_stairs")
        );
    }

    #[test]
    fn converting_a_cherry_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:cherry_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_cherry_stairs"
            ),
            "securitycraft:reinforced_cherry_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cherry_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:cherry_stairs"
            ),
            "minecraft:cherry_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_cherry_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_cobbled_deepslate_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:cobbled_deepslate_stairs", true),
            Some("securitycraft:reinforced_cobbled_deepslate_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobbled_deepslate_stairs", false),
            Some("minecraft:cobbled_deepslate_stairs")
        );
    }

    #[test]
    fn converting_a_cobbled_deepslate_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:cobbled_deepslate_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_cobbled_deepslate_stairs"
            ),
            "securitycraft:reinforced_cobbled_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobbled_deepslate_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:cobbled_deepslate_stairs"
            ),
            "minecraft:cobbled_deepslate_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_cobbled_deepslate_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_cobblestone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:cobblestone_stairs", true),
            Some("securitycraft:reinforced_cobblestone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cobblestone_stairs", false),
            Some("minecraft:cobblestone_stairs")
        );
    }

    #[test]
    fn converting_a_cobblestone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:cobblestone_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_cobblestone_stairs"
            ),
            "securitycraft:reinforced_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cobblestone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:cobblestone_stairs"
            ),
            "minecraft:cobblestone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_cobblestone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_crimson_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:crimson_stairs", true),
            Some("securitycraft:reinforced_crimson_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_crimson_stairs", false),
            Some("minecraft:crimson_stairs")
        );
    }

    #[test]
    fn converting_a_crimson_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:crimson_stairs declares the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_crimson_stairs"
            ),
            "securitycraft:reinforced_crimson_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crimson_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:crimson_stairs"
            ),
            "minecraft:crimson_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_crimson_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_crystal_quartz_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("securitycraft:crystal_quartz_stairs", true),
            Some("securitycraft:reinforced_crystal_quartz_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_crystal_quartz_stairs", false),
            Some("securitycraft:crystal_quartz_stairs")
        );
    }

    #[test]
    fn converting_a_crystal_quartz_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and the
        // minecraft:quartz_stairs template both carried blocks declare
        // carries the same four (80 states).
        assert_eq!(
            converted_state(
                "securitycraft:crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_crystal_quartz_stairs"
            ),
            "securitycraft:reinforced_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_crystal_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "securitycraft:crystal_quartz_stairs"
            ),
            "securitycraft:crystal_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_crystal_quartz_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_cut_copper_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:cut_copper_stairs", true),
            Some("securitycraft:reinforced_cut_copper_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_cut_copper_stairs", false),
            Some("minecraft:cut_copper_stairs")
        );
    }

    #[test]
    fn converting_a_cut_copper_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:cut_copper_stairs schema carries the same four
        // (80 states; oxidation/wax are separate block ids, not properties).
        assert_eq!(
            converted_state(
                "minecraft:cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_cut_copper_stairs"
            ),
            "securitycraft:reinforced_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:cut_copper_stairs"
            ),
            "minecraft:cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_cut_copper_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_dark_oak_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:dark_oak_stairs", true),
            Some("securitycraft:reinforced_dark_oak_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_dark_oak_stairs", false),
            Some("minecraft:dark_oak_stairs")
        );
    }

    #[test]
    fn converting_a_dark_oak_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:dark_oak_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_dark_oak_stairs"
            ),
            "securitycraft:reinforced_dark_oak_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_oak_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:dark_oak_stairs"
            ),
            "minecraft:dark_oak_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_dark_oak_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_dark_prismarine_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:dark_prismarine_stairs", true),
            Some("securitycraft:reinforced_dark_prismarine_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_dark_prismarine_stairs", false),
            Some("minecraft:dark_prismarine_stairs")
        );
    }

    #[test]
    fn converting_a_dark_prismarine_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:dark_prismarine_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_dark_prismarine_stairs"
            ),
            "securitycraft:reinforced_dark_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_dark_prismarine_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:dark_prismarine_stairs"
            ),
            "minecraft:dark_prismarine_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_dark_prismarine_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_deepslate_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:deepslate_brick_stairs", true),
            Some("securitycraft:reinforced_deepslate_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_brick_stairs", false),
            Some("minecraft:deepslate_brick_stairs")
        );
    }

    #[test]
    fn converting_a_deepslate_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:deepslate_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_deepslate_brick_stairs"
            ),
            "securitycraft:reinforced_deepslate_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:deepslate_brick_stairs"
            ),
            "minecraft:deepslate_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_deepslate_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_deepslate_tile_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:deepslate_tile_stairs", true),
            Some("securitycraft:reinforced_deepslate_tile_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_deepslate_tile_stairs", false),
            Some("minecraft:deepslate_tile_stairs")
        );
    }

    #[test]
    fn converting_a_deepslate_tile_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:deepslate_tile_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_deepslate_tile_stairs"
            ),
            "securitycraft:reinforced_deepslate_tile_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_deepslate_tile_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:deepslate_tile_stairs"
            ),
            "minecraft:deepslate_tile_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_deepslate_tile_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_diorite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:diorite_stairs", true),
            Some("securitycraft:reinforced_diorite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_diorite_stairs", false),
            Some("minecraft:diorite_stairs")
        );
    }

    #[test]
    fn converting_a_diorite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:diorite_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_diorite_stairs"
            ),
            "securitycraft:reinforced_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_diorite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:diorite_stairs"
            ),
            "minecraft:diorite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_diorite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_end_stone_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:end_stone_brick_stairs", true),
            Some("securitycraft:reinforced_end_stone_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_end_stone_brick_stairs", false),
            Some("minecraft:end_stone_brick_stairs")
        );
    }

    #[test]
    fn converting_an_end_stone_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:end_stone_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_end_stone_brick_stairs"
            ),
            "securitycraft:reinforced_end_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_end_stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:end_stone_brick_stairs"
            ),
            "minecraft:end_stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_end_stone_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_exposed_cut_copper_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:exposed_cut_copper_stairs", true),
            Some("securitycraft:reinforced_exposed_cut_copper_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_exposed_cut_copper_stairs", false),
            Some("minecraft:exposed_cut_copper_stairs")
        );
    }

    #[test]
    fn converting_an_exposed_cut_copper_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:exposed_cut_copper_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_exposed_cut_copper_stairs"
            ),
            "securitycraft:reinforced_exposed_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_exposed_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:exposed_cut_copper_stairs"
            ),
            "minecraft:exposed_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_exposed_cut_copper_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_granite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:granite_stairs", true),
            Some("securitycraft:reinforced_granite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_granite_stairs", false),
            Some("minecraft:granite_stairs")
        );
    }

    #[test]
    fn converting_a_granite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:granite_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_granite_stairs"
            ),
            "securitycraft:reinforced_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_granite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:granite_stairs"
            ),
            "minecraft:granite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_granite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_jungle_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:jungle_stairs", true),
            Some("securitycraft:reinforced_jungle_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_jungle_stairs", false),
            Some("minecraft:jungle_stairs")
        );
    }

    #[test]
    fn converting_a_jungle_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:jungle_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_jungle_stairs"
            ),
            "securitycraft:reinforced_jungle_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_jungle_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:jungle_stairs"
            ),
            "minecraft:jungle_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_jungle_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_mangrove_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:mangrove_stairs", true),
            Some("securitycraft:reinforced_mangrove_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mangrove_stairs", false),
            Some("minecraft:mangrove_stairs")
        );
    }

    #[test]
    fn converting_a_mangrove_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:mangrove_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_mangrove_stairs"
            ),
            "securitycraft:reinforced_mangrove_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mangrove_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:mangrove_stairs"
            ),
            "minecraft:mangrove_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_mangrove_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_mossy_cobblestone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:mossy_cobblestone_stairs", true),
            Some("securitycraft:reinforced_mossy_cobblestone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_cobblestone_stairs", false),
            Some("minecraft:mossy_cobblestone_stairs")
        );
    }

    #[test]
    fn converting_a_mossy_cobblestone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:mossy_cobblestone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_mossy_cobblestone_stairs"
            ),
            "securitycraft:reinforced_mossy_cobblestone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_cobblestone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:mossy_cobblestone_stairs"
            ),
            "minecraft:mossy_cobblestone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_mossy_cobblestone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_mossy_stone_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:mossy_stone_brick_stairs", true),
            Some("securitycraft:reinforced_mossy_stone_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mossy_stone_brick_stairs", false),
            Some("minecraft:mossy_stone_brick_stairs")
        );
    }

    #[test]
    fn converting_a_mossy_stone_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:mossy_stone_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_mossy_stone_brick_stairs"
            ),
            "securitycraft:reinforced_mossy_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mossy_stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:mossy_stone_brick_stairs"
            ),
            "minecraft:mossy_stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_mossy_stone_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_mud_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:mud_brick_stairs", true),
            Some("securitycraft:reinforced_mud_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_mud_brick_stairs", false),
            Some("minecraft:mud_brick_stairs")
        );
    }

    #[test]
    fn converting_a_mud_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:mud_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_mud_brick_stairs"
            ),
            "securitycraft:reinforced_mud_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_mud_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:mud_brick_stairs"
            ),
            "minecraft:mud_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_mud_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_nether_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:nether_brick_stairs", true),
            Some("securitycraft:reinforced_nether_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_nether_brick_stairs", false),
            Some("minecraft:nether_brick_stairs")
        );
    }

    #[test]
    fn converting_a_nether_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:nether_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_nether_brick_stairs"
            ),
            "securitycraft:reinforced_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_nether_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:nether_brick_stairs"
            ),
            "minecraft:nether_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_nether_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn an_oxidized_cut_copper_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:oxidized_cut_copper_stairs", true),
            Some("securitycraft:reinforced_oxidized_cut_copper_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_oxidized_cut_copper_stairs", false),
            Some("minecraft:oxidized_cut_copper_stairs")
        );
    }

    #[test]
    fn converting_an_oxidized_cut_copper_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:oxidized_cut_copper_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_oxidized_cut_copper_stairs"
            ),
            "securitycraft:reinforced_oxidized_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_oxidized_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:oxidized_cut_copper_stairs"
            ),
            "minecraft:oxidized_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_oxidized_cut_copper_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_andesite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_andesite_stairs", true),
            Some("securitycraft:reinforced_polished_andesite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_andesite_stairs", false),
            Some("minecraft:polished_andesite_stairs")
        );
    }

    #[test]
    fn converting_a_polished_andesite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_andesite_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_andesite_stairs"
            ),
            "securitycraft:reinforced_polished_andesite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_andesite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_andesite_stairs"
            ),
            "minecraft:polished_andesite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_andesite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_blackstone_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_blackstone_brick_stairs", true),
            Some("securitycraft:reinforced_polished_blackstone_brick_stairs")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_polished_blackstone_brick_stairs",
                false
            ),
            Some("minecraft:polished_blackstone_brick_stairs")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_blackstone_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_blackstone_brick_stairs"
            ),
            "securitycraft:reinforced_polished_blackstone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_blackstone_brick_stairs"
            ),
            "minecraft:polished_blackstone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_blackstone_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_blackstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_blackstone_stairs", true),
            Some("securitycraft:reinforced_polished_blackstone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_blackstone_stairs", false),
            Some("minecraft:polished_blackstone_stairs")
        );
    }

    #[test]
    fn converting_a_polished_blackstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_blackstone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_blackstone_stairs"
            ),
            "securitycraft:reinforced_polished_blackstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_blackstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_blackstone_stairs"
            ),
            "minecraft:polished_blackstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_blackstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_deepslate_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_deepslate_stairs", true),
            Some("securitycraft:reinforced_polished_deepslate_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_deepslate_stairs", false),
            Some("minecraft:polished_deepslate_stairs")
        );
    }

    #[test]
    fn converting_a_polished_deepslate_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_deepslate_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_deepslate_stairs"
            ),
            "securitycraft:reinforced_polished_deepslate_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_deepslate_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_deepslate_stairs"
            ),
            "minecraft:polished_deepslate_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_deepslate_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_diorite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_diorite_stairs", true),
            Some("securitycraft:reinforced_polished_diorite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_diorite_stairs", false),
            Some("minecraft:polished_diorite_stairs")
        );
    }

    #[test]
    fn converting_a_polished_diorite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_diorite_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_diorite_stairs"
            ),
            "securitycraft:reinforced_polished_diorite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_diorite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_diorite_stairs"
            ),
            "minecraft:polished_diorite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_diorite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_polished_granite_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:polished_granite_stairs", true),
            Some("securitycraft:reinforced_polished_granite_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_polished_granite_stairs", false),
            Some("minecraft:polished_granite_stairs")
        );
    }

    #[test]
    fn converting_a_polished_granite_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:polished_granite_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_polished_granite_stairs"
            ),
            "securitycraft:reinforced_polished_granite_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_polished_granite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:polished_granite_stairs"
            ),
            "minecraft:polished_granite_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_polished_granite_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_prismarine_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:prismarine_brick_stairs", true),
            Some("securitycraft:reinforced_prismarine_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_prismarine_brick_stairs", false),
            Some("minecraft:prismarine_brick_stairs")
        );
    }

    #[test]
    fn converting_a_prismarine_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:prismarine_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_prismarine_brick_stairs"
            ),
            "securitycraft:reinforced_prismarine_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_prismarine_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:prismarine_brick_stairs"
            ),
            "minecraft:prismarine_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_prismarine_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_prismarine_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:prismarine_stairs", true),
            Some("securitycraft:reinforced_prismarine_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_prismarine_stairs", false),
            Some("minecraft:prismarine_stairs")
        );
    }

    #[test]
    fn converting_a_prismarine_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:prismarine_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_prismarine_stairs"
            ),
            "securitycraft:reinforced_prismarine_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_prismarine_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:prismarine_stairs"
            ),
            "minecraft:prismarine_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_prismarine_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_purpur_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:purpur_stairs", true),
            Some("securitycraft:reinforced_purpur_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_purpur_stairs", false),
            Some("minecraft:purpur_stairs")
        );
    }

    #[test]
    fn converting_a_purpur_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:purpur_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_purpur_stairs"
            ),
            "securitycraft:reinforced_purpur_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_purpur_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:purpur_stairs"
            ),
            "minecraft:purpur_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_purpur_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_quartz_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:quartz_stairs", true),
            Some("securitycraft:reinforced_quartz_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_quartz_stairs", false),
            Some("minecraft:quartz_stairs")
        );
    }

    #[test]
    fn converting_a_quartz_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:quartz_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_quartz_stairs"
            ),
            "securitycraft:reinforced_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:quartz_stairs"
            ),
            "minecraft:quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_quartz_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_red_nether_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:red_nether_brick_stairs", true),
            Some("securitycraft:reinforced_red_nether_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_red_nether_brick_stairs", false),
            Some("minecraft:red_nether_brick_stairs")
        );
    }

    #[test]
    fn converting_a_red_nether_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:red_nether_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_red_nether_brick_stairs"
            ),
            "securitycraft:reinforced_red_nether_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_nether_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:red_nether_brick_stairs"
            ),
            "minecraft:red_nether_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_red_nether_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_red_sandstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:red_sandstone_stairs", true),
            Some("securitycraft:reinforced_red_sandstone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_red_sandstone_stairs", false),
            Some("minecraft:red_sandstone_stairs")
        );
    }

    #[test]
    fn converting_a_red_sandstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:red_sandstone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_red_sandstone_stairs"
            ),
            "securitycraft:reinforced_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_red_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:red_sandstone_stairs"
            ),
            "minecraft:red_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_red_sandstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_sandstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:sandstone_stairs", true),
            Some("securitycraft:reinforced_sandstone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_sandstone_stairs", false),
            Some("minecraft:sandstone_stairs")
        );
    }

    #[test]
    fn converting_a_sandstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:sandstone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_sandstone_stairs"
            ),
            "securitycraft:reinforced_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:sandstone_stairs"
            ),
            "minecraft:sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_sandstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_smooth_crystal_quartz_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("securitycraft:smooth_crystal_quartz_stairs", true),
            Some("securitycraft:reinforced_smooth_crystal_quartz_stairs")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_smooth_crystal_quartz_stairs",
                false
            ),
            Some("securitycraft:smooth_crystal_quartz_stairs")
        );
    }

    #[test]
    fn converting_a_smooth_crystal_quartz_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and the
        // minecraft:quartz_stairs template schema carries the same four (80 states).
        // The counterpart is jar-own securitycraft:smooth_crystal_quartz_stairs
        // (no vanilla minecraft:smooth_crystal_quartz_stairs exists at 26.3).
        assert_eq!(
            converted_state(
                "securitycraft:smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_smooth_crystal_quartz_stairs"
            ),
            "securitycraft:reinforced_smooth_crystal_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_smooth_crystal_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "securitycraft:smooth_crystal_quartz_stairs"
            ),
            "securitycraft:smooth_crystal_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_smooth_crystal_quartz_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_smooth_quartz_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:smooth_quartz_stairs", true),
            Some("securitycraft:reinforced_smooth_quartz_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_smooth_quartz_stairs", false),
            Some("minecraft:smooth_quartz_stairs")
        );
    }

    #[test]
    fn converting_a_smooth_quartz_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:smooth_quartz_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_smooth_quartz_stairs"
            ),
            "securitycraft:reinforced_smooth_quartz_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_smooth_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:smooth_quartz_stairs"
            ),
            "minecraft:smooth_quartz_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_smooth_quartz_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_smooth_red_sandstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:smooth_red_sandstone_stairs", true),
            Some("securitycraft:reinforced_smooth_red_sandstone_stairs")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_smooth_red_sandstone_stairs",
                false
            ),
            Some("minecraft:smooth_red_sandstone_stairs")
        );
    }

    #[test]
    fn converting_a_smooth_red_sandstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:smooth_red_sandstone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_smooth_red_sandstone_stairs"
            ),
            "securitycraft:reinforced_smooth_red_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_smooth_red_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:smooth_red_sandstone_stairs"
            ),
            "minecraft:smooth_red_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_smooth_red_sandstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_smooth_sandstone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:smooth_sandstone_stairs", true),
            Some("securitycraft:reinforced_smooth_sandstone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_smooth_sandstone_stairs", false),
            Some("minecraft:smooth_sandstone_stairs")
        );
    }

    #[test]
    fn converting_a_smooth_sandstone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:smooth_sandstone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_smooth_sandstone_stairs"
            ),
            "securitycraft:reinforced_smooth_sandstone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_smooth_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:smooth_sandstone_stairs"
            ),
            "minecraft:smooth_sandstone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_smooth_sandstone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_spruce_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:spruce_stairs", true),
            Some("securitycraft:reinforced_spruce_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_spruce_stairs", false),
            Some("minecraft:spruce_stairs")
        );
    }

    #[test]
    fn converting_a_spruce_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:spruce_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_spruce_stairs"
            ),
            "securitycraft:reinforced_spruce_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_spruce_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:spruce_stairs"
            ),
            "minecraft:spruce_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_spruce_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_stone_brick_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:stone_brick_stairs", true),
            Some("securitycraft:reinforced_stone_brick_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_stone_brick_stairs", false),
            Some("minecraft:stone_brick_stairs")
        );
    }

    #[test]
    fn converting_a_stone_brick_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:stone_brick_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_stone_brick_stairs"
            ),
            "securitycraft:reinforced_stone_brick_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:stone_brick_stairs"
            ),
            "minecraft:stone_brick_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_stone_brick_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_stone_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:stone_stairs", true),
            Some("securitycraft:reinforced_stone_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_stone_stairs", false),
            Some("minecraft:stone_stairs")
        );
    }

    #[test]
    fn converting_a_stone_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:stone_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_stone_stairs"
            ),
            "securitycraft:reinforced_stone_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_stone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:stone_stairs"
            ),
            "minecraft:stone_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_stone_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_warped_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:warped_stairs", true),
            Some("securitycraft:reinforced_warped_stairs")
        );
        assert_eq!(
            converted_block("securitycraft:reinforced_warped_stairs", false),
            Some("minecraft:warped_stairs")
        );
    }

    #[test]
    fn converting_a_warped_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:warped_stairs schema carries the same four (80 states).
        assert_eq!(
            converted_state(
                "minecraft:warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_warped_stairs"
            ),
            "securitycraft:reinforced_warped_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_warped_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:warped_stairs"
            ),
            "minecraft:warped_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_warped_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_weathered_cut_copper_stairs_pair_converts_both_ways() {
        assert_eq!(
            converted_block("minecraft:weathered_cut_copper_stairs", true),
            Some("securitycraft:reinforced_weathered_cut_copper_stairs")
        );
        assert_eq!(
            converted_block(
                "securitycraft:reinforced_weathered_cut_copper_stairs",
                false
            ),
            Some("minecraft:weathered_cut_copper_stairs")
        );
    }

    #[test]
    fn converting_a_weathered_cut_copper_stairs_copies_all_four_properties() {
        // The artefact ReinforcedStairsBlock declares FACING, HALF, SHAPE
        // and its own WATERLOGGED (SimpleWaterloggedBlock), and 26.3's
        // minecraft:weathered_cut_copper_stairs schema carries the same four
        // (80 states).
        assert_eq!(
            converted_state(
                "minecraft:weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]",
                "securitycraft:reinforced_weathered_cut_copper_stairs"
            ),
            "securitycraft:reinforced_weathered_cut_copper_stairs[facing=east,half=top,shape=inner_left,waterlogged=true]"
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_weathered_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]",
                "minecraft:weathered_cut_copper_stairs"
            ),
            "minecraft:weathered_cut_copper_stairs[facing=south,half=bottom,shape=outer_right,waterlogged=false]"
        );
        assert_eq!(
            converted_properties("securitycraft:reinforced_weathered_cut_copper_stairs"),
            &["facing", "half", "shape", "waterlogged"][..]
        );
    }

    #[test]
    fn a_reinforced_tuff_bricks_cube_converts_to_its_vanilla_counterpart() {
        assert_eq!(
            converted_block("securitycraft:reinforced_tuff_bricks", false),
            Some("minecraft:tuff_bricks")
        );
        assert_eq!(
            converted_state(
                "securitycraft:reinforced_tuff_bricks",
                "minecraft:tuff_bricks"
            ),
            "minecraft:tuff_bricks"
        );
    }

    #[test]
    fn a_vanilla_tuff_bricks_converts_to_its_reinforced_counterpart() {
        assert_eq!(
            converted_block("minecraft:tuff_bricks", true),
            Some("securitycraft:reinforced_tuff_bricks")
        );
        assert_eq!(
            converted_state(
                "minecraft:tuff_bricks",
                "securitycraft:reinforced_tuff_bricks"
            ),
            "securitycraft:reinforced_tuff_bricks"
        );
        assert!(
            converted_properties("securitycraft:reinforced_tuff_bricks").is_empty(),
            "the tuff bricks cube pair copies no properties"
        );
    }
}
