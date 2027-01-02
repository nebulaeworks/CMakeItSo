// Package facts finds what ctags can't tell about the names of code, with clang-query: which
// locals count a for statement, what auto stands for, and the names that ctags leaves out.
package facts

import (
	"bufio"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
)

// What a fact says about a declaration.
const (
	Local          = "local"           // a local named i, j or k
	Counter        = "counter"         // one declared in the first part of a for statement
	Auto           = "auto"            // a variable whose type is written with auto
	Binding        = "binding"         // a name of a structured binding
	Element        = "element"         // the element of a range-for
	Capture        = "capture"         // a variable that a lambda capture declares
	Concept        = "concept"         // a concept
	TypeParameter  = "type-parameter"  // a template parameter for a type or template
	ValueParameter = "value-parameter" // a template parameter for a value
	Override       = "override"        // a method that overrides without saying so
	Alias          = "alias"           // an alias from outside the project that it uses
)

// Fact is what clang-query found about one declaration.
type Fact struct {
	// Kind is one of the constants above.
	Kind string
	// File is the whole path of the file that declares Name, and Line and Column where in
	// it, counted from 1.
	File         string
	Line, Column int
	// Name is the name that is declared.
	Name string
	// Type is its type, without the aliases in it where clang says. For Auto it is what
	// auto stands for, and for Alias what the alias stands for.
	Type string
}

// The matchers, where {ours} limits one to the project's files and {alias} is a type that
// an alias from outside the project names.
var matchers = []string{
	`varDecl({ours}, {letter}, hasAncestor(functionDecl()), unless(parmVarDecl())).bind("local")`,
	`forStmt({ours}, hasLoopInit(declStmt(forEach(varDecl({letter}).bind("counter")))))`,
	`varDecl({ours}, unless(isImplicit()), anyOf(hasType(autoType()), ` +
		`hasType(references(autoType())), hasType(pointsTo(autoType())))).bind("auto")`,
	`bindingDecl({ours}).bind("binding")`,
	`cxxForRangeStmt({ours}, hasLoopVariable(varDecl().bind("element")))`,
	`varDecl({ours}, isInitCapture()).bind("capture")`,
	`conceptDecl({ours}).bind("concept")`,
	`templateTypeParmDecl({ours}, unless(isImplicit())).bind("type-parameter")`,
	`templateTemplateParmDecl({ours}).bind("type-parameter")`,
	`nonTypeTemplateParmDecl({ours}).bind("value-parameter")`,
	`cxxMethodDecl({ours}, isOverride(), unless(isImplicit()), ` +
		`unless(hasAttr("attr::Override")), unless(cxxDestructorDecl())).bind("override")`,
	`declaratorDecl({ours}, unless(isImplicit()), hasType({alias}))`,
	`typedefNameDecl({ours}, hasType({alias}))`,
	`functionDecl({ours}, unless(isImplicit()), returns({alias}))`,
}

// pattern returns a regular expression for the paths below directory.
func pattern(directory string) string {
	plain := regexp.MustCompile(`[^A-Za-z0-9_/-]`)
	return "^" + plain.ReplaceAllString(filepath.Clean(directory), ".") + "/"
}

// Options returns those of clang-query that have it find the facts about the files below
// root, apart from those below fetched, which are of other projects.
func Options(root, fetched string) []string {
	ours := fmt.Sprintf(`isExpansionInFileMatching("%s"), unless(isExpansionInFileMatching("%s"))`,
		pattern(root), pattern(fetched))
	outside := `typedefNameDecl(unless(allOf(` + ours + `))).bind("alias")`
	alias := `qualType(anyOf(hasDeclaration(` + outside + `), ` +
		`references(qualType(hasDeclaration(` + outside + `))), ` +
		`pointsTo(qualType(hasDeclaration(` + outside + `)))))`
	letter := `anyOf(hasName("i"), hasName("j"), hasName("k"))`
	fill := strings.NewReplacer("{ours}", ours, "{alias}", alias, "{letter}", letter)

	options := []string{"--extra-arg=-w"}
	for _, command := range []string{"set bind-root false", "set output diag", "enable output dump"} {
		options = append(options, "-c", command)
	}
	for _, matcher := range matchers {
		options = append(options, "-c", "match "+fill.Replace(matcher))
	}
	return options
}

// Run returns what clang-query, at tool, finds with arguments. That the code has errors
// doesn't stop it: what clang could make of the code is what there is to know.
func Run(tool string, arguments []string) ([]byte, error) {
	var errorOutput strings.Builder
	command := exec.Command(tool, arguments...)
	command.Stderr = &errorOutput
	output, err := command.Output()
	var exit *exec.ExitError
	// 1 is what it returns for code that doesn't compile.
	if err != nil && (!errors.As(err, &exit) || exit.ExitCode() != 1) {
		return nil, fmt.Errorf("%s: %w\n%s", tool, err, errorOutput.String())
	}
	return output, nil
}

var (
	// What clang-query says of a query that it doesn't understand, which has no file.
	notUnderstood = regexp.MustCompile(`^\d+:\d+: .*`)
	bound         = regexp.MustCompile(`: note: "([a-z-]+)" binds here$`)
	declaration   = regexp.MustCompile(`^[A-Za-z]+Decl 0x`)
	quoted        = regexp.MustCompile(`'([^']*)'(?::'([^']*)')?`)
)

