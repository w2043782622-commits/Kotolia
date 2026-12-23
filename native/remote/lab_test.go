package main

import (
	"encoding/json"
	"os"
	"path"
	"strings"
	"testing"
)

// TestLab reads real servers. Point KOTOLIA_LAB at a JSON list of accounts to run it.
func TestLab(t *testing.T) {
	raw, err := os.ReadFile(os.Getenv("KOTOLIA_LAB"))
	if err != nil {
		t.Skip("KOTOLIA_LAB is not set")
	}
	var servers []server
	if err := json.Unmarshal(raw, &servers); err != nil {
		t.Fatal(err)
	}
	for _, s := range servers {
		t.Run(s.Kind, func(t *testing.T) {
			t.Parallel()
			folders, videos, posters := 0, 0, 0
			var last entry
			var walk func(id string, depth int)
			walk = func(id string, depth int) {
				for start := 0; ; {
					page, err := run(request{Op: "list", Server: s, ID: id, Start: start}, nil)
					if key, ok := err.(hostKey); ok && s.Pin == "" {
						s.Pin = string(key)
						continue
					}
					if err != nil {
						t.Fatalf("list at depth %d: %v", depth, err)
					}
					for _, item := range page["items"].([]entry) {
						if item.Poster != "" {
							posters++
							if posters <= 3 {
								for _, large := range []bool{false, true} {
									if _, err := poster(t.Context(), s, item.Poster, large, make([]byte, 4<<20)); err != nil {
										t.Errorf("poster: %v", err)
									}
								}
							}
						}
						if item.Folder {
							folders++
							if depth < 5 {
								walk(item.ID, depth+1)
							}
							continue
						}
						videos++
						last = item
					}
					if page["more"] != true {
						return
					}
					start = page["next"].(int)
				}
			}
			walk("", 0)
			t.Logf("%d folders, %d videos, %d posters", folders, videos, posters)
			if videos == 0 {
				t.Fatal("no videos")
			}
			// Look for the last title by a part of its name, and open what the search found.
			name := []rune(strings.ReplaceAll(letters(strings.TrimSuffix(last.Title, path.Ext(last.Title))), " 2026", ""))
			if len(name) > 2 {
				name = name[len(name)-2:]
			}
			found, err := run(request{Op: "search", Server: s, Query: string(name)}, nil)
			if err != nil {
				t.Fatalf("search: %v", err)
			}
			source := ""
			for _, item := range found["items"].([]entry) {
				t.Logf("found %q (%s) in %q", item.Title, item.Type, item.Detail)
				if item.Title == last.Title && !item.Folder {
					source = item.Source
				}
			}
			if source == "" {
				t.Fatalf("search for %q missed %q", string(name), last.Title)
			}
			opened, err := run(request{Op: "open", Server: s, Source: source}, nil)
			if err != nil {
				t.Fatalf("open: %v", err)
			}
			handle := opened["handle"].(string)
			defer run(request{Op: "close", Handle: handle}, nil)
			length := opened["length"].(int64)
			for _, offset := range []int64{0, length / 2, length - 65536} {
				if _, err := run(request{Op: "read", Handle: handle, Offset: offset}, make([]byte, 65536)); err != nil {
					t.Errorf("read at %d: %v", offset, err)
				}
			}
		})
	}
}
