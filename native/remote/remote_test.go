package main

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/rand"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"github.com/pkg/sftp"
	"golang.org/x/crypto/ssh"
)

const fixtureID = "9b369ae9-0ec6-4c9a-af04-cb57c4223454"
const video = "sample-content-for-seeking"

func verify(t *testing.T, s server, folder string) {
	t.Helper()
	result, e := run(request{Op: "list", Server: s, ID: folder}, nil)
	if e != nil {
		t.Fatal(e)
	}
	entries := result["items"].([]entry)
	if len(entries) != 1 || entries[0].Source == "" {
		t.Fatal("expected one playable item")
	}
	link := entries[0].Source
	if strings.Contains(link, "private-token") || strings.Contains(link, "127.0.0.1") {
		t.Fatal("unexpected server info")
	}
	opened, e := run(request{Op: "open", Server: s, Source: link}, nil)
	if e != nil {
		t.Fatal(e)
	}
	handle := opened["handle"].(string)
	defer run(request{Op: "close", Handle: handle}, nil)
	for _, offset := range []int{10, 2, 0} {
		buf := make([]byte, 6)
		_, err := run(request{Op: "read", Handle: handle, Offset: int64(offset)}, buf)
		if err != nil || string(buf) != video[offset:offset+6] {
			t.Fatal("range mismatch", err)
		}
	}
	if _, e = run(request{Op: "read", Handle: handle, Offset: int64(len(video))}, make([]byte, 1)); e != invalid {
		t.Fatal("unexpected range")
	}
}

func serveVideo(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("ETag", `"v1"`)
	http.ServeContent(w, r, "sample.mp4", time.Time{}, strings.NewReader(video))
}
func TestWebDAV(t *testing.T) {
	h := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		name, pass, ok := r.BasicAuth()
		if !ok || name != "name" || pass != "private-token" {
			w.WriteHeader(401)
			return
		}
		if r.Method == "PROPFIND" && r.URL.Path == "/dav/Films/" && r.Header.Get("Depth") == "1" {
			w.WriteHeader(207)
			io.WriteString(w, `<d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/Films/</d:href></d:response><d:response><d:href>/dav/Films/Test%20film.mp4</d:href><d:propstat><d:status>HTTP/1.1 200 OK</d:status><d:prop><d:getetag>"v1"</d:getetag></d:prop></d:propstat></d:response><d:response><d:href>https://other.invalid/new.mp4</d:href></d:response></d:multistatus>`)
			return
		}
		if r.URL.Path == "/dav/Films/Test film.mp4" {
			serveVideo(w, r)
			return
		}
		w.WriteHeader(404)
	}))
	defer h.Close()
	s := server{ID: fixtureID, Kind: "webdav", Address: h.URL + "/dav/", User: "name", Secret: "private-token"}
	verify(t, s, "Films")
	items, err := run(request{Op: "list", Server: s, ID: "Films"}, nil)
	if err != nil || items["items"].([]entry)[0].Source != source(s, "Films/Test film.mp4", "\"v1\"", ".mp4") {
		t.Fatal("missing WebDAV revision", err)
	}
	stale := source(s, "Films/Test film.mp4", "\"old\"", ".mp4")
	if _, err := run(request{Op: "open", Server: s, Source: stale}, nil); err != changed {
		t.Fatal("accepted a replaced file", err)
	}
	s.Secret = "bad"
	if _, err := run(request{Op: "list", Server: s}, nil); err != denied {
		t.Fatal(err)
	}
	if _, err := run(request{Op: "list", Server: s, ID: "../other"}, nil); err != invalid {
		t.Fatal("unsafe path")
	}
}

