package TorrentEngine

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"net/url"
	"path"
	"strings"
	"time"
)

// streamReaderReadahead is the per-request readahead; it is clamped to the RAM budget.
const streamReaderReadahead int64 = 16 << 20

// openFunc returns a fresh reader for one HTTP request. The reader must stop blocking when ctx
// is done.
type openFunc func(ctx context.Context) (io.ReadSeekCloser, error)

type streamServer struct {
	ln       net.Listener
	srv      *http.Server
	token    string
	filename string
	open     openFunc
	modTime  time.Time
}

func newToken() (string, error) {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	return hex.EncodeToString(b[:]), nil
}

// newStreamHandler builds the handler without a listener (used directly by tests).
func newStreamHandler(token, filename string, open openFunc) *streamServer {
	return &streamServer{token: token, filename: filename, open: open, modTime: time.Now()}
}

// startStreamServer listens on loopback with a random port and token.
func startStreamServer(filename string, open openFunc) (*streamServer, error) {
	token, err := newToken()
	if err != nil {
		return nil, fmt.Errorf("generating token: %w", err)
	}
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, fmt.Errorf("listening: %w", err)
	}
	s := newStreamHandler(token, filename, open)
	s.ln = ln
	s.srv = &http.Server{
		Handler:           s,
		ReadHeaderTimeout: 10 * time.Second,
		ErrorLog:          log.New(io.Discard, "", 0),
	}
	go func() { _ = s.srv.Serve(ln) }()
	return s, nil
}

func (s *streamServer) URL() string {
	port := s.ln.Addr().(*net.TCPAddr).Port
	return fmt.Sprintf("http://127.0.0.1:%d/s/%s/%s", port, s.token, url.PathEscape(s.filename))
}

func (s *streamServer) Close() {
	if s.srv != nil {
		_ = s.srv.Close()
	}
}

func (s *streamServer) authorized(p string) bool {
	rest, ok := strings.CutPrefix(p, "/s/")
	if !ok {
		return false
	}
	tok, name, ok := strings.Cut(rest, "/")
	if !ok || name == "" {
		return false
	}
	return len(tok) == len(s.token) && subtle.ConstantTimeCompare([]byte(tok), []byte(s.token)) == 1
}

func (s *streamServer) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r.URL.Path) {
		http.NotFound(w, r)
		return
	}
	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.Header().Set("Allow", "GET, HEAD")
		http.Error(w, "method not allowed", http.StatusMethodNotAllowed)
		return
	}
	rd, err := s.open(r.Context())
	if err != nil {
		http.Error(w, "stream unavailable", http.StatusServiceUnavailable)
		return
	}
	defer rd.Close()
	w.Header().Set("Content-Type", contentTypeFor(s.filename))
	w.Header().Set("Cache-Control", "no-store")
	http.ServeContent(w, r, s.filename, s.modTime, rd)
}

var contentTypes = map[string]string{
	".mkv":  "video/x-matroska",
	".mk3d": "video/x-matroska",
	".mp4":  "video/mp4",
	".m4v":  "video/mp4",
	".mov":  "video/quicktime",
	".webm": "video/webm",
	".avi":  "video/x-msvideo",
	".ts":   "video/mp2t",
	".m2ts": "video/mp2t",
	".mts":  "video/mp2t",
	".mpg":  "video/mpeg",
	".mpeg": "video/mpeg",
	".wmv":  "video/x-ms-wmv",
	".flv":  "video/x-flv",
	".ogv":  "video/ogg",
	".3gp":  "video/3gpp",
	".mp3":  "audio/mpeg",
	".m4a":  "audio/mp4",
	".flac": "audio/flac",
	".srt":  "application/x-subrip",
	".vtt":  "text/vtt",
}

func contentTypeFor(name string) string {
	if ct, ok := contentTypes[strings.ToLower(path.Ext(name))]; ok {
		return ct
	}
	return "application/octet-stream"
}

func isVideoName(name string) bool {
	return strings.HasPrefix(contentTypeFor(name), "video/")
}
