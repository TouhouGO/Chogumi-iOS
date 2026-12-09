package ech

import (
	"bytes"
	"compress/gzip"
	"context"
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"io"
	"math/big"
	"net"
	"net/http"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

// ---------- Test fixtures (local TLS 1.3 ECH servers & TCP fronts) ----------

func echConfig(id byte, pub []byte, publicName string) []byte {
	var c []byte
	c = append(c, id, 0x00, 0x20, 0x00, byte(len(pub)))
	c = append(c, pub...)
	c = append(c, 0x00, 0x04, 0x00, 0x01, 0x00, 0x01, 0x00, byte(len(publicName)))
	c = append(c, publicName...)
	c = append(c, 0x00, 0x00)
	out := []byte{0xfe, 0x0d, 0, 0}
	binary.BigEndian.PutUint16(out[2:], uint16(len(c)))
	return append(out, c...)
}

func echList(configs ...[]byte) []byte {
	var body []byte
	for _, c := range configs {
		body = append(body, c...)
	}
	out := []byte{0, 0}
	binary.BigEndian.PutUint16(out, uint16(len(body)))
	return append(out, body...)
}

func selfSigned(t *testing.T) (tls.Certificate, *x509.CertPool) {
	t.Helper()
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	tmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "test"},
		DNSNames:              []string{"bgm.tv", "api.bgm.tv", "next.bgm.tv", "lain.bgm.tv", "cloudflare-ech.com"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &key.PublicKey, key)
	if err != nil {
		t.Fatal(err)
	}
	cert, _ := x509.ParseCertificate(der)
	pool := x509.NewCertPool()
	pool.AddCert(cert)
	return tls.Certificate{Certificate: [][]byte{der}, PrivateKey: key}, pool
}

type upstreamServer struct {
	addr   string
	config []byte
	roots  *x509.CertPool
	conns  *atomic.Int32
}

func echUpstream(t *testing.T) (addr string, config []byte, roots *x509.CertPool) {
	u := echServer(t, []string{"http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "ok")
	}))
	return u.addr, u.config, u.roots
}

func echServer(t *testing.T, protos []string, handler http.Handler) upstreamServer {
	return echEdges(t, protos, handler)[0]
}

func echEdges(t *testing.T, protos []string, handlers ...http.Handler) []upstreamServer {
	t.Helper()
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	cfg := echConfig(1, key.PublicKey().Bytes(), "cloudflare-ech.com")
	cert, roots := selfSigned(t)
	var edges []upstreamServer
	for _, handler := range handlers {
		ln, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{
			Certificates:             []tls.Certificate{cert},
			EncryptedClientHelloKeys: []tls.EncryptedClientHelloKey{{Config: cfg, PrivateKey: key.Bytes(), SendAsRetry: true}},
			NextProtos:               protos,
		})
		if err != nil {
			t.Fatal(err)
		}
		conns := &atomic.Int32{}
		srv := &http.Server{Handler: handler, ConnState: func(_ net.Conn, st http.ConnState) {
			if st == http.StateNew {
				conns.Add(1)
			}
		}}
		go srv.Serve(ln)
		t.Cleanup(func() { srv.Close() })
		edges = append(edges, upstreamServer{ln.Addr().String(), echList(cfg), roots, conns})
	}
	return edges
}

// plainTLS13Server speaks TLS 1.3 WITHOUT ECH keys (rejects ECH with no RetryConfigList).
func plainTLS13Server(t *testing.T) (string, *x509.CertPool) {
	t.Helper()
	cert, roots := selfSigned(t)
	ln, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{
		Certificates: []tls.Certificate{cert},
		MinVersion:   tls.VersionTLS13,
		NextProtos:   []string{"http/1.1"},
	})
	if err != nil {
		t.Fatal(err)
	}
	srv := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "plaintext-sni-leaked")
	})}
	go srv.Serve(ln)
	t.Cleanup(func() { srv.Close() })
	return ln.Addr().String(), roots
}

func stallingEdge(t *testing.T) (string, *atomic.Int32) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	var accepted atomic.Int32
	var held []net.Conn
	var mu sync.Mutex
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			accepted.Add(1)
			mu.Lock()
			held = append(held, c)
			mu.Unlock()
		}
	}()
	t.Cleanup(func() {
		ln.Close()
		mu.Lock()
		for _, c := range held {
			c.Close()
		}
		mu.Unlock()
	})
	return ln.Addr().String(), &accepted
}

func front(t *testing.T, target string, fail func(n int32) bool) (string, *atomic.Int32) {
	return slowFront(t, target, fail, 0)
}

func slowFront(t *testing.T, target string, fail func(n int32) bool, delay time.Duration) (string, *atomic.Int32) {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	var accepted atomic.Int32
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			n := accepted.Add(1)
			if fail(n) {
				c.(*net.TCPConn).SetLinger(0)
				c.Close()
				continue
			}
			go func() {
				time.Sleep(delay)
				up, err := net.Dial("tcp", target)
				if err != nil {
					c.Close()
					return
				}
				go func() { io.Copy(up, c); up.Close() }()
				io.Copy(c, up)
				c.Close()
			}()
		}
	}()
	t.Cleanup(func() { ln.Close() })
	return ln.Addr().String(), &accepted
}

func never(int32) bool  { return false }
func always(int32) bool { return true }

func silencingFront(t *testing.T, target string, silent *atomic.Bool) string {
	t.Helper()
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	pipe := func(dst, src net.Conn) {
		buf := make([]byte, 32*1024)
		for {
			n, err := src.Read(buf)
			if n > 0 && !silent.Load() {
				dst.Write(buf[:n])
			}
			if err != nil {
				dst.Close()
				return
			}
		}
	}
	go func() {
		for {
			c, err := ln.Accept()
			if err != nil {
				return
			}
			go func() {
				up, err := net.Dial("tcp", target)
				if err != nil {
					c.Close()
					return
				}
				go pipe(up, c)
				pipe(c, up)
			}()
		}
	}()
	t.Cleanup(func() { ln.Close() })
	return ln.Addr().String()
}

func startEngine(t *testing.T, o Options) *Engine {
	t.Helper()
	eng := NewEngine(o)
	t.Cleanup(func() { eng.Stop() })
	return eng
}

