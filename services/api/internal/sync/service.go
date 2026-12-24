package sync

import (
	"errors"
	"sort"
	"sync"
	"time"
)

// Canonical PostgreSQL 18.7 transactional SQL statements (`T-021`, `P0-1`, `P0-2`, `P1-5`).
const (
	SQLSelectUserSyncStateForUpdate = `
		SELECT current_revision, min_available_revision
		FROM user_sync_state
		WHERE user_id = $1
		FOR UPDATE;`

	SQLInsertSyncChange = `
		INSERT INTO sync_changes (user_id, revision, device_id, change_id, entity_type, entity_id, operation, payload_json)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8);`

	SQLPullSinceRevision = `
		SELECT revision, device_id, change_id, entity_type, entity_id, operation, payload_json, server_received_at
		FROM sync_changes
		WHERE user_id = $1 AND revision > $2
		ORDER BY revision ASC
		LIMIT $3;`
)

var (
	ErrResyncRequired = errors.New("410 RESYNC_REQUIRED: cursor behind min_available_revision")
	ErrDeviceRevoked  = errors.New("401 DEVICE_REVOKED")
)

type ChangeOp string

const (
	OpUpsert ChangeOp = "upsert"
	OpDelete ChangeOp = "delete"
)

type IncomingChange struct {
	ChangeID        string
	EntityType      string // OpenAPI SyncEntityType (singular) or legacy plural table names
	EntityID        string
	Operation       ChangeOp
	BaseRevision    int64
	ClientUpdatedAt time.Time
	PayloadJSON     string
}

type AcceptedChange struct {
	ChangeID string
	Revision int64
	Replayed bool
}

type ConflictRecord struct {
	ChangeID       string
	ConflictType   string // REVISION_MISMATCH | PARENT_DELETED
	EntityType     string
	EntityID       string
	ServerRevision int64
	ServerPayload  string
}

type PushResult struct {
	Accepted        []AcceptedChange
	Conflicts       []ConflictRecord
	CurrentRevision int64
}

type SyncChangeRecord struct {
	Revision         int64
	DeviceID         string
	ChangeID         string
	EntityType       string
	EntityID         string
	Operation        ChangeOp
	PayloadJSON      string
	ServerReceivedAt time.Time
}

type SnapshotItem struct {
	EntityType  string
	EntityID    string
	Revision    int64
	PayloadJSON string
}

type storedEntity struct {
	EntityType string
	EntityID   string
	Revision   int64
	Payload    string
	Deleted    bool
}

type userState struct {
	mu                   sync.Mutex
	currentRevision      int64
	minAvailableRevision int64
	changeByID           map[string]int64
	changes              []SyncChangeRecord
	entities             map[string]storedEntity // "entityType:entityID"
	revokedDevices       map[string]bool
}

// Engine implements gapless per-user revision sync with idempotent `change_id`,
// non-destructive conflict responses for notes/workspaces, tombstones, and 410 resync.
type Engine struct {
	mu    sync.Mutex
	users map[string]*userState
	nowFn func() time.Time
}

func NewEngine(nowFn func() time.Time) *Engine {
	if nowFn == nil {
		nowFn = time.Now
	}
	return &Engine{
		users: make(map[string]*userState),
		nowFn: nowFn,
	}
}

func (e *Engine) getOrCreateUser(userID string) *userState {
	e.mu.Lock()
	defer e.mu.Unlock()
	us, ok := e.users[userID]
	if !ok {
		us = &userState{
			changeByID:     make(map[string]int64),
			entities:       make(map[string]storedEntity),
			revokedDevices: make(map[string]bool),
		}
		e.users[userID] = us
	}
	return us
}

func (e *Engine) RevokeDevice(userID, deviceID string) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()
	us.revokedDevices[deviceID] = true
}

func (e *Engine) IsDeviceRevoked(userID, deviceID string) bool {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()
	return us.revokedDevices[deviceID]
}

func (e *Engine) MinAvailableRevision(userID string) int64 {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()
	return us.minAvailableRevision
}

func (e *Engine) CurrentRevision(userID, deviceID string) (int64, error) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()
	if us.revokedDevices[deviceID] {
		return 0, ErrDeviceRevoked
	}
	return us.currentRevision, nil
}

func (e *Engine) PruneBefore(userID string, minAvailableRevision int64) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()
	if minAvailableRevision > us.minAvailableRevision {
		us.minAvailableRevision = minAvailableRevision
	}
	kept := us.changes[:0]
	for _, ch := range us.changes {
		if ch.Revision >= us.minAvailableRevision {
			kept = append(kept, ch)
		}
	}
	us.changes = kept
}

func isConflictCopyEntity(entityType string) bool {
	return entityType == "notes" || entityType == "research_workspaces" ||
		entityType == "note" || entityType == "workspace"
}

