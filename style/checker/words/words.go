// Package words reads the word files of the style checker, merges them into an index and
// looks words up in it.
//
// The words come in layers: the word file of LanguageTool's English tagger, then
// CMakeItSo's own words, then the project's.
package words

import (
	"bufio"
	"fmt"
	"io"
	"slices"
	"strings"
	"unicode"
)

// Reading is one way a word can be read.
type Reading struct {
	// Lemma is the word that this is a form of, such as get for gets.
	Lemma string
	// Tag is the Penn Treebank tag, such as NNS, or CollectiveTag.
	Tag string
}

// CollectiveTag is the tag of a noun that stands for many, such as queue.
const CollectiveTag = "NN:collective"

// The kinds that a line of a word file can give a word, and the tag of each.
var kindTags = map[string]string{
	"noun":       "NN",
	"plural":     "NNS",
	"verb":       "VB",
	"adjective":  "JJ",
	"collective": CollectiveTag,
}

// The tags of a plain verb in the word file. They are renamed, so that only the verbs of
// CMakeItSo and the project count as verbs.
var renamedTags = map[string]string{"VB": "XVB", "VBP": "XVBP"}

// Entry is one line of a word file of CMakeItSo or of a project.
type Entry struct {
	Word    string
	Reading Reading
	// Replaces says that the line started with !, which drops the readings that the
	// word has from the layers before.
	Replaces bool
}

// Lexicon is the words and their readings. A word is in small letters.
type Lexicon map[string][]Reading

// ReadTagger reads the word file of the tagger: on each line a word, its lemma and a tag,
// separated by tabs. The words of that file that differ only in capitals, such as HTTP and
// http, are one word here. name is for errors.
func ReadTagger(name string, input io.Reader) (Lexicon, error) {
	lexicon := make(Lexicon, 340_000)
	err := eachLine(name, input, func(line string) error {
		word, rest, found := strings.Cut(line, "\t")
		lemma, tag, foundTag := strings.Cut(rest, "\t")
		if !found || !foundTag || word == "" || tag == "" || strings.Contains(tag, "\t") {
			return fmt.Errorf("this has to be <word> <lemma> <tag>, separated by tabs")
		}
		if renamed, ok := renamedTags[tag]; ok {
			tag = renamed
		}
		lexicon.add(strings.ToLower(word), Reading{Lemma: lemma, Tag: tag})
		return nil
	})
	if err != nil {
		return nil, err
	}
	return lexicon, nil
}

// ReadEntries reads a word file of CMakeItSo or of a project: on each line <word> <kind>,
// where ! before the word replaces its readings, and # starts a comment. name is for
// errors.
func ReadEntries(name string, input io.Reader) ([]Entry, error) {
	var entries []Entry
	err := eachLine(name, input, func(line string) error {
		line, _, _ = strings.Cut(line, "#")
		fields := strings.Fields(line)
		if len(fields) == 0 {
			return nil
		}
		if len(fields) != 2 {
			return fmt.Errorf("this has to be <word> <kind>")
		}
		word, replaces := strings.CutPrefix(fields[0], "!")
		if !isWord(word) {
			return fmt.Errorf("%q is no word that a name can have: "+
				"it has to be letters and digits, with a letter", word)
		}
		tag, known := kindTags[fields[1]]
		if !known {
			return fmt.Errorf("there is no kind %s: "+
				"noun, plural, verb, adjective or collective", fields[1])
		}
		word = strings.ToLower(word)
		entries = append(entries,
			Entry{Word: word, Reading: Reading{Lemma: word, Tag: tag}, Replaces: replaces})
		return nil
	})
	if err != nil {
		return nil, err
	}
	return entries, nil
}

// Apply adds the entries of one layer. A word that any of them replaces loses the readings
// that it had before, and gets all that the layer gives it, whatever their order.
func (l Lexicon) Apply(entries []Entry) {
	for _, entry := range entries {
		if entry.Replaces {
			delete(l, entry.Word)
		}
	}
	for _, entry := range entries {
		l.add(entry.Word, entry.Reading)
	}
}

// WriteIndex writes the index that Open reads: a line for each word, in byte order, with
// the word and then the lemma and tag of each reading, all separated by tabs.
func (l Lexicon) WriteIndex(output io.Writer) error {
	words := make([]string, 0, len(l))
	for word := range l {
		words = append(words, word)
	}
	slices.Sort(words)
	buffered := bufio.NewWriter(output)
	for _, word := range words {
		buffered.WriteString(word)
		for _, reading := range l[word] {
			buffered.WriteByte('\t')
			buffered.WriteString(reading.Lemma)
			buffered.WriteByte('\t')
			buffered.WriteString(reading.Tag)
		}
		buffered.WriteByte('\n')
	}
	return buffered.Flush()
}

func (l Lexicon) add(word string, reading Reading) {
	if !slices.Contains(l[word], reading) {
		l[word] = append(l[word], reading)
	}
}

// eachLine calls read with each line of input, and puts name and the number of the line
// before an error of it.
func eachLine(name string, input io.Reader, read func(line string) error) error {
	lines := bufio.NewScanner(input)
	for number := 1; lines.Scan(); number++ {
		if err := read(lines.Text()); err != nil {
			return fmt.Errorf("%s:%d: %w", name, number, err)
		}
	}
	if err := lines.Err(); err != nil {
		return fmt.Errorf("%s: %w", name, err)
	}
	return nil
}

// isWord reports whether a split name can have word in it.
func isWord(word string) bool {
	letters := false
	for _, r := range word {
		if unicode.IsLetter(r) {
			letters = true
		} else if !unicode.IsDigit(r) {
			return false
		}
	}
	return letters
}
