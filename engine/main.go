package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"sync"
	"syscall"
	"time"
)

type J = map[string]any

var alias = regexp.MustCompile("^[a-z0-9][a-z0-9_-]{0,29}$")
var project = regexp.MustCompile("^[a-z][a-z0-9-]{4,28}[a-z0-9]$")
var root, self string

func valid(p, n string) bool {
	return (p == "claude" || p == "codex") && alias.MatchString(n) && !regexp.MustCompile("^(con|prn|aux|nul|com[0-9]|lpt[0-9])$").MatchString(n)
}
func path(p, n string) string { return filepath.Join(root, p, n) }

// home is the CLI's configuration directory: the profile itself, or the existing one it links to.
func home(p, n string) string {
	if d, ok := read(filepath.Join(path(p, n), ".cronos.json"))["home"].(string); ok && d != "" {
		return d
	}
	return path(p, n)
}

// link shows an existing CLI configuration directory in Cronos. Its login, settings and
// history stay where they are: nothing in it is copied or changed.
func link(p, n, dir string, opts []string) error {
	if !valid(p, n) {
		return errors.New("use claude or codex and a lowercase alias starting with a letter or digit (1–30 characters)")
	}
	dir, e := filepath.Abs(dir)
	if e != nil {
		return e
	}
	if st, e := os.Stat(dir); e != nil || !st.IsDir() {
		return errors.New("the directory to link does not exist")
	}
	cfg := J{"created": true, "home": dir}
	for len(opts) >= 2 {
		switch opts[0] {
		case "--launch":
			cfg["launch"] = opts[1]
		case "--usage":
			f, e := filepath.Abs(opts[1])
			if e != nil {
				return e
			}
			cfg["usage"] = f
		default:
			return errors.New("unknown option " + opts[0])
		}
		opts = opts[2:]
	}
	if len(opts) > 0 {
		return errors.New("missing value for " + opts[0])
	}
	d := path(p, n)
	if e := os.MkdirAll(filepath.Dir(d), 0700); e != nil {
		return e
	}
	if e := os.Mkdir(d, 0700); e != nil {
		return errors.New("profile exists or cannot be created; choose another name")
	}
	if e := save(filepath.Join(d, ".cronos.json"), cfg); e != nil {
		return e
	}
	check(p, n) // Best effort: an unreadable status stays unknown.
	return nil
}
func save(f string, v any) error {
	b, e := json.Marshal(v)
	if e != nil {
		return e
	}
	tmp, e := os.CreateTemp(filepath.Dir(f), ".writing")
	if e != nil {
		return e
	}
	defer os.Remove(tmp.Name())
	if _, e = tmp.Write(b); e != nil {
		tmp.Close()
		return e
	}
	if e = tmp.Close(); e != nil {
		return e
	}
	return os.Rename(tmp.Name(), f)
}
func read(f string) J       { var j J; b, _ := os.ReadFile(f); json.Unmarshal(b, &j); return j }
func quote(s string) string { return "'" + strings.ReplaceAll(s, "'", "'\\''") + "'" }
func launch(p, n, op string) string {
	if runtime.GOOS == "windows" {
		return "& '" + strings.ReplaceAll(self, "'", "''") + "' " + op + " " + p + " " + n
	}
	return quote(self) + " " + op + " " + p + " " + n
}
func add(p, n string) error {
	if !valid(p, n) {
		return errors.New("use claude or codex and a lowercase alias starting with a letter or digit (1–30 characters)")
	}
	d := path(p, n)
	if e := os.MkdirAll(filepath.Dir(d), 0700); e != nil {
		return e
	}
	if e := os.Mkdir(d, 0700); e != nil {
		return errors.New("profile exists or cannot be created; choose another name")
	}
	if p == "claude" {
		hook := launch(p, n, "capture")
		if runtime.GOOS == "windows" {
			hook = quote(filepath.ToSlash(self)) + " capture claude " + n
		}
		if e := save(filepath.Join(d, "settings.json"), J{"statusLine": J{"type": "command", "command": hook}}); e != nil {
			return e
		}
	}
	// A new directory has no login yet.
	if e := save(filepath.Join(d, ".account.json"), J{"signed_in": false, "checked": time.Now().Unix()}); e != nil {
		return e
	}
	return save(filepath.Join(d, ".cronos.json"), J{"created": true})
}
func command(ctx context.Context, p, n string, args ...string) (*exec.Cmd, error) {
	d := home(p, n)
	if !valid(p, n) || read(filepath.Join(path(p, n), ".cronos.json"))["created"] != true {
		return nil, errors.New("unknown profile")
	}
	bin, e := exec.LookPath(p)
	if e != nil {
		home, _ := os.UserHomeDir()
		for _, dir := range []string{filepath.Join(home, ".local", "bin"), "/opt/homebrew/bin", "/usr/local/bin"} {
			if bin, e = exec.LookPath(filepath.Join(dir, p)); e == nil {
				break
			}
		}
	}
	if e != nil {
		return nil, fmt.Errorf("install %s CLI first and reopen Cronos", p)
	}
	var c *exec.Cmd
	if strings.EqualFold(filepath.Ext(bin), ".cmd") || strings.EqualFold(filepath.Ext(bin), ".bat") {
		// The Windows npm shim is a batch file: cmd.exe would interpret these characters. "call"
		// keeps the quotes around both paths when they contain spaces.
		if strings.ContainsAny(bin+strings.Join(args, ""), "&|<>^%!\"") {
			return nil, errors.New("a path contains characters the Windows command shell cannot pass safely")
		}
		c = exec.CommandContext(ctx, "cmd.exe", append([]string{"/d", "/c", "call", bin}, args...)...)
	} else {
		c = exec.CommandContext(ctx, bin, args...)
	}
	c.WaitDelay = time.Second
	for _, v := range os.Environ() {
		key, _, _ := strings.Cut(v, "=")
		switch strings.ToUpper(key) {
		case "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN", "OPENAI_API_KEY", "CODEX_API_KEY", "CODEX_HOME", "CLAUDE_CONFIG_DIR", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "ANTHROPIC_BASE_URL", "OPENAI_BASE_URL", "CODEX_ACCESS_TOKEN":
			continue
		}
		c.Env = append(c.Env, v)
	}
	key := "CODEX_HOME"
	if p == "claude" {
		key = "CLAUDE_CONFIG_DIR"
	}
	// The default directory works only without the override: Claude Code keeps that login elsewhere.
	if user, e := os.UserHomeDir(); e != nil || d != filepath.Join(user, "."+p) {
		c.Env = append(c.Env, key+"="+d)
	}
	return c, nil
}
func obj(x any) J { v, _ := x.(J); return v }
func quota(x any, used, reset string) J {
	w := obj(x)
	u, ok := w[used].(float64)
	if !ok || u < 0 || u > 100 {
		return nil
	}
	q := J{"left": 100 - u}
	if t, ok := w[reset].(float64); ok {
		q["resets_at"] = t
	}
	return q
}
func capture(p, n string) error {
	if !valid(p, n) || p != "claude" {
		return errors.New("invalid profile")
	}
	var input struct {
		Limits J `json:"rate_limits"`
	}
	if e := json.NewDecoder(os.Stdin).Decode(&input); e != nil {
		return e
	}
	s, w := quota(input.Limits["five_hour"], "used_percentage", "resets_at"), quota(input.Limits["seven_day"], "used_percentage", "resets_at")
	if w != nil || s != nil {
		if e := writeUsage(p, n, s, w); e != nil {
			return e
		}
	}
	fmt.Print("Cronos · ", n)
	return nil
}
func writeUsage(p, n string, s, w J) error {
	return save(filepath.Join(path(p, n), ".quota.json"), J{"time": time.Now().Unix(), "windows": J{"session": s, "weekly": w}})
}
func codex(n string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
	defer cancel()
	c, e := command(ctx, "codex", n, "app-server")
	if e != nil {
		return e
	}
	c.Dir = home("codex", n)
	in, e := c.StdinPipe()
	if e != nil {
		return e
	}
	out, e := c.StdoutPipe()
	if e != nil {
		return e
	}
	if e = c.Start(); e != nil {
		return e
	}
	defer func() { in.Close(); cancel(); c.Wait() }()
	enc, dec := json.NewEncoder(in), json.NewDecoder(out)
	call := func(id int, method string, params J) (J, error) {
		msg := J{"method": method, "params": params}
		if id > 0 {
			msg["id"] = id
		}
		if err := enc.Encode(msg); err != nil {
			return nil, err
		}
		for id > 0 {
			var m J
			if e := dec.Decode(&m); e != nil {
				return nil, e
			}
			if m["id"] == float64(id) {
				if m["error"] != nil {
					return nil, errors.New("Codex profile needs browser login or subscription access")
				}
				return obj(m["result"]), nil
			}
		}
		return nil, nil
	}
	if _, e = call(1, "initialize", J{"clientInfo": J{"name": "cronos", "version": "2.0"}}); e != nil {
		return e
	}
	if _, e = call(0, "initialized", J{}); e != nil {
		return e
	}
	r, e := call(2, "account/rateLimits/read", J{})
	if e != nil {
		return e
	}
	limits := obj(r["rateLimits"])
	if v := obj(obj(r["rateLimitsByLimitId"])["codex"]); v != nil {
		limits = v
	}
	var s, w J
	for _, k := range []string{"primary", "secondary"} {
		window := obj(limits[k])
		q := quota(window, "usedPercent", "resetsAt")
		switch window["windowDurationMins"] {
		case float64(300):
			s = q
		case float64(10080):
			w = q
		}
	}
	if s == nil && w == nil {
		return errors.New("no supported quota window reported")
	}
	return writeUsage("codex", n, s, w)
}

