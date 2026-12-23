package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"path"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"
)

var mediaID = regexp.MustCompile("^[a-zA-Z0-9_-]{1,256}$")

type login struct {
	User        struct{ ID string }
	AccessToken string
	until       time.Time
}

var logins = map[string]login{}
var loginLock sync.Mutex

func (a api) authenticate(ctx context.Context) (string, error) {
	s := a.server
	auth := fmt.Sprintf(`MediaBrowser Client="Kotolia", Device="Kotolia", DeviceId="%s", Version="1.0"`, s.ID)
	a.headers.Set("Authorization", auth)
	a.headers.Set("X-Emby-Authorization", auth)
	key := revision(s.ID + "\x00" + s.Address + "\x00" + s.User + "\x00" + s.Secret)
	loginLock.Lock()
	defer loginLock.Unlock()
	data, ok := logins[key]
	if !ok || time.Now().After(data.until) {
		payload, _ := json.Marshal(map[string]string{"Username": s.User, "Pw": s.Secret})
		if err := a.decode(ctx, "POST", a.link("Users/AuthenticateByName"), string(payload), http.Header{"Content-Type": {"application/json"}}, &data); err != nil {
			return "", err
		}
		if !mediaID.MatchString(data.User.ID) || data.AccessToken == "" || strings.ContainsAny(data.AccessToken, "\"\r\n") {
			return "", denied
		}
		if len(logins) > 16 {
			clear(logins)
		}
		data.until = time.Now().Add(15 * time.Minute)
		logins[key] = data
	}
	a.headers.Set("Authorization", auth+`, Token="`+data.AccessToken+`"`)
	a.headers.Set("X-Emby-Token", data.AccessToken)
	return data.User.ID, nil
}
func description(year int, duration int64, series string, season, number int) string {
	var fields []string
	if series != "" {
		fields = append(fields, series)
	}
	if number > 0 {
		fields = append(fields, fmt.Sprintf("S%02d E%02d", season, number))
	}
	if year > 0 {
		fields = append(fields, strconv.Itoa(year))
	}
	if duration >= 60000 {
		fields = append(fields, fmt.Sprintf("%d:%02d", duration/3600000, duration/60000%60))
	}
	return strings.Join(fields, "  ·  ")
}

var libraryTypes = map[string]string{"movies": "Movie", "tvshows": "Series"}

// backdrop marks the wide picture of a title. Its poster uses the bare id.
const backdrop = "~backdrop"

