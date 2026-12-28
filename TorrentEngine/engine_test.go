package TorrentEngine

import (
	"bytes"
	"context"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"math/rand/v2"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	g "github.com/anacrolix/generics"
	"github.com/anacrolix/torrent"
	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
	"github.com/anacrolix/torrent/storage"
)

func TestMain(m *testing.M) {
	// Hermetic: never announce to real trackers.
	builtinHTTPTrackers = nil
	builtinUDPTrackers = nil
	os.Exit(m.Run())
}

// ---------- RAM storage ----------

func testInfo(numPieces int, pieceLen int64) *metainfo.Info {
	return &metainfo.Info{
		Name:        "test.bin",
		PieceLength: pieceLen,
		Length:      int64(numPieces) * pieceLen,
		Pieces:      make([]byte, 20*numPieces),
	}
}

func writeFullPiece(t *testing.T, ti storage.TorrentImpl, info *metainfo.Info, i int, complete bool) storage.PieceImpl {
	t.Helper()
	p := ti.PieceWithHash(info.Piece(i), g.None[[]byte]())
	data := bytes.Repeat([]byte{byte(i)}, int(info.PieceLength))
	if n, err := p.WriteAt(data, 0); err != nil || n != len(data) {
		t.Fatalf("write piece %d: n=%d err=%v", i, n, err)
	}
	if complete {
		if err := p.MarkComplete(); err != nil {
			t.Fatal(err)
		}
	}
	return p
}

func TestRAMStorageCapAndEviction(t *testing.T) {
	const pl = 1024
	info := testInfo(10, pl)
	s := newRAMStorage(4 * pl)
	defer s.Close()
	var mu sync.Mutex
	var evicted []int
	s.setOnEvict(func(ev evictEvent) {
		mu.Lock()
		evicted = append(evicted, ev.index)
		mu.Unlock()
	})
	var ih metainfo.Hash
	ih[0] = 1
	ti, err := s.OpenTorrent(context.Background(), info, ih)
	if err != nil {
		t.Fatal(err)
	}
	if ti.Capacity == nil {
		t.Fatal("capacity not set")
	}
	if c, capped := (*ti.Capacity)(); !capped || c != 4*pl {
		t.Fatalf("capacity = %d,%v", c, capped)
	}
	pieces := make([]storage.PieceImpl, 10)
	for i := range 4 {
		pieces[i] = writeFullPiece(t, ti, info, i, true)
	}
	if got := s.usedBytes(); got != 4*pl {
		t.Fatalf("used = %d", got)
	}
	// Playhead at piece 2: piece 0 is furthest behind and must go first, then piece 1.
	s.setPlayhead(ih, 2)
	pieces[4] = writeFullPiece(t, ti, info, 4, true)
	if c := pieces[0].Completion(); !c.Ok || c.Complete {
		t.Fatalf("piece 0 should be evicted: %+v", c)
	}
	pieces[5] = writeFullPiece(t, ti, info, 5, false) // in progress
	if c := pieces[1].Completion(); c.Complete {
		t.Fatal("piece 1 should be evicted")
	}
	for _, i := range []int{2, 3, 4} {
		if c := pieces[i].Completion(); !c.Complete {
			t.Fatalf("piece %d should be resident", i)
		}
	}
	if got := s.usedBytes(); got > 4*pl {
		t.Fatalf("used %d exceeds cap", got)
	}
	// Evicted piece reads report missing data.
	buf := make([]byte, 10)
	if _, err := pieces[0].ReadAt(buf, 0); !errors.Is(err, io.EOF) {
		t.Fatalf("expected EOF reading evicted piece, got %v", err)
	}
	// Resident data intact.
	if _, err := pieces[3].ReadAt(buf, 0); err != nil || buf[0] != 3 {
		t.Fatalf("read piece 3: %v %v", buf[0], err)
	}
	// Playhead at 3 now: piece 2 is the only one behind; ahead pieces (4) are kept.
	s.setPlayhead(ih, 3)
	pieces[6] = writeFullPiece(t, ti, info, 6, true)
	if c := pieces[2].Completion(); c.Complete {
		t.Fatal("piece 2 (behind playhead) should be evicted before ahead pieces")
	}
	if c := pieces[4].Completion(); !c.Complete {
		t.Fatal("piece 4 (ahead) should be kept")
	}
	// The in-progress piece 5 is never evicted.
	if _, err := pieces[5].WriteAt([]byte{9}, 1); err != nil {
		t.Fatal(err)
	}
	if _, err := pieces[5].ReadAt(buf[:2], 0); err != nil || buf[0] != 5 || buf[1] != 9 {
		t.Fatalf("in-progress piece lost data: %v %v", buf[:2], err)
	}

	// Notifications are delivered asynchronously.
	deadline := time.Now().Add(2 * time.Second)
	for {
		mu.Lock()
		n := len(evicted)
		got := append([]int(nil), evicted...)
		mu.Unlock()
		if n >= 3 {
			if got[0] != 0 || got[1] != 1 || got[2] != 2 {
				t.Fatalf("eviction order %v", got)
			}
			break
		}
		if time.Now().After(deadline) {
			t.Fatalf("evictions not notified: %v", got)
		}
		time.Sleep(5 * time.Millisecond)
	}

	if err := s.Close(); err != nil {
		t.Fatal(err)
	}
	if s.usedBytes() != 0 {
		t.Fatal("memory not released on close")
	}
	if _, err := pieces[3].ReadAt(buf, 0); !errors.Is(err, io.EOF) {
		t.Fatal("data readable after close")
	}
}