// check asks the provider's CLI whether a profile is signed in and remembers the answer.
func check(p, n string) error {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	args := []string{"login", "status"}
	if p == "claude" {
		args = []string{"auth", "status"}
	}
	c, e := command(ctx, p, n, args...)
	if e != nil {
		return e
	}
	out, e := c.Output()
	if ctx.Err() != nil {
		return ctx.Err()
	}
	old := read(filepath.Join(path(p, n), ".account.json"))
	account := J{"signed_in": e == nil, "checked": time.Now().Unix()}
	if since, ok := old["since"]; ok {
		account["since"] = since
	}
	if p == "claude" {
		var status J
		if json.Unmarshal(out, &status) != nil {
			return errors.New("cannot read Claude sign-in status")
		}
		signedIn, ok := status["loggedIn"].(bool)
		if !ok {
			return errors.New("cannot read Claude sign-in status")
		}
		account["signed_in"] = signedIn
		if email, ok := status["email"].(string); ok && signedIn {
			account["email"] = email
			if before, ok := old["email"].(string); ok && before != email {
				forget(p, n, account)
			}
		}
	} else if exit := new(exec.ExitError); e != nil && !errors.As(e, &exit) {
		return e
	}
	return save(filepath.Join(path(p, n), ".account.json"), account)
}

