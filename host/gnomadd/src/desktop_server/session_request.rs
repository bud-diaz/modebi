//! In-memory, one-shot preparation for a Windows primary-display mirror.
//!
//! This deliberately has no Windows dependency: it is the synchronization and
//! expiry boundary shared by the HTTP preparation endpoint and the RDP server.
//! Nothing is persisted, so a daemon restart cannot reuse a request.

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant, SystemTime};

pub const REQUEST_TTL: Duration = Duration::from_secs(30);

/// Supplies both clocks required by a prepared request. `SystemTime` is only
/// for the RFC 3339 response deadline; `Instant` enforces the actual TTL so a
/// wall-clock adjustment cannot extend a reservation.
pub trait Clock: Send + Sync {
    fn now_system(&self) -> SystemTime;
    fn now_instant(&self) -> Instant;
}

#[derive(Debug)]
pub struct SystemClock;

impl Clock for SystemClock {
    fn now_system(&self) -> SystemTime {
        SystemTime::now()
    }

    fn now_instant(&self) -> Instant {
        Instant::now()
    }
}

/// Immutable, connection-owned configuration handed off after RDP acceptance.
/// Task 4/5 will use it to transform frames and map input; Task 3 must not
/// mutate the native capture/input behavior before those implementations exist.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SessionMirrorConfig {
    pub source_width: u16,
    pub source_height: u16,
    pub stream_width: u16,
    pub stream_height: u16,
}