func TestRAMStorageNeverEvictsIncomplete(t *testing.T) {
	const pl = 512
	info := testInfo(6, pl)
	s := newRAMStorage(2 * pl)
	defer s.Close()
	ti, _ := s.OpenTorrent(context.Background(), info, metainfo.Hash{})
	a := writeFullPiece(t, ti, info, 0, false)
	b := writeFullPiece(t, ti, info, 1, false)
	c := writeFullPiece(t, ti, info, 2, false) // soft overshoot, nothing evictable
	for i, p := range []storage.PieceImpl{a, b, c} {
		buf := make([]byte, 1)
		if _, err := p.ReadAt(buf, 0); err != nil || buf[0] != byte(i) {
			t.Fatalf("incomplete piece %d evicted", i)
		}
	}
	// Once complete, the next allocation brings usage back under the cap.
	_ = a.MarkComplete()
	_ = b.MarkComplete()
	_ = c.MarkComplete()
	writeFullPiece(t, ti, info, 3, false)
	if s.usedBytes() > 2*pl {
		t.Fatalf("used %d > cap", s.usedBytes())
	}
}

func TestRAMLimitsBelowCap(t *testing.T) {
	for _, c := range []int64{1 << 20, 96 << 20, 1 << 30} {
		ra, mu := ramLimits(c)
		if ra+mu >= c {
			t.Fatalf("cap %d: readahead %d + unverified %d not below cap", c, ra, mu)
		}
	}
}

// ---------- parsing ----------

func TestParseInfoHash(t *testing.T) {
	good := "0123456789abcdefABCDEF0123456789abcdef01"
	if _, err := parseInfoHash(good); err != nil {
		t.Fatal(err)
	}
	for _, bad := range []string{"", "abc", good + "0", strings.Replace(good, "0", "g", 1), "magnet:?xt=urn:btih:" + good} {
		if _, err := parseInfoHash(bad); !errors.Is(err, errInvalidInfoHash) {
			t.Fatalf("%q accepted", bad)
		}
		if _, err := StartStream(bad, -1, "", "", 0, "", ""); err == nil {
			t.Fatalf("StartStream accepted %q", bad)
		}
	}
}

