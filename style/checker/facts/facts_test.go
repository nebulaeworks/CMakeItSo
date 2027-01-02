package facts

import (
	"bytes"
	"encoding/json"
	"flag"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"

	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
)

// testdata/clang-query.txt is what clang-query prints for testdata/sample.cpp. To write it
// again, with clang-query installed: go test ./facts -run TestRead -update
var update = flag.Bool("update", false, "write testdata/clang-query.txt again")

// In the saved output, the directory of the sample is this one.
const saved = "/project"

func runSample(t *testing.T) {
	directory, err := filepath.Abs("testdata")
	if err != nil {
		t.Fatal(err)
	}
	build := t.TempDir()
	source := filepath.Join(directory, "sample.cpp")
	database, err := json.Marshal([]map[string]string{{
		"directory": directory,
		"file":      source,
		"command": "clang++ -std=c++20 -isystem " + filepath.Join(directory, "_deps") +
			" -c " + source,
	}})
	if err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(build, "compile_commands.json"), database, 0o644); err != nil {
		t.Fatal(err)
	}
	arguments := append([]string{"-p", build}, Options(directory, filepath.Join(directory, "_deps"))...)
	printed, err := Run("clang-query", append(arguments, source))
	if err != nil {
		t.Fatal(err)
	}
	printed = bytes.ReplaceAll(printed, []byte(directory), []byte(saved))
	if err := os.WriteFile("testdata/clang-query.txt", printed, 0o644); err != nil {
		t.Fatal(err)
	}
}

// sampleLines reads the files of the sample by their paths in the saved output.
func sampleLines(path string) ([]string, error) {
	code, err := os.ReadFile(strings.Replace(path, saved, "testdata", 1))
	return strings.Split(string(code), "\n"), err
}

func readSample(t *testing.T) []Fact {
	printed, err := os.Open("testdata/clang-query.txt")
	if err != nil {
		t.Fatal(err)
	}
	defer printed.Close()
	found, err := Read(printed, saved, sampleLines)
	if err != nil {
		t.Fatal(err)
	}
	return found
}

func TestRead(t *testing.T) {
	if *update {
		runSample(t)
	}
	found := readSample(t)
	source, header := saved+"/sample.cpp", saved+"/sample.h"
	for _, test := range []struct {
		kind string
		want []Fact
	}{
		{Local, []Fact{
			{Local, source, 23, 14, "i", "int"},
			{Local, source, 33, 14, "k", "int"},
			{Local, source, 35, 14, "i", "int"},
			{Local, source, 35, 21, "j", "int"},
			{Local, source, 37, 9, "k", "int"},
			{Local, header, 4, 9, "j", "int"},
		}},
		{Counter, []Fact{
			{Counter, source, 23, 14, "i", "int"},
			{Counter, source, 35, 14, "i", "int"},
			{Counter, source, 35, 21, "j", "int"},
		}},
		{Binding, []Fact{
			{Binding, source, 32, 11, "left", "int"},
			{Binding, source, 32, 17, "right", "int"},
			{Binding, source, 44, 11, "i", "int"},
			{Binding, source, 44, 14, "last", "int"},
		}},
		{Element, []Fact{{Element, source, 33, 14, "k", "int"}}},
		{Concept, []Fact{{Concept, source, 8, 9, "Small", ""}}},
		{TypeParameter, []Fact{
			{TypeParameter, source, 7, 20, "T", ""},
			{TypeParameter, source, 10, 34, "Holder_T", ""},
			{TypeParameter, source, 10, 67, "small_T", "Small"},
			{TypeParameter, source, 20, 17, "value_T", ""},
		}},
		{ValueParameter, []Fact{{ValueParameter, source, 10, 58, "N", "unsigned long"}}},
		{Override, []Fact{{Override, source, 15, 30, "run", "void ()"}}},
		{Alias, []Fact{
			{Alias, saved + "/_deps/other.h", 2, 7, "Handle", "void *"},
			{Alias, saved + "/_deps/other.h", 3, 28, "Ticks", "unsigned long long"},
		}},
	} {
		var got []Fact
		for _, fact := range found {
			if fact.Kind == test.kind {
				got = append(got, fact)
			}
		}
		slices.SortFunc(got, func(a, b Fact) int {
			if a.File != b.File {
				return strings.Compare(a.File, b.File)
			}
			return (a.Line-b.Line)*1000 + a.Column - b.Column
		})
		// The concept and the parameters have no type of their own to compare.
		if test.kind == Concept || test.kind == TypeParameter {
			for n := range got {
				if n < len(test.want) {
					got[n].Type = test.want[n].Type
				}
			}
		}
		if !slices.Equal(got, test.want) {
			t.Errorf("%s:\ngot  %v\nwant %v", test.kind, got, test.want)
		}
	}
}

// A template is instantiated with two types, and only those know what auto is. amount is
// declared with an alias, which is taken out.
func TestReadAuto(t *testing.T) {
	types := map[string]string{}
	for _, fact := range readSample(t) {
		if fact.Kind == Auto && fact.Name != "" {
			types[fact.Name] = fact.Type
		}
	}
	for name, want := range map[string]string{
		"copy": "int", "number": "long", "total": "long", "amount": "int",
	} {
		if types[name] != want {
			t.Errorf("auto %s is %q, want %q", name, types[name], want)
		}
	}
}