func dialDirect(t *testing.T, eng *Engine, limit time.Duration) error {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), limit)
	defer cancel()
	c, err := eng.up.dialTLS(ctx, "tcp", "api.bgm.tv:443")
	if c != nil {
		c.Close()
	}
	return err
}

// ---------- Host whitelist & argument validation ----------

func TestValidateURLAndHostWhitelist(t *testing.T) {
	allowed := map[string]string{
		"https://bgm.tv/":                           "https://bgm.tv/",
		"https://bgm.tv":                            "https://bgm.tv",
		"https://api.bgm.tv/v0/subjects/12":         "https://api.bgm.tv/v0/subjects/12",
		"https://lain.bgm.tv/pic/a%20b.jpg?x=1&y=2": "https://lain.bgm.tv/pic/a%20b.jpg?x=1&y=2",
		"https://next.bgm.tv/p1/home":               "https://next.bgm.tv/p1/home",
		"https://sub.api.bgm.tv/test":               "https://sub.api.bgm.tv/test",
		"https://API.BGM.TV:443/v0/me":              "https://api.bgm.tv/v0/me",
	}
	for in, want := range allowed {
		u, code, msg := ValidateURL(in)
		if code != ErrOK || u == nil || u.String() != want {
			t.Errorf("ValidateURL(%q) = (%v, %d, %q), want %q", in, u, code, msg, want)
		}
	}

	rejectedHost := []string{
		"http://bgm.tv/",
		"http://api.bgm.tv/v0/subjects/1",
		"ftp://bgm.tv/file",
		"ws://bgm.tv/socket",
		"https://example.com/",
		"https://bgm.tv.example.com/",
		"https://notbgm.tv/",
		"https://bgm.tv@example.com/",
		"https://user:pass@bgm.tv/",
		"https://bgm.tv:8443/",
		"https://api.bgm.tv:80/",
		"https://.bgm.tv/",
		"https://a..bgm.tv/",
		"https://-bad.bgm.tv/",
		"https://bgm.tv./",
		"https://104.26.8.23/",
		"/api.bgm.tv/v0/subjects/1",
		"mailto:test@bgm.tv",
	}
	for _, in := range rejectedHost {
		_, code, _ := ValidateURL(in)
		if code != ErrHostNotAllowed {
			t.Errorf("ValidateURL(%q) code = %d, want ErrHostNotAllowed (%d)", in, code, ErrHostNotAllowed)
		}
	}

	eng := startEngine(t, Options{})
	for _, in := range rejectedHost {
		resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: in})
		if resp.ErrorCode != ErrHostNotAllowed {
			t.Errorf("RoundTrip(%q) error_code = %d, want %d", in, resp.ErrorCode, ErrHostNotAllowed)
		}
	}

	for _, req := range []Request{
		{Method: "", URL: "https://bgm.tv/"},
		{Method: "CONNECT", URL: "https://bgm.tv/"},
		{Method: "GET BAD", URL: "https://bgm.tv/"},
		{Method: "GET", URL: ""},
		{Method: "GET", URL: "://bad"},
		{Method: "GET", URL: "https://bgm.tv/", Timeout: -time.Second},
		{Method: "GET", URL: "https://bgm.tv/", Headers: []Header{{Name: "  ", Value: "x"}}},
	} {
		resp := eng.RoundTrip(req)
		if resp.ErrorCode != ErrInvalidArg {
			t.Errorf("RoundTrip(%+v) error_code = %d, want ErrInvalidArg (%d)", req, resp.ErrorCode, ErrInvalidArg)
		}
	}
}

// ---------- Builtin ECH config & RFC 9849 parsing ----------

func TestValidECHConfigListAndBase64(t *testing.T) {
	if !ValidECHConfigList(BuiltinECHConfig) {
		t.Fatal("builtin config rejected")
	}
	encoded := base64.StdEncoding.EncodeToString(BuiltinECHConfig)
	decoded, ok := DecodeECHConfigBase64("  " + encoded + "\n")
	if !ok || !bytes.Equal(decoded, BuiltinECHConfig) {
		t.Fatal("base64 round-trip failed for builtin config")
	}
	rawEncoded := base64.RawStdEncoding.EncodeToString(BuiltinECHConfig)
	if decoded, ok := DecodeECHConfigBase64(rawEncoded); !ok || !bytes.Equal(decoded, BuiltinECHConfig) {
		t.Fatal("unpadded base64 round-trip failed")
	}
	if _, ok := DecodeECHConfigBase64(""); ok {
		t.Fatal("empty string accepted")
	}
	if _, ok := DecodeECHConfigBase64("!!!not-base64!!!"); ok {
		t.Fatal("garbage base64 accepted")
	}

	key, _ := ecdh.X25519().GenerateKey(rand.Reader)
	good := echList(echConfig(1, key.PublicKey().Bytes(), "cloudflare-ech.com"))
	if !ValidECHConfigList(good) {
		t.Fatal("well-formed ECHConfigList rejected")
	}
	for name, bad := range map[string][]byte{
		"empty":          {},
		"short":          {0x00},
		"length lies":    append([]byte{0x00, 0x99}, good[2:]...),
		"truncated":      good[:len(good)-3],
		"trailing bytes": append(append([]byte(nil), good...), 0x00),
		"empty list":     {0x00, 0x00},
	} {
		if ValidECHConfigList(bad) {
			t.Errorf("%s: accepted", name)
		}
	}
}

func TestAddressesWithoutPortUse443(t *testing.T) {
	got := withPort([]string{"104.26.8.23", "127.0.0.1:8443", "2606:4700::1"})
	want := []string{"104.26.8.23:443", "127.0.0.1:8443", net.JoinHostPort("2606:4700::1", "443")}
	for i := range want {
		if got[i] != want[i] {
			t.Errorf("%d: %s, want %s", i, got[i], want[i])
		}
	}
}

// ---------- ECH bootstrap, fail-closed, cert verification ----------

