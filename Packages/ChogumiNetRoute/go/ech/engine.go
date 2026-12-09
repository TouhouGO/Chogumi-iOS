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
	"net/url"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

// ErrorCode matches the C-ABI error_code enum in chogumi_ech.h.
type ErrorCode int32

const (
	ErrOK             ErrorCode = 0
	ErrInvalidArg     ErrorCode = 1
	ErrHostNotAllowed ErrorCode = 2
	ErrCancelled      ErrorCode = 3
	ErrTimeout        ErrorCode = 4
	ErrECHFailed      ErrorCode = 5
	ErrNetworkError   ErrorCode = 6
	ErrStopped        ErrorCode = 7
)

// Header represents a single ordered HTTP header pair, preserving multi-value headers
// such as multiple Set-Cookie entries.
type Header struct {
	Name  string
	Value string
}

// Request describes a single single-hop HTTPS request executed by Engine.
type Request struct {
	ID      uint64
	Method  string
	URL     string
	Headers []Header
	Body    []byte
	Timeout time.Duration
}

// Response is the complete result of a RoundTrip call.
type Response struct {
	StatusCode   int32
	Headers      []Header
	Body         []byte
	ErrorCode    ErrorCode
	ErrorMessage string
}

// Options configures an Engine instance. Zero values use safe built-in defaults.
type Options struct {
	Addrs       []string
	ECHConfig   []byte
	EdgeTimeout time.Duration
	OnECHConfig func(config []byte)
	Logf        func(format string, args ...any)
	RootCAs     *x509.CertPool
}

// configCallbackGate synchronizes OnECHConfig delivery against Engine.Stop so that
// after Stop returns, OnECHConfig is guaranteed never to fire again.
type configCallbackGate struct {
	mu      sync.RWMutex
	stopped bool
	fn      func([]byte)
}

func (g *configCallbackGate) emit(cfg []byte) {
	g.mu.RLock()
	defer g.mu.RUnlock()
	if g.stopped || g.fn == nil {
		return
	}
	g.fn(cfg)
}

func (g *configCallbackGate) stop() {
	g.mu.Lock()
	g.stopped = true
	g.fn = nil
	g.mu.Unlock()
}

type activeRequest struct {
	cancel    context.CancelFunc
	cancelled *atomic.Bool
}

const (
	pendingCancelTTL = 60 * time.Second
	pendingCancelMax = 1024
)

// Engine executes direct zero-DNS ECH HTTPS round trips for bgm.tv and *.bgm.tv.
type Engine struct {
	up         *upstream
	cbGate     *configCallbackGate
	baseCtx    context.Context
	baseCancel context.CancelFunc

	stoppedFlag atomic.Bool

	reqMu          sync.Mutex
	stopped        bool
	active         map[uint64]activeRequest
	pendingCancels map[uint64]time.Time
}

// NewEngine constructs an ECH Engine with built-in edge defaults and fail-closed ECH.
func NewEngine(o Options) *Engine {
	addrs := o.Addrs
	if len(addrs) == 0 {
		addrs = BuiltinAddrs
	}
	logf := o.Logf
	if logf == nil {
		logf = func(string, ...any) {}
	}
	cfg := append([]byte(nil), o.ECHConfig...)
	switch {
	case len(cfg) == 0:
		cfg = append([]byte(nil), BuiltinECHConfig...)
	case !ValidECHConfigList(cfg):
		logf("ech-config-invalid bytes=%d", len(cfg))
		cfg = append([]byte(nil), BuiltinECHConfig...)
	}
	edgeTimeout := o.EdgeTimeout
	if edgeTimeout <= 0 {
		edgeTimeout = DefaultEdgeTimeout
	}
	gate := &configCallbackGate{fn: o.OnECHConfig}
	list := withPort(addrs)
	up := &upstream{
		addrs:       list,
		dialer:      net.Dialer{},
		edgeTimeout: edgeTimeout,
		health:      newHealth(len(list), time.Now),
		slots:       map[string]chan struct{}{},
		roots:       o.RootCAs,
		onConfig:    gate.emit,
		logf:        logf,
	}
	up.ech.Store(&cfg)
	up.pool.Store(up.newPool())

	baseCtx, baseCancel := context.WithCancel(context.Background())
	return &Engine{
		up:             up,
		cbGate:         gate,
		baseCtx:        baseCtx,
		baseCancel:     baseCancel,
		active:         make(map[uint64]activeRequest),
		pendingCancels: make(map[uint64]time.Time),
	}
}

