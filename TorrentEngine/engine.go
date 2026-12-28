// Package TorrentEngine streams a single file from a BitTorrent swarm over a loopback HTTP
// server, keeping all piece data in RAM. Only StartStream, Stop and ScrapePeers are exported
// (gomobile).
package TorrentEngine

import (
	"context"
	"encoding/hex"
	"errors"
	"io"
	"log/slog"
	"net/url"
	"path"
	"strings"
	"sync"
	"time"

	alog "github.com/anacrolix/log"
	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/metainfo"
	"golang.org/x/net/proxy"
)

// metadataTimeout bounds how long StartStream waits for torrent metadata. Tests override it.
var metadataTimeout = 60 * time.Second

// Built-in public trackers appended to every session so magnets without usable trackers still
// find peers. Tests clear these to stay hermetic.
var (
	builtinHTTPTrackers = []string{
		"http://tracker.opentrackr.org:1337/announce",
		"https://tracker.gbitt.info:443/announce",
		"http://tracker.bt4g.com:2095/announce",
		"https://tracker.lilithraws.org:443/announce",
		"http://open.acgnxtracker.com:80/announce",
	}
	builtinUDPTrackers = []string{
		"udp://tracker.opentrackr.org:1337/announce",
		"udp://open.stealth.si:80/announce",
		"udp://tracker.torrent.eu.org:451/announce",
		"udp://exodus.desync.com:6969/announce",
		"udp://explodie.org:6969/announce",
	}
)

var (
	errInvalidInfoHash = errors.New("invalid info hash: expected 40 hex characters")
	errStopped         = errors.New("stream stopped")
	errMetadataTimeout = errors.New("timed out waiting for torrent metadata")
	errNoFiles         = errors.New("torrent has no files")
)

func init() {
	// Silence the library's legacy default logger as well as per-client loggers.
	alog.Default = alog.NewLogger()
	alog.Default.SetHandlers(alog.SlogHandlerAsHandler{SlogHandler: slog.DiscardHandler})
}

type streamParams struct {
	infoHash  metainfo.Hash
	fileIdx   int
	trackers  []string
	proxyHost string
	proxyPort int
	proxyUser string
	proxyPass string
}

func (p streamParams) proxied() bool { return p.proxyHost != "" }

var (
	stateMu        sync.Mutex
	startMu        sync.Mutex // serialises StartStream calls
	generation     uint64
	pendingCancel  context.CancelFunc
	currentSession *session
)

// StartStream starts streaming the given torrent file and returns a loopback URL for it. It
// blocks until metadata is available. Any previous stream is stopped.
func StartStream(infoHash string, fileIdx int, trackersCSV string, proxyHost string, proxyPort int, proxyUser string, proxyPass string) (string, error) {
	ih, err := parseInfoHash(infoHash)
	if err != nil {
		return "", err
	}
	proxyHost = strings.TrimSpace(proxyHost)
	if proxyHost != "" && (proxyPort < 1 || proxyPort > 65535) {
		return "", errors.New("invalid proxy port")
	}
	p := streamParams{
		infoHash:  ih,
		fileIdx:   fileIdx,
		proxyHost: proxyHost,
		proxyPort: proxyPort,
		proxyUser: proxyUser,
		proxyPass: proxyPass,
	}
	p.trackers = parseTrackers(trackersCSV, p.proxied())

	// Cancel whatever is in flight so we don't wait the full metadata timeout for it.
	stateMu.Lock()
	generation++
	myGen := generation
	if pendingCancel != nil {
		pendingCancel()
		pendingCancel = nil
	}
	stateMu.Unlock()

	startMu.Lock()
	defer startMu.Unlock()

	stateMu.Lock()
	if generation != myGen {
		stateMu.Unlock()
		return "", errStopped
	}
	old := currentSession
	currentSession = nil
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	pendingCancel = cancel
	stateMu.Unlock()

	if old != nil {
		old.close()
	}

	s, err := newSession(ctx, p)

	stateMu.Lock()
	if generation == myGen {
		pendingCancel = nil
	}
	if err == nil && generation != myGen {
		err = errStopped
	}
	if err != nil {
		stateMu.Unlock()
		if s != nil {
			s.close()
		}
		return "", err
	}
	currentSession = s
	stateMu.Unlock()
	return s.server.URL(), nil
}

