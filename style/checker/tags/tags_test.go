package tags

import (
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"
)

// testdata/sample.json is what ctags 6.2.1 lists for testdata/sample.cpp, made there with:
//
//	ctags --options=NONE -o - --sort=no --output-format=json '--kinds-C=+lpxzD' \
//	    '--kinds-C++=+lpxzDZ' --fields=+na sample.cpp > sample.json
func TestRead(t *testing.T) {
	file, err := os.Open("testdata/sample.json")
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	names, err := Read(file)
	if err != nil {
		t.Fatal(err)
	}

	// The calls in the concept, the constructor, the destructor, the operator and what
	// has no name are left out.
	want := []string{
		"2 macroparam a",
		"2 macroparam b",
		"2 macro KIT_MAX",
		"3 namespace kit_core",
		"3 namespace detail",
		"10 class Widget",
		"15 prototype widgetCount",
		"15 parameter frob_index",
		"17 member m_size",
		"20 enum Mode",
		"20 enumerator SLOW",
		"20 enumerator FAST",
		"21 typedef Alias",
		"22 function total",
		"22 parameter argc",
		"23 local i",
		"24 parameter x",
		"27 prototype fill",
		"27 tparam T",
		"27 tparam Key_T",
		"27 tparam N",
		"27 tparam Depth_V",
		"27 parameter t",
	}
	got := make([]string, 0, len(names))
	byName := map[string]Name{}
	for _, name := range names {
		got = append(got, fmt.Sprintf("%d %s %s", name.Line, name.Kind, name.Name))
		byName[name.Name] = name
	}
	if !slices.Equal(got, want) {
		t.Errorf("read\n%s\nwant\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}

	size := byName["m_size"]
	if size.Type != "int" || size.Access != "private" || size.Scope != "kit_core::detail::Widget" ||
		size.ScopeKind != "class" {
		t.Errorf("m_size is read as %+v", size)
	}
	for parameter, isType := range map[string]bool{"T": true, "Key_T": true, "N": false, "Depth_V": false} {
		if byName[parameter].IsTypeParameter != isType {
			t.Errorf("%s: a type parameter is %v, want %v", parameter, !isType, isType)
		}
	}
	if byName["total"].IsTypeParameter {
		t.Error("only a template parameter is a type parameter")
	}
}

func TestReadWhatCtagsDoesNotList(t *testing.T) {
	for about, test := range map[string]struct {
		line string
		read bool
	}{
		"a constructor of a template": {`{"_type": "tag", "name": "Box", "kind": "function", ` +
			`"scope": "kit::Box<T>", "scopeKind": "class"}`, false},
		"a function named as its namespace": {`{"_type": "tag", "name": "log", "kind": "function", ` +
			`"typeref": "typename:void", "scope": "log", "scopeKind": "namespace"}`, true},
		"a method named as a namespace": {`{"_type": "tag", "name": "kit", "kind": "prototype", ` +
			`"typeref": "typename:int", "scope": "kit::Box", "scopeKind": "class"}`, true},
		"a call through a pointer": {`{"_type": "tag", "name": "clear", "kind": "prototype", ` +
			`"typeref": "typename:other->"}`, false},
		"a function with conversion in its name": {`{"_type": "tag", "name": "operatorName", ` +
			`"kind": "function", "typeref": "typename:int"}`, true},
		"what only says what ctags did": {`{"_type": "ptag", "name": "TAG_PROGRAM_NAME"}`, false},
	} {
		names, err := Read(strings.NewReader(test.line + "\n"))
		if err != nil {
			t.Fatalf("%s: %v", about, err)
		}
		if (len(names) == 1) != test.read {
			t.Errorf("%s: read %+v", about, names)
		}
	}

	_, err := Read(strings.NewReader("{}\nctags: no such file\n"))
	if err == nil || !strings.Contains(err.Error(), "line 2 of the ctags output") {
		t.Errorf("a line that isn't JSON gives %v", err)
	}
}