func TestParseTrackers(t *testing.T) {
	csv := " tracker:http://a.example/announce ,tracker:udp://b.example:80/announce,dht:0123456789abcdef0123456789abcdef01234567," +
		"wss://c.example/ws,junk,,http://a.example/announce,TRACKER:HTTPS://D.example/announce,ftp://x/,http://user:pw@e.example/a"
	direct := parseTrackers(csv, false)
	wantDirect := []string{"http://a.example/announce", "udp://b.example:80/announce", "https://d.example/announce"}
	if fmt.Sprint(direct) != fmt.Sprint(wantDirect) {
		t.Fatalf("direct = %v", direct)
	}
	proxied := parseTrackers(csv, true)
	wantProxied := []string{"http://a.example/announce", "https://d.example/announce"}
	if fmt.Sprint(proxied) != fmt.Sprint(wantProxied) {
		t.Fatalf("proxied = %v", proxied)
	}

	oldH, oldU := builtinHTTPTrackers, builtinUDPTrackers
	defer func() { builtinHTTPTrackers, builtinUDPTrackers = oldH, oldU }()
	builtinHTTPTrackers = []string{"http://a.example/announce", "https://pub.example/announce"}
	builtinUDPTrackers = []string{"udp://pub.example:1337/announce"}
	if got := parseTrackers("", true); fmt.Sprint(got) != "[http://a.example/announce https://pub.example/announce]" {
		t.Fatalf("proxied builtins = %v", got)
	}
	got := parseTrackers("tracker:http://a.example/announce", false)
	if fmt.Sprint(got) != "[http://a.example/announce https://pub.example/announce udp://pub.example:1337/announce]" {
		t.Fatalf("direct builtins = %v", got)
	}
}

func TestChooseFile(t *testing.T) {
	files := []fileCandidate{
		{"Movie/sample.mkv", 10},
		{"Movie/extras.zip", 5000},
		{"Movie/movie.MP4", 900},
		{"Movie/movie.nfo", 1},
	}
	if got := chooseFile(files, 0); got != 0 {
		t.Fatal(got)
	}
	for _, idx := range []int{-1, 4, 99} {
		if got := chooseFile(files, idx); got != 2 {
			t.Fatalf("idx %d -> %d", idx, got)
		}
	}
	if got := chooseFile([]fileCandidate{{"a.txt", 1}, {"b.bin", 3}}, -1); got != 1 {
		t.Fatal(got)
	}
	if got := streamFilename("Show/S01/ep 1.mkv", "Show"); got != "ep 1.mkv" {
		t.Fatal(got)
	}
	if got := streamFilename("", "single.mp4"); got != "single.mp4" {
		t.Fatal(got)
	}
	if contentTypeFor("x.MKV") != "video/x-matroska" || contentTypeFor("x.mp4") != "video/mp4" || contentTypeFor("x") != "application/octet-stream" {
		t.Fatal("content types")
	}
}

// ---------- proxy config ----------

func TestProxyConfigFlags(t *testing.T) {
	st := newRAMStorage(8 << 20)
	defer st.Close()
	p := streamParams{proxyHost: "127.0.0.1", proxyPort: 1080, proxyUser: "user", proxyPass: "hunter2"}
	cfg, d, err := buildClientConfig(p, st)
	if err != nil || d == nil {
		t.Fatal(err)
	}
	checks := map[string]bool{
		"DisableTCP":              cfg.DisableTCP,
		"DisableUTP":              cfg.DisableUTP,
		"NoDHT":                   cfg.NoDHT,
		"DisableIPv6":             cfg.DisableIPv6,
		"DisableWebtorrent":       cfg.DisableWebtorrent,
		"DisableWebseeds":         cfg.DisableWebseeds,
		"!AcceptPeerConnections":  !cfg.AcceptPeerConnections,
		"!DialForPeerConns":       !cfg.DialForPeerConns,
		"LSD nil":                 cfg.LocalServiceDiscovery == nil,
		"NoDefaultPortForwarding": cfg.NoDefaultPortForwarding,
		"HTTPProxy nil":           cfg.HTTPProxy == nil,
		"TrackerDialContext":      cfg.TrackerDialContext != nil,
		"HTTPDialContext":         cfg.HTTPDialContext != nil,
		"AnonymousMode":           cfg.AnonymousMode,
		"!Seed":                   !cfg.Seed,
		"ListenPort 0":            cfg.ListenPort == 0,
		"Obfuscation":             cfg.HeaderObfuscationPolicy.Preferred,
		"Established 32":          cfg.EstablishedConnsPerTorrent == 32,
		"DefaultStorage":          cfg.DefaultStorage == storage.ClientImpl(st),
		"MaxUnverified < cap":     cfg.MaxUnverifiedBytes > 0 && cfg.MaxUnverifiedBytes < st.capBytes,
	}
	for name, ok := range checks {
		if !ok {
			t.Errorf("proxy config: %s not set", name)
		}
	}
	if _, err := cfg.ListenPacket("udp", ":0"); err == nil {
		t.Error("ListenPacket must fail")
	}
	if _, err := cfg.TrackerListenPacket("udp", ":0"); err == nil {
		t.Error("TrackerListenPacket must fail")
	}

	// Direct mode keeps the quiet profile.
	dcfg, dd, err := buildClientConfig(streamParams{}, st)
	if err != nil || dd != nil {
		t.Fatal(err)
	}
	if !dcfg.NoDefaultPortForwarding || dcfg.LocalServiceDiscovery != nil || dcfg.ListenPort != 0 ||
		!dcfg.AnonymousMode || dcfg.Seed || !dcfg.DisableWebtorrent || dcfg.EstablishedConnsPerTorrent != 32 ||
		dcfg.DefaultStorage == nil {
		t.Errorf("direct quiet profile wrong: %+v", dcfg)
	}

	// Invalid ports fail closed and never leak credentials.
	for _, port := range []int{0, -1, 70000} {
		_, err := StartStream(strings.Repeat("a", 40), -1, "", "proxy.example", port, "alice", "hunter2")
		if err == nil {
			t.Fatalf("port %d accepted", port)
		}
		if strings.Contains(err.Error(), "hunter2") || strings.Contains(err.Error(), "alice") {
			t.Fatal("credentials leaked in error")
		}
	}
}