// forget drops quota that belongs to the account used before now.
func forget(p, n string, account J) {
	account["since"] = time.Now().Unix()
	os.Remove(filepath.Join(path(p, n), ".quota.json"))
}
func login(p, n string) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	args := []string{"login"}
	if p == "claude" {
		args = []string{"auth", "login"}
	}
	c, e := command(ctx, p, n, args...)
	if e != nil {
		return e
	}
	c.Cancel = func() error {
		if runtime.GOOS == "windows" {
			return c.Process.Kill()
		}
		return c.Process.Signal(syscall.SIGTERM)
	}
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
	if e = c.Run(); e != nil {
		return e
	}
	account := J{"signed_in": true, "checked": time.Now().Unix()}
	forget(p, n, account)
	if e = save(filepath.Join(path(p, n), ".account.json"), account); e != nil {
		return e
	}
	if e = check(p, n); e != nil {
		fmt.Fprintln(os.Stderr, "Signed in, but status is unavailable:", e)
	}
	if p == "codex" {
		if e = codex(n); e != nil {
			fmt.Fprintln(os.Stderr, "Signed in, but usage is unavailable:", e)
		}
	}
	return nil
}

// external reads the usage file of a linked profile:
// {"fetched_at": unix, "windows": {"session"|"weekly": {"used": percent, "resets_at": unix}}}
func external(f J) J {
	w := obj(f["windows"])
	s, q := quota(w["session"], "used", "resets_at"), quota(w["weekly"], "used", "resets_at")
	t, ok := f["fetched_at"].(float64)
	if !ok || (s == nil && q == nil) {
		return nil
	}
	windows := J{}
	if s != nil {
		windows["session"] = s
	}
	if q != nil {
		windows["weekly"] = q
	}
	return J{"time": t, "windows": windows}
}
func newer(a, b J) J {
	x, _ := a["time"].(float64)
	y, _ := b["time"].(float64)
	if y > x {
		return b
	}
	return a
}
func snapshot() J {
	rows := []J{}
	best := -1.0
	var pick J
	for _, p := range []string{"claude", "codex"} {
		dirs, _ := os.ReadDir(filepath.Join(root, p))
		for _, d := range dirs {
			n := d.Name()
			if !d.IsDir() || !valid(p, n) || read(filepath.Join(path(p, n), ".cronos.json"))["created"] != true {
				continue
			}
			cfg := read(filepath.Join(path(p, n), ".cronos.json"))
			cache := read(filepath.Join(path(p, n), ".quota.json"))
			if f, ok := cfg["usage"].(string); ok {
				cache = newer(cache, external(read(f)))
			}
			account := read(filepath.Join(path(p, n), ".account.json"))
			since, _ := account["since"].(float64)
			stamp, _ := cache["time"].(float64)
			if stamp < since {
				cache, stamp = nil, 0
			}
			windows := obj(cache["windows"])
			if windows == nil {
				windows = J{}
			}
			stale := float64(time.Now().Unix())-stamp > 600
			row := J{"id": p + ":" + n, "provider": p, "profile": n, "command": launch(p, n, "run"), "login": launch(p, n, "login"), "windows": windows, "usage_stale": stale}
			checked, _ := account["checked"].(float64)
			// Left out when unknown. Quota newer than the last check proves a login.
			if signedIn, known := account["signed_in"].(bool); known || stamp > 0 {
				row["signed_in"] = signedIn || stamp > checked
			}
			if email, ok := account["email"].(string); ok {
				row["email"] = email
			}
			if cmd, ok := cfg["launch"].(string); ok && cmd != "" {
				row["command"] = cmd
			}
			if p == "claude" {
				row["resume"] = launch(p, n, "continue")
			}
			if stamp == 0 {
				row["error"] = "No usage yet"
			}
			score := -1.0
			for _, key := range []string{"weekly", "session"} {
				q := obj(windows[key])
				if t, ok := q["resets_at"].(float64); ok && t <= float64(time.Now().Unix()) {
					delete(windows, key)
					row["error"] = "Refresh usage"
					continue
				}
				if v, ok := q["left"].(float64); ok && (score < 0 || v < score) {
					score = v
				}
			}
			if p == "claude" && row["signed_in"] != false && !stale && score >= 5 && score > best && row["error"] == nil {
				best = score
				pick = J{"alias": n, "text": fmt.Sprintf("%.0f%%", score), "kind": "ready"}
			}
			rows = append(rows, row)
		}
	}
	cfg := read(filepath.Join(root, "cloud.json"))
	id, _ := cfg["project"].(string)
	result := J{"rows": rows, "polling": false, "all_out": false, "menu": pick}
	if project.MatchString(id) || awsID.MatchString(id) {
		result["billingOnly"] = cfg["billingOnly"] == true
		result["project"] = id
		result["inventory"] = read(filepath.Join(root, "inventory.json"))
	}
	return result
}

