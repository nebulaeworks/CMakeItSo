// Package rules holds the names of a file of code to the style rules.
package rules

import (
	"cmp"
	"fmt"
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
)

// The rules, as a finding names them.
const (
	CaseStyle    = "case-style"
	SingleLetter = "single-letter"
	UnknownWord  = "unknown-word"
)

// Finding is a name that breaks a rule. It has no level, which the policies give it.
type Finding struct {
	Line int
	// Rule is one of the constants above.
	Rule string
	// Text says what is wrong and what to do instead.
	Text string
}

// Language is the language of a file.
type Language string

const (
	C   Language = "C"
	CXX Language = "CXX"
	// Header is a .h header that may be of either.
	Header Language = "H"
)

// The group of affixes of each kind of ctags that has one.
var kindGroups = map[string]string{
	"class":      "type",
	"struct":     "type",
	"union":      "type",
	"enum":       "type",
	"typedef":    "type",
	"function":   "function",
	"prototype":  "function",
	"variable":   "variable",
	"externvar":  "variable",
	"local":      "variable",
	"parameter":  "parameter",
	"member":     "member",
	"enumerator": "enumerator",
	"macro":      "macro",
	"namespace":  "namespace",
	"concept":    "concept",
}

// Check returns what is wrong with names, which are those of one file, in the order of
// their lines. known reports whether a word is in the word lists. Without it, no rule that
// takes a name apart into words is checked.
func Check(names []tags.Name, language Language, settings Settings, known func(string) bool) []Finding {
	var findings []Finding
	for _, name := range names {
		words := wordsOf(name, language, settings)
		if name.Kind == "namespace" && settings.OneWordNamespaces && len(words) > 1 {
			findings = append(findings, Finding{name.Line, CaseStyle,
				fmt.Sprintf("namespace %s is more than one word: name it with one", name.Name)})
		}
		if known != nil && !isAllowedLetter(name) {
			findings = append(findings, checkWords(name, words, known)...)
		}
	}
	slices.SortStableFunc(findings, func(a, b Finding) int { return cmp.Compare(a.Line, b.Line) })
	return findings
}

// wordsOf splits name as its kind and the settings say.
func wordsOf(name tags.Name, language Language, settings Settings) []string {
	kind := split.Other
	switch {
	case name.Kind == "tparam":
		kind = split.TemplateParameter
	case name.Kind == "typedef" && language != CXX:
		kind = split.CTypeAlias
	}
	return split.Words(name.Name, kind, settings.Affixes[kindGroups[name.Kind]])
}

// isAllowedLetter reports whether name is one of the single letters that may be a name.
func isAllowedLetter(name tags.Name) bool {
	switch name.Name {
	case "i", "j", "k":
		// Where it isn't known whether a local counts a loop, nothing is said.
		return name.Kind == "local" && !name.IsNoCounter
	case "T":
		return name.Kind == "tparam" && name.IsTypeParameter
	case "N":
		return name.Kind == "tparam" && !name.IsTypeParameter
	}
	return false
}

// checkWords returns the words of name that are single letters, or that no list has. A
// word that is there more than once is one finding.
func checkWords(name tags.Name, words []string, known func(string) bool) []Finding {
	var findings []Finding
	for n, word := range words {
		if slices.Contains(words[:n], word) {
			continue
		}
		quoted := "'" + word + "'"
		if word != name.Name {
			quoted += " in " + name.Name
		}
		// A letter with a number, such as x1, is a letter too, unless the whole of it is
		// a word, such as u8.
		stem := strings.TrimRightFunc(word, unicode.IsDigit)
		isLetter := utf8.RuneCountInString(word) == 1 ||
			(utf8.RuneCountInString(stem) == 1 && !known(word))
		if isLetter {
			findings = append(findings, Finding{name.Line, SingleLetter,
				quoted + " is a single letter: write what it is"})
		} else if _, found := split.Find(word, known); !found {
			findings = append(findings, Finding{name.Line, UnknownWord,
				quoted + " is not a known word: write a whole word, or add it to style_words.txt"})
		}
	}
	return findings
}