// ---------- server ----------

type nopSeekCloser struct{ *bytes.Reader }

func (nopSeekCloser) Close() error { return nil }

func TestServerTokenAndRange(t *testing.T) {
	data := make([]byte, 100_000)
	for i := range data {
		data[i] = byte(i * 7)
	}
	tok, err := newToken()
	if err != nil || len(tok) != 32 || strings.ToLower(tok) != tok {
		t.Fatalf("token %q %v", tok, err)
	}
	opened := 0
	h := newStreamHandler(tok, "my movie.mkv", func(ctx context.Context) (io.ReadSeekCloser, error) {
		opened++
		return nopSeekCloser{bytes.NewReader(data)}, nil
	})
	srv := httptest.NewServer(h)
	defer srv.Close()

	wrongTok := strings.Repeat("0", 32)
	for _, p := range []string{"/", "/s/", "/s/" + tok, "/s/" + tok + "/", "/s/" + wrongTok + "/x.mkv", "/s/" + tok[:31] + "/x.mkv", "/x/" + tok + "/a.mkv"} {
		resp, err := http.Get(srv.URL + p)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode != http.StatusNotFound {
			t.Fatalf("%s -> %d", p, resp.StatusCode)
		}
	}
	if opened != 0 {
		t.Fatal("reader opened for unauthorized request")
	}
	good := srv.URL + "/s/" + tok + "/" + url.PathEscape("my movie.mkv")

	resp, err := http.Post(good, "text/plain", nil)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusMethodNotAllowed {
		t.Fatalf("POST -> %d", resp.StatusCode)
	}

	req, _ := http.NewRequest(http.MethodGet, good, nil)
	req.Header.Set("Range", "bytes=1000-1999")
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	body, _ := io.ReadAll(resp.Body)
	resp.Body.Close()
	if resp.StatusCode != http.StatusPartialContent || !bytes.Equal(body, data[1000:2000]) {
		t.Fatalf("range: %d len %d", resp.StatusCode, len(body))
	}
	if ct := resp.Header.Get("Content-Type"); ct != "video/x-matroska" {
		t.Fatalf("content type %q", ct)
	}
	if cr := resp.Header.Get("Content-Range"); cr != "bytes 1000-1999/100000" {
		t.Fatalf("content-range %q", cr)
	}

	req, _ = http.NewRequest(http.MethodHead, good, nil)
	resp, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusOK || resp.ContentLength != int64(len(data)) || resp.Header.Get("Accept-Ranges") != "bytes" {
		t.Fatalf("HEAD: %d %d", resp.StatusCode, resp.ContentLength)
	}
}

// ---------- test SOCKS5 server (RFC 1928 + RFC 1929 user/pass) ----------

