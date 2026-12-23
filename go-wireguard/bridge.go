package main

/*
#include <stdlib.h>
*/
import "C"

import (
	"bufio"
	"context"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/netip"
	"strconv"
	"strings"
	"sync"
	"time"
	"unsafe"

	"golang.zx2c4.com/wireguard/conn"
	"golang.zx2c4.com/wireguard/device"
	"golang.zx2c4.com/wireguard/tun/netstack"
)

type parsedPeer struct {
	publicKey           string
	presharedKey        string
	endpoint            string
	allowedIPs          []netip.Prefix
	persistentKeepalive int
}

type parsedConfig struct {
	privateKey     string
	addresses      []netip.Prefix
	dns            []netip.Addr
	mtu            int
	peers          []parsedPeer
	ipv4FullTunnel bool
}

type activeTunnel struct {
	dev            *device.Device
	tnet           *netstack.Net
	listener       net.Listener
	port           int
	startedAtMs    int64
	allowedIPs     []netip.Prefix
	ipv4FullTunnel bool
	cancel         context.CancelFunc
}

var (
	mu      sync.Mutex
	current *activeTunnel
)

func b64KeyToHex(s string) (string, error) {
	raw, err := base64.StdEncoding.DecodeString(strings.TrimSpace(s))
	if err != nil || len(raw) != 32 {
		return "", errors.New("invalid WireGuard key")
	}
	return hex.EncodeToString(raw), nil
}

func parseWireGuardConf(conf string) (*parsedConfig, error) {
	cfg := &parsedConfig{mtu: 1280}
	section := ""
	var curPeer *parsedPeer

	lines := strings.Split(strings.ReplaceAll(conf, "\r\n", "\n"), "\n")
	for _, raw := range lines {
		line := strings.TrimSpace(raw)
		if idx := strings.IndexByte(line, '#'); idx >= 0 {
			line = strings.TrimSpace(line[:idx])
		}
		if line == "" {
			continue
		}
		if strings.HasPrefix(line, "[") && strings.HasSuffix(line, "]") {
			sec := strings.ToLower(strings.TrimSpace(line[1 : len(line)-1]))
			switch sec {
			case "interface":
				section = "interface"
				curPeer = nil
			case "peer":
				section = "peer"
				cfg.peers = append(cfg.peers, parsedPeer{persistentKeepalive: 25})
				curPeer = &cfg.peers[len(cfg.peers)-1]
			default:
				return nil, fmt.Errorf("알 수 없는 섹션: %s", sec)
			}
			continue
		}

		eq := strings.IndexByte(line, '=')
		if eq < 0 {
			return nil, errors.New("WireGuard 설정 형식을 확인하세요.")
		}
		key := strings.ToLower(strings.TrimSpace(line[:eq]))
		val := strings.TrimSpace(line[eq+1:])

		switch section {
		case "interface":
			switch key {
			case "privatekey":
				h, err := b64KeyToHex(val)
				if err != nil {
					return nil, errors.New("PrivateKey 형식을 확인하세요.")
				}
				cfg.privateKey = h
			case "address":
				for _, part := range strings.Split(val, ",") {
					p := strings.TrimSpace(part)
					if p == "" {
						continue
					}
					if !strings.Contains(p, "/") {
						addr, err := netip.ParseAddr(p)
						if err != nil {
							return nil, errors.New("Interface Address 형식을 확인하세요.")
						}
						bits := 32
						if addr.Is6() {
							bits = 128
						}
						cfg.addresses = append(cfg.addresses, netip.PrefixFrom(addr, bits))
					} else {
						pfx, err := netip.ParsePrefix(p)
						if err != nil {
							return nil, errors.New("Interface Address 형식을 확인하세요.")
						}
						cfg.addresses = append(cfg.addresses, pfx)
					}
				}
			case "dns":
				for _, part := range strings.Split(val, ",") {
					p := strings.TrimSpace(part)
					if p == "" {
						continue
					}
					addr, err := netip.ParseAddr(p)
					if err != nil {
						return nil, errors.New("DNS 검색 도메인은 지원하지 않습니다.")
					}
					cfg.dns = append(cfg.dns, addr)
				}
			case "mtu":
				n, err := strconv.Atoi(val)
				if err != nil || n < 576 || n > 65535 {
					return nil, errors.New("MTU 값을 확인하세요.")
				}
				cfg.mtu = n
			case "includedapplications", "excludedapplications":
				return nil, errors.New("앱별 분할 설정은 지원하지 않습니다.")
			}
		case "peer":
			if curPeer == nil {
				return nil, errors.New("Peer 섹션이 잘못되었습니다.")
			}
			switch key {
			case "publickey":
				h, err := b64KeyToHex(val)
				if err != nil {
					return nil, errors.New("PublicKey 형식을 확인하세요.")
				}
				curPeer.publicKey = h
			case "presharedkey":
				h, err := b64KeyToHex(val)
				if err != nil {
					return nil, errors.New("PresharedKey 형식을 확인하세요.")
				}
				curPeer.presharedKey = h
			case "endpoint":
				curPeer.endpoint = val
			case "allowedips":
				for _, part := range strings.Split(val, ",") {
					p := strings.TrimSpace(part)
					if p == "" {
						continue
					}
					pfx, err := netip.ParsePrefix(p)
					if err != nil {
						return nil, errors.New("AllowedIPs 형식을 확인하세요.")
					}
					curPeer.allowedIPs = append(curPeer.allowedIPs, pfx)
				}
			case "persistentkeepalive":
				n, err := strconv.Atoi(val)
				if err != nil || n < 0 || n > 65535 {
					return nil, errors.New("PersistentKeepalive 값을 확인하세요.")
				}
				if n > 0 {
					curPeer.persistentKeepalive = n
				}
			}
		default:
			return nil, errors.New("WireGuard 설정 형식을 확인하세요.")
		}
	}

	if cfg.privateKey == "" || len(cfg.addresses) == 0 || len(cfg.peers) == 0 {
		return nil, errors.New("주소와 피어가 필요합니다.")
	}

	allV4 := true
	hasV4Default := false
	for _, p := range cfg.peers {
		if p.publicKey == "" {
			return nil, errors.New("피어마다 PublicKey가 필요합니다.")
		}
		if len(p.allowedIPs) == 0 {
			return nil, errors.New("피어마다 AllowedIPs가 필요합니다.")
		}
		if p.endpoint == "" {
			return nil, errors.New("피어마다 Endpoint가 필요합니다.")
		}
		for _, aip := range p.allowedIPs {
			if !aip.Addr().Is4() {
				allV4 = false
			} else if aip.Bits() == 0 {
				hasV4Default = true
			}
		}
	}
	cfg.ipv4FullTunnel = allV4 && hasV4Default

	if len(cfg.dns) > 0 && cfg.ipv4FullTunnel {
		v4dns := make([]netip.Addr, 0, len(cfg.dns))
		for _, d := range cfg.dns {
			if d.Is4() {
				v4dns = append(v4dns, d)
			}
		}
		if len(v4dns) == 0 {
			return nil, errors.New("IPv4 전체 터널에는 IPv4 DNS 서버를 지정하세요.")
		}
		cfg.dns = v4dns
	}

	return cfg, nil
}

