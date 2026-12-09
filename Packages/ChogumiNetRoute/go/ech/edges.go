package ech

import (
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptrace"
	"sort"
	"sync"
	"sync/atomic"
	"syscall"
	"time"
)

// DefaultEdgeTimeout is the default per-edge TCP dial + TLS ECH handshake budget.
// With 3 built-in edges staggered by EdgeTimeout/4, worst-case failover across all
// edges takes (3-1)*(4s/4) + 4s = 6s, well below iOS probe (8s) and request (15s) timeouts.
const DefaultEdgeTimeout = 4 * time.Second

const (
	failThreshold        = 2
	maxHandshakesPerHost = 3
	minStagger           = 250 * time.Millisecond
	ewmaWeight           = 0.3
)

// coolDowns defines escalating cooldown durations on the 1st, 2nd, and 3rd+ cooldowns.
var coolDowns = []time.Duration{30 * time.Second, 2 * time.Minute, 10 * time.Minute}

type upstream struct {
	addrs       []string
	dialer      net.Dialer
	edgeTimeout time.Duration
	health      *health
	slotsMu     sync.Mutex
	slots       map[string]chan struct{}
	ech         atomic.Pointer[[]byte]
	roots       *x509.CertPool
	pool        atomic.Pointer[http.Transport]
	onConfig    func([]byte)
	logf        func(string, ...any)
}

// ---------- Edge health table ----------

type health struct {
	mu        sync.Mutex
	now       func() time.Time
	ewma      []time.Duration // Measured handshake latency; 0 means unmeasured.
	fails     []int           // Consecutive failures.
	strikes   []int           // Cumulative cooldown entries.
	coolUntil []time.Time
}

func newHealth(n int, now func() time.Time) *health {
	return &health{
		now:       now,
		ewma:      make([]time.Duration, n),
		fails:     make([]int, n),
		strikes:   make([]int, n),
		coolUntil: make([]time.Time, n),
	}
}

func (h *health) coolingLocked(i int) bool { return h.now().Before(h.coolUntil[i]) }

// order returns the edge index sequence for a dial attempt:
// healthy measured edges (fastest EWMA first), then healthy unmeasured edges in
// configured order, then cooling edges last.
func (h *health) order() []int {
	h.mu.Lock()
	defer h.mu.Unlock()
	idx := make([]int, len(h.fails))
	for i := range idx {
		idx[i] = i
	}
	rank := func(i int) (int, time.Duration) {
		switch {
		case h.coolingLocked(i):
			return 2, 0
		case h.ewma[i] == 0:
			return 1, 0
		}
		return 0, h.ewma[i]
	}
	sort.SliceStable(idx, func(a, b int) bool {
		ga, ea := rank(idx[a])
		gb, eb := rank(idx[b])
		if ga != gb {
			return ga < gb
		}
		return ea < eb
	})
	return idx
}

// staggerFor returns the wait before launching the next edge attempt:
// 1.5x the preferred edge's EWMA clamped to [minStagger, edgeTimeout/2],
// or edgeTimeout/4 when unmeasured.
func (h *health) staggerFor(first int, edgeTimeout time.Duration) time.Duration {
	h.mu.Lock()
	measured := h.ewma[first]
	h.mu.Unlock()
	if measured == 0 {
		return edgeTimeout / 4
	}
	return min(max(measured*3/2, minStagger), edgeTimeout/2)
}

func (h *health) success(i int, took time.Duration) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.fails[i] = 0
	h.strikes[i] = 0
	h.coolUntil[i] = time.Time{}
	if h.ewma[i] == 0 {
		h.ewma[i] = took
	} else {
		h.ewma[i] = time.Duration(float64(h.ewma[i])*(1-ewmaWeight) + float64(took)*ewmaWeight)
	}
}

func (h *health) failure(i int) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.fails[i]++
	if h.fails[i] >= failThreshold {
		h.fails[i] = 0
		h.coolLocked(i, coolDowns[min(h.strikes[i], len(coolDowns)-1)])
		h.strikes[i]++
	}
}

func (h *health) coolLocked(i int, d time.Duration) { h.coolUntil[i] = h.now().Add(d) }

func (h *health) restricted(i int) {
	h.mu.Lock()
	defer h.mu.Unlock()
	h.coolLocked(i, coolDowns[len(coolDowns)-1])
}

func (h *health) reset() {
	h.mu.Lock()
	defer h.mu.Unlock()
	for i := range h.fails {
		h.ewma[i], h.fails[i], h.strikes[i], h.coolUntil[i] = 0, 0, 0, time.Time{}
	}
}

