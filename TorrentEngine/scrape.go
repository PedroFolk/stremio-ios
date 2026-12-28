package TorrentEngine

import (
	"context"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"time"

	"github.com/anacrolix/torrent/bencode"
	"github.com/anacrolix/torrent/metainfo"
	"golang.org/x/net/proxy"
)

// Tracker scrape (BEP 48 over HTTP(S), BEP 15 over UDP) to estimate swarm health before playback.
// It is independent of StartStream/Stop: it never touches the playback session, never opens a
// peer connection, and never downloads torrent data. Everything stays in RAM.
//
// Proxy mode follows the same rules as streaming (see socks5.go): HTTP(S) trackers only, every
// connection through the SOCKS5 dialer with the hostname unresolved (DNS at the proxy), and no
// UDP at all.

const (
	defaultScrapeTimeout = 2500 * time.Millisecond
	minScrapeTimeout     = 200 * time.Millisecond
	maxScrapeTimeout     = 5 * time.Second
	maxScrapeHashes      = 50 // also below the ~74 hash limit of a single UDP scrape packet
	maxScrapeTrackers    = 12
	scrapeConcurrency    = 6
	maxScrapeBodyBytes   = 1 << 20
	udpProtocolID        = 0x41727101980
	udpActionConnect     = 0
	udpActionScrape      = 2
	udpActionError       = 3
)

// scrapeCount is the JSON value reported per info hash.
type scrapeCount struct {
	Seeders  int  `json:"seeders"`
	Leechers int  `json:"leechers"`
	Known    bool `json:"known"`
}

type scrapeStats struct {
	seeders, leechers, downloaded int
}

// answered reports whether a tracker actually knows the torrent. Many public trackers answer
// with an all-zero entry for hashes they have never seen, which must stay "unknown" rather than
// turn into a confident "0 peers".
func (s scrapeStats) answered() bool {
	return s.seeders > 0 || s.leechers > 0 || s.downloaded > 0
}

// ScrapePeers asks trackers for seeder/leecher counts of up to 50 comma-separated info hashes and
// returns JSON like {"<hash>":{"seeders":N,"leechers":M,"known":true}}. Every valid requested
// hash appears in the result; "known" is false when no tracker reported it. timeoutMs bounds the
// whole call (default 2500, clamped to 200...5000). It never returns an error: failures simply
// leave hashes unknown.
func ScrapePeers(infoHashesCSV string, trackersCSV string, proxyHost string, proxyPort int, proxyUser string, proxyPass string, timeoutMs int) string {
	hashes := parseScrapeHashes(infoHashesCSV)
	result := make(map[string]scrapeCount, len(hashes))
	for _, h := range hashes {
		result[h.HexString()] = scrapeCount{}
	}
	if len(hashes) > 0 {
		proxied := proxyHost != ""
		trackers := parseTrackers(trackersCSV, proxied)
		if len(trackers) > maxScrapeTrackers {
			trackers = trackers[:maxScrapeTrackers]
		}
		var dialer proxy.ContextDialer
		if proxied {
			// Fail closed: with a broken proxy configuration nothing is contacted.
			if d, err := newSOCKS5Dialer(proxyHost, proxyPort, proxyUser, proxyPass); err == nil {
				dialer = d
			} else {
				trackers = nil
			}
		}
		ctx, cancel := context.WithTimeout(context.Background(), scrapeTimeout(timeoutMs))
		defer cancel()
		for hex, stats := range scrapeAll(ctx, hashes, trackers, dialer) {
			result[hex] = scrapeCount{Seeders: stats.seeders, Leechers: stats.leechers, Known: true}
		}
	}
	out, err := json.Marshal(result)
	if err != nil {
		return "{}"
	}
	return string(out)
}

func scrapeTimeout(ms int) time.Duration {
	if ms <= 0 {
		return defaultScrapeTimeout
	}
	d := time.Duration(ms) * time.Millisecond
	return min(max(d, minScrapeTimeout), maxScrapeTimeout)
}

func parseScrapeHashes(csv string) []metainfo.Hash {
	var out []metainfo.Hash
	seen := make(map[metainfo.Hash]struct{})
	for _, raw := range strings.Split(csv, ",") {
		h, err := parseInfoHash(raw)
		if err != nil {
			continue
		}
		if _, ok := seen[h]; ok {
			continue
		}
		seen[h] = struct{}{}
		out = append(out, h)
		if len(out) == maxScrapeHashes {
			break
		}
	}
	return out
}

