package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/nebulaeworks/CMakeItSo/style/checker/words"
)

func TestIndex(t *testing.T) {
	directory := t.TempDir()
	path := func(name string) string { return filepath.Join(directory, name) }
	for name, text := range map[string]string{
		"tagger.txt":  "conn\tconn\tVB\n",
		"verbs.txt":   "get verb\n",
		"nouns.txt":   "ptr noun\n!conn noun\n",
		"project.txt": "!ptr adjective\n",
		"bad.txt":     "ptr noun\nptr thing\n",
	} {
		if err := os.WriteFile(path(name), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	index := func(more ...string) (int, string) {
		arguments := append([]string{"index", "--tagger", path("tagger.txt"), "--words", path("verbs.txt"),
			"--words", path("nouns.txt"), "--output", path("words.index")}, more...)
		var errors strings.Builder
		status := run(arguments, strings.NewReader(""), &strings.Builder{}, &errors)
		return status, errors.String()
	}

	if status, errors := index("--project-words", path("project.txt")); status != 0 {
		t.Fatalf("status %d: %s", status, errors)
	}
	opened, err := words.Open(path("words.index"))
	if err != nil {
		t.Fatal(err)
	}
	// The project's words come after CMakeItSo's, which come after the tagger's.
	for word, tag := range map[string]string{"get": "VB", "conn": "NN", "ptr": "JJ"} {
		if readings := opened.Lookup(word); len(readings) != 1 || readings[0].Tag != tag {
			t.Errorf("%q reads as %v, want one reading with %s", word, readings, tag)
		}
	}

	for about, test := range map[string]struct {
		arguments []string
		errors    string
	}{
		"a bad line":              {[]string{"--project-words", path("bad.txt")}, "bad.txt:2: there is no kind thing"},
		"a file that isn't there": {[]string{"--words", path("none.txt")}, "none.txt"},
		"an unknown flag":         {[]string{"--more"}, "-more"},
		"no output":               {[]string{"--output", ""}, "--tagger and --output are needed"},
	} {
		if status, errors := index(test.arguments...); status != 2 || !strings.Contains(errors, test.errors) {
			t.Errorf("%s: status %d, errors %q, want %q in them", about, status, errors, test.errors)
		}
	}
}

func TestCheck(t *testing.T) {
	directory := t.TempDir()
	path := func(name string) string { return filepath.Join(directory, name) }
	write := func(name, text string) {
		if err := os.WriteFile(path(name), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write("words.index", "count\tcount\tNN\nframe\tframe\tNN\n")
	write("names.txt", "prefix member m_\n")
	write("tags.json", `{"_type": "tag", "name": "m_frobCount", "kind": "member", "line": 7}`+"\n")
	check := func(input string, arguments ...string) (int, string, string) {
		var output, errors strings.Builder
		status := run(append([]string{"check"}, arguments...), strings.NewReader(input), &output, &errors)
		return status, output.String(), errors.String()
	}
	all := []string{"--file", "src/frame.cpp", "--language", "CXX", "--settings", path("names.txt")}

	want := "src/frame.cpp:7: warning: 'frob' in m_frobCount is not a known word: " +
		"write a whole word, or add it to style_words.txt [unknown-word]\n"
	status, output, errors := check("", append(all, "--tags", path("tags.json"), "--words", path("words.index"))...)
	if status != 0 || output != want {
		t.Errorf("status %d, printed %q, errors %q", status, output, errors)
	}
	// From standard input, and without the words.
	status, output, errors = check(`{"_type": "tag", "name": "x", "kind": "local", "line": 1}`+"\n",
		append(all, "--tags", "-")...)
	if status != 0 || output != "" {
		t.Errorf("without words: status %d, printed %q, errors %q", status, output, errors)
	}

	tagsFlag := []string{"--tags", path("tags.json")}
	for about, test := range map[string]struct {
		arguments []string
		errors    string
	}{
		"no tags":                 {all, "--file, --tags and --settings are needed"},
		"an unknown language":     {append(tagsFlag, "--file", "a.rs", "--language", "Rust", "--settings", path("names.txt")), "--language has to be C, CXX or H"},
		"an index that isn't one": {append(append(all, tagsFlag...), "--words", path("none")), "none"},
		"tags that aren't there":  {append(all, "--tags", path("none.json")), "none.json"},
		"no settings file":        {append(append(all, tagsFlag...), "--settings", path("none.txt")), "none.txt"},
	} {
		status, _, errors := check("", test.arguments...)
		if status != 2 || !strings.Contains(errors, test.errors) {
			t.Errorf("%s: status %d, errors %q, want %q in them", about, status, errors, test.errors)
		}
	}
}

// A check of a file runs on every edit, so it has to be quick: also with an index as large
// as the real one.
func TestCheckIsQuick(t *testing.T) {
	directory := t.TempDir()
	path := func(name string) string { return filepath.Join(directory, name) }
	lexicon := words.Lexicon{}
	for _, word := range []string{"frame", "count", "status", "value"} {
		lexicon[word] = []words.Reading{{Lemma: word, Tag: "NN"}}
	}
	for number := range 400_000 {
		word := fmt.Sprintf("word%d", number)
		lexicon[word] = []words.Reading{{Lemma: word, Tag: "NN"}}
	}
	index, err := os.Create(path("words.index"))
	if err != nil {
		t.Fatal(err)
	}
	if err := lexicon.WriteIndex(index); err != nil {
		t.Fatal(err)
	}
	if err := index.Close(); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path("names.txt"), []byte("prefix member m_\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	for _, test := range []struct {
		names int
		limit time.Duration
	}{
		{names: 20_000, limit: time.Second},
		{names: 500, limit: 50 * time.Millisecond},
	} {
		var tagged strings.Builder
		for number := range test.names {
			// Every tenth name has a word that no list has.
			name := fmt.Sprintf("m_frameStatusValue%d", number)
			if number%10 == 0 {
				name = fmt.Sprintf("m_frobCount%d", number)
			}
			fmt.Fprintf(&tagged, `{"_type": "tag", "name": "%s", "path": "src/frame.cpp", `+
				`"pattern": "/^    int %s = 0;$/", "line": %d, "typeref": "typename:int", `+
				`"kind": "member", "access": "private", "scope": "Frame", "scopeKind": "class"}`+"\n",
				name, name, number+1)
		}
		if err := os.WriteFile(path("tags.json"), []byte(tagged.String()), 0o644); err != nil {
			t.Fatal(err)
		}
		var output, errors strings.Builder
		start := time.Now()
		status := run([]string{"check", "--file", "src/frame.cpp", "--language", "CXX",
			"--settings", path("names.txt"), "--words", path("words.index"),
			"--tags", path("tags.json")}, strings.NewReader(""), &output, &errors)
		taken := time.Since(start)
		if status != 0 || strings.Count(output.String(), "\n") != test.names/10 {
			t.Fatalf("status %d, %d findings: %s", status, strings.Count(output.String(), "\n"), errors.String())
		}
		t.Logf("%d names in %v", test.names, taken)
		if taken > test.limit {
			t.Errorf("%d names took %v, more than %v", test.names, taken, test.limit)
		}
	}
}

func TestRun(t *testing.T) {
	tests := []struct {
		about     string
		arguments []string
		input     string
		status    int
		output    string
		errors    string // a part of what is printed
	}{
		{
			about:     "a line for each name",
			arguments: []string{"split"},
			input:     "HTTPServer\n42\nuserIDs\n",
			output:    "http server\n\nuser ids\n",
		},
		{
			about:     "kinds",
			arguments: []string{"split"},
			input:     "template-parameter\tElement_T\nc-type-alias\tframe_t\nframe_t\n",
			output:    "element\nframe\nframe t\n",
		},
		{
			about: "affixes and module prefixes",
			arguments: []string{"split", "--prefix", "m_", "--suffix", "_M", "--module-prefix", "hal",
				"--module-prefix", "mad"},
			input:  "m_madClock\nHAL_SIZE_M\n",
			output: "clock\nsize\n",
		},
		{about: "no subcommand", status: 2, errors: "usage:"},
		{about: "an unknown subcommand", arguments: []string{"join"}, status: 2, errors: "usage:"},
		{
			about:     "an unknown flag",
			arguments: []string{"split", "--infix", "x"},
			status:    2,
			errors:    "-infix",
		},
		{
			about:     "a name as an argument",
			arguments: []string{"split", "HTTPServer"},
			status:    2,
			errors:    `unknown argument "HTTPServer"`,
		},
		{
			about:     "an unknown kind",
			arguments: []string{"split"},
			input:     "frame\nenum\tframe\n",
			status:    2,
			errors:    `line 2: there is no kind "enum"`,
		},
	}
	for _, test := range tests {
		var output, errors strings.Builder
		status := run(test.arguments, strings.NewReader(test.input), &output, &errors)
		if status != test.status {
			t.Errorf("%s: status %d, want %d: %s", test.about, status, test.status, errors.String())
		}
		if test.status == 0 && output.String() != test.output {
			t.Errorf("%s: printed %q, want %q", test.about, output.String(), test.output)
		}
		if !strings.Contains(errors.String(), test.errors) {
			t.Errorf("%s: errors %q, want %q in them", test.about, errors.String(), test.errors)
		}
	}
}