func TestMediaLibraries(t *testing.T) {
	for _, kind := range []string{"emby", "jellyfin", "plex"} {
		t.Run(kind, func(t *testing.T) {
			var width atomic.Value
			h := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				if r.URL.Path == "/Users/AuthenticateByName" {
					var body map[string]string
					if r.Method != "POST" || json.NewDecoder(r.Body).Decode(&body) != nil || body["Pw"] != "pass" {
						w.WriteHeader(401)
						return
					}
					io.WriteString(w, `{"AccessToken":"private-token","User":{"Id":"me"}}`)
					return
				}
				if r.Header.Get("X-Emby-Token") != "private-token" && r.Header.Get("X-Plex-Token") != "private-token" {
					w.WriteHeader(401)
					return
				}
				switch r.URL.Path {
				case "/Users/me/Views":
					io.WriteString(w, `{"Items":[{"Id":"films","Name":"Movies","CollectionType":"movies","IsFolder":true}]}`)
				case "/Users/me/Items":
					if q := r.URL.Query(); q.Get("ParentId") != "films" || q.Get("IncludeItemTypes") != "Movie" || q.Get("Recursive") != "true" {
						w.WriteHeader(400)
						return
					}
					io.WriteString(w, `{"Items":[{"Id":"item","Name":"Sample","Type":"Episode","MediaType":"Video","IndexNumber":3,"ParentIndexNumber":1,"SeriesName":"Series","Container":"mp4","ImageTags":{"Primary":"p"},"BackdropImageTags":["b"]}]}`)
				case "/library/sections":
					io.WriteString(w, `<MediaContainer><Directory type="show" key="1" title="Shows"/></MediaContainer>`)
				case "/library/sections/1/all":
					io.WriteString(w, `<MediaContainer><Directory title="All episodes" key="/library/metadata/2/allLeaves"/><Video title="Sample" art="/library/metadata/2/art/3" thumb="/library/metadata/2/thumb/3"><Media container="mp4"><Part key="/library/parts/2/3/file.mp4"/></Media></Video></MediaContainer>`)
				case "/library/parts/2/3/file.mp4", "/Videos/item/stream":
					serveVideo(w, r)
				case "/Items/item/Images/Primary", "/Items/item/Images/Backdrop/0", "/photo/:/transcode":
					width.Store(r.URL.Query().Get("maxWidth") + r.URL.Query().Get("width"))
					w.Header().Set("Content-Type", "image/jpeg")
					io.WriteString(w, "fake")
				default:
					w.WriteHeader(404)
				}
			}))
			defer h.Close()
			s := server{ID: fixtureID, Kind: kind, Address: h.URL, User: "me", Secret: "pass"}
			if kind == "plex" {
				s.Secret = "private-token"
			}
			result, e := run(request{Op: "list", Server: s}, nil)
			if e != nil {
				t.Fatal(e)
			}
			folder := result["items"].([]entry)[0].ID
			verify(t, s, folder)
			result, e = run(request{Op: "list", Server: s, ID: folder}, nil)
			if e != nil {
				t.Fatal(e)
			}
			if count := len(result["items"].([]entry)); count != 1 {
				t.Fatalf("%d titles, want 1", count)
			}
			wide := result["items"].([]entry)[0].Backdrop
			if _, e = poster(context.Background(), s, wide, true, make([]byte, 32)); e != nil || width.Load() != "1600" {
				t.Fatalf("backdrop %q: %v %v", wide, width.Load(), e)
			}
			id := result["items"].([]entry)[0].Poster
			for want, large := range map[string]bool{"360": false, "1080": true} {
				if _, e = poster(context.Background(), s, id, large, make([]byte, 32)); e != nil {
					t.Fatal(e)
				}
				if got := width.Load(); got != want {
					t.Fatalf("poster width %v, want %s", got, want)
				}
			}
		})
	}
}

func TestDLNA(t *testing.T) {
	h := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/desc":
			io.WriteString(w, `<root><device><serviceList><service><serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType><controlURL>/browse</controlURL></service></serviceList></device></root>`)
		case "/browse":
			if !strings.Contains(r.Header.Get("SOAPAction"), "#Browse") {
				w.WriteHeader(400)
				return
			}
			io.WriteString(w, "<Envelope><Body><BrowseResponse><Result>")
			xml.EscapeText(w, []byte(fmt.Sprintf(`<DIDL-Lite><item id="7"><title>Movie</title><res protocolInfo="http-get:*:video/mp4:*">http://%s/sample.mp4</res></item></DIDL-Lite>`, r.Host)))
			io.WriteString(w, "</Result></BrowseResponse></Body></Envelope>")
		case "/sample.mp4":
			serveVideo(w, r)
		default:
			w.WriteHeader(404)
		}
	}))
	defer h.Close()
	verify(t, server{ID: fixtureID, Kind: "dlna", Address: h.URL + "/desc"}, "")
}

