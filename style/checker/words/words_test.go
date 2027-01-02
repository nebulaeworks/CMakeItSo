package words

import (
	"bufio"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

// show writes readings as lemma/tag, in order, so that a test can compare them as text.
func show(readings []Reading) string {
	shown := make([]string, len(readings))
	for i, reading := range readings {
		shown[i] = reading.Lemma + "/" + reading.Tag
	}
	slices.Sort(shown)
	return strings.Join(shown, " ")
}

// build merges the word file in testdata with the layers, and opens the index of them.
func build(t *testing.T, layers ...string) *Index {
	t.Helper()
	file, err := os.Open("testdata/tagger.txt")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	lexicon, err := ReadTagger("tagger.txt", file)
	if err != nil {
		t.Fatal(err)
	}
	for _, layer := range layers {
		entries, err := ReadEntries("words.txt", strings.NewReader(layer))
		if err != nil {
			t.Fatal(err)
		}
		lexicon.Apply(entries)
	}
	return open(t, lexicon)
}

func open(t *testing.T, lexicon Lexicon) *Index {
	t.Helper()
	path := filepath.Join(t.TempDir(), "words.index")
	file, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	if err := lexicon.WriteIndex(file); err != nil {
		t.Fatal(err)
	}
	if err := file.Close(); err != nil {
		t.Fatal(err)
	}
	index, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	return index
}

func TestMerge(t *testing.T) {
	tests := []struct {
		about  string
		layers []string
		word   string
		want   string
	}{
		{about: "the plain verbs are renamed", word: "dance", want: "dance/NN dance/XVB dance/XVBP"},
		{about: "other forms keep their tags", word: "dances", want: "dance/NNS dance/VBZ"},
		{
			about: "capitals are one word, and no reading is dropped",
			word:  "mark", want: "Mark/NNP mark/NN mark/NNP mark/XVB",
		},
		{about: "a word only in capitals", word: "http", want: "HTTP/NNP"},
		{
			about:  "a line adds a reading",
			layers: []string{"dance verb"},
			word:   "dance", want: "dance/NN dance/VB dance/XVB dance/XVBP",
		},
		{
			about:  "a new word",
			layers: []string{"ptr noun\nptrs plural"},
			word:   "ptr", want: "ptr/NN",
		},
		{
			about:  "every kind",
			layers: []string{"x noun\nx plural\nx verb\nx adjective\nx collective"},
			word:   "x", want: "x/JJ x/NN x/NN:collective x/NNS x/VB",
		},
		{
			about:  "! replaces the readings",
			layers: []string{"!conn noun"},
			word:   "conn", want: "conn/NN",
		},
		{
			about:  "! replaces what the layer before added",
			layers: []string{"conn noun", "!conn adjective"},
			word:   "conn", want: "conn/JJ",
		},
		{
			about:  "! keeps the other lines of its layer, before it and after it",
			layers: []string{"conn plural\n!conn noun\nconn adjective"},
			word:   "conn", want: "conn/JJ conn/NN conn/NNS",
		},
		{
			about:  "a comment, a blank line and capitals in a word",
			layers: []string{"# all of it\n\n  Zulu noun # the rest of it\n"},
			word:   "zulu", want: "zulu/NN",
		},
		{
			about:  "the same reading twice",
			layers: []string{"ptr noun\nptr noun", "ptr noun"},
			word:   "ptr", want: "ptr/NN",
		},
	}
	for _, test := range tests {
		if got := show(build(t, test.layers...).Lookup(test.word)); got != test.want {
			t.Errorf("%s: %q reads as %q, want %q", test.about, test.word, got, test.want)
		}
	}
}

func TestLookup(t *testing.T) {
	index := build(t)
	// The first and last words of the index, and those between.
	for _, word := range []string{"can", "conn", "dance", "dances", "http", "mark", "zebra"} {
		if !index.Has(word) {
			t.Errorf("%q isn't found", word)
		}
	}
	// Before the first, after the last, between, and parts of words that are there.
	for _, word := range []string{"", "a", "zz", "dan", "dancer", "marks", "HTTP", "dance/NN", "can\tcan"} {
		if index.Has(word) {
			t.Errorf("%q is found", word)
		}
	}
	if empty := open(t, Lexicon{}); empty.Has("can") {
		t.Error("an empty index has a word")
	}
}

func TestOpen(t *testing.T) {
	path := filepath.Join(t.TempDir(), "words.index")
	if _, err := Open(path); err == nil {
		t.Error("a file that isn't there can be opened")
	}
	if err := os.WriteFile(path, []byte("can\tcan\tMD"), 0o644); err != nil {
		t.Fatal(err)
	}
	if _, err := Open(path); err == nil || !strings.Contains(err.Error(), "cut short") {
		t.Errorf("an index that is cut short: %v", err)
	}
}

func TestBadLines(t *testing.T) {
	entries := []struct{ text, err string }{
		{"ptr noun\nptr thing\n", "words.txt:2: there is no kind thing"},
		{"ptr", "words.txt:1: this has to be <word> <kind>"},
		{"ptr noun plural", "words.txt:1: this has to be <word> <kind>"},
		{"! ptr noun", "words.txt:1: this has to be <word> <kind>"},
		{"! noun", `words.txt:1: "" is no word`},
		{"frame_count noun", `words.txt:1: "frame_count" is no word`},
		{"64 noun", `words.txt:1: "64" is no word`},
		{"!!ptr noun", `words.txt:1: "!ptr" is no word`},
	}
	for _, test := range entries {
		_, err := ReadEntries("words.txt", strings.NewReader(test.text))
		if err == nil || !strings.Contains(err.Error(), test.err) {
			t.Errorf("%q: error %v, want %q", test.text, err, test.err)
		}
	}
	for _, line := range []string{"can", "can\tcan", "can\tcan\tMD\tx", "\tcan\tMD", "can\tcan\t"} {
		_, err := ReadTagger("tagger.txt", strings.NewReader("zebra\tzebra\tNN\n"+line+"\n"))
		if err == nil || !strings.Contains(err.Error(), "tagger.txt:2:") {
			t.Errorf("%q: error %v", line, err)
		}
	}
}

// CMakeItSo's own words, which CMake reads from ../../words.
func TestOwnWords(t *testing.T) {
	paths, err := filepath.Glob("../../words/*.txt")
	if err != nil || len(paths) == 0 {
		t.Fatalf("no word files: %v", err)
	}
	var entries []Entry
	for _, path := range paths {
		file, err := os.Open(path)
		if err != nil {
			t.Fatal(err)
		}
		defer file.Close()
		read, err := ReadEntries(path, file)
		if err != nil {
			t.Fatal(err)
		}
		entries = append(entries, read...)
	}
	lexicon := Lexicon{"err": {{Lemma: "err", Tag: "XVB"}}}
	lexicon.Apply(entries)
	index := open(t, lexicon)
	for word, want := range map[string]string{
		"get":      "get/VB",
		"err":      "err/NN",
		"lens":     "lens/NNS",
		"queue":    "queue/NN:collective queue/VB",
		"fifo":     "fifo/NN fifo/NN:collective",
		"expected": "expected/NN",
		"u16":      "u16/NN",
		"ipv4":     "ipv4/NN",
	} {
		if got := show(index.Lookup(word)); got != want {
			t.Errorf("%q reads as %q, want %q", word, got, want)
		}
	}
}

// A run checks one file of code, so reading the index and looking up its words has to be
// quick however many words there are.
func TestSpeed(t *testing.T) {
	var file strings.Builder
	for n := range 400_000 {
		fmt.Fprintf(&file, "word%d\tword%d\tNN\n", n, n)
	}
	lexicon, err := ReadTagger("generated", strings.NewReader(file.String()))
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "words.index")
	output, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	buffered := bufio.NewWriter(output)
	if err := lexicon.WriteIndex(buffered); err != nil {
		t.Fatal(err)
	}
	if err := buffered.Flush(); err != nil {
		t.Fatal(err)
	}
	if err := output.Close(); err != nil {
		t.Fatal(err)
	}

	start := time.Now()
	index, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	for n := range 500 {
		if word := fmt.Sprintf("word%d", n*797); !index.Has(word) {
			t.Fatalf("%q isn't found", word)
		}
	}
	if took := time.Since(start); took > 50*time.Millisecond {
		t.Errorf("reading the index and looking up 500 words took %v, over 50 ms", took)
	}
}