func TestUntrustedCertificateFailsAsNetworkError(t *testing.T) {
	addr, cfg, _ := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{addr}, ECHConfig: cfg})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/v0/subjects/12"})
	if resp.ErrorCode != ErrNetworkError {
		t.Fatalf("error_code = %d (%s), want ErrNetworkError", resp.ErrorCode, resp.ErrorMessage)
	}
	if !strings.Contains(resp.ErrorMessage, "certificate") {
		t.Fatalf("error_message = %q, want certificate failure", resp.ErrorMessage)
	}
}

func TestTrustedCertificateServesOverECH(t *testing.T) {
	addr, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{addr}, ECHConfig: cfg, RootCAs: roots})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/v0/subjects/12"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 || string(resp.Body) != "ok" {
		t.Fatalf("resp = %+v, want 200 ok", resp)
	}
}

func TestECHBootstrapFromBuiltinAndReportsConfig(t *testing.T) {
	addr, cfg, roots := echUpstream(t)
	var mu sync.Mutex
	var saved [][]byte
	eng := startEngine(t, Options{
		Addrs:   []string{addr},
		RootCAs: roots,
		OnECHConfig: func(c []byte) {
			mu.Lock()
			saved = append(saved, append([]byte(nil), c...))
			mu.Unlock()
		},
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200 after builtin bootstrap", resp)
	}
	mu.Lock()
	defer mu.Unlock()
	if len(saved) != 1 || !bytes.Equal(saved[0], cfg) {
		t.Fatalf("saved %d configs, want exact server config once", len(saved))
	}
}

func TestStaleConfigReplacedAndReported(t *testing.T) {
	addr, cfg, roots := echUpstream(t)
	other, _ := ecdh.X25519().GenerateKey(rand.Reader)
	stale := echList(echConfig(9, other.PublicKey().Bytes(), "cloudflare-ech.com"))
	var mu sync.Mutex
	var saved [][]byte
	eng := startEngine(t, Options{
		Addrs:     []string{addr},
		ECHConfig: stale,
		RootCAs:   roots,
		OnECHConfig: func(c []byte) {
			mu.Lock()
			saved = append(saved, append([]byte(nil), c...))
			mu.Unlock()
		},
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200 after stale config retry", resp)
	}
	mu.Lock()
	defer mu.Unlock()
	if len(saved) != 1 || !bytes.Equal(saved[0], cfg) {
		t.Fatalf("saved %d configs, want exact server config once", len(saved))
	}
}

func TestBrokenStoredConfigFallsBackToBuiltinAndBootstraps(t *testing.T) {
	addr, cfg, roots := echUpstream(t)
	var saved atomic.Int32
	eng := startEngine(t, Options{
		Addrs:       []string{addr},
		ECHConfig:   []byte{0x00, 0x05, 0xfe, 0x0d, 0x00, 0x01, 0x07},
		RootCAs:     roots,
		EdgeTimeout: 2 * time.Second,
		OnECHConfig: func(got []byte) {
			if bytes.Equal(got, cfg) {
				saved.Add(1)
			}
		},
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200", resp)
	}
	if saved.Load() != 1 {
		t.Fatalf("saved = %d, want 1", saved.Load())
	}
}

func TestStartKeepsOwnCopyOfInitialConfig(t *testing.T) {
	addr, cfg, roots := echUpstream(t)
	given := append([]byte(nil), cfg...)
	eng := startEngine(t, Options{Addrs: []string{addr}, ECHConfig: given, RootCAs: roots})
	for i := range given {
		given[i] = 0xff
	}
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200", resp)
	}
}

func TestFailClosedECHRejectionNeverFallsBackToPlaintextSNI(t *testing.T) {
	addr, roots := plainTLS13Server(t)
	eng := startEngine(t, Options{
		Addrs:       []string{addr},
		RootCAs:     roots,
		EdgeTimeout: 2 * time.Second,
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/secret"})
	if resp.ErrorCode != ErrECHFailed {
		t.Fatalf("error_code = %d (%s), want ErrECHFailed (%d)", resp.ErrorCode, resp.ErrorMessage, ErrECHFailed)
	}
	if len(resp.Body) != 0 {
		t.Fatalf("unexpected body %q on ECH rejection", resp.Body)
	}
}

// ---------- Redirects, multi-value headers, Accept-Encoding, POST body ----------

func TestDoesNotFollowRedirects(t *testing.T) {
	var hits atomic.Int32
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		w.Header().Add("Set-Cookie", "chii_sid=abc; Path=/; HttpOnly")
		w.Header().Add("Set-Cookie", "chii_auth=xyz; Path=/; Secure")
		w.Header().Set("Location", "/user/sai?from=1&to=2")
		w.WriteHeader(http.StatusFound)
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://bgm.tv/login"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != http.StatusFound {
		t.Fatalf("resp = %+v, want 302", resp)
	}
	if hits.Load() != 1 {
		t.Fatalf("hits = %d, want 1 (must not follow redirects)", hits.Load())
	}
	var cookies []string
	var location string
	for _, h := range resp.Headers {
		if h.Name == "Set-Cookie" {
			cookies = append(cookies, h.Value)
		}
		if h.Name == "Location" {
			location = h.Value
		}
	}
	if location != "/user/sai?from=1&to=2" {
		t.Fatalf("location = %q, want verbatim Location", location)
	}
	if len(cookies) != 2 || cookies[0] != "chii_sid=abc; Path=/; HttpOnly" || cookies[1] != "chii_auth=xyz; Path=/; Secure" {
		t.Fatalf("cookies = %v, want both Set-Cookie headers preserved", cookies)
	}
}

func TestPreservesMultiValueRequestHeadersAndIgnoresHostOverride(t *testing.T) {
	var gotHost string
	var gotCustom []string
	var gotCookies []string
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotHost = r.Host
		gotCustom = append([]string(nil), r.Header.Values("X-Multi")...)
		gotCookies = append([]string(nil), r.Header.Values("Cookie")...)
		w.Header().Add("X-Resp", "v1")
		w.Header().Add("X-Resp", "v2")
		w.WriteHeader(http.StatusOK)
		io.WriteString(w, "done")
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})
	resp := eng.RoundTrip(Request{
		ID:     1,
		Method: "GET",
		URL:    "https://api.bgm.tv/v0/me",
		Headers: []Header{
			{Name: "Host", Value: "evil.example.com"},
			{Name: "X-Multi", Value: "one"},
			{Name: "X-Multi", Value: "two"},
			{Name: "Cookie", Value: "a=1"},
			{Name: "Cookie", Value: "b=2"},
		},
	})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v", resp)
	}
	if gotHost != "api.bgm.tv" {
		t.Fatalf("upstream Host = %q, want api.bgm.tv", gotHost)
	}
	if strings.Join(gotCustom, ",") != "one,two" {
		t.Fatalf("X-Multi = %v, want [one two]", gotCustom)
	}
	if len(gotCookies) == 0 || !strings.Contains(strings.Join(gotCookies, "; "), "a=1") || !strings.Contains(strings.Join(gotCookies, "; "), "b=2") {
		t.Fatalf("Cookie = %v, want both cookies", gotCookies)
	}
	var respMulti []string
	for _, h := range resp.Headers {
		if h.Name == "X-Resp" {
			respMulti = append(respMulti, h.Value)
		}
	}
	if strings.Join(respMulti, ",") != "v1,v2" {
		t.Fatalf("X-Resp = %v, want [v1 v2]", respMulti)
	}
}

