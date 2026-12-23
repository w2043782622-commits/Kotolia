package main

import (
	"context"
	"strings"
	"time"
	"unicode"
)

// Enough to choose from. A longer list only says that the words were too few.
const searchResults = 60

// Shares cannot search themselves, so their folders are read one by one within these bounds.
const searchFolders = 2000

var searchTime = 12 * time.Second

func plain(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsSpace(r) {
			return -1
		}
		return unicode.ToLower(r)
	}, s)
}

// letters leaves only what a title is recognised by. Plex refuses a query of loose punctuation.
func letters(s string) string {
	return strings.Join(strings.FieldsFunc(s, func(r rune) bool { return !unicode.IsLetter(r) && !unicode.IsMark(r) && !unicode.IsNumber(r) }), " ")
}

// walk looks through the folders level by level, so what lies near the top is found first.
// The reply says when it had to stop early.
func walk(ctx context.Context, q request, read func(id string) ([]entry, error)) (reply, error) {
	type folder struct {
		id    string
		trail []string
	}
	until := time.Now().Add(searchTime)
	words := plain(q.Query)
	items := []entry{}
	found, visited := map[string]bool{}, map[string]bool{"": true}
	queue := []folder{{}}
	partial := false
	for count := 0; len(queue) > 0; count++ {
		if count == searchFolders || len(items) == searchResults || time.Now().After(until) || ctx.Err() != nil {
			partial = true
			break
		}
		at := queue[0]
		queue = queue[1:]
		rows, err := read(at.id)
		if err != nil {
			if count == 0 {
				return nil, err
			}
			// One closed folder does not hide the others.
			partial = partial || ctx.Err() != nil
			continue
		}
		for _, item := range rows {
			if item.Folder && !visited[item.ID] {
				visited[item.ID] = true
				queue = append(queue, folder{item.ID, append(append([]string{}, at.trail...), item.Title)})
			}
			// A DLNA server hangs the same film in several places.
			key := item.ID
			if q.Server.Kind == "dlna" {
				key = item.Title + "\x00" + item.Detail
			}
			if len(items) == searchResults || found[key] || !strings.Contains(plain(item.Title), words) {
				continue
			}
			found[key] = true
			if item.Detail == "" {
				item.Detail = strings.Join(at.trail, " / ")
			}
			items = append(items, item)
		}
	}
	return reply{"items": items, "partial": partial}, nil
}