// Push serializes all mutations for a single user (mirroring `SELECT ... FOR UPDATE`).
func (e *Engine) Push(userID, deviceID string, batch []IncomingChange) (PushResult, error) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()

	if us.revokedDevices[deviceID] {
		return PushResult{}, ErrDeviceRevoked
	}

	res := PushResult{}
	now := e.nowFn().UTC()

	for _, ch := range batch {
		// Idempotent replay check (`UNIQUE(user_id, change_id)`).
		if prevRev, exists := us.changeByID[ch.ChangeID]; exists {
			res.Accepted = append(res.Accepted, AcceptedChange{
				ChangeID: ch.ChangeID,
				Revision: prevRev,
				Replayed: true,
			})
			continue
		}

		key := ch.EntityType + ":" + ch.EntityID
		cur, hasExisting := us.entities[key]

		// Non-destructive conflict copy check for notes & research_workspaces.
		if isConflictCopyEntity(ch.EntityType) &&
			hasExisting &&
			ch.Operation == OpUpsert &&
			ch.BaseRevision < cur.Revision &&
			ch.PayloadJSON != cur.Payload {
			res.Conflicts = append(res.Conflicts, ConflictRecord{
				ChangeID:       ch.ChangeID,
				ConflictType:   "REVISION_MISMATCH",
				EntityType:     ch.EntityType,
				EntityID:       ch.EntityID,
				ServerRevision: cur.Revision,
				ServerPayload:  cur.Payload,
			})
			continue
		}

		us.currentRevision++
		nextRev := us.currentRevision
		us.changeByID[ch.ChangeID] = nextRev

		us.entities[key] = storedEntity{
			EntityType: ch.EntityType,
			EntityID:   ch.EntityID,
			Revision:   nextRev,
			Payload:    ch.PayloadJSON,
			Deleted:    ch.Operation == OpDelete,
		}
		us.changes = append(us.changes, SyncChangeRecord{
			Revision:         nextRev,
			DeviceID:         deviceID,
			ChangeID:         ch.ChangeID,
			EntityType:       ch.EntityType,
			EntityID:         ch.EntityID,
			Operation:        ch.Operation,
			PayloadJSON:      ch.PayloadJSON,
			ServerReceivedAt: now,
		})
		res.Accepted = append(res.Accepted, AcceptedChange{
			ChangeID: ch.ChangeID,
			Revision: nextRev,
		})
	}

	res.CurrentRevision = us.currentRevision
	return res, nil
}

// Pull returns committed changes strictly greater than `cursor` in monotonic order.
// Returns `ErrResyncRequired` (HTTP 410) when `cursor > 0 && cursor < min_available_revision`.
func (e *Engine) Pull(userID, deviceID string, cursor int64, limit int) ([]SyncChangeRecord, int64, error) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()

	if us.revokedDevices[deviceID] {
		return nil, 0, ErrDeviceRevoked
	}
	if cursor > 0 && cursor < us.minAvailableRevision {
		return nil, us.minAvailableRevision, ErrResyncRequired
	}
	if limit <= 0 {
		limit = 500
	}

	var out []SyncChangeRecord
	for _, ch := range us.changes {
		if ch.Revision > cursor {
			out = append(out, ch)
			if len(out) >= limit {
				break
			}
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Revision < out[j].Revision })
	return out, us.currentRevision, nil
}

// SnapshotPage returns keyset-paginated non-deleted entities for `entityType` at or below
// `snapshotRevision`, ordered lexicographically by `EntityID > afterID`.
func (e *Engine) SnapshotPage(
	userID, deviceID string,
	snapshotRevision int64,
	entityType, afterID string,
	limit int,
) ([]SnapshotItem, string, bool, error) {
	us := e.getOrCreateUser(userID)
	us.mu.Lock()
	defer us.mu.Unlock()

	if us.revokedDevices[deviceID] {
		return nil, "", false, ErrDeviceRevoked
	}
	if limit <= 0 {
		limit = 200
	}
	if limit > 500 {
		limit = 500
	}

	var matched []SnapshotItem
	for _, ent := range us.entities {
		if ent.Deleted || ent.EntityType != entityType || ent.Revision > snapshotRevision {
			continue
		}
		if afterID != "" && ent.EntityID <= afterID {
			continue
		}
		matched = append(matched, SnapshotItem{
			EntityType:  ent.EntityType,
			EntityID:    ent.EntityID,
			Revision:    ent.Revision,
			PayloadJSON: ent.Payload,
		})
	}
	sort.Slice(matched, func(i, j int) bool { return matched[i].EntityID < matched[j].EntityID })

	hasMore := len(matched) > limit
	if hasMore {
		matched = matched[:limit]
	}
	nextAfterID := ""
	if len(matched) > 0 {
		nextAfterID = matched[len(matched)-1].EntityID
	}
	return matched, nextAfterID, hasMore, nil
}
