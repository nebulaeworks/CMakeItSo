package facts

import (
	"path/filepath"
	"strings"
)

// Dependencies returns the whole paths of the files that depfile, which a compiler wrote in
// directory with -MM, names after its target.
func Dependencies(depfile, directory string) []string {
	joined := strings.NewReplacer("\\\r\n", " ", "\\\n", " ").Replace(depfile)
	_, list, found := strings.Cut(joined, ": ")
	if !found {
		return nil
	}
	var paths []string
	var path strings.Builder
	end := func() {
		if path.Len() == 0 {
			return
		}
		name := path.String()
		if !filepath.IsAbs(name) {
			name = filepath.Join(directory, name)
		}
		paths = append(paths, filepath.Clean(name))
		path.Reset()
	}
	for at := 0; at < len(list); at++ {
		next := byte(0)
		if at+1 < len(list) {
			next = list[at+1]
		}
		switch {
		case list[at] == '\\' && (next == ' ' || next == '#'), list[at] == '$' && next == '$':
			path.WriteByte(next)
			at++
		case strings.IndexByte(" \t\r\n", list[at]) >= 0:
			end()
		default:
			path.WriteByte(list[at])
		}
	}
	end()
	return paths
}
