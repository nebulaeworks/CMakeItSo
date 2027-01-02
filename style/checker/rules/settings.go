package rules

import (
	"bufio"
	"fmt"
	"io"
	"slices"
	"strings"

	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
)

// Settings is how the project writes the names of one language, which CMake writes to a
// file.
type Settings struct {
	// Affixes are what the case styles put before and after the names of each group: type,
	// function, variable, parameter, member, enumerator, macro, namespace or concept.
	Affixes map[string]split.Affixes
	// OneWordNamespaces says that a namespace has one word.
	OneWordNamespaces bool
}

var groups = []string{
	"type", "function", "variable", "parameter", "member", "enumerator", "macro", "namespace",
	"concept",
}

// ReadSettings reads a file of settings: on each line prefix <group> <text>, suffix
// <group> <text> or namespace-one-word. name is for errors.
func ReadSettings(name string, input io.Reader) (Settings, error) {
	settings := Settings{Affixes: map[string]split.Affixes{}}
	lines := bufio.NewScanner(input)
	for number := 1; lines.Scan(); number++ {
		fields := strings.Fields(lines.Text())
		switch {
		case len(fields) == 0:
		case len(fields) == 1 && fields[0] == "namespace-one-word":
			settings.OneWordNamespaces = true
		case len(fields) == 3 && (fields[0] == "prefix" || fields[0] == "suffix") &&
			slices.Contains(groups, fields[1]):
			affixes := settings.Affixes[fields[1]]
			if fields[0] == "prefix" {
				affixes.Prefixes = append(affixes.Prefixes, fields[2])
			} else {
				affixes.Suffixes = append(affixes.Suffixes, fields[2])
			}
			settings.Affixes[fields[1]] = affixes
		default:
			return Settings{}, fmt.Errorf("%s:%d: this is no setting: %s", name, number, lines.Text())
		}
	}
	if err := lines.Err(); err != nil {
		return Settings{}, fmt.Errorf("%s: %w", name, err)
	}
	return settings, nil
}