func TestSFTP(t *testing.T) {
	root := t.TempDir()
	if e := os.WriteFile(filepath.Join(root, "sample.mp4"), []byte(video), 0600); e != nil {
		t.Fatal(e)
	}
	_, key, _ := ed25519.GenerateKey(rand.Reader)
	signer, e := ssh.NewSignerFromKey(key)
	if e != nil {
		t.Fatal(e)
	}
	cfg := &ssh.ServerConfig{PasswordCallback: func(c ssh.ConnMetadata, p []byte) (*ssh.Permissions, error) {
		if c.User() == "fixture" && bytes.Equal(p, []byte("pass")) {
			return nil, nil
		}
		return nil, denied
	}}
	cfg.AddHostKey(signer)
	listener, e := net.Listen("tcp", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	defer listener.Close()
	go func() {
		for {
			conn, e := listener.Accept()
			if e != nil {
				return
			}
			go func() {
				defer conn.Close()
				server, ch, reqs, e := ssh.NewServerConn(conn, cfg)
				if e != nil {
					return
				}
				defer server.Close()
				go ssh.DiscardRequests(reqs)
				for next := range ch {
					channel, requests, err := next.Accept()
					if err != nil {
						return
					}
					for req := range requests {
						if req.Type != "subsystem" {
							req.Reply(false, nil)
							continue
						}
						req.Reply(true, nil)
						fs, err := sftp.NewServer(channel, sftp.ReadOnly())
						if err != nil {
							return
						}
						fs.Serve()
						fs.Close()
						return
					}
				}
			}()
		}
	}()
	s := server{ID: fixtureID, Kind: "sftp", Address: "sftp://" + listener.Addr().String() + root, User: "fixture", Secret: "pass"}
	if _, err := run(request{Op: "list", Server: s}, nil); err != hostKey(ssh.FingerprintSHA256(signer.PublicKey())) {
		t.Fatal("missing host verification")
	}
	s.Pin = "wrong"
	if _, err := run(request{Op: "list", Server: s}, nil); err != denied {
		t.Fatal("wrong key accepted")
	}
	s.Pin = ssh.FingerprintSHA256(signer.PublicKey())
	verify(t, s, "")
}

func TestServerScope(t *testing.T) {
	s := server{ID: fixtureID, Kind: "smb"}
	link := source(s, "Movies/海.mp4", "42", ".mp4")
	id, rev, e := parseSource(s, link)
	if e != nil || id != "Movies/海.mp4" || rev != revision("42") {
		t.Fatal("round trip failed")
	}
	s.ID = "11111111-2222-3333-4444-555555555555"
	if _, _, e = parseSource(s, link); e == nil {
		t.Fatal("cross-server reference")
	}
	for _, p := range []string{"../x", "a/./b", "a\\b", "/absolute"} {
		if safePath(p) {
			t.Fatal("unsafe locator")
		}
	}
}

type limitedReader int

func (maxBytes limitedReader) ReadAt(buf []byte, offset int64) (int, error) {
	return copy(buf[:min(len(buf), int(maxBytes))], video[offset:]), nil
}
func TestShortReads(t *testing.T) {
	buf := make([]byte, 9)
	if err := readAt(limitedReader(2), buf, 3); err != nil || string(buf) != video[3:12] {
		t.Fatal("incomplete read", err)
	}
	if err := readAt(limitedReader(0), buf, 3); err != io.ErrNoProgress {
		t.Fatal("stalled reader", err)
	}
}

func TestConcurrentWebDAVRanges(t *testing.T) {
	entered := make(chan struct{}, 2)
	release := make(chan struct{})
	h := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Header.Get("Range") {
		case "bytes=0-0":
		case "bytes=8-8":
			w.WriteHeader(http.StatusTooManyRequests)
			return
		default:
			entered <- struct{}{}
			<-release
		}
		serveVideo(w, r)
	}))
	defer h.Close()
	s := server{ID: fixtureID, Kind: "webdav", Address: h.URL}
	opened, err := run(request{Op: "open", Server: s, Source: source(s, "movie.mp4", "", ".mp4")}, nil)
	if err != nil || opened["parallel"] != true {
		t.Fatal("parallel ranges unavailable", err)
	}
	handle := opened["handle"].(string)
	defer run(request{Op: "close", Handle: handle}, nil)
	results := make(chan error, 2)
	for _, offset := range []int64{1, 5} {
		go func(start int64) {
			buf := make([]byte, 3)
			_, err := run(request{Op: "read", Handle: handle, Offset: start}, buf)
			if err == nil && string(buf) != video[start:start+3] {
				err = fmt.Errorf("range mismatch at %d", start)
			}
			results <- err
		}(offset)
	}
	for n := 0; n < 2; n++ {
		select {
		case <-entered:
		case <-time.After(3 * time.Second):
			close(release)
			t.Fatal("independent reads did not overlap")
		}
	}
	close(release)
	for n := 0; n < 2; n++ {
		if err := <-results; err != nil {
			t.Fatal(err)
		}
	}
	if _, err := run(request{Op: "read", Handle: handle, Offset: 8}, make([]byte, 1)); err != throttled {
		t.Fatal("expected throttling", err)
	}
}
