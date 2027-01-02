// Package tags reads the names that Universal Ctags lists for a file of code, from its
// output with --output-format=json and the fields line, kind and access.
package tags

import (
	"bufio"
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"strings"
)

// Name is something that a file of code names.
type Name struct {
	// Name is as it is written.
	Name string
	// Kind is what ctags calls it, such as function, member or tparam.
	Kind string
	// Type is its type as written, or for a function what it returns. It is empty where
	// ctags gives none.
	Type string
	// Scope is what it belongs to, such as kit::Label, and ScopeKind what that is.
	Scope, ScopeKind string
	// Access is public, protected or private for what belongs to a class.
	Access string
	// Line is the line that it is on, counted from 1.
	Line int
	// IsTypeParameter says that a template parameter stands for a type, not a value.
	IsTypeParameter bool
	// IsNoCounter says of a local that it is known not to be declared in the first part of
	// a for statement. ctags can't tell, so it is false for what it lists.
	IsNoCounter bool
}

type line struct {
	Type      string `json:"_type"`
	Name      string `json:"name"`
	Kind      string `json:"kind"`
	TypeRef   string `json:"typeref"`
	Scope     string `json:"scope"`
	ScopeKind string `json:"scopeKind"`
	Access    string `json:"access"`
	Line      int    `json:"line"`
}

// Read returns the names that input, the output of ctags, lists. What isn't a name that
// someone chose is left out: operators, constructors, destructors, what has no name, and
// the declarations that ctags takes calls in a requires-expression for.
func Read(input io.Reader) ([]Name, error) {
	var names []Name
	lines := bufio.NewScanner(input)
	// A line has the whole line of code in it, which can be long.
	lines.Buffer(nil, 16<<20)
	for number := 1; lines.Scan(); number++ {
		var read line
		if err := json.Unmarshal(lines.Bytes(), &read); err != nil {
			return nil, fmt.Errorf("line %d of the ctags output: %w", number, err)
		}
		if read.Type != "tag" || isNoName(read) {
			continue
		}
		// The type comes after what kind of type it is, as in typename:int.
		sort, written, _ := strings.Cut(read.TypeRef, ":")
		names = append(names, Name{
			Name:            read.Name,
			Kind:            read.Kind,
			Type:            written,
			Scope:           read.Scope,
			ScopeKind:       read.ScopeKind,
			Access:          read.Access,
			Line:            read.Line,
			IsTypeParameter: read.Kind == "tparam" && sort != "typename",
		})
	}
	if err := lines.Err(); err != nil {
		return nil, fmt.Errorf("the ctags output: %w", err)
	}
	return names, nil
}

// isNoName reports whether read is something that nobody named.
func isNoName(read line) bool {
	if read.Name == "" || strings.HasPrefix(read.Name, "__anon") ||
		strings.HasPrefix(read.Name, "~") || strings.HasPrefix(read.Name, "operator ") {
		return true
	}
	if read.Kind != "function" && read.Kind != "prototype" {
		return false
	}
	// A constructor is named as its class is. The class of one of a template can be
	// written with arguments.
	scopes := strings.Split(read.Scope, "::")
	class, _, _ := strings.Cut(scopes[len(scopes)-1], "<")
	if class == read.Name && slices.Contains([]string{"class", "struct", "union"}, read.ScopeKind) {
		return true
	}
	// A call in a requires-expression looks like a declaration without a type, or with
	// the object that it is called on for one.
	return read.Kind == "prototype" && (read.TypeRef == "" ||
		strings.HasSuffix(read.TypeRef, ".") || strings.HasSuffix(read.TypeRef, "->"))
}