type socksServer struct {
	ln         net.Listener
	user, pass string
	mu         sync.Mutex
	targets    []string
	authFails  int
}

func startSOCKS(t *testing.T, user, pass string) *socksServer {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	s := &socksServer{ln: ln, user: user, pass: pass}
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go s.handle(c)
		}
	}()
	t.Cleanup(func() { ln.Close() })
	return s
}

func (s *socksServer) port() int { return s.ln.Addr().(*net.TCPAddr).Port }

func (s *socksServer) seen() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return append([]string(nil), s.targets...)
}

func (s *socksServer) handle(c net.Conn) {
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(10 * time.Second))
	hdr := make([]byte, 2)
	if _, err := io.ReadFull(c, hdr); err != nil || hdr[0] != 5 {
		return
	}
	methods := make([]byte, hdr[1])
	if _, err := io.ReadFull(c, methods); err != nil || !bytes.Contains(methods, []byte{2}) {
		_, _ = c.Write([]byte{5, 0xff})
		return
	}
	_, _ = c.Write([]byte{5, 2})
	// Username/password sub-negotiation.
	if _, err := io.ReadFull(c, hdr[:2]); err != nil || hdr[0] != 1 {
		return
	}
	u := make([]byte, hdr[1])
	io.ReadFull(c, u)
	io.ReadFull(c, hdr[:1])
	pw := make([]byte, hdr[0])
	io.ReadFull(c, pw)
	if string(u) != s.user || string(pw) != s.pass {
		s.mu.Lock()
		s.authFails++
		s.mu.Unlock()
		_, _ = c.Write([]byte{1, 1})
		return
	}
	_, _ = c.Write([]byte{1, 0})
	req := make([]byte, 4)
	if _, err := io.ReadFull(c, req); err != nil || req[1] != 1 {
		return
	}
	var host string
	switch req[3] {
	case 1:
		b := make([]byte, 4)
		io.ReadFull(c, b)
		host = net.IP(b).String()
	case 3:
		io.ReadFull(c, hdr[:1])
		b := make([]byte, hdr[0])
		io.ReadFull(c, b)
		host = string(b)
	case 4:
		b := make([]byte, 16)
		io.ReadFull(c, b)
		host = net.IP(b).String()
	default:
		return
	}
	pb := make([]byte, 2)
	io.ReadFull(c, pb)
	target := net.JoinHostPort(host, strconv.Itoa(int(binary.BigEndian.Uint16(pb))))
	s.mu.Lock()
	s.targets = append(s.targets, target)
	s.mu.Unlock()
	up, err := net.DialTimeout("tcp", target, 5*time.Second)
	if err != nil {
		_, _ = c.Write([]byte{5, 5, 0, 1, 0, 0, 0, 0, 0, 0})
		return
	}
	defer up.Close()
	_, _ = c.Write([]byte{5, 0, 0, 1, 127, 0, 0, 1, 0, 0})
	_ = c.SetDeadline(time.Time{})
	done := make(chan struct{}, 2)
	go func() { io.Copy(up, c); done <- struct{}{} }()
	go func() { io.Copy(c, up); done <- struct{}{} }()
	<-done
}

// ---------- end-to-end ----------

// seedStorage serves fixed bytes for a seeding client, entirely in memory.
type seedStorage struct{ data []byte }

func (s seedStorage) OpenTorrent(context.Context, *metainfo.Info, metainfo.Hash) (storage.TorrentImpl, error) {
	return storage.TorrentImpl{
		Piece: func(p metainfo.Piece) storage.PieceImpl { return seedPiece{s.data, p.Offset(), p.Length()} },
		Close: func() error { return nil },
	}, nil
}

type seedPiece struct {
	data      []byte
	off, size int64
}

func (p seedPiece) ReadAt(b []byte, off int64) (int, error) {
	if off >= p.size {
		return 0, io.EOF
	}
	n := copy(b, p.data[p.off+off:p.off+p.size])
	if n < len(b) {
		return n, io.EOF
	}
	return n, nil
}
func (seedPiece) WriteAt([]byte, int64) (int, error) { return 0, errors.New("read only") }
func (seedPiece) MarkComplete() error                { return nil }
func (seedPiece) MarkNotComplete() error             { return nil }
func (seedPiece) Completion() storage.Completion     { return storage.Completion{Ok: true, Complete: true} }

