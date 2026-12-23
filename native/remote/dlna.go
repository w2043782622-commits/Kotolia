package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/xml"
	"fmt"
	"net"
	"net/http"
	"net/url"
	"strings"
	"time"
)

// Only send the standard MediaServer discovery query when the user requests it.
func discover() (reply, error) {
	c, e := net.ListenUDP("udp4", &net.UDPAddr{IP: net.IPv4zero})
	if e != nil {
		return nil, e
	}
	defer c.Close()
	query := "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n"
	dst := &net.UDPAddr{IP: net.IPv4(239, 255, 255, 250), Port: 1900}
	if _, e = c.WriteToUDP([]byte(query), dst); e != nil {
		return nil, e
	}
	c.SetReadDeadline(time.Now().Add(3 * time.Second))
	seen := map[string]bool{}
	items := []entry{}
	buf := make([]byte, 8192)
	for len(items) < 32 {
		n, peer, err := c.ReadFromUDP(buf)
		if err != nil {
			break
		}
		if !peer.IP.IsPrivate() && !peer.IP.IsLinkLocalUnicast() {
			continue
		}
		r, err := http.ReadResponse(bufio.NewReader(bytes.NewReader(buf[:n])), nil)
		if err != nil {
			continue
		}
		r.Body.Close()
		loc := r.Header.Get("Location")
		u, err := url.Parse(loc)
		if err != nil || u.User != nil || u.RawQuery != "" || u.Fragment != "" || !peer.IP.Equal(net.ParseIP(u.Hostname())) || (u.Scheme != "http" && u.Scheme != "https") || seen[loc] {
			continue
		}
		seen[loc] = true
		items = append(items, entry{ID: loc, Title: u.Host, Detail: "DLNA"})
	}
	return reply{"items": items}, nil
}

type descriptor struct {
	Base     string `xml:"URLBase"`
	Services []struct {
		Kind    string `xml:"serviceType"`
		Control string `xml:"controlURL"`
	} `xml:"device>serviceList>service"`
}
type didlItem struct {
	ID        string `xml:"id,attr"`
	Title     string `xml:"title"`
	Resources []struct {
		Address  string `xml:",chardata"`
		Info     string `xml:"protocolInfo,attr"`
		Duration string `xml:"duration,attr"`
	} `xml:"res"`
}
type didl struct {
	Folders []didlItem `xml:"container"`
	Items   []didlItem `xml:"item"`
}

func (a api) dlna(ctx context.Context, q request) (reply, *reader, error) {
	if q.Op == "search" {
		result, err := walk(ctx, q, func(id string) ([]entry, error) {
			var items []entry
			for start, more := 0, true; more && start < 1000; {
				page, _, err := a.dlna(ctx, request{Op: "list", ID: id, Start: start, Server: q.Server})
				if err != nil {
					return items, err
				}
				items = append(items, page["items"].([]entry)...)
				start, more = page["next"].(int), page["more"].(bool)
			}
			return items, nil
		})
		return result, nil, err
	}
	var doc descriptor
	if err := a.decode(ctx, "GET", a.base, "", nil, &doc); err != nil {
		return nil, nil, err
	}
	var control *url.URL
	var service string
	for _, v := range doc.Services {
		if strings.HasPrefix(v.Kind, "urn:schemas-upnp-org:service:ContentDirectory:") {
			base := a.base
			if u, e := url.Parse(doc.Base); e == nil && sameServer(base, u) {
				base = u
			}
			control, _ = base.Parse(v.Control)
			service = v.Kind
			break
		}
	}
	if control == nil || !sameServer(a.base, control) {
		return nil, nil, unsupported
	}
	id := q.ID
	if id == "" {
		id = "0"
	}
	flag := "BrowseDirectChildren"
	if q.Op == "open" {
		flag = "BrowseMetadata"
	}
	var escaped bytes.Buffer
	xml.EscapeText(&escaped, []byte(id))
	if strings.ContainsAny(service, "\"<>&\r\n") {
		return nil, nil, invalid
	}
	body := fmt.Sprintf(`<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body><u:Browse xmlns:u="%s"><ObjectID>%s</ObjectID><BrowseFlag>%s</BrowseFlag><Filter>*</Filter><StartingIndex>%d</StartingIndex><RequestedCount>80</RequestedCount><SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>`, service, escaped.String(), flag, q.Start)
	var soap struct {
		Result   string `xml:"Body>BrowseResponse>Result"`
		Total    int    `xml:"Body>BrowseResponse>TotalMatches"`
		Returned int    `xml:"Body>BrowseResponse>NumberReturned"`
	}
	err := a.decode(ctx, "POST", control, body, http.Header{"Soapaction": {"\"" + service + "#Browse\""}, "Content-Type": {"text/xml; charset=utf-8"}}, &soap)
	if err != nil {
		return nil, nil, err
	}
	var list didl
	if err = xml.Unmarshal([]byte(soap.Result), &list); err != nil {
		return nil, nil, err
	}
	items := []entry{}
	for _, v := range list.Folders {
		items = append(items, entry{ID: v.ID, Title: v.Title, Folder: true})
	}
	for _, v := range list.Items {
		for _, f := range v.Resources {
			u, err := a.base.Parse(strings.TrimSpace(f.Address))
			if err != nil || u.User != nil || !strings.EqualFold(a.base.Hostname(), u.Hostname()) || u.Scheme != a.base.Scheme {
				continue
			}
			ext := extension(u.Path)
			if ext == "" {
				if !strings.Contains(f.Info, "video/") {
					continue
				}
				ext = ".mp4"
			}
			if q.Op == "open" && v.ID == id {
				a.base = u
				return a.stream(ctx, u)
			}
			items = append(items, entry{ID: v.ID, Title: v.Title, Source: source(q.Server, v.ID, "", ext), Detail: strings.Split(f.Duration, ".")[0]})
			break
		}
	}
	next := q.Start + soap.Returned
	return reply{"items": items, "next": next, "more": soap.Returned > 0 && next < soap.Total}, nil, nil
}