// scrapeAll queries every tracker concurrently and keeps, per hash, the best counts any tracker
// reported. It returns when all trackers finished or ctx expired.
func scrapeAll(ctx context.Context, hashes []metainfo.Hash, trackers []string, dialer proxy.ContextDialer) map[string]scrapeStats {
	var (
		mu     sync.Mutex
		merged = make(map[string]scrapeStats)
		wg     sync.WaitGroup
		sem    = make(chan struct{}, scrapeConcurrency)
	)
	client := scrapeHTTPClient(dialer)
	defer client.CloseIdleConnections()
	for _, tracker := range trackers {
		u, err := url.Parse(tracker)
		if err != nil {
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			select {
			case sem <- struct{}{}:
				defer func() { <-sem }()
			case <-ctx.Done():
				return
			}
			var (
				stats map[metainfo.Hash]scrapeStats
				err   error
			)
			switch u.Scheme {
			case "http", "https":
				stats, err = scrapeHTTP(ctx, client, u, hashes)
			case "udp":
				if dialer != nil {
					return // never UDP in proxy mode
				}
				stats, err = scrapeUDP(ctx, u.Host, hashes)
			default:
				return
			}
			if err != nil {
				return
			}
			mu.Lock()
			defer mu.Unlock()
			for h, s := range stats {
				if !s.answered() {
					continue
				}
				key := h.HexString()
				cur := merged[key]
				merged[key] = scrapeStats{
					seeders:    max(cur.seeders, s.seeders),
					leechers:   max(cur.leechers, s.leechers),
					downloaded: max(cur.downloaded, s.downloaded),
				}
			}
		}()
	}
	done := make(chan struct{})
	go func() { wg.Wait(); close(done) }()
	select {
	case <-done:
	case <-ctx.Done():
	}
	mu.Lock()
	defer mu.Unlock()
	out := make(map[string]scrapeStats, len(merged))
	for k, v := range merged {
		out[k] = v
	}
	return out
}

func scrapeHTTPClient(dialer proxy.ContextDialer) *http.Client {
	transport := &http.Transport{
		Proxy:                  nil, // never consult environment proxies
		DisableKeepAlives:      true,
		MaxResponseHeaderBytes: 64 << 10,
		TLSHandshakeTimeout:    maxScrapeTimeout,
	}
	if dialer != nil {
		// The SOCKS5 dialer receives "host:port" unresolved, so DNS happens at the proxy.
		transport.DialContext = dialer.DialContext
	} else {
		transport.DialContext = (&net.Dialer{}).DialContext
	}
	return &http.Client{
		Transport: transport,
		// A redirect could leave the tracker host; scrape answers never need one.
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
}

// httpScrapeURL converts an announce URL to its scrape URL (BEP 48): the last path segment must
// start with "announce", which is replaced by "scrape". Otherwise the tracker can't scrape.
func httpScrapeURL(announce *url.URL) (*url.URL, bool) {
	i := strings.LastIndex(announce.Path, "/")
	if i < 0 || !strings.HasPrefix(announce.Path[i+1:], "announce") {
		return nil, false
	}
	u := *announce
	u.Path = announce.Path[:i+1] + "scrape" + strings.TrimPrefix(announce.Path[i+1:], "announce")
	u.RawPath = ""
	u.Fragment = ""
	return &u, true
}

type httpScrapeResponse struct {
	Files map[string]struct {
		Complete   int `bencode:"complete"`
		Incomplete int `bencode:"incomplete"`
		Downloaded int `bencode:"downloaded"`
	} `bencode:"files"`
}

func scrapeHTTP(ctx context.Context, client *http.Client, announce *url.URL, hashes []metainfo.Hash) (map[metainfo.Hash]scrapeStats, error) {
	u, ok := httpScrapeURL(announce)
	if !ok {
		return nil, errors.New("tracker does not support scrape")
	}
	var query strings.Builder
	query.WriteString(u.RawQuery)
	for _, h := range hashes {
		if query.Len() > 0 {
			query.WriteByte('&')
		}
		query.WriteString("info_hash=")
		query.WriteString(url.QueryEscape(string(h[:])))
	}
	u.RawQuery = query.String()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u.String(), nil)
	if err != nil {
		return nil, err
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, errors.New("scrape http status " + resp.Status)
	}
	body, err := io.ReadAll(io.LimitReader(resp.Body, maxScrapeBodyBytes))
	if err != nil {
		return nil, err
	}
	var decoded httpScrapeResponse
	if err := bencode.Unmarshal(body, &decoded); err != nil {
		return nil, err
	}
	out := make(map[metainfo.Hash]scrapeStats, len(decoded.Files))
	for key, file := range decoded.Files {
		if len(key) != 20 {
			continue
		}
		var h metainfo.Hash
		copy(h[:], key)
		out[h] = scrapeStats{seeders: max(file.Complete, 0), leechers: max(file.Incomplete, 0), downloaded: max(file.Downloaded, 0)}
	}
	return out, nil
}