func startSeeder(t *testing.T, name string, data []byte, pieceLen int64) (metainfo.Hash, int) {
	info := metainfo.Info{Name: name, PieceLength: pieceLen, Length: int64(len(data))}
	if err := info.GeneratePieces(func(metainfo.FileInfo) (io.ReadCloser, error) {
		return io.NopCloser(bytes.NewReader(data)), nil
	}); err != nil {
		t.Fatal(err)
	}
	ib, err := bencode.Marshal(info)
	if err != nil {
		t.Fatal(err)
	}
	mi := &metainfo.MetaInfo{InfoBytes: ib}

	cfg := torrent.NewDefaultClientConfig()
	cfg.DefaultStorage = seedStorage{data}
	cfg.DataDir = t.TempDir()
	cfg.Slogger = slog.New(slog.DiscardHandler)
	cfg.ListenHost = func(string) string { return "127.0.0.1" }
	cfg.ListenPort = 0
	cfg.NoDHT = true
	cfg.DisableUTP = true
	cfg.DisableIPv6 = true
	cfg.NoDefaultPortForwarding = true
	cfg.DisableWebtorrent = true
	cfg.DisableTrackers = true
	cfg.Seed = true
	cl, err := torrent.NewClient(cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { cl.Close() })
	tor, err := cl.AddTorrent(mi)
	if err != nil {
		t.Fatal(err)
	}
	<-tor.GotInfo()
	return tor.InfoHash(), cl.LocalPort()
}

func startTracker(t *testing.T, peerPort int) *httptest.Server {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		peer := []byte{127, 0, 0, 1, byte(peerPort >> 8), byte(peerPort)}
		fmt.Fprintf(w, "d8:intervali60e5:peers%d:%se", len(peer), peer)
	}))
	t.Cleanup(srv.Close)
	return srv
}