impl SessionMirrorConfig {
    pub const fn new(
        source_width: u16,
        source_height: u16,
        stream_width: u16,
        stream_height: u16,
    ) -> Self {
        Self {
            source_width,
            source_height,
            stream_width,
            stream_height,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PrepareError {
    ActiveConnection,
    PendingRequest,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PreparedMirrorRequest {
    config: SessionMirrorConfig,
    expires_at: SystemTime,
    expires_at_instant: Instant,
}

impl PreparedMirrorRequest {
    pub fn config(self) -> SessionMirrorConfig {
        self.config
    }

    /// Wall-clock deadline for the API response only. Expiration enforcement
    /// uses the private monotonic deadline instead.
    pub fn expires_at(self) -> SystemTime {
        self.expires_at
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ReservationResult {
    RejectedActive,
    Reserved,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ConsumeResult {
    NoActiveConnection,
    NoPendingRequest,
    Consumed(SessionMirrorConfig),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct ProvisionalLock {
    request: PreparedMirrorRequest,
    restoration_permitted: bool,
}

#[derive(Debug, Default)]
struct State {
    pending: Option<PreparedMirrorRequest>,
    active: bool,
    /// The current active connection's pre-auth sizing request. The RDP
    /// acceptor needs its stream size before credentials are checked, but an
    /// unauthenticated disconnect must restore the original unexpired request
    /// unless a credential rotation explicitly revoked that authority.
    locked: Option<ProvisionalLock>,
}

/// The only pending-request state. A single mutex makes prepare, raw socket
/// reservation, and authenticated consumption atomic.
pub struct PendingMirrorRequestStore {
    clock: Arc<dyn Clock>,
    state: Mutex<State>,
}

impl PendingMirrorRequestStore {
    pub fn new(clock: Arc<dyn Clock>) -> Self {
        Self {
            clock,
            state: Mutex::new(State::default()),
        }
    }

    pub fn prepare(
        &self,
        config: SessionMirrorConfig,
    ) -> Result<PreparedMirrorRequest, PrepareError> {
        let now_system = self.clock.now_system();
        let now_instant = self.clock.now_instant();
        let mut state = self.state.lock().expect("pending mirror request lock");
        Self::discard_expired(&mut state, now_instant);
        if state.active {
            return Err(PrepareError::ActiveConnection);
        }
        if state.pending.is_some() {
            return Err(PrepareError::PendingRequest);
        }
        let request = PreparedMirrorRequest {
            config,
            expires_at: now_system + REQUEST_TTL,
            expires_at_instant: now_instant + REQUEST_TTL,
        };
        state.pending = Some(request);
        Ok(request)
    }

    /// Reserves only the single raw TCP/RDP slot. This is intentionally safe
    /// before authentication: it never consumes the pending mirror request.
    pub fn reserve_connection(&self) -> ReservationResult {
        let mut state = self.state.lock().expect("pending mirror request lock");
        if state.active {
            return ReservationResult::RejectedActive;
        }
        state.active = true;
        ReservationResult::Reserved
    }

    /// Called once from the pre-authentication `RdpServerDisplay::size()`
    /// hook, after `reserve_connection` has set the active slot. Moves an
    /// unexpired pending request into a connection-scoped lock, because the
    /// RDP acceptor is built from this return value *before* authentication
    /// completes: a later credential rotation (which only clears `pending`,
    /// never `locked`) must not retract a size already reported to it.
    pub fn lock_pending_request_for_active_connection(&self) -> Option<SessionMirrorConfig> {
        let now = self.clock.now_instant();
        let mut state = self.state.lock().expect("pending mirror request lock");
        if !state.active {
            return None;
        }
        Self::discard_expired(&mut state, now);
        state.locked = state.pending.take().map(|request| ProvisionalLock {
            request,
            restoration_permitted: true,
        });
        state.locked.map(|lock| lock.request.config)
    }

    /// Consumes the configuration locked in by `size()` from the universal
    /// post-authenticated session-start callback. Calling this more than once
    /// is harmless: only the first call can receive the one-shot value.
    pub fn consume_on_authenticated_session_start(&self) -> ConsumeResult {
        let now = self.clock.now_instant();
        let mut state = self.state.lock().expect("pending mirror request lock");
        if !state.active {
            return ConsumeResult::NoActiveConnection;
        }
        Self::discard_expired(&mut state, now);
        match state.locked.take() {
            Some(lock) => ConsumeResult::Consumed(lock.request.config),
            None => ConsumeResult::NoPendingRequest,
        }
    }

    /// Compatibility spelling for portable store tests that don't model the
    /// separate pre-auth `size()` hook: locks and consumes in one step.
    /// Runtime RDP code must call the two hooks separately so the lock
    /// happens before authentication, as IronRDP requires.
    pub fn consume_for_authenticated_connection(&self) -> ConsumeResult {
        self.lock_pending_request_for_active_connection();
        self.consume_on_authenticated_session_start()
    }

    /// Releases the active slot. An unconsumed provisional lock returns to
    /// pending only when its original monotonic deadline has not passed and
    /// credential rotation has not revoked restoration.
    pub fn disconnect(&self) {
        let now = self.clock.now_instant();
        let mut state = self.state.lock().expect("pending mirror request lock");
        state.active = false;
        if let Some(lock) = state.locked.take() {
            if lock.restoration_permitted && lock.request.expires_at_instant > now {
                state.pending = Some(lock.request);
            }
        }
        Self::discard_expired(&mut state, now);
    }

    /// Drops all process-local state before each listener generation/restart.
    pub fn clear(&self) {
        let mut state = self.state.lock().expect("pending mirror request lock");
        *state = State::default();
    }

    /// Clears an unreserved request on credential rotation. A request already
    /// locked into a live acceptor remains consumable: its size was safely
    /// reported before authentication, while `restoration_permitted = false`
    /// prevents a failed pre-auth connection from putting it back for later.
    pub fn clear_for_credential_rotation(&self) {
        let mut state = self.state.lock().expect("pending mirror request lock");
        state.pending = None;
        if let Some(lock) = &mut state.locked {
            lock.restoration_permitted = false;
        }
    }

    fn discard_expired(state: &mut State, now: Instant) {
        if state
            .pending
            .is_some_and(|request| request.expires_at_instant <= now)
        {
            state.pending = None;
        }
        if state
            .locked
            .is_some_and(|lock| lock.request.expires_at_instant <= now)
        {
            state.locked = None;
        }
    }
}