// AllowedHost reports whether host is bgm.tv or a valid subdomain of bgm.tv.
func AllowedHost(host string) bool {
	h := strings.ToLower(host)
	if h == "bgm.tv" {
		return true
	}
	if !strings.HasSuffix(h, ".bgm.tv") {
		return false
	}
	sub := strings.TrimSuffix(h, ".bgm.tv")
	if sub == "" || strings.HasPrefix(sub, ".") || strings.HasSuffix(sub, ".") || strings.Contains(sub, "..") {
		return false
	}
	for _, label := range strings.Split(sub, ".") {
		if len(label) == 0 || label[0] == '-' || label[len(label)-1] == '-' {
			return false
		}
		for i := 0; i < len(label); i++ {
			c := label[i]
			if !((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-') {
				return false
			}
		}
	}
	return true
}

// ValidateURL parses rawURL and enforces the strict https:// + bgm.tv/*.bgm.tv whitelist.
// Returns (u, ErrOK, "") on success, or ErrInvalidArg / ErrHostNotAllowed on rejection.
func ValidateURL(rawURL string) (*url.URL, ErrorCode, string) {
	if rawURL == "" {
		return nil, ErrInvalidArg, "empty url"
	}
	u, err := url.Parse(rawURL)
	if err != nil {
		return nil, ErrInvalidArg, fmt.Sprintf("invalid url: %v", err)
	}
	if u.Opaque != "" {
		return nil, ErrHostNotAllowed, "opaque url not allowed"
	}
	if !strings.EqualFold(u.Scheme, "https") {
		return nil, ErrHostNotAllowed, fmt.Sprintf("scheme %q not allowed; only https is permitted", u.Scheme)
	}
	if u.User != nil {
		return nil, ErrHostNotAllowed, "url userinfo not allowed"
	}
	port := u.Port()
	if port != "" && port != "443" {
		return nil, ErrHostNotAllowed, fmt.Sprintf("port %q not allowed", port)
	}
	hostname := strings.ToLower(u.Hostname())
	if !AllowedHost(hostname) {
		return nil, ErrHostNotAllowed, fmt.Sprintf("host %q not allowed", hostname)
	}
	normalized := *u
	normalized.Scheme = "https"
	normalized.Host = hostname
	return &normalized, ErrOK, ""
}

func isValidHTTPMethod(m string) bool {
	if m == "" || strings.EqualFold(m, http.MethodConnect) {
		return false
	}
	for i := 0; i < len(m); i++ {
		c := m[i]
		if c <= 0x20 || c >= 0x7f {
			return false
		}
		switch c {
		case '(', ')', '<', '>', '@', ',', ';', ':', '\\', '"', '/', '[', ']', '?', '=', '{', '}':
			return false
		}
	}
	return true
}

// RoundTrip executes a single direct ECH HTTPS request without following redirects.
func (e *Engine) RoundTrip(r Request) Response {
	if e.stoppedFlag.Load() {
		return errorResponse(ErrStopped, "engine stopped")
	}
	if !isValidHTTPMethod(r.Method) {
		return errorResponse(ErrInvalidArg, fmt.Sprintf("invalid method %q", r.Method))
	}
	if r.Timeout < 0 {
		return errorResponse(ErrInvalidArg, "negative timeout")
	}
	u, code, msg := ValidateURL(r.URL)
	if code != ErrOK {
		return errorResponse(code, msg)
	}
	for _, h := range r.Headers {
		if strings.TrimSpace(h.Name) == "" {
			return errorResponse(ErrInvalidArg, "empty header name")
		}
	}

	reqCtx, reqCancel, explicitCancel, code, msg := e.registerRequest(r.ID)
	if code != ErrOK {
		return errorResponse(code, msg)
	}
	defer e.unregisterRequest(r.ID, reqCancel)

	callCtx := reqCtx
	var timeoutCtx context.Context
	var timeoutCancel context.CancelFunc
	if r.Timeout > 0 {
		timeoutCtx, timeoutCancel = context.WithTimeout(reqCtx, r.Timeout)
		defer timeoutCancel()
		callCtx = timeoutCtx
	}

	var bodyReader io.Reader
	if len(r.Body) > 0 {
		bodyReader = bytes.NewReader(r.Body)
	}
	httpReq, err := http.NewRequestWithContext(callCtx, r.Method, u.String(), bodyReader)
	if err != nil {
		return errorResponse(ErrInvalidArg, fmt.Sprintf("build request: %v", err))
	}
	httpReq.Host = u.Host
	for _, h := range r.Headers {
		if strings.EqualFold(h.Name, "Host") || strings.EqualFold(h.Name, "Content-Length") {
			continue
		}
		httpReq.Header.Add(h.Name, h.Value)
	}

	resp, err := e.up.RoundTrip(httpReq)
	if err != nil {
		return e.classifyError(err, explicitCancel, timeoutCtx)
	}
	defer resp.Body.Close()

	respBody, err := io.ReadAll(resp.Body)
	if err != nil {
		return e.classifyError(err, explicitCancel, timeoutCtx)
	}

	return Response{
		StatusCode: int32(resp.StatusCode),
		Headers:    flattenHeaders(resp.Header),
		Body:       respBody,
		ErrorCode:  ErrOK,
	}
}

func (e *Engine) registerRequest(id uint64) (context.Context, context.CancelFunc, *atomic.Bool, ErrorCode, string) {
	e.reqMu.Lock()
	defer e.reqMu.Unlock()
	if e.stopped {
		return nil, nil, nil, ErrStopped, "engine stopped"
	}
	if id != 0 {
		if _, preCancelled := e.pendingCancels[id]; preCancelled {
			delete(e.pendingCancels, id)
			return nil, nil, nil, ErrCancelled, "request cancelled"
		}
		if _, dup := e.active[id]; dup {
			return nil, nil, nil, ErrInvalidArg, "duplicate active request id"
		}
	}
	reqCtx, reqCancel := context.WithCancel(e.baseCtx)
	explicitCancel := &atomic.Bool{}
	if id != 0 {
		e.active[id] = activeRequest{cancel: reqCancel, cancelled: explicitCancel}
	}
	return reqCtx, reqCancel, explicitCancel, ErrOK, ""
}

func (e *Engine) unregisterRequest(id uint64, cancel context.CancelFunc) {
	cancel()
	if id == 0 {
		return
	}
	e.reqMu.Lock()
	delete(e.active, id)
	e.reqMu.Unlock()
}

// Cancel cancels an in-flight request or records a pending cancellation if it
// arrives before RoundTrip registers the same request ID.
func (e *Engine) Cancel(requestID uint64) {
	if requestID == 0 {
		return
	}
	e.reqMu.Lock()
	defer e.reqMu.Unlock()
	if e.stopped {
		return
	}
	if ar, ok := e.active[requestID]; ok {
		ar.cancelled.Store(true)
		ar.cancel()
		return
	}
	now := time.Now()
	e.prunePendingCancelsLocked(now)
	e.pendingCancels[requestID] = now
}

func (e *Engine) prunePendingCancelsLocked(now time.Time) {
	cutoff := now.Add(-pendingCancelTTL)
	for id, ts := range e.pendingCancels {
		if ts.Before(cutoff) {
			delete(e.pendingCancels, id)
		}
	}
	if len(e.pendingCancels) >= pendingCancelMax {
		// Evict oldest half to keep map strictly bounded under abusive callers.
		type entry struct {
			id uint64
			ts time.Time
		}
		entries := make([]entry, 0, len(e.pendingCancels))
		for id, ts := range e.pendingCancels {
			entries = append(entries, entry{id: id, ts: ts})
		}
		sort.Slice(entries, func(i, j int) bool { return entries[i].ts.Before(entries[j].ts) })
		for _, item := range entries[:len(entries)/2] {
			delete(e.pendingCancels, item.id)
		}
	}
}

// ResetNetwork clears learned edge latency/cooldown health and retires the active pool.
func (e *Engine) ResetNetwork() {
	if e.stoppedFlag.Load() {
		return
	}
	e.up.health.reset()
	e.up.retire(e.up.pool.Load())
}

// Stop marks the engine stopped, cancels all in-flight requests, closes idle connections,
// and blocks until any active OnECHConfig callback returns so it can never fire again.
func (e *Engine) Stop() {
	e.reqMu.Lock()
	if e.stopped {
		e.reqMu.Unlock()
		return
	}
	e.stopped = true
	e.stoppedFlag.Store(true)
	clear(e.pendingCancels)
	e.baseCancel()
	for _, ar := range e.active {
		ar.cancel()
	}
	e.reqMu.Unlock()

	e.up.pool.Load().CloseIdleConnections()
	e.cbGate.stop()
}

func (e *Engine) classifyError(err error, explicitCancel *atomic.Bool, timeoutCtx context.Context) Response {
	switch {
	case explicitCancel.Load():
		return errorResponse(ErrCancelled, "request cancelled")
	case e.stoppedFlag.Load():
		return errorResponse(ErrStopped, "engine stopped")
	case timeoutCtx != nil && errors.Is(timeoutCtx.Err(), context.DeadlineExceeded):
		return errorResponse(ErrTimeout, err.Error())
	case errors.Is(err, context.Canceled):
		return errorResponse(ErrCancelled, err.Error())
	case isECHError(err):
		return errorResponse(ErrECHFailed, err.Error())
	case isTimeoutError(err):
		return errorResponse(ErrTimeout, err.Error())
	default:
		return errorResponse(ErrNetworkError, err.Error())
	}
}

func isECHError(err error) bool {
	var rej *tls.ECHRejectionError
	if errors.As(err, &rej) {
		return true
	}
	msg := err.Error()
	return strings.Contains(msg, "tls:") &&
		(strings.Contains(msg, "ECH") || strings.Contains(msg, "EncryptedClientHello"))
}

func isTimeoutError(err error) bool {
	if errors.Is(err, context.DeadlineExceeded) {
		return true
	}
	var ne net.Error
	return errors.As(err, &ne) && ne.Timeout()
}

func flattenHeaders(h http.Header) []Header {
	keys := make([]string, 0, len(h))
	for k := range h {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out := make([]Header, 0, len(keys))
	for _, k := range keys {
		for _, v := range h[k] {
			out = append(out, Header{Name: k, Value: v})
		}
	}
	return out
}

func errorResponse(code ErrorCode, msg string) Response {
	return Response{
		ErrorCode:    code,
		ErrorMessage: msg,
	}
}