func httpGet(t *testing.T, u, rng string) (int, []byte) {
	t.Helper()
	req, _ := http.NewRequest(http.MethodGet, u, nil)
	if rng != "" {
		req.Header.Set("Range", rng)
	}
	c := &http.Client{Timeout: 20 * time.Second}
	resp, err := c.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	b, err := io.ReadAll(resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	return resp.StatusCode, b
}

func TestEndToEndThroughSOCKS5(t *testing.T) {
	const pieceLen = 64 << 10
	data := make([]byte, 40*pieceLen+1234)
	rng := rand.New(rand.NewPCG(1, 2))
	for i := range data {
		data[i] = byte(rng.Uint32())
	}
	oldCap, oldTimeout := defaultRAMCacheBytes, metadataTimeout
	defaultRAMCacheBytes = 8 * pieceLen // much smaller than the file: forces eviction
	metadataTimeout = 15 * time.Second
	defer func() { defaultRAMCacheBytes, metadataTimeout = oldCap, oldTimeout }()

	ih, seedPort := startSeeder(t, "clip.mp4", data, pieceLen)
	tr := startTracker(t, seedPort)
	trURL, _ := url.Parse(tr.URL)
	// Use a hostname so we can prove tracker DNS goes through the proxy.
	trackerURL := "http://localhost:" + trURL.Port() + "/announce"
	socks := startSOCKS(t, "alice", "s3cret")

	csv := "tracker:" + trackerURL + ",dht:" + ih.HexString() + ",udp://127.0.0.1:1/announce"
	u, err := StartStream(ih.HexString(), -1, csv, "127.0.0.1", socks.port(), "alice", "s3cret")
	if err != nil {
		t.Fatal(err)
	}
	defer Stop()
	pu, err := url.Parse(u)
	if err != nil || pu.Scheme != "http" || pu.Hostname() != "127.0.0.1" {
		t.Fatalf("bad url %q", u)
	}
	parts := strings.Split(pu.EscapedPath(), "/")
	if len(parts) != 4 || parts[1] != "s" || len(parts[2]) != 32 || parts[3] != "clip.mp4" {
		t.Fatalf("bad path %q", pu.EscapedPath())
	}

	code, body := httpGet(t, u, "")
	if code != http.StatusOK || !bytes.Equal(body, data) {
		t.Fatalf("full read: code %d len %d match %v", code, len(body), bytes.Equal(body, data))
	}
	// Early pieces were evicted; a range request near the start must refetch them.
	code, body = httpGet(t, u, "bytes=100-70000")
	if code != http.StatusPartialContent || !bytes.Equal(body, data[100:70001]) {
		t.Fatalf("range read: code %d len %d", code, len(body))
	}
	stateMu.Lock()
	st := currentSession.storage
	stateMu.Unlock()
	if used := st.usedBytes(); used > defaultRAMCacheBytes+pieceLen {
		t.Fatalf("ram usage %d exceeds cap %d", used, defaultRAMCacheBytes)
	}

	seen := socks.seen()
	var sawTracker, sawPeer bool
	for _, s := range seen {
		if s == "localhost:"+trURL.Port() {
			sawTracker = true
		}
		if s == net.JoinHostPort("127.0.0.1", strconv.Itoa(seedPort)) {
			sawPeer = true
		}
		if strings.HasSuffix(s, ":1") {
			t.Fatalf("udp tracker reached via proxy: %v", seen)
		}
	}
	if !sawTracker || !sawPeer {
		t.Fatalf("expected tracker (by hostname) and peer via proxy, saw %v", seen)
	}

	Stop()
	Stop() // idempotent
	if _, err := http.Get(u); err == nil {
		t.Fatal("server still up after Stop")
	}
}

func TestSOCKS5BadCredentialsFailClosed(t *testing.T) {
	old := metadataTimeout
	metadataTimeout = 1500 * time.Millisecond
	defer func() { metadataTimeout = old }()
	socks := startSOCKS(t, "alice", "right")
	tr := startTracker(t, 1)
	_, err := StartStream(strings.Repeat("ab", 20), -1, "tracker:"+tr.URL+"/announce", "127.0.0.1", socks.port(), "alice", "wrong-pass")
	if err == nil {
		t.Fatal("expected failure")
	}
	if strings.Contains(err.Error(), "wrong-pass") {
		t.Fatal("password leaked")
	}
	socks.mu.Lock()
	fails := socks.authFails
	socks.mu.Unlock()
	if fails == 0 {
		t.Fatal("tracker was not contacted through the proxy")
	}
}

func TestStopCancelsInFlightStart(t *testing.T) {
	socks := startSOCKS(t, "u", "p")
	errc := make(chan error, 1)
	go func() {
		_, err := StartStream(strings.Repeat("cd", 20), -1, "", "127.0.0.1", socks.port(), "u", "p")
		errc <- err
	}()
	time.Sleep(200 * time.Millisecond)
	start := time.Now()
	Stop()
	select {
	case err := <-errc:
		if !errors.Is(err, errStopped) {
			t.Fatalf("got %v", err)
		}
		if time.Since(start) > 3*time.Second {
			t.Fatal("stop too slow")
		}
	case <-time.After(5 * time.Second):
		t.Fatal("StartStream not cancelled by Stop")
	}
	Stop()
}

func TestNewStartStopsPrevious(t *testing.T) {
	socks := startSOCKS(t, "u", "p")
	errc := make(chan error, 1)
	go func() {
		_, err := StartStream(strings.Repeat("ef", 20), -1, "", "127.0.0.1", socks.port(), "u", "p")
		errc <- err
	}()
	time.Sleep(200 * time.Millisecond)
	// A second start with an invalid port still validates first and does not cancel.
	if _, err := StartStream(strings.Repeat("ef", 20), -1, "", "127.0.0.1", 0, "u", "p"); err == nil {
		t.Fatal("invalid port accepted")
	}
	go func() {
		time.Sleep(300 * time.Millisecond)
		Stop()
	}()
	_, _ = StartStream(strings.Repeat("12", 20), -1, "", "127.0.0.1", socks.port(), "u", "p")
	select {
	case err := <-errc:
		if !errors.Is(err, errStopped) {
			t.Fatalf("first start: %v", err)
		}
	case <-time.After(5 * time.Second):
		t.Fatal("first StartStream not cancelled by second")
	}
}
