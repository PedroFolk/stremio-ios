package TorrentEngine

import (
	"context"
	"errors"
	"io"
	"sync"

	g "github.com/anacrolix/generics"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"
)

// defaultRAMCacheBytes bounds the piece data held in memory per session. Tests override it.
var defaultRAMCacheBytes int64 = 96 << 20

var errStorageClosed = errors.New("ram storage closed")

// evictEvent tells the torrent client that a piece it believed complete is gone.
type evictEvent struct {
	ih    metainfo.Hash
	index int
}

// ramStorage is a storage.ClientImpl that keeps all piece data in memory with a hard byte budget.
// Nothing is ever written to disk. Complete pieces are evicted (furthest behind the playhead
// first) to make room for new ones; the piece currently being written is never evicted.
type ramStorage struct {
	capBytes int64
	capFunc  func() (int64, bool)

	mu       sync.Mutex
	used     int64
	clock    uint64
	resident map[*ramPiece]struct{}
	torrents map[*ramTorrent]struct{}
	closed   bool

	// Eviction notifications are delivered from a dedicated goroutine because
	// Piece.UpdateCompletion takes the client lock, and WriteAt may run while it is held.
	notifyMu   sync.Mutex
	notifyCond *sync.Cond
	queue      []evictEvent
	onEvict    func(evictEvent)
	notifyStop bool
	notifyDone chan struct{}
}

func newRAMStorage(capBytes int64) *ramStorage {
	if capBytes <= 0 {
		capBytes = defaultRAMCacheBytes
	}
	s := &ramStorage{
		capBytes:   capBytes,
		resident:   make(map[*ramPiece]struct{}),
		torrents:   make(map[*ramTorrent]struct{}),
		notifyDone: make(chan struct{}),
	}
	s.capFunc = func() (int64, bool) { return s.capBytes, true }
	s.notifyCond = sync.NewCond(&s.notifyMu)
	go s.notifyLoop()
	return s
}

var _ storage.ClientImplCloser = (*ramStorage)(nil)

// setOnEvict installs the callback invoked (asynchronously) for each evicted piece.
func (s *ramStorage) setOnEvict(f func(evictEvent)) {
	s.notifyMu.Lock()
	s.onEvict = f
	s.notifyMu.Unlock()
}

func (s *ramStorage) notifyLoop() {
	defer close(s.notifyDone)
	for {
		s.notifyMu.Lock()
		for len(s.queue) == 0 && !s.notifyStop {
			s.notifyCond.Wait()
		}
		if s.notifyStop {
			s.queue = nil
			s.notifyMu.Unlock()
			return
		}
		ev := s.queue[0]
		s.queue[0] = evictEvent{}
		s.queue = s.queue[1:]
		f := s.onEvict
		s.notifyMu.Unlock()
		if f != nil {
			f(ev)
		}
	}
}

func (s *ramStorage) enqueueEvict(ev evictEvent) {
	s.notifyMu.Lock()
	if !s.notifyStop {
		s.queue = append(s.queue, ev)
		s.notifyCond.Signal()
	}
	s.notifyMu.Unlock()
}

// stopNotifier stops eviction delivery and waits for the goroutine to exit. Idempotent.
func (s *ramStorage) stopNotifier() {
	s.notifyMu.Lock()
	s.notifyStop = true
	s.notifyCond.Broadcast()
	s.notifyMu.Unlock()
	<-s.notifyDone
}

// Close releases all piece memory. Idempotent.
func (s *ramStorage) Close() error {
	s.stopNotifier()
	s.mu.Lock()
	defer s.mu.Unlock()
	s.closed = true
	for p := range s.resident {
		p.buf = nil
		p.complete = false
	}
	clear(s.resident)
	for t := range s.torrents {
		t.pieces = nil
	}
	clear(s.torrents)
	s.used = 0
	return nil
}

// usedBytes reports bytes currently held.
func (s *ramStorage) usedBytes() int64 {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.used
}

// setPlayhead records the piece the player is currently reading for the given torrent.
func (s *ramStorage) setPlayhead(ih metainfo.Hash, piece int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for t := range s.torrents {
		if t.ih == ih {
			t.playhead = piece
		}
	}
}

func (s *ramStorage) OpenTorrent(_ context.Context, info *metainfo.Info, ih metainfo.Hash) (storage.TorrentImpl, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return storage.TorrentImpl{}, errStorageClosed
	}
	t := &ramTorrent{
		s:           s,
		ih:          ih,
		pieces:      make([]*ramPiece, info.NumPieces()),
		playhead:    -1,
		lastWritten: -1,
	}
	s.torrents[t] = struct{}{}
	return storage.TorrentImpl{
		PieceWithHash: func(p metainfo.Piece, _ g.Option[[]byte]) storage.PieceImpl {
			return t.piece(p)
		},
		Close:    t.close,
		Capacity: &s.capFunc,
	}, nil
}