func TestAcceptEncodingMatchesURLSession(t *testing.T) {
	payload := strings.Repeat("bangumi-ech-gzip-payload-", 40)
	var seenAE atomic.Value
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		ae := r.Header.Get("Accept-Encoding")
		seenAE.Store(ae)
		if strings.Contains(ae, "gzip") {
			var buf bytes.Buffer
			gz := gzip.NewWriter(&buf)
			gz.Write([]byte(payload))
			gz.Close()
			w.Header().Set("Content-Encoding", "gzip")
			w.Header().Set("Content-Length", strconv.Itoa(buf.Len()))
			w.WriteHeader(http.StatusOK)
			w.Write(buf.Bytes())
			return
		}
		w.WriteHeader(http.StatusOK)
		io.WriteString(w, payload)
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})

	// 1. Caller does not set Accept-Encoding: Go negotiates gzip, decompresses body, strips Content-Encoding & Content-Length.
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/v0/subjects/1"})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 || string(resp.Body) != payload {
		t.Fatalf("auto-gzip resp error=%d status=%d bodyLen=%d", resp.ErrorCode, resp.StatusCode, len(resp.Body))
	}
	if ae, _ := seenAE.Load().(string); !strings.Contains(ae, "gzip") {
		t.Fatalf("upstream Accept-Encoding = %q, want gzip", ae)
	}
	for _, h := range resp.Headers {
		if strings.EqualFold(h.Name, "Content-Encoding") || strings.EqualFold(h.Name, "Content-Length") {
			t.Fatalf("unexpected header %s=%q after transparent gzip decompression", h.Name, h.Value)
		}
	}

	// 2. Caller explicitly sets Accept-Encoding: identity -> passed verbatim.
	resp2 := eng.RoundTrip(Request{
		ID:      2,
		Method:  "GET",
		URL:     "https://api.bgm.tv/v0/subjects/1",
		Headers: []Header{{Name: "Accept-Encoding", Value: "identity"}},
	})
	if resp2.ErrorCode != ErrOK || string(resp2.Body) != payload {
		t.Fatalf("explicit identity resp failed: %+v", resp2)
	}
	if ae, _ := seenAE.Load().(string); ae != "identity" {
		t.Fatalf("upstream Accept-Encoding = %q, want identity", ae)
	}
}

func TestPOSTWithBodyAnd204EmptyResponse(t *testing.T) {
	wantBody := []byte(`{"type":3,"rate":8}`)
	var gotBody []byte
	var gotMethod string
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		gotMethod = r.Method
		gotBody, _ = io.ReadAll(r.Body)
		w.WriteHeader(http.StatusNoContent)
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})
	resp := eng.RoundTrip(Request{
		ID:      1,
		Method:  "POST",
		URL:     "https://api.bgm.tv/v0/users/-/collections/12",
		Headers: []Header{{Name: "Content-Type", Value: "application/json"}},
		Body:    wantBody,
	})
	if resp.ErrorCode != ErrOK || resp.StatusCode != http.StatusNoContent || len(resp.Body) != 0 {
		t.Fatalf("resp = %+v", resp)
	}
	if gotMethod != "POST" || !bytes.Equal(gotBody, wantBody) {
		t.Fatalf("upstream got method=%q body=%q", gotMethod, gotBody)
	}
}

// ---------- Cancellation, cancel-before-register, timeout, destroy barrier ----------

func TestCancelInFlightRequestAndKeepHTTP2Connection(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	var startedOnce sync.Once
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/cancelled" {
			startedOnce.Do(func() { close(started) })
		}
		select {
		case <-release:
			io.WriteString(w, "ok")
		case <-r.Context().Done():
		}
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots, EdgeTimeout: 2 * time.Second})

	cancelledResp := make(chan Response, 1)
	go func() {
		cancelledResp <- eng.RoundTrip(Request{ID: 100, Method: "GET", URL: "https://api.bgm.tv/cancelled", Timeout: 5 * time.Second})
	}()
	<-started

	var wg sync.WaitGroup
	var okCount atomic.Int32
	for i := 0; i < 5; i++ {
		reqID := uint64(200 + i)
		wg.Add(1)
		go func() {
			defer wg.Done()
			r := eng.RoundTrip(Request{ID: reqID, Method: "GET", URL: "https://api.bgm.tv/kept", Timeout: 5 * time.Second})
			if r.ErrorCode == ErrOK && r.StatusCode == 200 {
				okCount.Add(1)
			}
		}()
	}
	time.Sleep(100 * time.Millisecond)

	eng.Cancel(100)
	cr := <-cancelledResp
	if cr.ErrorCode != ErrCancelled {
		t.Fatalf("cancelled request error_code = %d (%s), want ErrCancelled", cr.ErrorCode, cr.ErrorMessage)
	}

	close(release)
	wg.Wait()
	if okCount.Load() != 5 {
		t.Fatalf("okCount = %d, want 5", okCount.Load())
	}
	if got := up.conns.Load(); got != 1 {
		t.Fatalf("conns = %d, want 1 shared HTTP/2 connection", got)
	}
}