// scrapeUDP performs a BEP 15 connect + scrape exchange. Only used when not proxied.
func scrapeUDP(ctx context.Context, hostPort string, hashes []metainfo.Hash) (map[metainfo.Hash]scrapeStats, error) {
	conn, err := (&net.Dialer{}).DialContext(ctx, "udp", hostPort)
	if err != nil {
		return nil, err
	}
	defer conn.Close()
	if deadline, ok := ctx.Deadline(); ok {
		_ = conn.SetDeadline(deadline)
	}
	stop := context.AfterFunc(ctx, func() { _ = conn.SetDeadline(time.Unix(1, 0)) })
	defer stop()

	tx, err := randomTransactionID()
	if err != nil {
		return nil, err
	}
	connect := make([]byte, 16)
	binary.BigEndian.PutUint64(connect[0:], udpProtocolID)
	binary.BigEndian.PutUint32(connect[8:], udpActionConnect)
	binary.BigEndian.PutUint32(connect[12:], tx)
	resp, err := udpExchange(conn, connect, tx, 16)
	if err != nil {
		return nil, err
	}
	connectionID := binary.BigEndian.Uint64(resp[8:16])

	if tx, err = randomTransactionID(); err != nil {
		return nil, err
	}
	scrape := make([]byte, 16, 16+20*len(hashes))
	binary.BigEndian.PutUint64(scrape[0:], connectionID)
	binary.BigEndian.PutUint32(scrape[8:], udpActionScrape)
	binary.BigEndian.PutUint32(scrape[12:], tx)
	for _, h := range hashes {
		scrape = append(scrape, h[:]...)
	}
	resp, err = udpExchange(conn, scrape, tx, 8)
	if err != nil {
		return nil, err
	}
	out := make(map[metainfo.Hash]scrapeStats, len(hashes))
	body := resp[8:]
	for i, h := range hashes {
		if len(body) < (i+1)*12 {
			break
		}
		entry := body[i*12 : (i+1)*12]
		out[h] = scrapeStats{
			seeders:    int(binary.BigEndian.Uint32(entry[0:4]) & 0x7fffffff),
			downloaded: int(binary.BigEndian.Uint32(entry[4:8]) & 0x7fffffff),
			leechers:   int(binary.BigEndian.Uint32(entry[8:12]) & 0x7fffffff),
		}
	}
	return out, nil
}

// udpExchange sends req and waits for a reply carrying the same transaction id (other datagrams
// are ignored). The connection deadline bounds the wait.
func udpExchange(conn net.Conn, req []byte, tx uint32, minLen int) ([]byte, error) {
	if _, err := conn.Write(req); err != nil {
		return nil, err
	}
	expected := binary.BigEndian.Uint32(req[8:12])
	buf := make([]byte, 2048)
	for {
		n, err := conn.Read(buf)
		if err != nil {
			return nil, err
		}
		if n < 8 || binary.BigEndian.Uint32(buf[4:8]) != tx {
			continue
		}
		action := binary.BigEndian.Uint32(buf[0:4])
		if action == udpActionError {
			return nil, errors.New("udp tracker error")
		}
		if action != expected || n < minLen {
			return nil, errors.New("unexpected udp tracker response")
		}
		return append([]byte(nil), buf[:n]...), nil
	}
}

func randomTransactionID() (uint32, error) {
	var b [4]byte
	if _, err := rand.Read(b[:]); err != nil {
		return 0, err
	}
	return binary.BigEndian.Uint32(b[:]), nil
}
