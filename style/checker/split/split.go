// Package split cuts the name of something in code into its words.
package split

import (
	"slices"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Kind says what a name names, where that changes how it is split.
type Kind int

const (
	// Other is every name of a kind that has no ending of its own to remove.
	Other Kind = iota
	// TemplateParameter is a name that can end in _T or _V.
	TemplateParameter
	// CTypeAlias is a name from C that can end in _t.
	CTypeAlias
)

// Affixes is what is removed from the names of one kind before they are split.
type Affixes struct {
	// Prefixes and Suffixes are the ones that the case style of the kind requires, such
	// as m_ and _M. They are matched as they are written, and only where a word ends or
	// starts: the prefix k is removed from kSize, but not from key.
	Prefixes, Suffixes []string
	// Modules are the module prefixes, such as hal or MadNet. They are matched as words,
	// so hal is removed from halInit, HAL_INIT and HALInit.
	Modules []string
}

// Words returns the words of name, in small letters.
func Words(name string, kind Kind, affixes Affixes) []string {
	name = trimLongest(name, affixes.Prefixes, cutPrefixWord)
	name = trimLongest(name, affixes.Suffixes, cutSuffixWord)
	switch kind {
	case TemplateParameter:
		name = trimLongest(name, []string{"_T", "_V"}, strings.CutSuffix)
	case CTypeAlias:
		name = trimLongest(name, []string{"_t"}, strings.CutSuffix)
	}
	return trimModule(cut(name), affixes.Modules)
}

// Find returns the form of word that known has: the word as it is, or else without the
// number at its end. It returns false if known has neither.
func Find(word string, known func(string) bool) (string, bool) {
	if known(word) {
		return word, true
	}
	stem := strings.TrimRight(word, "0123456789")
	if stem != word && stem != "" && known(stem) {
		return stem, true
	}
	return "", false
}

// cutPrefixWord is strings.CutPrefix for a prefix that a word starts after.
func cutPrefixWord(name, prefix string) (string, bool) {
	rest, found := strings.CutPrefix(name, prefix)
	first, _ := utf8.DecodeRuneInString(rest)
	return rest, found && (strings.HasSuffix(prefix, "_") || !unicode.IsLower(first))
}

// cutSuffixWord is strings.CutSuffix for a suffix that is a word of its own.
func cutSuffixWord(name, suffix string) (string, bool) {
	rest, found := strings.CutSuffix(name, suffix)
	first, _ := utf8.DecodeRuneInString(suffix)
	return rest, found && !unicode.IsLower(first)
}

// trimLongest removes the longest of affixes that name has and that leaves something.
func trimLongest(name string, affixes []string, trim func(name, affix string) (string, bool)) string {
	shortest := name
	for _, affix := range affixes {
		if rest, found := trim(name, affix); found && rest != "" && len(rest) < len(shortest) {
			shortest = rest
		}
	}
	return shortest
}

// trimModule removes the longest module prefix that words start with and that leaves
// something.
func trimModule(words, modules []string) []string {
	skip := 0
	for _, module := range modules {
		prefix := cut(module)
		if len(prefix) > skip && len(prefix) < len(words) && slices.Equal(prefix, words[:len(prefix)]) {
			skip = len(prefix)
		}
	}
	return words[skip:]
}

// cut splits a name at _, before a capital that starts a word, and around the words that
// are kept whole. A number on its own is left out.
func cut(name string) []string {
	var words []string
	add := func(letters []rune) {
		if slices.ContainsFunc(letters, unicode.IsLetter) {
			words = append(words, strings.ToLower(string(letters)))
		}
	}
	for _, piece := range strings.Split(name, "_") {
		letters := []rune(piece)
		start := 0
		for i := 0; i < len(letters); i++ {
			if length := wholeWord(letters, i); length > 0 {
				add(letters[start:i])
				add(letters[i : i+length])
				start = i + length
				i = start - 1
			} else if i > start && startsWord(letters, i) {
				add(letters[start:i])
				start = i
			}
		}
		add(letters[start:])
	}
	return words
}

// wholeWords are cut out of a name before it is split at capitals, which would break
// them up.
var wholeWords = []string{"ipv4", "ipv6", "i2c", "i2s", "2d", "3d"}

// wholeWord returns the length of the word of wholeWords, or of its plural, that starts
// at letters[i], or 0 if none does.
func wholeWord(letters []rune, i int) int {
	for _, word := range wholeWords {
		end := i + len(word)
		if end > len(letters) || !strings.EqualFold(string(letters[i:end]), word) {
			continue
		}
		if unicode.IsDigit(letters[i]) {
			// The end of a longer number starts no word: u32Data has no 2d.
			if i > 0 && unicode.IsDigit(letters[i-1]) {
				continue
			}
		} else if i > 0 && unicode.IsLetter(letters[i-1]) && !unicode.IsUpper(letters[i]) {
			// Nor does the middle of a word: zipv4 has no IPv4.
			continue
		}
		if end < len(letters) && isPluralS(letters, end) {
			end++
		}
		// A small letter that follows is part of the same word, as in a2dp.
		if end < len(letters) && unicode.IsLower(letters[end]) {
			continue
		}
		return end - i
	}
	return 0
}

// startsWord reports whether a word starts at letters[i], which is not the first.
func startsWord(letters []rune, i int) bool {
	if !unicode.IsUpper(letters[i]) {
		return false
	}
	previous := letters[i-1]
	if unicode.IsLower(previous) || unicode.IsDigit(previous) {
		return true
	}
	// The last capital of an acronym starts the next word, as in HTTPServer. A plural
	// acronym, as in userIDs, stays whole.
	return unicode.IsUpper(previous) && i+1 < len(letters) && unicode.IsLower(letters[i+1]) &&
		!isPluralS(letters, i+1)
}

// isPluralS reports whether letters[i] is the s of a plural: one that no small letter
// follows.
func isPluralS(letters []rune, i int) bool {
	return letters[i] == 's' && (i+1 == len(letters) || !unicode.IsLower(letters[i+1]))
}
