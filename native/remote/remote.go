// Package main exposes a read-only protocol adapter to the two native clients.
// C++ owns media rows, cache files, scheduling, playback and subtitle identity.
package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/url"
	"path"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

type server struct {
	ID, Kind, Address, User, Secret, Pin string
}
type request struct {
	Op, ID, Source, Handle string
	Query                  string
	Offset                 int64
	Start                  int
	Large                  bool
	Limit                  int
	Server                 server
}
type entry struct {
	ID, Title, Detail, Poster, Source, Overview string
	Folder                                      bool
	// Media servers also describe their titles. File shares leave these out.
	Type, Backdrop  string  `json:",omitempty"`
	Year            int     `json:",omitempty"`
	Season, Episode int     `json:",omitempty"`
	Seasons, Items  int     `json:",omitempty"`
	Duration        int64   `json:",omitempty"`
	Watched         float64 `json:",omitempty"`
}

// pageSize keeps one listing small. A caller that only needs a preview can ask for less.
func (q request) pageSize() string {
	if q.Limit > 0 && q.Limit < 80 {
		return strconv.Itoa(q.Limit)
	}
	return "80"
}

type reply map[string]any

var invalid = errors.New("invalid")
var denied = errors.New("denied")
var unsupported = errors.New("unsupported")
var throttled = errors.New("throttled")
var changed = errors.New("changed")

type hostKey string

func (e hostKey) Error() string { return "hostKey" }

type reader struct {
	length    int64
	validator string
	read      func([]byte, int64) error
	close     func()
	parallel  bool
	mu        sync.RWMutex
	closed    bool
}

var readers sync.Map
var serverID = regexp.MustCompile("^[0-9a-fA-F-]{36}$")

func extension(name string) string {
	ext := strings.ToLower(path.Ext(name))
	switch ext {
	case ".mp4", ".m4v", ".mkv", ".mov", ".webm":
		return ext
	}
	return ""
}
func revision(s string) string {
	if s == "" {
		return ""
	}
	sum := sha256.Sum256([]byte(s))
	return hex.EncodeToString(sum[:12])
}
func source(s server, id, version, ext string) string {
	return "nas://" + s.ID + "/" + base64.RawURLEncoding.EncodeToString([]byte(id)) + "~" + revision(version) + ext
}
func parseSource(s server, v string) (string, string, error) {
	u, err := url.Parse(v)
	if err != nil || u.Scheme != "nas" || u.Host != s.ID || u.User != nil || u.RawQuery != "" || u.Fragment != "" || extension(v) == "" {
		return "", "", invalid
	}
	id, rev, ok := strings.Cut(strings.TrimSuffix(strings.TrimPrefix(u.Path, "/"), path.Ext(u.Path)), "~")
	raw, err := base64.RawURLEncoding.DecodeString(id)
	if !ok || err != nil || len(raw) == 0 {
		return "", "", invalid
	}
	return string(raw), rev, nil
}
func page(items []entry, start int) reply {
	sort.SliceStable(items, func(i, j int) bool {
		if items[i].Folder != items[j].Folder {
			return items[i].Folder
		}
		return strings.ToLower(items[i].Title) < strings.ToLower(items[j].Title)
	})
	start = min(len(items), start)
	end := min(start+100, len(items))
	if items == nil {
		items = []entry{}
	}
	return reply{"items": items[start:end], "more": end < len(items), "next": end}
}
func run(q request, buf []byte) (reply, error) {
	if q.Op == "read" || q.Op == "close" {
		v, ok := readers.Load(q.Handle)
		if !ok {
			return nil, invalid
		}
		r := v.(*reader)
		// HTTP ranges use independent requests. Stateful file handles still
		// serialize their reads, and close must join every in-flight read.
		if r.parallel && q.Op == "read" {
			r.mu.RLock()
			defer r.mu.RUnlock()
		} else {
			r.mu.Lock()
			defer r.mu.Unlock()
		}
		if r.closed {
			return nil, invalid
		}
		if q.Op == "close" {
			readers.Delete(q.Handle)
			r.closed = true
			r.close()
			return reply{}, nil
		}
		if len(buf) == 0 || q.Offset < 0 || q.Offset > r.length-int64(len(buf)) {
			return nil, invalid
		}
		if err := r.read(buf, q.Offset); err != nil {
			return nil, err
		}
		return reply{"count": len(buf)}, nil
	}
	if q.Op == "discover" {
		return discover()
	}
	s := q.Server
	if !serverID.MatchString(s.ID) || q.Start < 0 || q.Start > 1000000 || len(s.Address) > 4096 || len(q.ID) > 8192 {
		return nil, invalid
	}
	ctx, cancel := context.WithTimeout(context.Background(), 18*time.Second)
	defer cancel()
	if q.Op == "poster" {
		return poster(ctx, s, q.ID, q.Large, buf)
	}
	var rev string
	if q.Op == "open" {
		var err error
		q.ID, rev, err = parseSource(s, q.Source)
		if err != nil {
			return nil, err
		}
	} else if q.Op == "search" {
		q.ID, q.Start, q.Query = "", 0, strings.TrimSpace(q.Query)
		if q.Query == "" || len(q.Query) > 512 {
			return nil, invalid
		}
	} else if q.Op != "list" {
		return nil, invalid
	}
	var result reply
	var r *reader
	var err error
	switch s.Kind {
	case "smb", "sftp", "nfs":
		result, r, err = files(ctx, q)
	case "webdav", "jellyfin", "emby", "plex", "dlna":
		result, r, err = web(ctx, q)
	default:
		return nil, invalid
	}
	if err != nil {
		return nil, err
	}
	if q.Op != "open" {
		return result, nil
	}
	if r == nil {
		return nil, invalid
	}
	if r.length <= 0 || r.length > 128<<30 {
		r.close()
		return nil, unsupported
	}
	if rev != "" && rev != revision(r.validator) {
		r.close()
		return nil, changed
	}
	var token [16]byte
	rand.Read(token[:])
	handle := hex.EncodeToString(token[:])
	readers.Store(handle, r)
	return reply{"handle": handle, "parallel": r.parallel, "length": r.length, "validator": revision(r.validator)}, nil
}
func response(payload []byte, buf []byte) (out []byte) {
	defer func() {
		if recover() != nil {
			out = []byte("{\"error\":\"failed\"}")
		}
	}()
	var q request
	if json.Unmarshal(payload, &q) != nil {
		return []byte("{\"error\":\"invalid\"}")
	}
	data, err := run(q, buf)
	if err != nil {
		code := "failed"
		switch err {
		case invalid, denied, unsupported, changed, throttled:
			code = err.Error()
		}
		data = reply{"error": code}
		if pin, ok := err.(hostKey); ok {
			data = reply{"error": "hostKey", "pin": string(pin)}
		}
	}
	out, _ = json.Marshal(data)
	return
}

func readAt(f io.ReaderAt, buf []byte, offset int64) error {
	for len(buf) > 0 {
		n, err := f.ReadAt(buf, offset)
		if n == len(buf) {
			return nil
		}
		if err != nil {
			return err
		}
		if n <= 0 {
			return io.ErrNoProgress
		}
		offset += int64(n)
		buf = buf[n:]
	}
	return nil
}
