package main

import (
	"bytes"
	"context"
	"encoding/json"
	"encoding/xml"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"path"
	"strings"
	"time"
)

type api struct {
	server  server
	base    *url.URL
	headers http.Header
}

func endpoint(s server) (api, error) {
	u, e := url.Parse(strings.TrimSpace(s.Address))
	if e != nil || u.User != nil || u.Hostname() == "" || u.Fragment != "" || u.RawQuery != "" || (u.Scheme != "http" && u.Scheme != "https") {
		return api{}, invalid
	}
	if u.Scheme == "http" && s.Kind != "dlna" {
		ip := net.ParseIP(u.Hostname())
		if !ip.IsPrivate() && !ip.IsLoopback() && u.Hostname() != "localhost" && !strings.HasSuffix(u.Hostname(), ".local") {
			return api{}, invalid
		}
	}
	h := make(http.Header)
	h.Set("Accept-Encoding", "identity")
	return api{s, u, h}, nil
}
func (a api) link(id string) *url.URL {
	u := *a.base
	u.Path = path.Join("/", u.Path, id)
	u.RawPath = ""
	return &u
}
func sameServer(a, b *url.URL) bool {
	return a.Scheme == b.Scheme && strings.EqualFold(a.Host, b.Host) && b.User == nil
}
func (a api) call(ctx context.Context, method string, u *url.URL, body string, h http.Header) (*http.Response, error) {
	if !sameServer(a.base, u) {
		return nil, invalid
	}
	req, e := http.NewRequestWithContext(ctx, method, u.String(), strings.NewReader(body))
	if e != nil {
		return nil, e
	}
	req.Header = a.headers.Clone()
	if a.server.Kind == "webdav" && a.server.User != "" {
		req.SetBasicAuth(a.server.User, a.server.Secret)
	}
	for k, v := range h {
		req.Header[k] = v
	}
	client := http.Client{Timeout: 18 * time.Second, CheckRedirect: func(r *http.Request, via []*http.Request) error {
		if len(via) > 4 || r.URL.User != nil {
			return http.ErrUseLastResponse
		}
		if sameServer(a.base, r.URL) {
			return nil
		}
		// WebDAV gateways can redirect a file to a signed HTTPS object. Never
		// forward a user's password or server-specific headers to that host.
		if a.server.Kind != "webdav" || method != "GET" || r.URL.Scheme != "https" {
			return http.ErrUseLastResponse
		}
		r.Header = make(http.Header)
		for _, k := range []string{"Range", "If-Range", "Accept-Encoding"} {
			if value := req.Header.Get(k); value != "" {
				r.Header.Set(k, value)
			}
		}
		return nil
	}}
	res, e := client.Do(req)
	if e != nil {
		return nil, e
	}
	if res.StatusCode < 200 || res.StatusCode >= 300 {
		res.Body.Close()
		if res.StatusCode == 429 || res.StatusCode == 503 {
			return nil, throttled
		}
		if res.StatusCode == 401 || res.StatusCode == 403 {
			return nil, denied
		}
		return nil, unsupported
	}
	return res, nil
}
func (a api) decode(ctx context.Context, method string, u *url.URL, body string, h http.Header, result any) error {
	res, e := a.call(ctx, method, u, body, h)
	if e != nil {
		return e
	}
	defer res.Body.Close()
	payload, e := io.ReadAll(io.LimitReader(res.Body, 8<<20))
	if e != nil {
		return e
	}
	if bytes.HasPrefix(bytes.TrimSpace(payload), []byte("<")) {
		return xml.Unmarshal(payload, result)
	}
	return json.Unmarshal(payload, result)
}
func (a api) stream(ctx context.Context, u *url.URL) (reply, *reader, error) {
	res, e := a.call(ctx, "GET", u, "", http.Header{"Range": {"bytes=0-0"}})
	if e != nil {
		return nil, nil, e
	}
	defer res.Body.Close()
	var size int64
	if _, e = fmt.Sscanf(res.Header.Get("Content-Range"), "bytes 0-0/%d", &size); e != nil || res.StatusCode != 206 || size <= 0 {
		return nil, nil, unsupported
	}
	etag := res.Header.Get("ETag")
	if etag == "" || strings.HasPrefix(etag, "W/") {
		etag = res.Header.Get("Last-Modified")
	}
	return nil, &reader{parallel: true, length: size, validator: etag, close: func() {}, read: func(buf []byte, off int64) error {
		interval := fmt.Sprintf("%d-%d", off, off+int64(len(buf))-1)
		h := http.Header{"Range": {"bytes=" + interval}}
		if etag != "" {
			h.Set("If-Range", etag)
		}
		res, err := a.call(context.Background(), "GET", u, "", h)
		if err != nil {
			return err
		}
		defer res.Body.Close()
		if res.StatusCode != 206 || res.Header.Get("Content-Range") != fmt.Sprintf("bytes %s/%d", interval, size) {
			return changed
		}
		_, err = io.ReadFull(res.Body, buf)
		return err
	}}, nil
}

