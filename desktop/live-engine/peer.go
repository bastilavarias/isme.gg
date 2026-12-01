package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/pion/webrtc/v4"
)

const channelLabel = "isme-live-demo-v1"
const chunkSize = 12 << 10

type response struct {
	data []byte
	err  error
}
type pending struct {
	id   uint64
	data []byte
	done chan response
}
type peer struct {
	pc      *webrtc.PeerConnection
	mu      sync.Mutex
	dc      *webrtc.DataChannel
	pending *pending
	next    atomic.Uint64
	upload  chan struct{}
	lab     *lab
}

func newPeer(l *lab) (*peer, error) {
	var settings webrtc.SettingEngine
	settings.SetIncludeLoopbackCandidate(true)
	settings.SetIPFilter(func(ip net.IP) bool { return ip.To4() != nil && (!l.loopbackOnly || ip.IsLoopback()) })
	settings.SetInterfaceFilter(func(name string) bool {
		if l.loopbackOnly {
			return true
		}
		return !strings.HasPrefix(name, "docker") && !strings.HasPrefix(name, "br-") && !strings.HasPrefix(name, "veth")
	})
	pc, err := webrtc.NewAPI(webrtc.WithSettingEngine(settings)).NewPeerConnection(webrtc.Configuration{})
	if err != nil {
		return nil, err
	}
	p := &peer{pc: pc, lab: l, upload: make(chan struct{}, 1)}
	pc.OnDataChannel(func(dc *webrtc.DataChannel) {
		if dc.Label() != channelLabel {
			_ = dc.Close()
			return
		}
		p.attach(dc)
	})
	return p, nil
}
func (p *peer) attach(dc *webrtc.DataChannel) {
	p.mu.Lock()
	if p.dc != nil {
		p.mu.Unlock()
		_ = dc.Close()
		return
	}
	p.dc = dc
	p.mu.Unlock()
	dc.OnMessage(func(m webrtc.DataChannelMessage) {
		if !m.IsString {
			p.receive(dc, m.Data)
		}
	})
}
func (p *peer) connected() bool {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.dc != nil && p.dc.ReadyState() == webrtc.DataChannelStateOpen
}
func frame(kind byte, id uint64, data []byte) []byte {
	b := make([]byte, 9+len(data))
	b[0] = kind
	binary.BigEndian.PutUint64(b[1:9], id)
	copy(b[9:], data)
	return b
}
func (p *peer) receive(dc *webrtc.DataChannel, b []byte) {
	if len(b) < 9 || len(b) > 9+chunkSize {
		return
	}
	kind, id, data := b[0], binary.BigEndian.Uint64(b[1:9]), b[9:]
	if kind == 'q' {
		if !segmentName.Match(data) {
			return
		}
		select {
		case p.upload <- struct{}{}:
			go p.sendCached(dc, id, string(data))
		default:
			_ = dc.Send(frame('m', id, nil))
		}
		return
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	q := p.pending
	if q == nil || q.id != id {
		return
	}
	finish := func(r response) { p.pending = nil; q.done <- r }
	switch kind {
	case 'd':
		if len(q.data)+len(data) > maxSegment {
			finish(response{err: errors.New("oversized peer segment")})
			return
		}
		q.data = append(q.data, data...)
	case 'e':
		finish(response{data: q.data})
	case 'm':
		finish(response{err: errors.New("peer cache miss")})
	}
}
func (p *peer) sendCached(dc *webrtc.DataChannel, id uint64, name string) {
	defer func() { <-p.upload }()
	// Only origin-fetched segments are served; no proxying arbitrary peer requests.
	b := p.lab.cache.get(name)
	if b == nil {
		_ = dc.Send(frame('m', id, nil))
		return
	}
	deadline := time.Now().Add(2 * time.Second)
	for i := 0; i < len(b); i += chunkSize {
		for dc.BufferedAmount() > 128<<10 {
			if time.Now().After(deadline) || dc.ReadyState() != webrtc.DataChannelStateOpen {
				return
			}
			time.Sleep(5 * time.Millisecond)
		}
		end := min(i+chunkSize, len(b))
		if err := dc.Send(frame('d', id, b[i:end])); err != nil {
			return
		}
		p.lab.stats.upload.Add(uint64(end - i))
	}
	_ = dc.Send(frame('e', id, nil))
}
func (p *peer) request(ctx context.Context, name string) ([]byte, error) {
	p.mu.Lock()
	dc := p.dc
	if dc == nil || dc.ReadyState() != webrtc.DataChannelStateOpen || p.pending != nil {
		p.mu.Unlock()
		return nil, errors.New("peer unavailable or busy")
	}
	q := &pending{id: p.next.Add(1), done: make(chan response, 1)}
	p.pending = q
	p.mu.Unlock()
	defer func() {
		p.mu.Lock()
		if p.pending == q {
			p.pending = nil
		}
		p.mu.Unlock()
	}()
	if err := dc.Send(frame('q', q.id, []byte(name))); err != nil {
		return nil, err
	}
	select {
	case r := <-q.done:
		return r.data, r.err
	case <-ctx.Done():
		return nil, ctx.Err()
	}
}
func (p *peer) description(offer bool) (webrtc.SessionDescription, error) {
	var d webrtc.SessionDescription
	var err error
	if offer {
		dc, e := p.pc.CreateDataChannel(channelLabel, nil)
		if e != nil {
			return d, e
		}
		p.attach(dc)
		d, err = p.pc.CreateOffer(nil)
	} else {
		d, err = p.pc.CreateAnswer(nil)
	}
	if err != nil {
		return d, err
	}
	gathered := webrtc.GatheringCompletePromise(p.pc)
	if err = p.pc.SetLocalDescription(d); err != nil {
		return d, err
	}
	select {
	case <-gathered:
	case <-time.After(6 * time.Second):
		return d, errors.New("ICE gathering timed out")
	}
	return *p.pc.LocalDescription(), nil
}
func (l *lab) replacePeer(p *peer) {
	l.mu.Lock()
	old := l.peer
	l.peer = p
	l.mu.Unlock()
	if old != nil {
		_ = old.pc.Close()
	}
}
func (l *lab) signal(w http.ResponseWriter, r *http.Request, action string) {
	l.signalMu.Lock()
	defer l.signalMu.Unlock()
	fail := func() { http.Error(w, "pairing failed", 400) }
	if action == "disconnect" {
		l.replacePeer(nil)
		w.WriteHeader(204)
		return
	}
	var remote webrtc.SessionDescription
	if action != "offer" {
		r.Body = http.MaxBytesReader(w, r.Body, 64<<10)
		if err := json.NewDecoder(r.Body).Decode(&remote); err != nil {
			fail()
			return
		}
	}
	if action == "accept" {
		l.mu.Lock()
		p := l.peer
		l.mu.Unlock()
		if p == nil || remote.Type != webrtc.SDPTypeAnswer || p.pc.SetRemoteDescription(remote) != nil {
			fail()
			return
		}
		w.WriteHeader(204)
		return
	}
	p, err := newPeer(l)
	if err != nil {
		fail()
		return
	}
	if action == "answer" {
		if remote.Type != webrtc.SDPTypeOffer || p.pc.SetRemoteDescription(remote) != nil {
			_ = p.pc.Close()
			fail()
			return
		}
	}
	local, err := p.description(action == "offer")
	if err != nil {
		_ = p.pc.Close()
		fail()
		return
	}
	l.replacePeer(p)
	w.Header().Set("Content-Type", "application/json")
	_ = json.NewEncoder(w).Encode(local)
}