func TestCancelBeforeRegisterRace(t *testing.T) {
	var hits atomic.Int32
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		hits.Add(1)
		io.WriteString(w, "ok")
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})

	// Cancel arrives BEFORE RoundTrip registers request ID 77.
	eng.Cancel(77)
	resp := eng.RoundTrip(Request{ID: 77, Method: "GET", URL: "https://api.bgm.tv/v0/subjects/1"})
	if resp.ErrorCode != ErrCancelled {
		t.Fatalf("error_code = %d, want ErrCancelled (%d)", resp.ErrorCode, ErrCancelled)
	}
	if hits.Load() != 0 {
		t.Fatalf("upstream was contacted %d times despite pre-cancellation", hits.Load())
	}
}

func TestRequestTimeoutReturnsErrTimeout(t *testing.T) {
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		select {
		case <-time.After(3 * time.Second):
			io.WriteString(w, "late")
		case <-r.Context().Done():
		}
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})

	began := time.Now()
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/slow", Timeout: 200 * time.Millisecond})
	if resp.ErrorCode != ErrTimeout {
		t.Fatalf("error_code = %d (%s), want ErrTimeout", resp.ErrorCode, resp.ErrorMessage)
	}
	if took := time.Since(began); took > 2*time.Second {
		t.Fatalf("timeout took %v, expected ~200ms", took)
	}
}

func TestStopBarrierGuaranteesNoCallbackAfterReturn(t *testing.T) {
	addr, _, roots := echUpstream(t)
	cbEntered := make(chan struct{})
	cbRelease := make(chan struct{})
	var cbReturned atomic.Bool
	var cbCallsAfterStop atomic.Int32
	var stopReturned atomic.Bool

	eng := NewEngine(Options{
		Addrs:   []string{addr},
		RootCAs: roots,
		OnECHConfig: func(cfg []byte) {
			if stopReturned.Load() {
				cbCallsAfterStop.Add(1)
			}
			close(cbEntered)
			<-cbRelease
			cbReturned.Store(true)
		},
	})

	reqDone := make(chan Response, 1)
	go func() {
		reqDone <- eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/bootstrap", Timeout: 5 * time.Second})
	}()

	select {
	case <-cbEntered:
	case <-time.After(5 * time.Second):
		t.Fatal("OnECHConfig callback was never entered")
	}

	stopDone := make(chan struct{})
	go func() {
		eng.Stop()
		stopReturned.Store(true)
		close(stopDone)
	}()

	// Stop MUST block while OnECHConfig is still running.
	select {
	case <-stopDone:
		t.Fatal("Stop returned while OnECHConfig was still executing")
	case <-time.After(100 * time.Millisecond):
	}

	close(cbRelease)
	select {
	case <-stopDone:
	case <-time.After(5 * time.Second):
		t.Fatal("Stop did not return after OnECHConfig finished")
	}
	if !cbReturned.Load() {
		t.Fatal("Stop returned before callback finished")
	}

	// Emitting after Stop must NEVER invoke the callback.
	eng.cbGate.emit(BuiltinECHConfig)
	if cbCallsAfterStop.Load() != 0 {
		t.Fatalf("callback invoked %d times after Stop returned", cbCallsAfterStop.Load())
	}

	// In-flight and post-stop requests return ErrStopped.
	r1 := <-reqDone
	if r1.ErrorCode != ErrStopped {
		t.Fatalf("in-flight request during Stop returned error_code = %d (%s), want ErrStopped", r1.ErrorCode, r1.ErrorMessage)
	}
	r2 := eng.RoundTrip(Request{ID: 2, Method: "GET", URL: "https://api.bgm.tv/after"})
	if r2.ErrorCode != ErrStopped {
		t.Fatalf("post-stop request returned error_code = %d, want ErrStopped", r2.ErrorCode)
	}
	// Second Stop must be a safe idempotent no-op.
	eng.Stop()
}

// ---------- Edge racing, EWMA health, cooldown, HTTP/2 pooling, 1034 rotation ----------

func TestStalledEdgeHandsOverToNextWithinBudget(t *testing.T) {
	stalled, _ := stallingEdge(t)
	good, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{stalled, good}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 300 * time.Millisecond})

	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 2 * time.Second})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200 via second edge", resp)
	}
}

func TestHealthyPreferredEdgeIsOnlyOneContacted(t *testing.T) {
	stalled, accepted := stallingEdge(t)
	good, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{good, stalled}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 300 * time.Millisecond})

	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 2 * time.Second})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200", resp)
	}
	if got := accepted.Load(); got != 0 {
		t.Fatalf("contacted second edge %d times while first was healthy", got)
	}
}

func TestStalledFirstEdgeOnlyCostsOneStagger(t *testing.T) {
	stalled, _ := stallingEdge(t)
	good, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{stalled, good}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 2 * time.Second})

	began := time.Now()
	if err := dialDirect(t, eng, 5*time.Second); err != nil {
		t.Fatal(err)
	}
	if took := time.Since(began); took > 1500*time.Millisecond {
		t.Fatalf("took %v, want about one stagger (500ms)", took)
	}
}

func TestOneFailureDoesNotMovePreferredEdge(t *testing.T) {
	up1, cfg, roots := echUpstream(t)
	flaky, _ := front(t, up1, func(n int32) bool { return n == 2 })
	other, otherAccepted := slowFront(t, up1, never, 100*time.Millisecond)
	eng := startEngine(t, Options{Addrs: []string{flaky, other}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 2 * time.Second})

	if err := dialDirect(t, eng, 3*time.Second); err != nil {
		t.Fatal(err)
	}
	if err := dialDirect(t, eng, 3*time.Second); err != nil {
		t.Fatal(err)
	}
	if got := eng.up.health.order()[0]; got != 0 {
		t.Fatalf("first edge is %d after one failure, want 0", got)
	}
	before := otherAccepted.Load()
	if err := dialDirect(t, eng, 3*time.Second); err != nil {
		t.Fatal(err)
	}
	if got := otherAccepted.Load() - before; got != 0 {
		t.Fatalf("third dial contacted other edge %d times", got)
	}
}