func watched(at, length int64, done bool) float64 {
	if done {
		return 1
	}
	if at <= 0 || length <= 0 {
		return 0
	}
	return min(1, float64(at)/float64(length))
}
func (a api) library(ctx context.Context, q request) (reply, *reader, error) {
	// A library keeps its kind in its id, so films listed from it are films and not the folders they lie in.
	shelf, id, typed := strings.Cut(q.ID, ":")
	if typed {
		q.ID = id
	}
	if q.ID != "" && !mediaID.MatchString(q.ID) || typed && libraryTypes[shelf] == "" {
		return nil, nil, invalid
	}
	user, err := a.authenticate(ctx)
	if err != nil {
		return nil, nil, err
	}
	if q.Op == "open" {
		u := a.link("Videos/" + q.ID + "/stream")
		u.RawQuery = "static=true"
		return a.stream(ctx, u)
	}
	u := a.link("Users/" + user + "/Views")
	// The first page of a server holds its libraries. Everything else is made of titles.
	top := q.ID == "" && q.Op != "search"
	if q.Op == "search" {
		u = a.link("Users/" + user + "/Items")
		p := url.Values{"SearchTerm": {q.Query}, "Recursive": {"true"}, "IncludeItemTypes": {"Movie,Series,Episode,Video"},
			"Limit": {strconv.Itoa(searchResults)}, "Fields": {"MediaSources,Overview,ProductionYear"}}
		if a.server.Kind == "emby" {
			ids, err := a.named(ctx, u, q.Query)
			if err != nil {
				return nil, nil, err
			}
			if len(ids) > 0 {
				p.Del("SearchTerm")
				p.Set("Ids", strings.Join(ids, ","))
			}
		}
		u.RawQuery = p.Encode()
	} else if q.ID != "" {
		u = a.link("Users/" + user + "/Items")
		p := url.Values{"ParentId": {q.ID}, "StartIndex": {strconv.Itoa(q.Start)}, "Limit": {q.pageSize()}, "Fields": {"MediaSources,Overview,ProductionYear"}, "SortBy": {"SortName"}}
		if typed {
			p.Set("Recursive", "true")
			p.Set("IncludeItemTypes", libraryTypes[shelf])
		}
		u.RawQuery = p.Encode()
	}
	var result struct {
		TotalRecordCount int
		Items            []struct {
			ID, Name, Type, MediaType, Container, SeriesName, Overview, CollectionType string
			IsFolder                                                                   bool
			ProductionYear, ParentIndexNumber, IndexNumber                             int
			RunTimeTicks                                                               int64
			ImageTags                                                                  map[string]string
			BackdropImageTags                                                          []string
			UserData                                                                   struct {
				PlaybackPositionTicks int64
				Played                bool
			}
			MediaSources []struct{ Container string }
		}
	}
	if err := a.decode(ctx, "GET", u, "", nil, &result); err != nil {
		return nil, nil, err
	}
	items := []entry{}
	for _, v := range result.Items {
		if !mediaID.MatchString(v.ID) {
			continue
		}
		item := entry{ID: v.ID, Title: v.Name, Overview: v.Overview, Folder: v.IsFolder || top, Detail: description(v.ProductionYear, v.RunTimeTicks/10000, v.SeriesName, v.ParentIndexNumber, v.IndexNumber)}
		if top && libraryTypes[v.CollectionType] != "" {
			item.ID = v.CollectionType + ":" + v.ID
		}
		item.Type = strings.ToLower(v.Type)
		item.Year, item.Season, item.Episode, item.Duration = v.ProductionYear, v.ParentIndexNumber, v.IndexNumber, v.RunTimeTicks/10000
		if item.Type == "season" {
			item.Season, item.Episode = v.IndexNumber, 0
		}
		item.Watched = watched(v.UserData.PlaybackPositionTicks, v.RunTimeTicks, v.UserData.Played)
		if v.ImageTags["Primary"] != "" {
			item.Poster = v.ID
		}
		if len(v.BackdropImageTags) > 0 {
			item.Backdrop = v.ID + backdrop
		}
		if !item.Folder {
			if v.MediaType != "Video" && v.Type != "Movie" && v.Type != "Episode" && v.Type != "Video" {
				continue
			}
			container := v.Container
			if len(v.MediaSources) > 0 {
				container = v.MediaSources[0].Container
			}
			ext := extension("file." + container)
			if ext == "" {
				ext = ".mp4"
			}
			item.Source = source(q.Server, v.ID, "", ext)
		}
		items = append(items, item)
	}
	next := q.Start + len(result.Items)
	return reply{"items": items, "next": next, "more": q.ID != "" && len(result.Items) > 0 && result.TotalRecordCount > next, "total": result.TotalRecordCount, "partial": q.Op == "search" && len(result.Items) == searchResults}, nil, nil
}

// Emby only looks at how words begin, which misses most of a title written without spaces.
// For such a query the names of all titles are compared here instead.
func (a api) named(ctx context.Context, items *url.URL, query string) ([]string, error) {
	if spaced(query) {
		return nil, nil
	}
	u := *items
	u.RawQuery = url.Values{"Recursive": {"true"}, "IncludeItemTypes": {"Movie,Series,Episode,Video"}, "Limit": {"20000"},
		"SortBy": {"SortName"}, "EnableImages": {"false"}, "EnableUserData": {"false"}}.Encode()
	var all struct{ Items []struct{ ID, Name string } }
	if err := a.decode(ctx, "GET", &u, "", nil, &all); err != nil {
		return nil, err
	}
	var ids []string
	for _, v := range all.Items {
		if len(ids) < searchResults && mediaID.MatchString(v.ID) && strings.Contains(plain(v.Name), plain(query)) {
			ids = append(ids, v.ID)
		}
	}
	return ids, nil
}

// spaced says whether a server can tell the words of a query apart.
func spaced(query string) bool {
	return !strings.ContainsFunc(query, func(r rune) bool { return r >= 0x2E80 })
}

