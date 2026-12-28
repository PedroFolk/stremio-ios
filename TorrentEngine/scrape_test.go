package TorrentEngine

import (
	"encoding/binary"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/anacrolix/torrent/metainfo"
)

func hashOf(b byte) metainfo.Hash {
	var h metainfo.Hash
	for i := range h {
		h[i] = b
	}
	return h
}

func decodeScrape(t *testing.T, raw string) map[string]scrapeCount {
	t.Helper()
	var out map[string]scrapeCount
	if err := json.Unmarshal([]byte(raw), &out); err != nil {
		t.Fatalf("bad json %q: %v", raw, err)
	}
	return out
}

// startScrapeTracker serves BEP 48 scrape responses from counts (seeders, leechers per hash).
func startScrapeTracker(t *testing.T, counts map[metainfo.Hash][2]int, hits *atomic.Int32) *httptest.Server {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if hits != nil {
			hits.Add(1)
		}
		if r.URL.Path != "/scrape" {
			http.NotFound(w, r)
			return
		}
		var b strings.Builder
		b.WriteString("d5:filesd")
		for _, raw := range r.URL.Query()["info_hash"] {
			var h metainfo.Hash
			copy(h[:], raw)
			c := counts[h] // unknown hashes get an all-zero entry, like real public trackers
			fmt.Fprintf(&b, "20:%sd8:completei%de10:downloadedi%de10:incompletei%dee", raw, c[0], c[0], c[1])
		}
		b.WriteString("ee")
		_, _ = w.Write([]byte(b.String()))
	}))
	t.Cleanup(srv.Close)
	return srv
}

// startUDPScrapeTracker is a minimal BEP 15 tracker answering connect and scrape.
func startUDPScrapeTracker(t *testing.T, counts map[metainfo.Hash][2]int) (string, *atomic.Int32) {
	pc, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { pc.Close() })
	var packets atomic.Int32
	const connID = 0x1122334455667788
	go func() {
		buf := make([]byte, 2048)
		for {
			n, addr, err := pc.ReadFrom(buf)
			if err != nil {
				return
			}
			packets.Add(1)
			if n < 16 {
				continue
			}
			action := binary.BigEndian.Uint32(buf[8:12])
			tx := buf[12:16]
			switch {
			case action == udpActionConnect && binary.BigEndian.Uint64(buf[0:8]) == udpProtocolID:
				resp := make([]byte, 16)
				copy(resp[4:8], tx)
				binary.BigEndian.PutUint64(resp[8:], connID)
				_, _ = pc.WriteTo(resp, addr)
			case action == udpActionScrape && binary.BigEndian.Uint64(buf[0:8]) == connID:
				resp := make([]byte, 8)
				binary.BigEndian.PutUint32(resp[0:], udpActionScrape)
				copy(resp[4:8], tx)
				for off := 16; off+20 <= n; off += 20 {
					var h metainfo.Hash
					copy(h[:], buf[off:off+20])
					c := counts[h]
					entry := make([]byte, 12)
					binary.BigEndian.PutUint32(entry[0:], uint32(c[0]))
					binary.BigEndian.PutUint32(entry[4:], uint32(c[0]))
					binary.BigEndian.PutUint32(entry[8:], uint32(c[1]))
					resp = append(resp, entry...)
				}
				_, _ = pc.WriteTo(resp, addr)
			}
		}
	}()
	return "udp://" + pc.LocalAddr().String() + "/announce", &packets
}

func TestHTTPScrapeURL(t *testing.T) {
	cases := map[string]string{
		"http://t.example/announce":           "http://t.example/scrape",
		"http://t.example/x/announce.php":     "http://t.example/x/scrape.php",
		"http://t.example/announce?passkey=1": "http://t.example/scrape?passkey=1",
		"http://t.example/a":                  "",
		"http://t.example/announce/x":         "",
	}
	for in, want := range cases {
		u, _ := url.Parse(in)
		got, ok := httpScrapeURL(u)
		if want == "" {
			if ok {
				t.Errorf("%s: expected not scrapable, got %s", in, got)
			}
			continue
		}
		if !ok || got.String() != want {
			t.Errorf("%s: got %v %v want %s", in, got, ok, want)
		}
	}
}