func TestFailingEdgeCoolsDown(t *testing.T) {
	up, cfg, roots := echUpstream(t)
	broken, brokenAccepted := front(t, up, func(n int32) bool { return n >= 2 })
	good, _ := slowFront(t, up, never, 100*time.Millisecond)
	eng := startEngine(t, Options{Addrs: []string{broken, good}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 2 * time.Second})

	for i := 0; i < 1+failThreshold; i++ {
		if err := dialDirect(t, eng, 3*time.Second); err != nil {
			t.Fatal(err)
		}
	}
	before := brokenAccepted.Load()
	if err := dialDirect(t, eng, 3*time.Second); err != nil {
		t.Fatal(err)
	}
	if got := brokenAccepted.Load() - before; got != 0 {
		t.Fatalf("cooling edge was tried again (%d connections)", got)
	}
	if order := eng.up.health.order(); order[0] != 1 {
		t.Fatalf("order %v, want good edge first", order)
	}
}

func TestResetNetworkForgetsEdgeHealth(t *testing.T) {
	up, cfg, roots := echUpstream(t)
	broken, _ := front(t, up, always)
	good, _ := front(t, up, never)
	eng := startEngine(t, Options{Addrs: []string{broken, good}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 2 * time.Second})
	for i := 0; i < failThreshold; i++ {
		if err := dialDirect(t, eng, 3*time.Second); err != nil {
			t.Fatal(err)
		}
	}

	eng.ResetNetwork()

	if order := eng.up.health.order(); order[0] != 0 || eng.up.health.ewma[1] != 0 {
		t.Fatalf("order %v ewma %v after reset, want clean table", order, eng.up.health.ewma)
	}
}

func TestHandshakesPerHostAreLimited(t *testing.T) {
	stalled, accepted := stallingEdge(t)
	_, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{Addrs: []string{stalled}, ECHConfig: cfg, RootCAs: roots, EdgeTimeout: 2 * time.Second})

	var wg sync.WaitGroup
	for i := 0; i < 10; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			dialDirect(t, eng, time.Second)
		}()
	}
	time.Sleep(300 * time.Millisecond)
	got := accepted.Load()
	wg.Wait()

	if got > maxHandshakesPerHost {
		t.Fatalf("%d handshakes to one host at once, want at most %d", got, maxHandshakesPerHost)
	}
}

func TestConcurrentRequestsShareOneHTTP2Connection(t *testing.T) {
	var h2 atomic.Int32
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.ProtoMajor == 2 {
			h2.Add(1)
		}
		time.Sleep(50 * time.Millisecond)
		io.WriteString(w, "ok")
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots, EdgeTimeout: 2 * time.Second})

	var wg sync.WaitGroup
	var failed atomic.Int32
	for i := 0; i < 20; i++ {
		reqID := uint64(i + 1)
		wg.Add(1)
		go func() {
			defer wg.Done()
			r := eng.RoundTrip(Request{ID: reqID, Method: "GET", URL: "https://api.bgm.tv/a"})
			if r.ErrorCode != ErrOK || r.StatusCode != 200 {
				failed.Add(1)
			}
		}()
	}
	wg.Wait()

	if failed.Load() != 0 {
		t.Fatalf("%d of 20 requests failed", failed.Load())
	}
	if got := up.conns.Load(); got != 1 {
		t.Fatalf("%d connections for 20 concurrent requests, want 1", got)
	}
	if got := h2.Load(); got != 20 {
		t.Fatalf("%d of 20 requests over HTTP/2", got)
	}
}

type fakeClock struct{ t time.Time }

func (c *fakeClock) now() time.Time          { return c.t }
func (c *fakeClock) advance(d time.Duration) { c.t = c.t.Add(d) }

func TestCoolDownGrowsWithStrikesAndResetsOnSuccess(t *testing.T) {
	clock := &fakeClock{t: time.Unix(0, 0)}
	h := newHealth(2, clock.now)
	coolFor := func() time.Duration { return h.coolUntil[0].Sub(clock.t) }
	strike := func() {
		for i := 0; i < failThreshold; i++ {
			h.failure(0)
		}
	}

	for _, want := range []time.Duration{30 * time.Second, 2 * time.Minute, 10 * time.Minute, 10 * time.Minute} {
		strike()
		if got := coolFor(); got != want {
			t.Fatalf("cooldown %v, want %v", got, want)
		}
		clock.advance(want)
	}
	h.success(0, 100*time.Millisecond)
	strike()
	if got := coolFor(); got != 30*time.Second {
		t.Fatalf("cooldown after success = %v, want 30s", got)
	}
}

func TestEquallyHealthyEdgesOrderedByHandshakeTime(t *testing.T) {
	h := newHealth(3, time.Now)
	h.success(0, 900*time.Millisecond)
	h.success(1, 300*time.Millisecond)

	if got := h.order(); got[0] != 1 || got[1] != 0 || got[2] != 2 {
		t.Fatalf("order %v, want [1 0 2]", got)
	}
	h.failure(1)
	if got := h.order(); got[0] != 1 {
		t.Fatalf("order %v after one failure, want fast edge still first", got)
	}
}

func TestStaggerFollowsMeasuredHandshakeTime(t *testing.T) {
	budget := 4 * time.Second
	h := newHealth(1, time.Now)
	if got := h.staggerFor(0, budget); got != budget/4 {
		t.Fatalf("unmeasured stagger %v, want %v", got, budget/4)
	}
	h.success(0, 400*time.Millisecond)
	if got := h.staggerFor(0, budget); got != 600*time.Millisecond {
		t.Fatalf("stagger %v, want 600ms", got)
	}
	h.reset()
	h.success(0, 50*time.Millisecond)
	if got := h.staggerFor(0, budget); got != minStagger {
		t.Fatalf("stagger %v, want %v", got, minStagger)
	}
	h.reset()
	h.success(0, 3*time.Second)
	if got := h.staggerFor(0, budget); got != budget/2 {
		t.Fatalf("stagger %v, want %v", got, budget/2)
	}
}