type plexItem struct {
	RatingKey string `xml:"ratingKey,attr"`
	Key       string `xml:"key,attr"`
	Title     string `xml:"title,attr"`
	Summary   string `xml:"summary,attr"`
	Thumb     string `xml:"thumb,attr"`
	Year      int    `xml:"year,attr"`
	Duration  int64  `xml:"duration,attr"`
	Type      string `xml:"type,attr"`
	Index     int    `xml:"index,attr"`
	Season    int    `xml:"parentIndex,attr"`
	Series    string `xml:"grandparentTitle,attr"`
	Art       string `xml:"art,attr"`
	Seasons   int    `xml:"childCount,attr"`
	Leaves    int    `xml:"leafCount,attr"`
	Offset    int64  `xml:"viewOffset,attr"`
	Views     int    `xml:"viewCount,attr"`
	Media     []struct {
		Container string `xml:"container,attr"`
		Part      []struct {
			Key string `xml:"key,attr"`
		} `xml:"Part"`
	} `xml:"Media"`
}
type plexList struct {
	Folders []plexItem `xml:"Directory"`
	Videos  []plexItem `xml:"Video"`
	Total   int        `xml:"totalSize,attr"`
	Hubs    []plexList `xml:"Hub"`
}

func plexArt(id string) string {
	if strings.HasPrefix(id, "/library/metadata/") && strings.Contains(id, "/art/") {
		return id
	}
	return ""
}
func empty(hubs []plexList) bool {
	for _, hub := range hubs {
		if len(hub.Folders)+len(hub.Videos) > 0 {
			return false
		}
	}
	return true
}

// Plex cuts such titles into words of its own. When none of them fits, the names on each shelf are compared here.
func (a api) shelves(ctx context.Context, query string, found *plexList) error {
	var sections plexList
	if err := a.decode(ctx, "GET", a.link("library/sections"), "", nil, &sections); err != nil {
		return err
	}
	a.headers.Set("X-Plex-Container-Start", "0")
	a.headers.Set("X-Plex-Container-Size", "5000")
	for _, section := range sections.Folders {
		if !mediaID.MatchString(section.Key) || section.Type != "movie" && section.Type != "show" {
			continue
		}
		var all plexList
		if err := a.decode(ctx, "GET", a.link("library/sections/"+section.Key+"/all"), "", nil, &all); err != nil {
			return err
		}
		for _, v := range all.Videos {
			if len(found.Videos) < searchResults && strings.Contains(plain(v.Title), plain(query)) {
				found.Videos = append(found.Videos, v)
			}
		}
		for _, d := range all.Folders {
			if len(found.Folders) < searchResults && d.Type == "show" && strings.Contains(plain(d.Title), plain(query)) {
				found.Folders = append(found.Folders, d)
			}
		}
	}
	return nil
}
func (a api) plexHeaders() {
	a.headers.Set("X-Plex-Token", a.server.Secret)
	a.headers.Set("X-Plex-Client-Identifier", a.server.ID)
	a.headers.Set("X-Plex-Product", "Kotolia")
	a.headers.Set("Accept", "application/xml")
}
func (a api) plex(ctx context.Context, q request) (reply, *reader, error) {
	a.plexHeaders()
	if q.Op == "open" {
		if !strings.HasPrefix(q.ID, "/library/parts/") || !safePath(strings.TrimPrefix(q.ID, "/")) {
			return nil, nil, invalid
		}
		return a.stream(ctx, a.link(q.ID))
	}
	route := "library/sections"
	if q.ID != "" {
		typ, id, ok := strings.Cut(q.ID, ":")
		if !ok || !mediaID.MatchString(id) {
			return nil, nil, invalid
		}
		switch typ {
		case "section":
			route += "/" + id + "/all"
		case "item":
			route = "library/metadata/" + id + "/children"
		default:
			return nil, nil, invalid
		}
	}
	u := a.link(route)
	top := q.ID == "" && q.Op != "search"
	if q.Op == "search" {
		words := letters(q.Query)
		if words == "" {
			return reply{"items": []entry{}, "partial": false}, nil, nil
		}
		u = a.link("hubs/search")
		u.RawQuery = url.Values{"query": {words}, "limit": {"30"}}.Encode()
	} else {
		a.headers.Set("X-Plex-Container-Start", strconv.Itoa(q.Start))
		a.headers.Set("X-Plex-Container-Size", q.pageSize())
	}
	var result plexList
	if err := a.decode(ctx, "GET", u, "", nil, &result); err != nil {
		return nil, nil, err
	}
	if q.Op == "search" && !spaced(q.Query) && empty(result.Hubs) {
		if err := a.shelves(ctx, q.Query, &result); err != nil {
			return nil, nil, err
		}
	}
	partial := len(result.Videos) == searchResults
	for _, hub := range result.Hubs {
		partial = partial || len(hub.Folders)+len(hub.Videos) >= 30
		result.Videos = append(result.Videos, hub.Videos...)
		// People and genres answer as well, but they are not titles.
		for _, d := range hub.Folders {
			if d.Type == "show" {
				result.Folders = append(result.Folders, d)
			}
		}
	}
	items := []entry{}
	for _, d := range result.Folders {
		id := "item:" + d.RatingKey
		if top {
			if d.Type != "movie" && d.Type != "show" && d.Type != "video" {
				continue
			}
			id = "section:" + d.Key
		} else if !mediaID.MatchString(d.RatingKey) {
			// "All episodes" stands beside the seasons but is not a folder of its own.
			continue
		}
		item := entry{Title: d.Title, ID: id, Folder: true, Poster: d.Thumb, Detail: description(d.Year, 0, "", 0, 0), Overview: d.Summary, Year: d.Year, Items: d.Leaves}
		if top {
			// A section only has generic artwork.
			item.Poster = ""
		} else {
			item.Type, item.Backdrop = d.Type, plexArt(d.Art)
		}
		if d.Type == "show" {
			item.Type, item.Seasons = "series", d.Seasons
		} else if d.Type == "season" {
			item.Season = d.Index
		}
		items = append(items, item)
	}
	for _, v := range result.Videos {
		if len(v.Media) == 0 || len(v.Media[0].Part) == 0 {
			continue
		}
		id := strings.Split(v.Media[0].Part[0].Key, "?")[0]
		if !strings.HasPrefix(id, "/library/parts/") {
			continue
		}
		ext := extension(id)
		if ext == "" {
			ext = extension("file." + v.Media[0].Container)
		}
		if ext == "" {
			ext = ".mp4"
		}
		number := 0
		if v.Type == "episode" {
			number = v.Index
		}
		items = append(items, entry{Title: v.Title, ID: id, Type: v.Type, Year: v.Year, Season: v.Season, Episode: number, Duration: v.Duration, Backdrop: plexArt(v.Art), Watched: watched(v.Offset, v.Duration, v.Views > 0 && v.Offset == 0), Overview: v.Summary, Poster: v.Thumb, Source: source(q.Server, id, "", ext), Detail: description(v.Year, v.Duration, v.Series, v.Season, number)})
	}
	next := q.Start + len(result.Folders) + len(result.Videos)
	return reply{"items": items, "next": next, "more": next > q.Start && result.Total > next, "total": result.Total, "partial": partial}, nil, nil
}