func TestNames(t *testing.T) {
	names := Names(readSample(t))
	source, header := saved+"/sample.cpp", saved+"/sample.h"
	if want := []tags.Name{{Name: "j", Kind: "local", Line: 4, IsNoCounter: true}}; !slices.Equal(names[header], want) {
		t.Errorf("header: got %v, want %v", names[header], want)
	}
	var got []string
	for _, name := range names[source] {
		described := name.Kind + " " + name.Name
		if name.IsNoCounter {
			described += " no counter"
		}
		if name.IsTypeParameter {
			described += " type"
		}
		got = append(got, described)
	}
	slices.Sort(got)
	want := []string{
		"concept Small",
		"local i no counter", "local k no counter", "local k no counter",
		"local last", "local left", "local right", "local total",
		"tparam Holder_T type", "tparam N", "tparam T type", "tparam small_T type",
		"tparam value_T type",
	}
	if !slices.Equal(got, want) {
		t.Errorf("source:\ngot  %v\nwant %v", got, want)
	}
}

func TestReadWrongQuery(t *testing.T) {
	printed := strings.NewReader("1:1: Matcher not found: bindingDecl\n")
	if _, err := Read(printed, saved, sampleLines); err == nil {
		t.Error("a query that clang-query doesn't understand is no error")
	}
}

func TestRunFails(t *testing.T) {
	if _, err := Run(filepath.Join(t.TempDir(), "none"), nil); err == nil {
		t.Error("running what isn't there is no error")
	}
	// clang-query returns 1 for code that doesn't compile.
	if _, err := Run("sh", []string{"-c", "exit 1"}); err != nil {
		t.Errorf("exit status 1 is an error: %v", err)
	}
	if _, err := Run("sh", []string{"-c", "exit 3"}); err == nil {
		t.Error("exit status 3 is no error")
	}
}

func TestNeeds(t *testing.T) {
	for code, want := range map[string]bool{
		"int f() { return 0; }":                            false,
		"template <class value_T, typename other_T> x;":    false,
		"template <> struct hash<Pair> {};":                false,
		"template <class value_T = std::vector<int>> x;":   false,
		"auto sum = 0; auto* pointer = &sum; auto row[3];": false,
		"for (auto value : values) {} for (;;) {}":         false,
		"for (int n = 0; n < 2; ++n) {}":                   false,
		"values[at] = other[std::min(a, b)];":              false,
		"int many[sizeof(x) < 4];":                         false,
		"if (values[0] < limit) {}":                        false,
		"[this](int x) { return x; };":                     false,
		"[=, &sum] { return [&] {}; };":                    false,
		"[[nodiscard]] int f();":                           false,
		"// concept, auto [a] and for (x : {1})":           false,
		`/* concept */ puts("concept"); c = '"';`:          false,
		`puts(R"x(a " concept )x");`:                       false,
		"int n = 1'000'000; concept_t value;":              false,

		"template <class T> concept Small = true;":   true,
		"auto [left, right] = pair;":                 true,
		"for (const auto& [key, value] : map) {}":    true,
		"auto&& [left, right] = pair;":               true,
		"for (int n : {1, 2}) {}":                    true,
		"for (auto n : std::initializer_list{1}) {}": false,
		"auto f = [total = 0] {};":                   true,
		"run([&sum, part{1}] {});":                   true,
		"return [value = 1] { return value; };":      true,
		"auto f = []<class T>(T value) {};":          true,
		"template <std::size_t N> struct Fixed {};":  true,
		"template <int N> struct Fixed {};":          true,
		"template <class T, auto V> x;":              true,
		"template <template <class> class H> x;":     true,
		"template <std::integral whole_T> x;":        true,
		"template <typename T::size_type N> x;":      true,
		"template <class T = int, Small other_T> x;": true,
		`auto url = "http://x"; auto [a, b] = pair;`: true,
		"int n = 1'000; concept Big = true; char c;": true,
		"int x; /* unfinished":                       false,
	} {
		if got := HasUnlisted([]byte(code)); got != want {
			t.Errorf("HasUnlisted(%q) = %v", code, got)
		}
	}
	for code, want := range map[string]bool{
		"for (int i = 0;;) {}":    true,
		"int j;":                  true,
		"values[k]":               true,
		"int index; // i":         false,
		`puts("i j k"); int i2;`:  false,
		"int ii, I; float value;": false,
	} {
		if got := HasCounterName([]byte(code)); got != want {
			t.Errorf("HasCounterName(%q) = %v", code, got)
		}
	}
}

func TestDependencies(t *testing.T) {
	depfile := "/build/a\\ b.txt: /src/a.cpp /src/with\\ space.h \\\n" +
		" ../include/one.h \\\r\n /src/$$money.h /src/\\#1.h\n"
	want := []string{"/src/a.cpp", "/src/with space.h", "/include/one.h", "/src/$money.h", "/src/#1.h"}
	if got := Dependencies(depfile, "/build"); !slices.Equal(got, want) {
		t.Errorf("got %q, want %q", got, want)
	}
	if got := Dependencies("nothing", "/build"); got != nil {
		t.Errorf("got %q, want none", got)
	}
}