func resolveEndpoint(endpoint string) (string, error) {
	host, port, err := net.SplitHostPort(endpoint)
	if err != nil {
		return "", errors.New("Endpoint 형식을 확인하세요.")
	}
	if ip, err := netip.ParseAddr(host); err == nil {
		return net.JoinHostPort(ip.String(), port), nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()
	ips, err := net.DefaultResolver.LookupIPAddr(ctx, host)
	if err != nil || len(ips) == 0 {
		return "", fmt.Errorf("Endpoint 주소를 해석하지 못했습니다: %s", host)
	}
	// Prefer IPv4 first for broad compatibility, fallback to IPv6
	for _, ip := range ips {
		if v4 := ip.IP.To4(); v4 != nil {
			return net.JoinHostPort(v4.String(), port), nil
		}
	}
	return net.JoinHostPort(ips[0].IP.String(), port), nil
}

func (t *activeTunnel) ipAllowed(addr netip.Addr) bool {
	addr = addr.Unmap()
	if t.ipv4FullTunnel && !addr.Is4() {
		return false
	}
	for _, pfx := range t.allowedIPs {
		if pfx.Contains(addr) {
			return true
		}
	}
	return false
}

func (t *activeTunnel) dialThroughTunnel(ctx context.Context, target string) (net.Conn, error) {
	host, port, err := net.SplitHostPort(target)
	if err != nil {
		return nil, err
	}
	if addr, err := netip.ParseAddr(host); err == nil {
		if !t.ipAllowed(addr) {
			return nil, errors.New("blocked by AllowedIPs")
		}
		return t.tnet.DialContext(ctx, "tcp", net.JoinHostPort(addr.String(), port))
	}

	lookupCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	addrs, err := t.tnet.LookupContextHost(lookupCtx, host)
	if err != nil || len(addrs) == 0 {
		return nil, fmt.Errorf("DNS lookup failed: %w", err)
	}

	var lastErr error
	for _, a := range addrs {
		ip, err := netip.ParseAddr(a)
		if err != nil {
			continue
		}
		if !t.ipAllowed(ip) {
			continue
		}
		c, err := t.tnet.DialContext(ctx, "tcp", net.JoinHostPort(ip.String(), port))
		if err == nil {
			return c, nil
		}
		lastErr = err
	}
	if lastErr == nil {
		lastErr = errors.New("no allowed IP for destination")
	}
	return nil, lastErr
}

func (t *activeTunnel) serveProxy(ctx context.Context) {
	for {
		clientConn, err := t.listener.Accept()
		if err != nil {
			return
		}
		go t.handleProxyConn(ctx, clientConn)
	}
}

func (t *activeTunnel) handleProxyConn(ctx context.Context, client net.Conn) {
	defer client.Close()
	_ = client.SetReadDeadline(time.Now().Add(15 * time.Second))
	br := bufio.NewReader(client)
	req, err := http.ReadRequest(br)
	if err != nil {
		return
	}
	_ = client.SetReadDeadline(time.Time{})

	if strings.EqualFold(req.Method, http.MethodConnect) {
		target := req.Host
		if _, _, splitErr := net.SplitHostPort(target); splitErr != nil {
			target = net.JoinHostPort(strings.Trim(target, "[]"), "443")
		}
		dialCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
		upstream, err := t.dialThroughTunnel(dialCtx, target)
		cancel()
		if err != nil {
			_, _ = io.WriteString(client, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
			return
		}
		defer upstream.Close()
		_, _ = io.WriteString(client, "HTTP/1.1 200 Connection Established\r\n\r\n")

		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			_, _ = io.Copy(upstream, br)
			if tc, ok := upstream.(interface{ CloseWrite() error }); ok {
				_ = tc.CloseWrite()
			}
		}()
		go func() {
			defer wg.Done()
			_, _ = io.Copy(client, upstream)
			if tc, ok := client.(interface{ CloseWrite() error }); ok {
				_ = tc.CloseWrite()
			}
		}()
		wg.Wait()
		return
	}

	// Plain HTTP fallback
	target := req.Host
	if target == "" && req.URL != nil {
		target = req.URL.Host
	}
	if _, _, splitErr := net.SplitHostPort(target); splitErr != nil {
		target = net.JoinHostPort(strings.Trim(target, "[]"), "80")
	}
	dialCtx, cancel := context.WithTimeout(ctx, 15*time.Second)
	upstream, err := t.dialThroughTunnel(dialCtx, target)
	cancel()
	if err != nil {
		_, _ = io.WriteString(client, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
		return
	}
	defer upstream.Close()
	req.RequestURI = ""
	req.Header.Del("Proxy-Connection")
	if err := req.Write(upstream); err != nil {
		return
	}
	_, _ = io.Copy(client, upstream)
}

func stopLocked() {
	if current == nil {
		return
	}
	if current.cancel != nil {
		current.cancel()
	}
	if current.listener != nil {
		_ = current.listener.Close()
	}
	if current.dev != nil {
		current.dev.Close()
	}
	current = nil
}

//export WGStart
func WGStart(confC *C.char) *C.char {
	confStr := C.GoString(confC)

	mu.Lock()
	stopLocked()
	mu.Unlock()

	cfg, err := parseWireGuardConf(confStr)
	if err != nil {
		return cJSON(map[string]any{"ok": false, "error": err.Error()})
	}

	localAddrs := make([]netip.Addr, 0, len(cfg.addresses))
	hasV4Addr := false
	hasV6Addr := false
	for _, pfx := range cfg.addresses {
		a := pfx.Addr().Unmap()
		localAddrs = append(localAddrs, a)
		if a.Is4() {
			hasV4Addr = true
		} else if a.Is6() {
			hasV6Addr = true
		}
	}
	dnsAddrs := cfg.dns
	if len(dnsAddrs) == 0 {
		if hasV4Addr {
			dnsAddrs = append(dnsAddrs, netip.MustParseAddr("1.1.1.1"))
		}
		if hasV6Addr && !cfg.ipv4FullTunnel {
			dnsAddrs = append(dnsAddrs, netip.MustParseAddr("2606:4700:4700::1111"))
		}
		if len(dnsAddrs) == 0 {
			dnsAddrs = []netip.Addr{netip.MustParseAddr("1.1.1.1")}
		}
	}

	var uapi strings.Builder
	uapi.WriteString("private_key=" + cfg.privateKey + "\n")
	uapi.WriteString("replace_peers=true\n")

	allAllowed := make([]netip.Prefix, 0)
	for _, p := range cfg.peers {
		resolved, err := resolveEndpoint(p.endpoint)
		if err != nil {
			return cJSON(map[string]any{"ok": false, "error": err.Error()})
		}
		uapi.WriteString("public_key=" + p.publicKey + "\n")
		if p.presharedKey != "" {
			uapi.WriteString("preshared_key=" + p.presharedKey + "\n")
		}
		uapi.WriteString("endpoint=" + resolved + "\n")
		for _, aip := range p.allowedIPs {
			uapi.WriteString("allowed_ip=" + aip.String() + "\n")
			allAllowed = append(allAllowed, aip)
		}
		uapi.WriteString(fmt.Sprintf("persistent_keepalive_interval=%d\n", p.persistentKeepalive))
	}

	tunDev, tnet, err := netstack.CreateNetTUN(localAddrs, dnsAddrs, cfg.mtu)
	if err != nil {
		return cJSON(map[string]any{"ok": false, "error": "터널 초기화 실패: " + err.Error()})
	}

	startedAtMs := time.Now().UnixMilli()
	dev := device.NewDevice(tunDev, conn.NewDefaultBind(), device.NewLogger(device.LogLevelSilent, ""))
	if err := dev.IpcSet(uapi.String()); err != nil {
		dev.Close()
		return cJSON(map[string]any{"ok": false, "error": "WireGuard 구성 적용 실패: " + err.Error()})
	}
	if err := dev.Up(); err != nil {
		dev.Close()
		return cJSON(map[string]any{"ok": false, "error": "WireGuard 시작 실패: " + err.Error()})
	}

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		dev.Close()
		return cJSON(map[string]any{"ok": false, "error": "로컬 프록시 시작 실패: " + err.Error()})
	}
	port := ln.Addr().(*net.TCPAddr).Port
	ctx, cancel := context.WithCancel(context.Background())

	at := &activeTunnel{
		dev:            dev,
		tnet:           tnet,
		listener:       ln,
		port:           port,
		startedAtMs:    startedAtMs,
		allowedIPs:     allAllowed,
		ipv4FullTunnel: cfg.ipv4FullTunnel,
		cancel:         cancel,
	}

	mu.Lock()
	current = at
	mu.Unlock()

	go at.serveProxy(ctx)

	return cJSON(map[string]any{
		"ok":          true,
		"port":        port,
		"startedAtMs": at.startedAtMs,
	})
}

//export WGStop
func WGStop() {
	mu.Lock()
	defer mu.Unlock()
	stopLocked()
}

//export WGRefresh
func WGRefresh() {
	mu.Lock()
	at := current
	mu.Unlock()
	if at != nil && at.dev != nil {
		_ = at.dev.BindUpdate()
	}
}

//export WGStatusJSON
func WGStatusJSON() *C.char {
	mu.Lock()
	at := current
	mu.Unlock()

	if at == nil {
		return cJSON(map[string]any{
			"running":         false,
			"port":            0,
			"startedAtMs":     int64(0),
			"lastHandshakeMs": int64(0),
			"rxBytes":         int64(0),
			"txBytes":         int64(0),
		})
	}

	var maxSec, maxNsec, rxTotal, txTotal int64
	if ipc, err := at.dev.IpcGet(); err == nil {
		var curSec int64
		for _, line := range strings.Split(ipc, "\n") {
			if strings.HasPrefix(line, "last_handshake_time_sec=") {
				v, _ := strconv.ParseInt(strings.TrimPrefix(line, "last_handshake_time_sec="), 10, 64)
				curSec = v
				if v > maxSec {
					maxSec = v
					maxNsec = 0
				}
			} else if strings.HasPrefix(line, "last_handshake_time_nsec=") {
				v, _ := strconv.ParseInt(strings.TrimPrefix(line, "last_handshake_time_nsec="), 10, 64)
				if curSec == maxSec && v > maxNsec {
					maxNsec = v
				}
			} else if strings.HasPrefix(line, "rx_bytes=") {
				v, _ := strconv.ParseInt(strings.TrimPrefix(line, "rx_bytes="), 10, 64)
				rxTotal += v
			} else if strings.HasPrefix(line, "tx_bytes=") {
				v, _ := strconv.ParseInt(strings.TrimPrefix(line, "tx_bytes="), 10, 64)
				txTotal += v
			}
		}
	}

	lastHandshakeMs := int64(0)
	if maxSec > 0 {
		lastHandshakeMs = maxSec*1000 + maxNsec/1_000_000
	}

	return cJSON(map[string]any{
		"running":         true,
		"port":            at.port,
		"startedAtMs":     at.startedAtMs,
		"lastHandshakeMs": lastHandshakeMs,
		"rxBytes":         rxTotal,
		"txBytes":         txTotal,
	})
}

//export WGFreeString
func WGFreeString(s *C.char) {
	if s != nil {
		C.free(unsafe.Pointer(s))
	}
}

func cJSON(v any) *C.char {
	b, err := json.Marshal(v)
	if err != nil {
		return C.CString(`{"ok":false,"error":"json marshal failed"}`)
	}
	return C.CString(string(b))
}

func main() {}