// restricted marks an edge as returning HTTP 403 error code 1034 and retires the pool.
func (u *upstream) restricted(addr string, served *http.Transport) {
	for i, a := range u.addrs {
		if a == addr {
			u.health.restricted(i)
		}
	}
	u.retire(served)
}

// newPool creates a fresh HTTP/2-capable Transport using ECH TLS dialing.
// DisableCompression stays false so requests without explicit Accept-Encoding
// transparently negotiate and decompress gzip, matching Apple URLSession semantics.
func (u *upstream) newPool() *http.Transport {
	return &http.Transport{
		DialTLSContext:        u.dialTLS,
		ForceAttemptHTTP2:     true,
		MaxConnsPerHost:       1,
		HTTP2:                 &http.HTTP2Config{SendPingTimeout: u.edgeTimeout, PingTimeout: u.edgeTimeout / 2},
		IdleConnTimeout:       90 * time.Second,
		ExpectContinueTimeout: time.Second,
		DisableCompression:    false,
	}
}

// retire swaps out old if it is still the active pool and closes its idle connections.
func (u *upstream) retire(old *http.Transport) {
	if u.pool.CompareAndSwap(old, u.newPool()) {
		old.CloseIdleConnections()
	}
}

// ---------- Upstream RoundTrip with 1034 edge rotation ----------

func (u *upstream) RoundTrip(req *http.Request) (*http.Response, error) {
	replayable := req.Body == nil || req.Body == http.NoBody
	for attempt := 0; ; attempt++ {
		var addrPtr atomic.Pointer[string]
		trace := &httptrace.ClientTrace{GotConn: func(info httptrace.GotConnInfo) {
			if info.Conn != nil && info.Conn.RemoteAddr() != nil {
				s := info.Conn.RemoteAddr().String()
				addrPtr.Store(&s)
			}
		}}
		pool := u.pool.Load()
		resp, err := pool.RoundTrip(req.WithContext(httptrace.WithClientTrace(req.Context(), trace)))
		if err != nil || !edgeRestricted(resp) {
			return resp, err
		}
		var addr string
		if p := addrPtr.Load(); p != nil {
			addr = *p
		}
		u.logf("edge-restricted host=%s edge=%s", req.URL.Host, addr)
		u.restricted(addr, pool)
		if !replayable || attempt+1 >= len(u.addrs) {
			return resp, nil
		}
		resp.Body.Close()
	}
}

type bodyWithPrefix struct {
	io.Reader
	closer io.Closer
}

func (b *bodyWithPrefix) Close() error { return b.closer.Close() }

type errReader struct {
	err error
}

func (e errReader) Read([]byte) (int, error) { return 0, e.err }

// edgeRestricted detects Cloudflare's HTTP 403 "error code: 1034" response while
// preserving the full response body whether Content-Length is explicit or unknown.
func edgeRestricted(resp *http.Response) bool {
	if resp == nil || resp.StatusCode != http.StatusForbidden || resp.Body == nil {
		return false
	}
	const maxInspect = 64
	if resp.ContentLength > maxInspect {
		return false
	}
	peek, err := io.ReadAll(io.LimitReader(resp.Body, maxInspect+1))
	if err != nil {
		resp.Body = &bodyWithPrefix{
			Reader: io.MultiReader(bytes.NewReader(peek), errReader{err: err}),
			closer: resp.Body,
		}
		return false
	}
	if len(peek) <= maxInspect {
		resp.Body.Close()
		resp.Body = io.NopCloser(bytes.NewReader(peek))
		return bytes.HasPrefix(peek, []byte("error code: 1034"))
	}
	resp.Body = &bodyWithPrefix{
		Reader: io.MultiReader(bytes.NewReader(peek), resp.Body),
		closer: resp.Body,
	}
	return false
}

// ---------- Staggered parallel ECH dialing ----------

type attemptResult struct {
	conn net.Conn
	idx  int
	err  error
}

func (u *upstream) dialTLS(ctx context.Context, _, hostport string) (net.Conn, error) {
	host, _, err := net.SplitHostPort(hostport)
	if err != nil {
		return nil, err
	}
	order := u.health.order()
	if len(order) == 0 {
		return nil, errors.New("no edge addresses configured")
	}
	race, cancel := context.WithCancel(ctx)
	defer cancel()
	results := make(chan attemptResult, len(order))
	launched, finished := 0, 0
	launch := func() {
		i := order[launched]
		launched++
		go func() {
			c, err := u.attempt(race, host, i)
			results <- attemptResult{c, i, err}
		}()
	}
	drain := func() {
		pending := launched - finished
		go func() {
			for ; pending > 0; pending-- {
				if r := <-results; r.conn != nil {
					r.conn.Close()
				}
			}
		}()
	}
	launch()
	step := u.health.staggerFor(order[0], u.edgeTimeout)
	stagger := time.NewTimer(step)
	defer stagger.Stop()
	var errs []error
	for finished < len(order) {
		select {
		case r := <-results:
			finished++
			if r.err == nil {
				cancel()
				drain()
				return r.conn, nil
			}
			errs = append(errs, fmt.Errorf("%s: %w", u.addrs[r.idx], r.err))
			if launched < len(order) {
				launch()
				stagger.Reset(step)
			}
		case <-stagger.C:
			if launched < len(order) {
				launch()
				stagger.Reset(step)
			}
		case <-ctx.Done():
			cancel()
			drain()
			return nil, ctx.Err()
		}
	}
	return nil, errors.Join(errs...)
}

