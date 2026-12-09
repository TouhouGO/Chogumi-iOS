package main

import (
	"crypto/ecdh"
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/binary"
	"encoding/json"
	"io"
	"math/big"
	"net/http"
	"strings"
	"sync"
	"testing"
	"time"

	"chogumiech/ech"
)

func TestHeadersJSONDecodeAndEncode(t *testing.T) {
	// Empty / whitespace -> nil headers
	for _, raw := range []string{"", "   ", "[]"} {
		got, err := decodeHeadersJSON(raw)
		if err != nil || len(got) != 0 {
			t.Fatalf("decodeHeadersJSON(%q) = (%v, %v), want empty nil err", raw, got, err)
		}
	}

	// Valid multi-value pairs
	raw := `[["Cookie","a=1"],["Cookie","b=2"],["User-Agent","Chogumi/1.0"]]`
	got, err := decodeHeadersJSON(raw)
	if err != nil {
		t.Fatalf("decodeHeadersJSON valid error: %v", err)
	}
	if len(got) != 3 || got[0].Name != "Cookie" || got[0].Value != "a=1" || got[1].Value != "b=2" {
		t.Fatalf("unexpected decoded headers: %+v", got)
	}

	// Invalid JSON inputs
	for _, bad := range []string{
		`null`,
		`{"Cookie":"a=1"}`,
		`[["OnlyOne"]]`,
		`[["A","B","C"]]`,
		`[["","val"]]`,
		`[["  ","val"]]`,
		`not json`,
	} {
		if _, err := decodeHeadersJSON(bad); err == nil {
			t.Errorf("decodeHeadersJSON(%q) succeeded, want error", bad)
		}
	}

	// Encode preserves multi-value order, never returns null, and does not HTML-escape '&'.
	emptyEncoded, err := encodeHeadersJSON(nil)
	if err != nil || emptyEncoded != "[]" {
		t.Fatalf("encodeHeadersJSON(nil) = (%q, %v), want []", emptyEncoded, err)
	}
	encoded, err := encodeHeadersJSON([]ech.Header{
		{Name: "Location", Value: "https://bgm.tv/a?x=1&y=2"},
		{Name: "Set-Cookie", Value: "k1=v1; Path=/"},
		{Name: "Set-Cookie", Value: "k2=v2; Path=/"},
	})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(encoded, `\u0026`) {
		t.Fatalf("encoded JSON escaped &: %s", encoded)
	}
	var decoded [][]string
	if err := json.Unmarshal([]byte(encoded), &decoded); err != nil {
		t.Fatalf("re-parse encoded JSON: %v", err)
	}
	if len(decoded) != 3 || decoded[1][0] != "Set-Cookie" || decoded[2][1] != "k2=v2; Path=/" {
		t.Fatalf("unexpected encoded pairs: %v", decoded)
	}
}

func makeTestECHServer(t *testing.T, handler http.Handler) (string, []byte, *x509.CertPool) {
	t.Helper()
	key, err := ecdh.X25519().GenerateKey(rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	pub := key.PublicKey().Bytes()
	var c []byte
	c = append(c, 1, 0x00, 0x20, 0x00, byte(len(pub)))
	c = append(c, pub...)
	pn := "cloudflare-ech.com"
	c = append(c, 0x00, 0x04, 0x00, 0x01, 0x00, 0x01, 0x00, byte(len(pn)))
	c = append(c, pn...)
	c = append(c, 0x00, 0x00)
	single := []byte{0xfe, 0x0d, 0, 0}
	binary.BigEndian.PutUint16(single[2:], uint16(len(c)))
	single = append(single, c...)
	list := []byte{0, 0}
	binary.BigEndian.PutUint16(list, uint16(len(single)))
	list = append(list, single...)

	ckey, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	tmpl := &x509.Certificate{
		SerialNumber:          big.NewInt(1),
		Subject:               pkix.Name{CommonName: "test"},
		DNSNames:              []string{"api.bgm.tv", "cloudflare-ech.com"},
		NotBefore:             time.Now().Add(-time.Hour),
		NotAfter:              time.Now().Add(time.Hour),
		IsCA:                  true,
		BasicConstraintsValid: true,
		KeyUsage:              x509.KeyUsageDigitalSignature | x509.KeyUsageCertSign,
		ExtKeyUsage:           []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth},
	}
	der, err := x509.CreateCertificate(rand.Reader, tmpl, tmpl, &ckey.PublicKey, ckey)
	if err != nil {
		t.Fatal(err)
	}
	cert, _ := x509.ParseCertificate(der)
	roots := x509.NewCertPool()
	roots.AddCert(cert)

	ln, err := tls.Listen("tcp", "127.0.0.1:0", &tls.Config{
		Certificates:             []tls.Certificate{{Certificate: [][]byte{der}, PrivateKey: ckey}},
		EncryptedClientHelloKeys: []tls.EncryptedClientHelloKey{{Config: single, PrivateKey: key.Bytes(), SendAsRetry: true}},
		NextProtos:               []string{"h2", "http/1.1"},
	})
	if err != nil {
		t.Fatal(err)
	}
	srv := &http.Server{Handler: handler}
	go srv.Serve(ln)
	t.Cleanup(func() { srv.Close() })
	return ln.Addr().String(), list, roots
}