func TestScrapeHTTPAndUDPMergesBestCounts(t *testing.T) {
	healthy, dead, unknown := hashOf(1), hashOf(2), hashOf(3)
	httpTracker := startScrapeTracker(t, map[metainfo.Hash][2]int{healthy: {42, 7}}, nil)
	udpTracker, _ := startUDPScrapeTracker(t, map[metainfo.Hash][2]int{healthy: {100, 3}})
	// A dead torrent the tracker knows about: no seeders, but it was downloaded before.
	deadTracker := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw := string(dead[:])
		fmt.Fprintf(w, "d5:filesd20:%sd8:completei0e10:downloadedi9e10:incompletei0eeee", raw)
	}))
	defer deadTracker.Close()

	csv := strings.Join([]string{healthy.HexString(), strings.ToUpper(dead.HexString()), unknown.HexString(), "junk", healthy.HexString()}, ",")
	trackers := "tracker:" + httpTracker.URL + "/announce," + udpTracker + "," + deadTracker.URL + "/announce"
	got := decodeScrape(t, ScrapePeers(csv, trackers, "", 0, "", "", 2000))

	if len(got) != 3 {
		t.Fatalf("expected 3 hashes, got %v", got)
	}
	if c := got[healthy.HexString()]; !c.Known || c.Seeders != 100 || c.Leechers != 7 {
		t.Fatalf("healthy: %+v", c)
	}
	if c := got[dead.HexString()]; !c.Known || c.Seeders != 0 {
		t.Fatalf("dead: %+v", c)
	}
	if c := got[unknown.HexString()]; c.Known {
		t.Fatalf("all-zero entries must stay unknown: %+v", c)
	}
}

func TestScrapeNoTrackersOrHashes(t *testing.T) {
	if got := ScrapePeers("", "", "", 0, "", "", 500); got != "{}" {
		t.Fatalf("got %s", got)
	}
	h := hashOf(9)
	got := decodeScrape(t, ScrapePeers(h.HexString(), "dht:abc,ws://x/announce", "", 0, "", "", 500))
	if c, ok := got[h.HexString()]; !ok || c.Known {
		t.Fatalf("expected unknown entry, got %v", got)
	}
}

func TestScrapeRespectsTimeout(t *testing.T) {
	release := make(chan struct{})
	var once sync.Once
	slow := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-release:
		case <-r.Context().Done():
		}
	}))
	defer func() { once.Do(func() { close(release) }); slow.Close() }()
	// A UDP "tracker" that never answers.
	pc, err := net.ListenPacket("udp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer pc.Close()

	h := hashOf(4)
	start := time.Now()
	raw := ScrapePeers(h.HexString(), "tracker:"+slow.URL+"/announce,udp://"+pc.LocalAddr().String()+"/announce", "", 0, "", "", 300)
	if elapsed := time.Since(start); elapsed > 2*time.Second {
		t.Fatalf("scrape took %v", elapsed)
	}
	if c := decodeScrape(t, raw)[h.HexString()]; c.Known {
		t.Fatalf("expected unknown, got %+v", c)
	}
	once.Do(func() { close(release) })
}

func TestScrapeThroughSOCKS5SkipsUDP(t *testing.T) {
	h := hashOf(5)
	tr := startScrapeTracker(t, map[metainfo.Hash][2]int{h: {12, 1}}, nil)
	trURL, _ := url.Parse(tr.URL)
	udpTracker, udpPackets := startUDPScrapeTracker(t, map[metainfo.Hash][2]int{h: {500, 1}})
	socks := startSOCKS(t, "alice", "s3cret")

	trackers := "tracker:http://localhost:" + trURL.Port() + "/announce," + udpTracker
	got := decodeScrape(t, ScrapePeers(h.HexString(), trackers, "127.0.0.1", socks.port(), "alice", "s3cret", 2000))
	if c := got[h.HexString()]; !c.Known || c.Seeders != 12 {
		t.Fatalf("expected HTTP count via proxy, got %+v", c)
	}
	if n := udpPackets.Load(); n != 0 {
		t.Fatalf("udp tracker contacted in proxy mode (%d packets)", n)
	}
	var sawTracker bool
	for _, s := range socks.seen() {
		if s == "localhost:"+trURL.Port() {
			sawTracker = true // hostname unresolved: DNS at the proxy
		}
	}
	if !sawTracker {
		t.Fatalf("tracker not reached through proxy by hostname: %v", socks.seen())
	}
}

func TestScrapeBadProxyFailsClosed(t *testing.T) {
	h := hashOf(6)
	var hits atomic.Int32
	tr := startScrapeTracker(t, map[metainfo.Hash][2]int{h: {3, 0}}, &hits)
	got := decodeScrape(t, ScrapePeers(h.HexString(), "tracker:"+tr.URL+"/announce", "127.0.0.1", 0, "", "", 500))
	if c := got[h.HexString()]; c.Known {
		t.Fatalf("expected unknown with invalid proxy, got %+v", c)
	}
	if hits.Load() != 0 {
		t.Fatal("tracker contacted directly despite proxy mode")
	}
}

func TestScrapeDoesNotTouchStreamSession(t *testing.T) {
	stateMu.Lock()
	before := currentSession
	stateMu.Unlock()
	ScrapePeers(hashOf(7).HexString(), "", "", 0, "", "", 200)
	stateMu.Lock()
	after := currentSession
	stateMu.Unlock()
	if before != after {
		t.Fatal("scrape changed the playback session")
	}
}