func (u *upstream) attempt(race context.Context, host string, i int) (net.Conn, error) {
	addr := u.addrs[i]
	release, err := u.acquire(race, host)
	if err != nil {
		return nil, err
	}
	defer release()
	ctx, cancel := context.WithTimeout(race, u.edgeTimeout)
	defer cancel()
	start := time.Now()
	c, err := u.handshake(ctx, host, addr)
	took := time.Since(start)
	result := "ok"
	switch {
	case err == nil:
		u.health.success(i, took)
		result = "ok proto=" + protoOf(c)
	case race.Err() != nil:
		result = "canceled"
	default:
		result = classifyHandshake(ctx, err)
		u.health.failure(i)
	}
	u.logf("handshake host=%s edge=%s ms=%d result=%s", host, addr, took.Milliseconds(), result)
	return c, err
}

func (u *upstream) acquire(ctx context.Context, host string) (func(), error) {
	u.slotsMu.Lock()
	slot, ok := u.slots[host]
	if !ok {
		slot = make(chan struct{}, maxHandshakesPerHost)
		u.slots[host] = slot
	}
	u.slotsMu.Unlock()
	select {
	case slot <- struct{}{}:
		return func() { <-slot }, nil
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}

func protoOf(c net.Conn) string {
	if tc, ok := c.(*tls.Conn); ok && tc.ConnectionState().NegotiatedProtocol == "h2" {
		return "h2"
	}
	return "h1"
}

func classifyHandshake(ctx context.Context, err error) string {
	var rej *tls.ECHRejectionError
	var ne net.Error
	switch {
	case errors.As(err, &rej):
		return "ech-rejected"
	case errors.Is(ctx.Err(), context.DeadlineExceeded), errors.As(err, &ne) && ne.Timeout():
		return "timeout"
	case errors.Is(err, syscall.ECONNRESET), errors.Is(err, syscall.EPIPE), errors.Is(err, io.EOF), errors.Is(err, io.ErrUnexpectedEOF):
		return "reset"
	case errors.Is(err, syscall.ECONNREFUSED):
		return "refused"
	}
	return "error"
}

// handshake performs a fail-closed TLS 1.3 ECH handshake against addr.
// On an ECHRejectionError carrying a valid RetryConfigList, it stores the new config,
// notifies onConfig if changed, and retries once. It never falls back to plaintext SNI.
func (u *upstream) handshake(ctx context.Context, host, addr string) (net.Conn, error) {
	for retried := false; ; retried = true {
		raw, err := u.dialer.DialContext(ctx, "tcp", addr)
		if err != nil {
			return nil, err
		}
		tc := tls.Client(raw, &tls.Config{
			ServerName:                     host,
			RootCAs:                        u.roots,
			EncryptedClientHelloConfigList: *u.ech.Load(),
			MinVersion:                     tls.VersionTLS13,
			NextProtos:                     []string{"h2", "http/1.1"},
		})
		err = tc.HandshakeContext(ctx)
		if err == nil {
			return tc, nil
		}
		raw.Close()
		var rej *tls.ECHRejectionError
		if !retried && errors.As(err, &rej) && len(rej.RetryConfigList) > 0 && ValidECHConfigList(rej.RetryConfigList) {
			u.logf("ech-retry host=%s edge=%s bytes=%d", host, addr, len(rej.RetryConfigList))
			cfg := append([]byte(nil), rej.RetryConfigList...)
			prev := u.ech.Swap(&cfg)
			if prev == nil || !bytes.Equal(*prev, cfg) {
				u.onConfig(cfg)
			}
			continue
		}
		return nil, err
	}
}

func withPort(addrs []string) []string {
	out := make([]string, 0, len(addrs))
	for _, a := range addrs {
		if _, _, err := net.SplitHostPort(a); err != nil {
			a = net.JoinHostPort(a, "443")
		}
		out = append(out, a)
	}
	return out
}
