package TorrentEngine

import (
	"errors"
	"net"
	"strconv"

	"github.com/anacrolix/torrent"
	"golang.org/x/net/proxy"
)

// Proxy mode routing (audited against anacrolix/torrent v1.66.2):
//   - Peer connections: listeners are disabled (DisableTCP/DisableUTP, no sockets are opened), so
//     the only entry in Client.dialers is the SOCKS5 NetworkDialer added after NewClient.
//     Holepunch rendezvous only re-dials through those same dialers.
//   - HTTP(S) trackers: tracker/http builds an http.Transport from TrackerDialContext and
//     HTTPProxy; with HTTPProxy == nil no environment proxy is consulted and the "host:port" is
//     handed to the SOCKS5 dialer unresolved, so DNS happens at the proxy.
//   - UDP trackers: dropped from the list; TrackerListenPacket errors as a backstop.
//   - Client http.Client (metainfo sources, webseeds): HTTPDialContext is the SOCKS5 dialer and
//     webseeds are disabled.
//   - DHT, LSD (bep14), UPnP/NAT-PMP, webtorrent/WebRTC: disabled via NoDHT,
//     LocalServiceDiscovery == nil, NoDefaultPortForwarding, DisableWebtorrent.
//   - ListenPacket errors so uTP/DHT can never open a UDP socket.

var errUDPDisabled = errors.New("udp disabled in proxy mode")

func errListenPacket(string, string) (net.PacketConn, error) { return nil, errUDPDisabled }

// newSOCKS5Dialer builds a SOCKS5 context dialer. Credentials are only used when user is
// non-empty, and never appear in returned errors.
func newSOCKS5Dialer(host string, port int, user, pass string) (proxy.ContextDialer, error) {
	if host == "" {
		return nil, errors.New("proxy host is empty")
	}
	if port < 1 || port > 65535 {
		return nil, errors.New("invalid proxy port")
	}
	var auth *proxy.Auth
	if user != "" {
		auth = &proxy.Auth{User: user, Password: pass}
	}
	d, err := proxy.SOCKS5("tcp", net.JoinHostPort(host, strconv.Itoa(port)), auth, proxy.Direct)
	if err != nil {
		return nil, errors.New("cannot create socks5 dialer")
	}
	cd, ok := d.(proxy.ContextDialer)
	if !ok {
		return nil, errors.New("socks5 dialer lacks context support")
	}
	return cd, nil
}

// applyProxyConfig locks the client config down so every connection goes through dialer.
func applyProxyConfig(cfg *torrent.ClientConfig, dialer proxy.ContextDialer) {
	cfg.DisableTCP = true
	cfg.DisableUTP = true
	cfg.NoDHT = true
	cfg.DisableIPv6 = true
	cfg.DisableWebtorrent = true
	cfg.DisableWebseeds = true
	cfg.AcceptPeerConnections = false
	cfg.DialForPeerConns = false
	cfg.LocalServiceDiscovery = nil
	cfg.NoDefaultPortForwarding = true
	cfg.PeriodicallyAnnounceTorrentsToDht = false
	cfg.HTTPProxy = nil
	cfg.TrackerDialContext = dialer.DialContext
	cfg.HTTPDialContext = dialer.DialContext
	cfg.TrackerListenPacket = errListenPacket
	cfg.ListenPacket = errListenPacket
}
