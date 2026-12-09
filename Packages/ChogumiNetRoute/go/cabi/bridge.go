package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"chogumiech/ech"
)

type handleRegistry struct {
	mu      sync.RWMutex
	handles map[uint64]*ech.Engine
	nextID  atomic.Uint64
}

func newHandleRegistry() *handleRegistry {
	return &handleRegistry{
		handles: make(map[uint64]*ech.Engine),
	}
}

func (r *handleRegistry) allocID() uint64 {
	for {
		id := r.nextID.Add(1)
		if id != 0 {
			return id
		}
	}
}

func (r *handleRegistry) Create(initialECHBase64 string, onECHConfig func(string)) uint64 {
	var initialConfig []byte
	if decoded, ok := ech.DecodeECHConfigBase64(initialECHBase64); ok {
		initialConfig = decoded
	}
	var onConfigBytes func([]byte)
	if onECHConfig != nil {
		onConfigBytes = func(cfg []byte) {
			if len(cfg) == 0 {
				return
			}
			onECHConfig(base64.StdEncoding.EncodeToString(cfg))
		}
	}
	return r.CreateWithOptions(ech.Options{
		ECHConfig:   initialConfig,
		OnECHConfig: onConfigBytes,
	})
}

func (r *handleRegistry) CreateWithOptions(opts ech.Options) uint64 {
	eng := ech.NewEngine(opts)
	id := r.allocID()
	r.mu.Lock()
	r.handles[id] = eng
	r.mu.Unlock()
	return id
}

func (r *handleRegistry) Get(handle uint64) (*ech.Engine, bool) {
	if handle == 0 {
		return nil, false
	}
	r.mu.RLock()
	eng, ok := r.handles[handle]
	r.mu.RUnlock()
	return eng, ok
}

func (r *handleRegistry) RoundTrip(
	handle uint64,
	requestID uint64,
	method string,
	rawURL string,
	headersJSON string,
	body []byte,
	timeoutMS int64,
) (ech.Response, string) {
	if handle == 0 {
		return ech.Response{ErrorCode: ech.ErrInvalidArg, ErrorMessage: "invalid handle 0"}, ""
	}
	eng, ok := r.Get(handle)
	if !ok {
		return ech.Response{ErrorCode: ech.ErrStopped, ErrorMessage: "engine stopped"}, ""
	}
	if timeoutMS < 0 {
		return ech.Response{ErrorCode: ech.ErrInvalidArg, ErrorMessage: "negative timeout_ms"}, ""
	}
	headers, err := decodeHeadersJSON(headersJSON)
	if err != nil {
		return ech.Response{ErrorCode: ech.ErrInvalidArg, ErrorMessage: err.Error()}, ""
	}
	resp := eng.RoundTrip(ech.Request{
		ID:      requestID,
		Method:  method,
		URL:     rawURL,
		Headers: headers,
		Body:    body,
		Timeout: time.Duration(timeoutMS) * time.Millisecond,
	})
	if resp.ErrorCode != ech.ErrOK {
		return resp, ""
	}
	encodedHeaders, err := encodeHeadersJSON(resp.Headers)
	if err != nil {
		return ech.Response{
			ErrorCode:    ech.ErrNetworkError,
			ErrorMessage: fmt.Sprintf("encode response headers: %v", err),
		}, ""
	}
	return resp, encodedHeaders
}

func (r *handleRegistry) Cancel(handle uint64, requestID uint64) {
	if eng, ok := r.Get(handle); ok {
		eng.Cancel(requestID)
	}
}

func (r *handleRegistry) ResetNetwork(handle uint64) {
	if eng, ok := r.Get(handle); ok {
		eng.ResetNetwork()
	}
}

func (r *handleRegistry) Destroy(handle uint64) {
	if handle == 0 {
		return
	}
	r.mu.Lock()
	eng, ok := r.handles[handle]
	if ok {
		delete(r.handles, handle)
	}
	r.mu.Unlock()
	if ok && eng != nil {
		eng.Stop()
	}
}

func decodeHeadersJSON(raw string) ([]ech.Header, error) {
	if strings.TrimSpace(raw) == "" {
		return nil, nil
	}
	var pairs [][]string
	if err := json.Unmarshal([]byte(raw), &pairs); err != nil {
		return nil, fmt.Errorf("invalid headers_json: %w", err)
	}
	if pairs == nil {
		return nil, errors.New("invalid headers_json: null")
	}
	out := make([]ech.Header, 0, len(pairs))
	for i, pair := range pairs {
		if len(pair) != 2 {
			return nil, fmt.Errorf("invalid headers_json entry %d: expected [name, value]", i)
		}
		if strings.TrimSpace(pair[0]) == "" {
			return nil, fmt.Errorf("invalid headers_json entry %d: empty header name", i)
		}
		out = append(out, ech.Header{Name: pair[0], Value: pair[1]})
	}
	return out, nil
}

func encodeHeadersJSON(headers []ech.Header) (string, error) {
	pairs := make([][2]string, len(headers))
	for i, h := range headers {
		pairs[i] = [2]string{h.Name, h.Value}
	}
	var buf bytes.Buffer
	enc := json.NewEncoder(&buf)
	enc.SetEscapeHTML(false)
	if err := enc.Encode(pairs); err != nil {
		return "", err
	}
	return string(bytes.TrimSuffix(buf.Bytes(), []byte("\n"))), nil
}

var globalRegistry = newHandleRegistry()