type ramTorrent struct {
	s           *ramStorage
	ih          metainfo.Hash
	pieces      []*ramPiece // guarded by s.mu
	playhead    int
	lastWritten int
}

func (t *ramTorrent) piece(mp metainfo.Piece) *ramPiece {
	s := t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	i := mp.Index()
	if i < 0 || i >= len(t.pieces) {
		// Closed or out of range: return a detached piece that holds nothing.
		return &ramPiece{t: t, index: i, length: mp.Length()}
	}
	if t.pieces[i] == nil {
		t.pieces[i] = &ramPiece{t: t, index: i, length: mp.Length()}
	}
	return t.pieces[i]
}

func (t *ramTorrent) close() error {
	s := t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, p := range t.pieces {
		if p != nil && p.buf != nil {
			s.dropLocked(p)
		}
	}
	t.pieces = nil
	delete(s.torrents, t)
	return nil
}

type ramPiece struct {
	t        *ramTorrent
	index    int
	length   int64
	buf      []byte // nil when not resident
	complete bool
	lastUse  uint64
}

func (s *ramStorage) tickLocked() uint64 {
	s.clock++
	return s.clock
}

func (s *ramStorage) dropLocked(p *ramPiece) {
	s.used -= int64(len(p.buf))
	p.buf = nil
	p.complete = false
	delete(s.resident, p)
}

// evictionLess reports whether a should be evicted before b. Pieces behind the playhead go
// first (furthest behind first), then pieces ahead (furthest ahead first). Without a playhead,
// least recently used goes first.
func evictionLess(a, b *ramPiece) bool {
	ka, da := evictionKey(a)
	kb, db := evictionKey(b)
	if ka != kb {
		return ka < kb
	}
	if da != db {
		return da > db
	}
	return a.lastUse < b.lastUse
}

func evictionKey(p *ramPiece) (tier int, dist int) {
	ph := p.t.playhead
	if ph < 0 {
		return 2, 0
	}
	if p.index < ph {
		return 0, ph - p.index
	}
	return 1, p.index - ph
}

// makeRoomLocked evicts complete pieces until need more bytes fit, never touching keep. If
// nothing else is evictable the budget is exceeded softly rather than failing the write (a
// failed write would make the client stop downloading altogether).
func (s *ramStorage) makeRoomLocked(need int64, keep *ramPiece) {
	for s.used+need > s.capBytes {
		var victim *ramPiece
		for p := range s.resident {
			if p == keep || !p.complete || p.index == p.t.lastWritten {
				continue
			}
			if victim == nil || evictionLess(p, victim) {
				victim = p
			}
		}
		if victim == nil {
			return
		}
		ev := evictEvent{ih: victim.t.ih, index: victim.index}
		s.dropLocked(victim)
		s.enqueueEvict(ev)
	}
}

func (p *ramPiece) ReadAt(b []byte, off int64) (int, error) {
	s := p.t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	if p.buf == nil || off >= int64(len(p.buf)) {
		return 0, io.EOF
	}
	p.lastUse = s.tickLocked()
	n := copy(b, p.buf[off:])
	if n < len(b) {
		return n, io.EOF
	}
	return n, nil
}

func (p *ramPiece) WriteAt(b []byte, off int64) (int, error) {
	s := p.t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.closed {
		return 0, errStorageClosed
	}
	if off < 0 || off+int64(len(b)) > p.length {
		return 0, io.ErrShortWrite
	}
	p.t.lastWritten = p.index
	if p.buf == nil {
		s.makeRoomLocked(p.length, p)
		p.buf = make([]byte, p.length)
		s.used += p.length
		s.resident[p] = struct{}{}
	}
	p.lastUse = s.tickLocked()
	return copy(p.buf[off:], b), nil
}

func (p *ramPiece) MarkComplete() error {
	s := p.t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	if p.buf == nil {
		return errors.New("piece data not resident")
	}
	p.complete = true
	p.lastUse = s.tickLocked()
	if p.t.lastWritten == p.index {
		p.t.lastWritten = -1
	}
	return nil
}

func (p *ramPiece) MarkNotComplete() error {
	s := p.t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	p.complete = false
	return nil
}

func (p *ramPiece) Completion() storage.Completion {
	s := p.t.s
	s.mu.Lock()
	defer s.mu.Unlock()
	return storage.Completion{Ok: true, Complete: p.complete && p.buf != nil}
}