// Stop stops the current stream and cancels an in-flight StartStream. Idempotent.
func Stop() {
	stateMu.Lock()
	generation++
	if pendingCancel != nil {
		pendingCancel()
		pendingCancel = nil
	}
	old := currentSession
	currentSession = nil
	stateMu.Unlock()
	if old != nil {
		old.close()
	}
}

func parseInfoHash(s string) (metainfo.Hash, error) {
	var h metainfo.Hash
	s = strings.TrimSpace(s)
	if len(s) != 40 {
		return h, errInvalidInfoHash
	}
	b, err := hex.DecodeString(s)
	if err != nil {
		return h, errInvalidInfoHash
	}
	copy(h[:], b)
	return h, nil
}

// parseTrackers turns Stremio's tracker list into announce URLs: strips "tracker:", ignores
// "dht:" and junk, keeps http/https (and udp only when direct), dedupes, then appends the
// built-in public trackers.
func parseTrackers(csv string, proxied bool) []string {
	var out []string
	seen := make(map[string]struct{})
	add := func(raw string) {
		raw = strings.TrimSpace(raw)
		if len(raw) >= len("tracker:") && strings.EqualFold(raw[:len("tracker:")], "tracker:") {
			raw = strings.TrimSpace(raw[len("tracker:"):])
		}
		if raw == "" {
			return
		}
		u, err := url.Parse(raw)
		if err != nil || u.Host == "" || u.Hostname() == "" || u.User != nil {
			return
		}
		u.Scheme = strings.ToLower(u.Scheme)
		switch u.Scheme {
		case "http", "https":
		case "udp":
			if proxied {
				return
			}
		default: // dht:, ws:, wss:, magnet:, junk
			return
		}
		u.Host = strings.ToLower(u.Host)
		key := u.String()
		if _, ok := seen[key]; ok {
			return
		}
		seen[key] = struct{}{}
		out = append(out, key)
	}
	for _, t := range strings.Split(csv, ",") {
		add(t)
	}
	for _, t := range builtinHTTPTrackers {
		add(t)
	}
	if !proxied {
		for _, t := range builtinUDPTrackers {
			add(t)
		}
	}
	return out
}

// ramReadahead returns readahead and unverified-byte limits that sit comfortably below cap.
func ramLimits(capBytes int64) (readahead, maxUnverified int64) {
	readahead = min(streamReaderReadahead, capBytes/6)
	maxUnverified = min(int64(24<<20), capBytes/4)
	return max(readahead, 1), max(maxUnverified, 1)
}

// buildClientConfig returns the quiet, RAM-only client config, plus the SOCKS5 dialer when
// proxied.
func buildClientConfig(p streamParams, st *ramStorage) (*torrent.ClientConfig, proxy.ContextDialer, error) {
	cfg := torrent.NewDefaultClientConfig()
	cfg.DefaultStorage = st
	cfg.DataDir = ""
	cfg.Slogger = slog.New(slog.DiscardHandler)
	cfg.Debug = false

	// Quiet profile.
	cfg.NoDefaultPortForwarding = true
	cfg.LocalServiceDiscovery = nil
	cfg.ListenPort = 0
	cfg.HeaderObfuscationPolicy = torrent.HeaderObfuscationPolicy{Preferred: true}
	cfg.EstablishedConnsPerTorrent = 32
	cfg.HalfOpenConnsPerTorrent = 12
	cfg.TotalHalfOpenConns = 24
	cfg.Seed = false
	cfg.DisableWebtorrent = true
	cfg.AnonymousMode = true
	_, cfg.MaxUnverifiedBytes = ramLimits(st.capBytes)

	if !p.proxied() {
		return cfg, nil, nil
	}
	d, err := newSOCKS5Dialer(p.proxyHost, p.proxyPort, p.proxyUser, p.proxyPass)
	if err != nil {
		return nil, nil, err
	}
	applyProxyConfig(cfg, d)
	return cfg, d, nil
}

type session struct {
	client  *torrent.Client
	storage *ramStorage
	server  *streamServer
	once    sync.Once
}

func (s *session) close() {
	s.once.Do(func() {
		if s.server != nil {
			s.server.Close()
		}
		if s.storage != nil {
			s.storage.stopNotifier()
		}
		if s.client != nil {
			s.client.Close()
		}
		if s.storage != nil {
			_ = s.storage.Close()
		}
	})
}