// Shelves need thumbnails. A title that fills the screen asks for a large picture.
func poster(ctx context.Context, s server, id string, large bool, buf []byte) (reply, error) {
	width, height := 360, 540
	if large {
		width, height = 1080, 1620
	}
	a, err := endpoint(s)
	if err != nil {
		return nil, err
	}
	var u *url.URL
	switch s.Kind {
	case "jellyfin", "emby":
		id, wide := strings.CutSuffix(id, backdrop)
		if !mediaID.MatchString(id) {
			return nil, invalid
		}
		if _, e := a.authenticate(ctx); e != nil {
			return nil, e
		}
		u = a.link("Items/" + id + "/Images/Primary")
		if wide {
			u = a.link("Items/" + id + "/Images/Backdrop/0")
			width = 720
			if large {
				width = 1600
			}
		}
		u.RawQuery = "quality=80&maxWidth=" + strconv.Itoa(width)
	case "plex":
		if !strings.HasPrefix(id, "/library/metadata/") || path.Clean(id) != id || strings.ContainsAny(id, "?#") {
			return nil, invalid
		}
		if strings.Contains(id, "/art/") {
			width, height = 720, 405
			if large {
				width, height = 1600, 900
			}
		}
		a.plexHeaders()
		u = a.link("photo/:/transcode")
		u.RawQuery = url.Values{"url": {id}, "width": {strconv.Itoa(width)}, "height": {strconv.Itoa(height)}, "minSize": {"1"}}.Encode()
	default:
		return nil, invalid
	}
	res, e := a.call(ctx, "GET", u, "", nil)
	if e != nil {
		return nil, e
	}
	defer res.Body.Close()
	if !strings.HasPrefix(res.Header.Get("Content-Type"), "image/") || res.ContentLength > int64(len(buf)) {
		return nil, unsupported
	}
	n, e := io.ReadFull(res.Body, buf)
	if e != nil && e != io.ErrUnexpectedEOF {
		return nil, e
	}
	return reply{"count": n}, nil
}
