package words

import (
	"bytes"
	"fmt"
	"os"
	"strings"
)

// Index is the words that WriteIndex has written. It is searched as it is, without being
// taken apart first, so that a run for one file of code starts quickly.
type Index struct {
	data []byte
}

// Open reads the index in the file at path.
func Open(path string) (*Index, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	if len(data) > 0 && data[len(data)-1] != '\n' {
		return nil, fmt.Errorf("%s: the index is cut short", path)
	}
	return &Index{data: data}, nil
}

// Lookup returns the readings of word, which is in small letters, or nil if the index
// doesn't have it.
func (i *Index) Lookup(word string) []Reading {
	// Searched by halving. low and high are always the start of a line.
	key := []byte(word)
	low, high := 0, len(i.data)
	for low < high {
		middle := (low + high) / 2
		start := low + bytes.LastIndexByte(i.data[low:middle], '\n') + 1
		end := start + bytes.IndexByte(i.data[start:], '\n')
		line := i.data[start:end]
		found, rest, _ := bytes.Cut(line, []byte{'\t'})
		switch order := bytes.Compare(key, found); {
		case order == 0:
			return readings(string(rest))
		case order < 0:
			high = start
		default:
			low = end + 1
		}
	}
	return nil
}

// Has reports whether the index has word.
func (i *Index) Has(word string) bool {
	return i.Lookup(word) != nil
}

// readings takes apart what follows the word on its line.
func readings(fields string) []Reading {
	parts := strings.Split(fields, "\t")
	result := make([]Reading, 0, len(parts)/2)
	for n := 0; n+1 < len(parts); n += 2 {
		result = append(result, Reading{Lemma: parts[n], Tag: parts[n+1]})
	}
	return result
}