func newSession(ctx context.Context, p streamParams) (_ *session, err error) {
	st := newRAMStorage(defaultRAMCacheBytes)
	s := &session{storage: st}
	defer func() {
		if err != nil {
			s.close()
		}
	}()
	cfg, dialer, err := buildClientConfig(p, st)
	if err != nil {
		return nil, err
	}
	cl, err := torrent.NewClient(cfg)
	if err != nil {
		return nil, errors.New("cannot start torrent client")
	}
	s.client = cl
	if dialer != nil {
		cl.AddDialer(torrent.NetworkDialer{Network: "tcp", Dialer: dialer})
	}
	st.setOnEvict(func(ev evictEvent) {
		t, ok := cl.Torrent(ev.ih)
		if !ok || t.Info() == nil || ev.index < 0 || ev.index >= t.NumPieces() {
			return
		}
		t.Piece(ev.index).UpdateCompletion()
	})

	t, _ := cl.AddTorrentOpt(torrent.AddTorrentOpts{InfoHash: p.infoHash})
	if len(p.trackers) > 0 {
		tiers := make([][]string, 0, len(p.trackers))
		for _, tr := range p.trackers {
			tiers = append(tiers, []string{tr})
		}
		t.AddTrackers(tiers)
	}

	timer := time.NewTimer(metadataTimeout)
	defer timer.Stop()
	select {
	case <-t.GotInfo():
	case <-ctx.Done():
		return nil, errStopped
	case <-timer.C:
		return nil, errMetadataTimeout
	}

	files := t.Files()
	if len(files) == 0 {
		return nil, errNoFiles
	}
	cands := make([]fileCandidate, len(files))
	for i, f := range files {
		cands[i] = fileCandidate{name: f.DisplayPath(), length: f.Length()}
	}
	f := files[chooseFile(cands, p.fileIdx)]
	name := streamFilename(f.DisplayPath(), t.Name())

	readahead, _ := ramLimits(st.capBytes)
	pieceLen := t.Info().PieceLength
	fileOffset := f.Offset()
	ih := p.infoHash
	open := func(ctx context.Context) (io.ReadSeekCloser, error) {
		r := f.NewReader()
		r.SetContext(ctx)
		r.SetReadahead(readahead)
		r.SetResponsive()
		return &playheadReader{r: r, report: func(pos int64) {
			if pieceLen > 0 {
				st.setPlayhead(ih, int((fileOffset+pos)/pieceLen))
			}
		}}, nil
	}
	srv, err := startStreamServer(name, open)
	if err != nil {
		return nil, err
	}
	s.server = srv
	return s, nil
}

type fileCandidate struct {
	name   string
	length int64
}

// chooseFile returns idx when valid, else the largest video file, else the largest file.
func chooseFile(files []fileCandidate, idx int) int {
	if idx >= 0 && idx < len(files) {
		return idx
	}
	best, bestVideo := -1, -1
	for i, f := range files {
		if best < 0 || f.length > files[best].length {
			best = i
		}
		if isVideoName(f.name) && (bestVideo < 0 || f.length > files[bestVideo].length) {
			bestVideo = i
		}
	}
	if bestVideo >= 0 {
		return bestVideo
	}
	return max(best, 0)
}

// streamFilename returns the last path element of the file, falling back to the torrent name.
func streamFilename(displayPath, torrentName string) string {
	name := path.Base(strings.ReplaceAll(displayPath, "\\", "/"))
	if name == "" || name == "." || name == "/" || name == ".." {
		name = path.Base(torrentName)
	}
	if name == "" || name == "." || name == "/" || name == ".." {
		name = "stream"
	}
	return name
}

// playheadReader reports the read position so RAM eviction can favour pieces behind it.
type playheadReader struct {
	r      torrent.Reader
	pos    int64
	report func(int64)
}

func (p *playheadReader) Read(b []byte) (int, error) {
	p.report(p.pos)
	n, err := p.r.Read(b)
	p.pos += int64(n)
	return n, err
}

func (p *playheadReader) Seek(off int64, whence int) (int64, error) {
	n, err := p.r.Seek(off, whence)
	if err == nil {
		p.pos = n
	}
	return n, err
}

func (p *playheadReader) Close() error { return p.r.Close() }
