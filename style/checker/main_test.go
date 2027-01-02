package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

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