func TestHandleRegistryLifecycleAndMultiValueHeaders(t *testing.T) {
	reg := newHandleRegistry()

	// Handle 0 -> ErrInvalidArg
	if resp, _ := reg.RoundTrip(0, 1, "GET", "https://api.bgm.tv/", "", nil, 1000); resp.ErrorCode != ech.ErrInvalidArg {
		t.Fatalf("handle 0 code = %d, want ErrInvalidArg", resp.ErrorCode)
	}
	// Unknown handle -> ErrStopped
	if resp, _ := reg.RoundTrip(999, 1, "GET", "https://api.bgm.tv/", "", nil, 1000); resp.ErrorCode != ech.ErrStopped {
		t.Fatalf("unknown handle code = %d, want ErrStopped", resp.ErrorCode)
	}

	addr, wantCfg, roots := makeTestECHServer(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Add("Set-Cookie", "a=1; Path=/")
		w.Header().Add("Set-Cookie", "b=2; Path=/")
		w.WriteHeader(http.StatusOK)
		io.WriteString(w, "hello-cabi")
	}))

	var mu sync.Mutex
	var gotBase64 []string
	h := reg.CreateWithOptions(ech.Options{
		Addrs:   []string{addr},
		RootCAs: roots,
		OnECHConfig: func(cfg []byte) {
			mu.Lock()
			gotBase64 = append(gotBase64, base64.StdEncoding.EncodeToString(cfg))
			mu.Unlock()
		},
	})
	defer reg.Destroy(h)

	// Invalid headers_json -> ErrInvalidArg
	if resp, _ := reg.RoundTrip(h, 1, "GET", "https://api.bgm.tv/", "{bad", nil, 1000); resp.ErrorCode != ech.ErrInvalidArg {
		t.Fatalf("bad headers_json code = %d, want ErrInvalidArg", resp.ErrorCode)
	}
	// Negative timeout -> ErrInvalidArg
	if resp, _ := reg.RoundTrip(h, 2, "GET", "https://api.bgm.tv/", "[]", nil, -1); resp.ErrorCode != ech.ErrInvalidArg {
		t.Fatalf("negative timeout code = %d, want ErrInvalidArg", resp.ErrorCode)
	}
	// Disallowed host -> ErrHostNotAllowed
	if resp, _ := reg.RoundTrip(h, 3, "GET", "https://example.com/", "[]", nil, 1000); resp.ErrorCode != ech.ErrHostNotAllowed {
		t.Fatalf("disallowed host code = %d, want ErrHostNotAllowed", resp.ErrorCode)
	}

	// Valid roundtrip bootstraps ECH and preserves multiple Set-Cookie headers in JSON.
	resp, hdrsJSON := reg.RoundTrip(h, 4, "GET", "https://api.bgm.tv/v0/me", `[["Accept","application/json"]]`, nil, 5000)
	if resp.ErrorCode != ech.ErrOK || resp.StatusCode != 200 || string(resp.Body) != "hello-cabi" {
		t.Fatalf("roundtrip failed: %+v", resp)
	}
	var pairs [][]string
	if err := json.Unmarshal([]byte(hdrsJSON), &pairs); err != nil {
		t.Fatalf("invalid response headers_json %q: %v", hdrsJSON, err)
	}
	var cookies []string
	for _, p := range pairs {
		if len(p) == 2 && p[0] == "Set-Cookie" {
			cookies = append(cookies, p[1])
		}
	}
	if len(cookies) != 2 || cookies[0] != "a=1; Path=/" || cookies[1] != "b=2; Path=/" {
		t.Fatalf("cookies = %v, want both Set-Cookie values", cookies)
	}

	mu.Lock()
	if len(gotBase64) != 1 || gotBase64[0] != base64.StdEncoding.EncodeToString(wantCfg) {
		t.Fatalf("callback base64 = %v, want exact server config", gotBase64)
	}
	mu.Unlock()

	// Cancel-before-register via registry
	reg.Cancel(h, 55)
	if r, _ := reg.RoundTrip(h, 55, "GET", "https://api.bgm.tv/v0/me", "", nil, 5000); r.ErrorCode != ech.ErrCancelled {
		t.Fatalf("pre-cancelled code = %d, want ErrCancelled", r.ErrorCode)
	}

	// Destroy and verify subsequent calls return ErrStopped; double destroy is safe.
	reg.Destroy(h)
	reg.Destroy(h)
	if r, _ := reg.RoundTrip(h, 6, "GET", "https://api.bgm.tv/v0/me", "", nil, 5000); r.ErrorCode != ech.ErrStopped {
		t.Fatalf("post-destroy code = %d, want ErrStopped", r.ErrorCode)
	}
}