func TestSilentHTTP2ConnectionDroppedQuickly(t *testing.T) {
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.WriteString(w, "ok")
	}))
	var silent atomic.Bool
	edge := silencingFront(t, up.addr, &silent)
	eng := startEngine(t, Options{Addrs: []string{edge}, ECHConfig: up.config, RootCAs: up.roots, EdgeTimeout: 300 * time.Millisecond})

	if r := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a"}); r.ErrorCode != ErrOK || r.StatusCode != 200 {
		t.Fatalf("first request failed: %+v", r)
	}

	silent.Store(true)
	began := time.Now()
	r := eng.RoundTrip(Request{ID: 2, Method: "GET", URL: "https://api.bgm.tv/b", Timeout: 5 * time.Second})
	if took := time.Since(began); r.ErrorCode == ErrOK || took > 2*time.Second {
		t.Fatalf("resp = %+v after %v, want fast failure once silent h2 connection drops", r, took)
	}
}

type heldStream struct {
	started chan struct{}
	release chan struct{}
	once    sync.Once
}

func newHeldStream() *heldStream {
	return &heldStream{started: make(chan struct{}), release: make(chan struct{})}
}

func (h *heldStream) serve(w http.ResponseWriter, r *http.Request) bool {
	if r.URL.Path != "/held" {
		return false
	}
	h.once.Do(func() { close(h.started) })
	<-h.release
	io.WriteString(w, "held")
	return true
}

func (h *heldStream) open(t *testing.T, eng *Engine, reqID uint64) <-chan Response {
	t.Helper()
	done := make(chan Response, 1)
	go func() {
		done <- eng.RoundTrip(Request{ID: reqID, Method: "GET", URL: "https://api.bgm.tv/held", Timeout: 5 * time.Second})
	}()
	select {
	case <-h.started:
	case <-time.After(5 * time.Second):
		t.Fatal("held stream never reached upstream")
	}
	return done
}

func restrictedPage(w http.ResponseWriter) {
	w.Header().Set("Content-Length", strconv.Itoa(len("error code: 1034")))
	w.WriteHeader(http.StatusForbidden)
	io.WriteString(w, "error code: 1034")
}

func TestEdgeRestricted1034RotatesEvenWhileActiveStreamsRun(t *testing.T) {
	held := newHeldStream()
	edges := echEdges(t, []string{"h2", "http/1.1"},
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if !held.serve(w, r) {
				restrictedPage(w)
			}
		}),
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "ok-edge2") }),
	)
	eng := startEngine(t, Options{
		Addrs:       []string{edges[0].addr, edges[1].addr},
		ECHConfig:   edges[0].config,
		RootCAs:     edges[0].roots,
		EdgeTimeout: 2 * time.Second,
	})
	inFlight := held.open(t, eng, 1)

	resp := eng.RoundTrip(Request{ID: 2, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 5 * time.Second})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 || string(resp.Body) != "ok-edge2" {
		t.Fatalf("resp = %+v, want 200 ok-edge2 after 1034 rotation", resp)
	}
	if order := eng.up.health.order(); order[0] != 1 {
		t.Fatalf("order = %v, want edge 1 preferred while edge 0 cools", order)
	}

	close(held.release)
	heldResp := <-inFlight
	if heldResp.ErrorCode != ErrOK || heldResp.StatusCode != 200 {
		t.Fatalf("in-flight stream on retired connection ended %+v, want 200", heldResp)
	}
}

func TestEdgeRestrictedRecognizesUnknownContentLengthAndPreservesLarge403(t *testing.T) {
	// Chunked / unknown ContentLength 1034
	r1034 := &http.Response{
		StatusCode:    http.StatusForbidden,
		ContentLength: -1,
		Body:          io.NopCloser(strings.NewReader("error code: 1034\n")),
	}
	if !edgeRestricted(r1034) {
		t.Fatal("1034 with ContentLength=-1 not recognised")
	}
	b, _ := io.ReadAll(r1034.Body)
	if string(b) != "error code: 1034\n" {
		t.Fatalf("body lost: %q", b)
	}

	// Plain short 403 preserved
	rPlain := &http.Response{
		StatusCode:    http.StatusForbidden,
		ContentLength: -1,
		Body:          io.NopCloser(strings.NewReader("forbidden")),
	}
	if edgeRestricted(rPlain) {
		t.Fatal("plain 403 taken as 1034")
	}
	b, _ = io.ReadAll(rPlain.Body)
	if string(b) != "forbidden" {
		t.Fatalf("plain 403 body lost: %q", b)
	}

	// Large (>64 byte) unknown ContentLength 403 preserved verbatim
	largeBody := strings.Repeat("forbidden-html-page-", 10)
	rLarge := &http.Response{
		StatusCode:    http.StatusForbidden,
		ContentLength: -1,
		Body:          io.NopCloser(strings.NewReader(largeBody)),
	}
	if edgeRestricted(rLarge) {
		t.Fatal("large 403 taken as 1034")
	}
	b, _ = io.ReadAll(rLarge.Body)
	if string(b) != largeBody {
		t.Fatalf("large 403 body corrupted: got len=%d want len=%d", len(b), len(largeBody))
	}
}

func TestEdgeRestricted1034OnGzippedResponseRotates(t *testing.T) {
	edges := echEdges(t, []string{"h2", "http/1.1"},
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			var buf bytes.Buffer
			gz := gzip.NewWriter(&buf)
			gz.Write([]byte("error code: 1034"))
			gz.Close()
			w.Header().Set("Content-Encoding", "gzip")
			w.WriteHeader(http.StatusForbidden)
			w.Write(buf.Bytes())
		}),
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { io.WriteString(w, "ok-after-gz-1034") }),
	)
	eng := startEngine(t, Options{
		Addrs:       []string{edges[0].addr, edges[1].addr},
		ECHConfig:   edges[0].config,
		RootCAs:     edges[0].roots,
		EdgeTimeout: 2 * time.Second,
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 5 * time.Second})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 || string(resp.Body) != "ok-after-gz-1034" {
		t.Fatalf("resp = %+v, want 200 after gzipped 1034 rotation", resp)
	}
}