func web(ctx context.Context, q request) (reply, *reader, error) {
	a, err := endpoint(q.Server)
	if err != nil {
		return nil, nil, err
	}
	switch q.Server.Kind {
	case "dlna":
		return a.dlna(ctx, q)
	case "webdav":
		return a.webdav(ctx, q)
	case "plex":
		return a.plex(ctx, q)
	default:
		return a.library(ctx, q)
	}
}

type davResults struct {
	Responses []struct {
		Href  string `xml:"href"`
		Props []struct {
			Status     string    `xml:"status"`
			ETag       string    `xml:"prop>getetag"`
			Collection *struct{} `xml:"prop>resourcetype>collection"`
		} `xml:"propstat"`
	} `xml:"response"`
}

func (a api) webdav(ctx context.Context, q request) (reply, *reader, error) {
	if !safePath(q.ID) {
		return nil, nil, invalid
	}
	if q.Op == "open" {
		return a.stream(ctx, a.link(q.ID))
	}
	return browse(ctx, q, func(id string) ([]entry, error) { return a.collection(ctx, q, id) })
}

func (a api) collection(ctx context.Context, q request, folder string) ([]entry, error) {
	u := a.link(folder)
	u.Path = strings.TrimSuffix(u.Path, "/") + "/"
	var result davResults
	err := a.decode(ctx, "PROPFIND", u, "<d:propfind xmlns:d=\"DAV:\"><d:prop><d:resourcetype/><d:getetag/></d:prop></d:propfind>",
		http.Header{"Depth": {"1"}, "Content-Type": {"application/xml"}}, &result)
	if err != nil {
		return nil, err
	}
	var items []entry
	for _, row := range result.Responses {
		href, err := u.Parse(row.Href)
		if err != nil || !sameServer(u, href) || !strings.HasPrefix(href.Path, u.Path) {
			continue
		}
		name := strings.TrimSuffix(strings.TrimPrefix(href.Path, u.Path), "/")
		if name == "" || strings.HasPrefix(name, ".") || strings.Contains(name, "/") || !safePath(name) {
			continue
		}
		inner := strings.HasSuffix(href.Path, "/")
		var version string
		for _, p := range row.Props {
			if !strings.Contains(p.Status, " 200 ") {
				continue
			}
			inner = inner || p.Collection != nil
			if tag := strings.TrimSpace(p.ETag); len(tag) > 2 && strings.HasPrefix(tag, "\"") && strings.HasSuffix(tag, "\"") {
				version = tag
			}
		}
		id := path.Join(folder, name)
		item := entry{ID: id, Title: name, Folder: inner}
		if !inner {
			ext := extension(name)
			if ext == "" {
				continue
			}
			item.Source = source(q.Server, id, version, ext)
		}
		items = append(items, item)
	}
	return items, nil
}
