package rules

import (
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
)

func wordList(words string) func(string) bool {
	list := strings.Fields(words)
	return func(word string) bool { return slices.Contains(list, word) }
}

func describe(findings []Finding) string {
	var lines []string
	for _, finding := range findings {
		lines = append(lines, fmt.Sprintf("%d %s %s", finding.Line, finding.Rule, finding.Text))
	}
	return strings.Join(lines, "\n")
}

// The names that ctags lists for ../tags/testdata/sample.cpp.
func TestCheckSample(t *testing.T) {
	file, err := os.Open("../tags/testdata/sample.json")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	names, err := tags.Read(file)
	if err != nil {
		t.Fatal(err)
	}
	settings := Settings{
		Affixes:           map[string]split.Affixes{"member": {Prefixes: []string{"m_"}}},
		OneWordNamespaces: true,
	}
	known := wordList("kit core detail widget count index size mode slow fast alias total " +
		"fill key depth max")

	letter := func(line int, word string) Finding {
		return Finding{line, SingleLetter, word + " is a single letter: write what it is"}
	}
	unknown := func(line int, word string) Finding {
		return Finding{line, UnknownWord,
			word + " is not a known word: write a whole word, or add it to style_words.txt"}
	}
	want := []Finding{
		letter(2, "'a'"),
		letter(2, "'b'"),
		{3, CaseStyle, "namespace kit_core is more than one word: name it with one"},
		unknown(15, "'frob' in frob_index"),
		unknown(22, "'argc'"),
		letter(24, "'x'"),
		letter(27, "'t'"),
	}
	got := Check(names, CXX, settings, known)
	if !slices.Equal(got, want) {
		t.Errorf("found\n%s\nwant\n%s", describe(got), describe(want))
	}

	// Without the words, only the namespace is checked.
	got = Check(names, CXX, settings, nil)
	if !slices.Equal(got, want[2:3]) {
		t.Errorf("without words, found\n%s", describe(got))
	}
	// And that only where a namespace has to be one word.
	settings.OneWordNamespaces = false
	if got = Check(names, CXX, settings, nil); len(got) != 0 {
		t.Errorf("without a namespace style, found\n%s", describe(got))
	}
}

func TestCheck(t *testing.T) {
	known := wordList("max size data u8 x86 2d key link frame status value copy")
	settings := Settings{Affixes: map[string]split.Affixes{
		"variable": {Prefixes: []string{"k", "g_"}},
		"macro":    {Suffixes: []string{"_M"}},
	}}
	name := func(kind, text string) tags.Name { return tags.Name{Name: text, Kind: kind, Line: 1} }
	parameter := func(text string, isType bool) tags.Name {
		return tags.Name{Name: text, Kind: "tparam", Line: 1, IsTypeParameter: isType}
	}

	for about, test := range map[string]struct {
		name     tags.Name
		language Language
		// The rules and words of the findings, such as single-letter x.
		want []string
	}{
		"a counter": {name: name("local", "i")},
		"a local that counts nothing": {
			name: tags.Name{Name: "j", Kind: "local", Line: 1, IsNoCounter: true},
			want: []string{"single-letter j"},
		},
		"another counter":                {name: name("local", "k")},
		"a counter that is a parameter":  {name: name("parameter", "i"), want: []string{"single-letter i"}},
		"a counter in a longer name":     {name: name("local", "max_i"), want: []string{"single-letter i"}},
		"another letter that is local":   {name: name("local", "n"), want: []string{"single-letter n"}},
		"a type parameter T":             {name: parameter("T", true)},
		"a value parameter N":            {name: parameter("N", false)},
		"a value parameter T":            {name: parameter("T", false), want: []string{"single-letter t"}},
		"a type parameter N":             {name: parameter("N", true), want: []string{"single-letter n"}},
		"a variable T":                   {name: name("variable", "T"), want: []string{"single-letter t"}},
		"a type parameter U":             {name: parameter("U", true), want: []string{"single-letter u"}},
		"a suffix after one letter":      {name: parameter("K_T", true), want: []string{"single-letter k"}},
		"a suffix after a word":          {name: parameter("Key_T", true)},
		"a letter in a name":             {name: name("function", "sizeX"), want: []string{"single-letter x"}},
		"a letter with a number":         {name: name("local", "x1"), want: []string{"single-letter x1"}},
		"technical words":                {name: name("local", "u8_data_x86_2d")},
		"a number after a word":          {name: name("local", "value2")},
		"a word twice":                   {name: name("local", "frob_frob"), want: []string{"unknown-word frob"}},
		"two words":                      {name: name("local", "frobNib"), want: []string{"unknown-word frob", "unknown-word nib"}},
		"a suffix of macros":             {name: name("macro", "MAX_SIZE_M")},
		"a suffix of macros elsewhere":   {name: name("local", "size_M"), want: []string{"single-letter m"}},
		"a prefix before a word":         {name: name("variable", "kMaxSize")},
		"a prefix that starts a word":    {name: name("variable", "key")},
		"an alias of C":                  {name: name("typedef", "frame_t"), language: C},
		"an alias of a header":           {name: name("typedef", "frame_t"), language: Header},
		"an alias of C++":                {name: name("typedef", "frame_t"), want: []string{"single-letter t"}},
		"what isn't an alias ends in _t": {name: name("local", "frame_t"), language: C, want: []string{"single-letter t"}},
	} {
		language := test.language
		if language == "" {
			language = CXX
		}
		var got []string
		for _, finding := range Check([]tags.Name{test.name}, language, settings, known) {
			word := strings.SplitN(finding.Text, "'", 3)[1]
			got = append(got, finding.Rule+" "+word)
		}
		if !slices.Equal(got, test.want) {
			t.Errorf("%s: %s gives %v, want %v", about, test.name.Name, got, test.want)
		}
	}
}

func TestReadSettings(t *testing.T) {
	settings, err := ReadSettings("names.txt", strings.NewReader(
		"prefix member m_\nprefix member s_\n\nsuffix macro _M\nnamespace-one-word\n"))
	if err != nil {
		t.Fatal(err)
	}
	if !settings.OneWordNamespaces ||
		!slices.Equal(settings.Affixes["member"].Prefixes, []string{"m_", "s_"}) ||
		!slices.Equal(settings.Affixes["macro"].Suffixes, []string{"_M"}) {
		t.Errorf("read %+v", settings)
	}

	for _, line := range []string{"prefix member", "infix member m", "suffix thing _M", "other"} {
		_, err := ReadSettings("names.txt", strings.NewReader("namespace-one-word\n"+line+"\n"))
		if err == nil || !strings.Contains(err.Error(), "names.txt:2") {
			t.Errorf("%q gives %v", line, err)
		}
	}
}