// Read returns the facts in output, which clang-query printed in directory. lines returns
// the lines of a file that it mentions.
func Read(output io.Reader, directory string, lines func(path string) ([]string, error)) ([]Fact, error) {
	var found []Fact
	places := map[Fact]int{}
	kind, isFromMacro := "", false
	scanner := bufio.NewScanner(output)
	scanner.Buffer(nil, 16<<20)
	for scanner.Scan() {
		line := scanner.Text()
		if notUnderstood.MatchString(line) {
			return nil, fmt.Errorf("clang-query: %s", line)
		}
		if match := bound.FindStringSubmatch(line); match != nil {
			kind, isFromMacro = match[1], false
			continue
		}
		if strings.Contains(line, ": note: expanded from ") {
			isFromMacro = true
			continue
		}
		// What is indented is what a declaration has in it.
		if kind == "" || !declaration.MatchString(line) {
			continue
		}
		// A name that a macro makes isn't one of the code that is looked at.
		fact := Fact{Kind: kind}
		kind = ""
		if isFromMacro {
			continue
		}
		rest, located := locate(line, &fact)
		if !located {
			continue
		}
		if !filepath.IsAbs(fact.File) {
			fact.File = filepath.Join(directory, fact.File)
		}
		fact.File = filepath.Clean(fact.File)
		text, err := lines(fact.File)
		if err != nil {
			return nil, err
		}
		// What has no name is at something that isn't one, such as the [ of a structured
		// binding or the > after a template parameter.
		if fact.Name = nameAt(text, fact.Line, fact.Column); fact.Name == "" {
			continue
		}
		if types := quoted.FindStringSubmatch(rest); types != nil {
			fact.Type = types[1]
			if types[2] != "" {
				fact.Type = types[2]
			}
		}
		// A template is there once for each of its uses, and only some know the types.
		place := fact
		place.Type = ""
		if at, seen := places[place]; seen {
			if isUnknownType(found[at].Type) {
				found[at].Type = fact.Type
			}
			continue
		}
		places[place] = len(found)
		found = append(found, fact)
	}
	if err := scanner.Err(); err != nil {
		return nil, fmt.Errorf("the output of clang-query: %w", err)
	}
	return found, nil
}

func isUnknownType(name string) bool {
	return name == "" || name == "auto" || name == "<dependent type>"
}

// locate sets where the declaration that line begins is, and returns what comes after
// that. A location leaves out the file and the line that it shares with the one before it,
// and there are the two ends of the range and then that of the name.
func locate(line string, fact *Fact) (string, bool) {
	_, after, found := strings.Cut(line, " <")
	if !found {
		return "", false
	}
	extent, rest, found := strings.Cut(after, "> ")
	if !found {
		return "", false
	}
	name, rest, _ := strings.Cut(rest, " ")
	for _, location := range append(strings.Split(extent, ", "), name) {
		last := strings.LastIndexByte(location, ':')
		if last < 0 {
			return "", false
		}
		column, err := strconv.Atoi(location[last+1:])
		if err != nil {
			return "", false
		}
		fact.Column = column
		before := location[:last]
		if before == "col" {
			continue
		}
		colon := strings.LastIndexByte(before, ':')
		if colon < 0 {
			return "", false
		}
		if fact.Line, err = strconv.Atoi(before[colon+1:]); err != nil {
			return "", false
		}
		if before[:colon] != "line" {
			fact.File = before[:colon]
		}
	}
	return rest, fact.File != ""
}

func isNameRune(r rune) bool { return r == '_' || unicode.IsLetter(r) || unicode.IsDigit(r) }

// nameAt returns the name that starts at column, counted from 1 in bytes, of the line with
// number, or "" if none does.
func nameAt(lines []string, number, column int) string {
	if number < 1 || number > len(lines) || column < 1 || column > len(lines[number-1]) {
		return ""
	}
	text := lines[number-1][column-1:]
	first, _ := utf8.DecodeRuneInString(text)
	if !isNameRune(first) || unicode.IsDigit(first) {
		return ""
	}
	if end := strings.IndexFunc(text, func(r rune) bool { return !isNameRune(r) }); end >= 0 {
		return text[:end]
	}
	return text
}

// IsCounterName reports whether name is one that a counter can have.
func IsCounterName(name string) bool { return name == "i" || name == "j" || name == "k" }

// Names returns the names that found has for each file, as ctags would list them. Those
// of Local are the ones that don't count a for statement.
func Names(found []Fact) map[string][]tags.Name {
	type place struct {
		file         string
		line, column int
	}
	counters := map[place]bool{}
	for _, fact := range found {
		if fact.Kind == Counter {
			counters[place{fact.File, fact.Line, fact.Column}] = true
		}
	}
	names := map[string][]tags.Name{}
	listed := map[place]int{}
	for _, fact := range found {
		name := tags.Name{Name: fact.Name, Line: fact.Line, Kind: "local"}
		at := place{fact.File, fact.Line, fact.Column}
		switch fact.Kind {
		case Local:
			if counters[at] {
				continue
			}
			name.IsNoCounter = true
		case Binding:
			name.IsNoCounter = IsCounterName(fact.Name)
		case Element, Capture:
		case Concept:
			name.Kind = "concept"
		case TypeParameter, ValueParameter:
			name.Kind = "tparam"
			name.IsTypeParameter = fact.Kind == TypeParameter
		default:
			continue
		}
		// One declaration can be more than one kind of fact.
		if n, seen := listed[at]; seen {
			names[fact.File][n].IsNoCounter = names[fact.File][n].IsNoCounter || name.IsNoCounter
			continue
		}
		listed[at] = len(names[fact.File])
		names[fact.File] = append(names[fact.File], name)
	}
	return names
}