func TestNetworkChangeStopsReusingConnectionsCarryingStreams(t *testing.T) {
	held := newHeldStream()
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !held.serve(w, r) {
			io.WriteString(w, "ok")
		}
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots, EdgeTimeout: 2 * time.Second})
	inFlight := held.open(t, eng, 1)

	eng.ResetNetwork()
	resp := eng.RoundTrip(Request{ID: 2, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 5 * time.Second})
	if resp.ErrorCode != ErrOK || resp.StatusCode != 200 {
		t.Fatalf("resp = %+v, want 200", resp)
	}
	if got := up.conns.Load(); got != 2 {
		t.Fatalf("conns = %d, want 2 (fresh connection after ResetNetwork)", got)
	}
	close(held.release)
	if r := <-inFlight; r.ErrorCode != ErrOK || r.StatusCode != 200 {
		t.Fatalf("in-flight stream ended %+v, want 200", r)
	}
}

func TestHandshakesAreLogged(t *testing.T) {
	up, cfg, roots := echUpstream(t)
	broken, _ := front(t, up, always)
	good, _ := front(t, up, never)
	var mu sync.Mutex
	var lines []string
	eng := startEngine(t, Options{
		Addrs:       []string{broken, good},
		ECHConfig:   cfg,
		RootCAs:     roots,
		EdgeTimeout: 2 * time.Second,
		Logf: func(f string, a ...any) {
			mu.Lock()
			lines = append(lines, fmt.Sprintf(f, a...))
			mu.Unlock()
		},
	})
	if err := dialDirect(t, eng, 3*time.Second); err != nil {
		t.Fatal(err)
	}
	mu.Lock()
	defer mu.Unlock()
	joined := strings.Join(lines, "\n")
	for _, want := range []string{
		"handshake host=api.bgm.tv edge=" + broken + " ",
		"result=reset",
		"handshake host=api.bgm.tv edge=" + good + " ",
		"result=ok",
	} {
		if !strings.Contains(joined, want) {
			t.Errorf("log missing %q:\n%s", want, joined)
		}
	}
}

func TestEdgeRestricted1034NonReplayablePOSTCoolsEdgeWithoutReplay(t *testing.T) {
	var edge1Hits, edge2Hits atomic.Int32
	edges := echEdges(t, []string{"h2", "http/1.1"},
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			edge1Hits.Add(1)
			restrictedPage(w)
		}),
		http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			edge2Hits.Add(1)
			io.WriteString(w, "edge2-ok")
		}),
	)
	eng := startEngine(t, Options{
		Addrs:       []string{edges[0].addr, edges[1].addr},
		ECHConfig:   edges[0].config,
		RootCAs:     edges[0].roots,
		EdgeTimeout: 2 * time.Second,
	})

	// POST with body must NOT replay automatically, but must cool down edge 0.
	r1 := eng.RoundTrip(Request{
		ID:     1,
		Method: "POST",
		URL:    "https://api.bgm.tv/v0/write",
		Body:   []byte(`{"k":"v"}`),
	})
	if r1.ErrorCode != ErrOK || r1.StatusCode != http.StatusForbidden {
		t.Fatalf("POST 1034 resp = %+v, want 403 returned without replay", r1)
	}
	if edge1Hits.Load() != 1 || edge2Hits.Load() != 0 {
		t.Fatalf("hits = (%d, %d), want (1, 0) for non-replayable POST", edge1Hits.Load(), edge2Hits.Load())
	}

	// Next request should go directly to edge 1 because edge 0 is now cooling down.
	r2 := eng.RoundTrip(Request{ID: 2, Method: "GET", URL: "https://api.bgm.tv/v0/read"})
	if r2.ErrorCode != ErrOK || r2.StatusCode != 200 || string(r2.Body) != "edge2-ok" {
		t.Fatalf("follow-up GET resp = %+v, want 200 edge2-ok", r2)
	}
}

func TestAllEdgesStalledReturnsErrTimeout(t *testing.T) {
	s1, _ := stallingEdge(t)
	s2, _ := stallingEdge(t)
	_, cfg, roots := echUpstream(t)
	eng := startEngine(t, Options{
		Addrs:       []string{s1, s2},
		ECHConfig:   cfg,
		RootCAs:     roots,
		EdgeTimeout: 150 * time.Millisecond,
	})
	resp := eng.RoundTrip(Request{ID: 1, Method: "GET", URL: "https://api.bgm.tv/a", Timeout: 2 * time.Second})
	if resp.ErrorCode != ErrTimeout {
		t.Fatalf("error_code = %d (%s), want ErrTimeout", resp.ErrorCode, resp.ErrorMessage)
	}
}

func TestDuplicateActiveRequestIDRejectedAndPendingCancelsBounded(t *testing.T) {
	started := make(chan struct{})
	release := make(chan struct{})
	up := echServer(t, []string{"h2", "http/1.1"}, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		close(started)
		<-release
		io.WriteString(w, "ok")
	}))
	eng := startEngine(t, Options{Addrs: []string{up.addr}, ECHConfig: up.config, RootCAs: up.roots})

	done := make(chan Response, 1)
	go func() {
		done <- eng.RoundTrip(Request{ID: 42, Method: "GET", URL: "https://api.bgm.tv/hold", Timeout: 5 * time.Second})
	}()
	<-started

	dup := eng.RoundTrip(Request{ID: 42, Method: "GET", URL: "https://api.bgm.tv/dup", Timeout: 5 * time.Second})
	if dup.ErrorCode != ErrInvalidArg {
		t.Fatalf("duplicate request id code = %d, want ErrInvalidArg", dup.ErrorCode)
	}
	close(release)
	if r := <-done; r.ErrorCode != ErrOK {
		t.Fatalf("original request failed: %+v", r)
	}

	// Verify pendingCancels remains strictly bounded under many stray Cancel calls.
	for id := uint64(1000); id < uint64(1000+pendingCancelMax+200); id++ {
		eng.Cancel(id)
	}
	eng.reqMu.Lock()
	pendingCount := len(eng.pendingCancels)
	eng.reqMu.Unlock()
	if pendingCount > pendingCancelMax {
		t.Fatalf("pendingCancels grew to %d, want <= %d", pendingCount, pendingCancelMax)
	}
}
