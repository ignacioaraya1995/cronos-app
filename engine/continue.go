package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"

	"golang.org/x/text/unicode/norm"
)

var chatID = regexp.MustCompile("^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$")
var chatTitle = regexp.MustCompile(`"(customTitle|aiTitle)":("(?:[^"\\]|\\.)*")`)
var chatEntry = regexp.MustCompile(`"entrypoint":"([^"]*)"`)

type chat struct {
	profile, file, title string
	changed              time.Time
}

// slug is the folder name Claude Code gives a working directory under projects/.
func slug(dir string) (string, error) {
	var b strings.Builder
	for _, r := range norm.NFC.String(dir) { // a terminal may hand over decomposed accents
		switch {
		case r >= 'a' && r <= 'z', r >= 'A' && r <= 'Z', r >= '0' && r <= '9':
			b.WriteRune(r)
		case r > 0xFFFF: // two UTF-16 units in Claude Code
			b.WriteString("--")
		default:
			b.WriteByte('-')
		}
	}
	if b.Len() > 200 { // Claude Code adds an undocumented hash here
		return "", errors.New("this folder's path is too long to continue from Cronos; use claude --resume")
	}
	return b.String(), nil
}

// peek reads the end of a transcript for a title. The format is internal to Claude Code, so a
// missing title is normal. It returns false for chats that cannot be continued by a person.
func peek(file string) (string, bool) {
	f, e := os.Open(file)
	if e != nil {
		return "", false
	}
	defer f.Close()
	const most = 256 << 10
	st, e := f.Stat()
	if e != nil {
		return "", false
	}
	if st.Size() > most {
		f.Seek(-most, io.SeekEnd)
	}
	b, _ := io.ReadAll(io.LimitReader(f, most))
	if st.Size() <= most && !strings.Contains(string(b), `"type":"assistant"`) {
		return "", false // opened and closed without a reply
	}
	if m := chatEntry.FindAllSubmatch(b, -1); m != nil && strings.HasPrefix(string(m[len(m)-1][1]), "sdk") {
		return "", false // a script ran it
	}
	title := ""
	for _, m := range chatTitle.FindAllSubmatch(b, -1) {
		var s string
		if json.Unmarshal(m[2], &s) == nil && s != "" {
			title = s
		}
	}
	title = strings.Map(func(r rune) rune {
		if unicode.IsPrint(r) {
			return r
		}
		return -1
	}, title)
	if r := []rune(title); len(r) > 60 {
		title = string(r[:59]) + "…"
	}
	return title, true
}

// chats lists the Claude Code conversations of one folder in every profile, newest first.
func chats(dir string) ([]chat, error) {
	name, e := slug(dir)
	if e != nil {
		return nil, e
	}
	newest := map[string]chat{}
	profiles, _ := os.ReadDir(filepath.Join(root, "claude"))
	for _, d := range profiles {
		n := d.Name()
		if !d.IsDir() || !valid("claude", n) || read(filepath.Join(path("claude", n), ".cronos.json"))["created"] != true {
			continue
		}
		folder := filepath.Join(home("claude", n), "projects", name)
		files, _ := os.ReadDir(folder)
		for _, f := range files {
			id, ok := strings.CutSuffix(f.Name(), ".jsonl")
			info, e := f.Info()
			if !ok || e != nil || !info.Mode().IsRegular() || !chatID.MatchString(id) {
				continue
			}
			if old, ok := newest[id]; !ok || info.ModTime().After(old.changed) {
				newest[id] = chat{profile: n, file: filepath.Join(folder, f.Name()), changed: info.ModTime()}
			}
		}
	}
	all := []chat{}
	for _, c := range newest {
		all = append(all, c)
	}
	sort.Slice(all, func(i, j int) bool { return all[i].changed.After(all[j].changed) })
	found := []chat{}
	for _, c := range all {
		if len(found) == 5 {
			break
		}
		if title, ok := peek(c.file); ok {
			if c.title = title; title == "" {
				c.title = "Untitled " + filepath.Base(c.file)[:8]
			}
			found = append(found, c)
		}
	}
	return found, nil
}

// choose asks only when several chats of this folder were used within the same hour.
func choose(found []chat) (chat, error) {
	recent := 0
	for recent < len(found) && found[0].changed.Sub(found[recent].changed) < time.Hour {
		recent++
	}
	st, e := os.Stdin.Stat()
	if recent < 2 || e != nil || st.Mode()&os.ModeCharDevice == 0 {
		return found[0], nil
	}
	fmt.Println("Recent conversations in this folder:")
	for i, c := range found[:recent] {
		fmt.Printf("  %d  %s  (%s, %s)\n", i+1, c.title, c.profile, c.changed.Format("15:04"))
	}
	fmt.Printf("Continue which one? [1-%d, Enter for 1] ", recent)
	line, b := "", make([]byte, 1)
	for { // one byte at a time: what follows belongs to Claude Code
		if n, e := os.Stdin.Read(b); e != nil || n == 0 {
			return chat{}, errors.New("cancelled")
		}
		if b[0] == '\n' {
			break
		}
		line += string(b)
	}
	if line = strings.TrimSpace(line); line == "" {
		return found[0], nil
	}
	i, e := strconv.Atoi(line)
	if e != nil || i < 1 || i > recent {
		return chat{}, errors.New("no such conversation")
	}
	return found[i-1], nil
}

// resume opens this folder's latest conversation in profile n. Cronos copies nothing. For a chat of
// another account, Claude Code asks and makes the copy itself. On the same account it goes on in
// the original file.
func resume(n string) error {
	dir, e := os.Getwd()
	if e != nil {
		return e
	}
	if dir, e = filepath.EvalSymlinks(dir); e != nil {
		return e
	}
	if read(filepath.Join(path("claude", n), ".cronos.json"))["created"] != true {
		return errors.New("unknown profile")
	}
	found, e := chats(dir)
	if e != nil {
		return e
	}
	if len(found) == 0 {
		return errors.New("no Claude Code conversation found for this folder; run this where you started it")
	}
	from, e := choose(found)
	if e != nil {
		return e
	}
	c, e := command(context.Background(), "claude", n, "--resume", from.file)
	if e != nil {
		return e
	}
	if runtime.GOOS != "windows" {
		// A linked profile may start through its own launcher, which adds the user's options.
		if own, ok := read(filepath.Join(path("claude", n), ".cronos.json"))["launch"].(string); ok && own != "" {
			if bin, e := exec.LookPath(own); e == nil {
				c.Path, c.Args[0] = bin, bin
			}
		}
	}
	used := from.changed.Format("Jan 2, 15:04")
	if from.profile == n {
		fmt.Printf("Continuing \"%s\" (%s) in %s\n", from.title, used, n)
	} else {
		fmt.Printf("Continuing \"%s\" (%s) from %s in %s. Claude Code may ask before it shares it with another account.\n", from.title, used, from.profile, n)
	}
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
	e = c.Run()
	check("claude", n)
	return e
}