var awsID = regexp.MustCompile("^aws:[A-Za-z0-9_][A-Za-z0-9_.-]{0,63}:[a-z]{2}(-[a-z0-9]+)+-[0-9]+$")

func cloud(id string, only bool) error {
	if id == "off" {
		id = ""
	} else if !project.MatchString(id) && !awsID.MatchString(id) {
		return errors.New("invalid project ID or AWS profile and region")
	}
	os.Remove(filepath.Join(root, "inventory.json"))
	return save(filepath.Join(root, "cloud.json"), J{"project": id, "billingOnly": only})
}
func inventory(id string) error {
	if awsID.MatchString(id) {
		parts := strings.Split(id, ":")
		ctx, stop := context.WithTimeout(context.Background(), 20*time.Second)
		defer stop()
		cmd := exec.CommandContext(ctx, "aws", "ec2", "describe-instances", "--profile", parts[1], "--region", parts[2], "--filters", "Name=instance-state-name,Values=pending,running,stopping,stopped,shutting-down", "--query", "Reservations[].Instances[].{Name:InstanceId,Status:State.Name,Zone:Placement.AvailabilityZone}", "--output", "json", "--no-cli-pager")
		cmd.WaitDelay = time.Second
		b, e := cmd.Output()
		if e != nil {
			return errors.New("check AWS CLI v2, profile, region and ec2:DescribeInstances permission")
		}
		var machines []struct{ Name, Status, Zone string }
		if json.Unmarshal(b, &machines) != nil || machines == nil {
			return errors.New("invalid EC2 response")
		}
		for i := range machines {
			machines[i].Status = strings.ToUpper(machines[i].Status)
		}
		return save(filepath.Join(root, "inventory.json"), J{"machines": machines, "time": time.Now().Unix(), "project": id})
	}
	if !project.MatchString(id) {
		return errors.New("invalid project")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	bin, e := exec.LookPath("gcloud")
	if e != nil {
		return errors.New("Google Cloud CLI unavailable")
	}
	args := []string{"compute", "instances", "list", "--project", id, "--quiet", "--format=json(name,status,zone)"}
	c := exec.CommandContext(ctx, bin, args...)
	if runtime.GOOS == "windows" && strings.HasSuffix(strings.ToLower(bin), ".cmd") {
		c = exec.CommandContext(ctx, "cmd.exe", append([]string{"/d", "/c", bin}, args...)...)
	}
	c.WaitDelay = time.Second
	b, e := c.Output()
	if e != nil {
		return errors.New("check gcloud login and Compute Viewer access")
	}
	var machines []struct{ Name, Status, Zone string }
	if json.Unmarshal(b, &machines) != nil {
		return errors.New("invalid inventory")
	}
	return save(filepath.Join(root, "inventory.json"), J{"machines": machines, "time": time.Now().Unix(), "project": id})
}
func run(a []string) error {
	var err error
	self, err = os.Executable()
	if err != nil {
		return err
	}
	base, err := os.UserConfigDir()
	if err != nil {
		return err
	}
	root = filepath.Join(base, "Cronos", "Profiles")
	if err = os.MkdirAll(root, 0700); err != nil {
		return err
	}
	if len(a) == 1 {
		switch a[0] {
		case "data":
			return json.NewEncoder(os.Stdout).Encode(snapshot())
		case "setup":
			reader := bufio.NewReader(os.Stdin)
			ask := func(q string) string { fmt.Print(q); s, _ := reader.ReadString('\n'); return strings.TrimSpace(s) }
			p := strings.ToLower(ask("Add a profile [claude/codex/skip]: "))
			if p != "skip" && p != "" {
				n := ask("Local profile name (e.g. work): ")
				if err = add(p, n); err != nil {
					return err
				}
				fmt.Println("Launch with", launch(p, n, "run"))
				if strings.EqualFold(ask("Sign in through the official CLI now? [y/N] "), "y") {
					if err = run([]string{"login", p, n}); err != nil {
						fmt.Println("Sign in later with", launch(p, n, "login"))
					}
				}
			}
			return askCloud(ask)
		case "refresh", "refresh-cloud":
			data := snapshot()
			if a[0] == "refresh" {
				var wg sync.WaitGroup
				for _, row := range data["rows"].([]J) {
					p, n := row["provider"].(string), row["profile"].(string)
					wg.Add(1)
					go func() { defer wg.Done(); check(p, n) }()
				}
				wg.Wait()
				data = snapshot()
			}
			for _, row := range data["rows"].([]J) {
				if a[0] == "refresh" && row["provider"] == "codex" && row["signed_in"] != false {
					if e := codex(row["profile"].(string)); e != nil {
						err = errors.New("Codex unavailable. Check login and plan limits.")
					}
				}
			}
			if id, ok := data["project"].(string); ok && data["billingOnly"] != true {
				if e := inventory(id); e != nil {
					err = e
				}
			}
			return err
		}
	}
	if len(a) == 2 && a[0] == "cloud" {
		return cloud(a[1], false)
	}
	if len(a) == 3 && a[0] == "cloud" && a[2] == "billing-only" {
		return cloud(a[1], true)
	}
	if len(a) == 3 && valid(a[1], a[2]) {
		p, n := a[1], a[2]
		switch a[0] {
		case "add":
			return add(p, n)
		case "capture":
			return capture(p, n)
		case "login":
			return login(p, n)
		case "continue":
			if p != "claude" {
				return errors.New("only Claude Code conversations can continue in another profile")
			}
			return resume(n)
		case "run":
			c, e := command(context.Background(), p, n)
			if e != nil {
				return e
			}
			c.Stdout = os.Stdout
			c.Stdin = os.Stdin
			c.Stderr = os.Stderr
			e = c.Run()
			check(p, n)
			if e != nil {
				return e
			}
			if p == "codex" {
				return codex(n)
			}
			return nil
		}
	}
	if len(a) >= 4 && a[0] == "link" {
		return link(a[1], a[2], a[3], a[4:])
	}
	return errors.New("usage: cronos setup | link <claude|codex> <name> <directory> [--launch command] [--usage file] | add/login/run <claude|codex> <name> | continue claude <name> | data | refresh | cloud <project-id|off>")
}
func main() {
	if e := run(os.Args[1:]); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}

func askCloud(ask func(string) string) error {
	prompt := "Cloud [none/google/aws/off] (Enter skips, off disconnects): "
	provider := strings.ToLower(ask(prompt))
	var id string
	switch provider {
	case "", "n", "no":
		return nil
	case "none", "off":
		return cloud("off", false)
	case "google", "gcp":
		id = ask("Google Cloud project ID: ")
		if !project.MatchString(id) {
			return errors.New("invalid project ID")
		}
	case "aws":
		profile := ask("Existing AWS CLI profile [default]: ")
		if profile == "" {
			profile = "default"
		}
		region := ask("AWS region (e.g. us-east-1): ")
		id = "aws:" + profile + ":" + region
	default:
		return errors.New("unknown cloud provider")
	}
	vm := strings.EqualFold(ask("Show read-only VM inventory on Refresh? [y/N] (No keeps billing only) "), "y")
	return cloud(id, !vm)
}
