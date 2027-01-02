// Command style-checker checks how the names and comments of a project's code read. CMake
// builds it where a style rule needs it: see ../checker.cmake. It checks the names of one
// file of code, splits names into words, and prepares the index of the words that it looks
// them up in:
//
//	style-checker check --file FILE --language C|CXX|H --tags FILE --settings FILE [--words FILE]
//	    [--clang-query PROGRAM --database DIR --root DIR --dir DIR... --depfile FILE
//	    [--clang-arg ARGUMENT]...]
//	style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]...
//	style-checker index --tagger FILE [--words FILE]... [--project-words FILE] --output FILE
//
// For check, --tags is what Universal Ctags lists for the file, as JSON, or - for standard
// input, --settings says how the project writes names of the language, and --words is the
// index. H is the language of a .h header that may be C or C++. Each finding is printed as
// <file>:<line>: warning: <text> [<rule>]. It has no level: the report gives it one.
// Without --words, the rules that look words up aren't checked.
//
// With --clang-query, which is for a source file, what ctags can't tell is found where it
// is needed, and the headers that the file includes are covered too. --database is the
// build directory, --root that of the project, each --dir one with code to check, --depfile
// what the compiler lists as the file's headers, and each --clang-arg an option of
// clang-query.
//
// For split, each line of standard input is a name, which may be preceded by its kind,
// template-parameter or c-type-alias, and a tab. The words of each name are printed on a
// line of their own, separated by spaces.
//
// For index, --tagger is the word file of LanguageTool's English tagger, each --words is a
// file of CMakeItSo's own words and --project-words is the project's, which is applied
// after them.
package main

import (
	"bufio"
	"bytes"
	"errors"
	"flag"
	"fmt"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/nebulaeworks/CMakeItSo/style/checker/facts"
	"github.com/nebulaeworks/CMakeItSo/style/checker/rules"
	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
	"github.com/nebulaeworks/CMakeItSo/style/checker/words"
)

const (
	checkUsage = "style-checker check --file FILE --language C|CXX|H --tags FILE " +
		"--settings FILE [--words FILE]\n           [--clang-query PROGRAM --database DIR " +
		"--root DIR --dir DIR... --depfile FILE [--clang-arg ARGUMENT]...]"
	splitUsage = "style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]..."
	indexUsage = "style-checker index --tagger FILE [--words FILE]... " +
		"[--project-words FILE] --output FILE"
	usage = "usage: " + checkUsage + "\n       " + splitUsage + "\n       " + indexUsage
)

var kinds = map[string]split.Kind{
	"template-parameter": split.TemplateParameter,
	"c-type-alias":       split.CTypeAlias,
}

// values is a flag that can be given more than once.
type values []string

func (v *values) String() string { return strings.Join(*v, " ") }

func (v *values) Set(value string) error {
	*v = append(*v, value)
	return nil
}

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

// run does what arguments say, and returns the exit status: 0, or 2 if it couldn't.
func run(arguments []string, input io.Reader, output, complaints io.Writer) int {
	var err error
	switch {
	case len(arguments) > 0 && arguments[0] == "check":
		err = checkNames(arguments[1:], input, output)
	case len(arguments) > 0 && arguments[0] == "split":
		err = splitNames(arguments[1:], input, output)
	case len(arguments) > 0 && arguments[0] == "index":
		err = writeIndex(arguments[1:])
	default:
		fmt.Fprintln(complaints, usage)
		return 2
	}
	if err != nil {
		fmt.Fprintf(complaints, "style-checker: %v\n", err)
		return 2
	}
	return 0
}

// parse reads the flags of a subcommand, which takes nothing else.
func parse(flags *flag.FlagSet, arguments []string) error {
	flags.SetOutput(io.Discard)
	if err := flags.Parse(arguments); err != nil {
		return fmt.Errorf("%w\n%s", err, usage)
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("unknown argument %q\n%s", flags.Arg(0), usage)
	}
	return nil
}

// checkNames prints the findings about the names of one file.
func checkNames(arguments []string, input io.Reader, output io.Writer) error {
	flags := flag.NewFlagSet("check", flag.ContinueOnError)
	file := flags.String("file", "", "the file that is checked")
	language := flags.String("language", "", "its language")
	tagged := flags.String("tags", "", "what ctags lists for it")
	set := flags.String("settings", "", "how names of the language are written")
	index := flags.String("words", "", "the index of the words")
	var source compiled
	flags.StringVar(&source.tool, "clang-query", "", "clang-query")
	flags.StringVar(&source.database, "database", "", "the build directory")
	flags.StringVar(&source.root, "root", "", "the directory of the project")
	flags.StringVar(&source.depfile, "depfile", "", "the headers of the file")
	flags.Var(&source.directories, "dir", "a directory with code to check")
	flags.Var(&source.arguments, "clang-arg", "an option of clang-query")
	if err := parse(flags, arguments); err != nil {
		return err
	}
	if *file == "" || *tagged == "" || *set == "" {
		return fmt.Errorf("--file, --tags and --settings are needed\n%s", usage)
	}
	if source.tool != "" && (source.database == "" || source.root == "" || source.depfile == "") {
		return fmt.Errorf("--clang-query needs --database, --root and --depfile\n%s", usage)
	}
	languages := []rules.Language{rules.C, rules.CXX, rules.Header}
	if !slices.Contains(languages, rules.Language(*language)) {
		return fmt.Errorf("--language has to be C, CXX or H\n%s", usage)
	}

	settingsFile, err := os.Open(*set)
	if err != nil {
		return err
	}
	defer settingsFile.Close()
	settings, err := rules.ReadSettings(*set, settingsFile)
	if err != nil {
		return err
	}
	var known func(string) bool
	if *index != "" {
		opened, err := words.Open(*index)
		if err != nil {
			return err
		}
		known = opened.Has
	}
	if *tagged != "-" {
		tagFile, err := os.Open(*tagged)
		if err != nil {
			return err
		}
		defer tagFile.Close()
		input = tagFile
	}
	names, err := tags.Read(input)
	if err != nil {
		return err
	}

	// The names of each file: this one, and those that only clang-query can see into.
	files := map[string][]tags.Name{*file: names}
	if source.tool != "" {
		added, err := source.findNames(*file, names, rules.Language(*language) == rules.CXX)
		if err != nil {
			return err
		}
		for path, more := range added {
			files[path] = append(files[path], more...)
		}
	}

	printed := bufio.NewWriter(output)
	paths := make([]string, 0, len(files))
	for path := range files {
		paths = append(paths, path)
	}
	slices.Sort(paths)
	for _, path := range paths {
		for _, finding := range rules.Check(files[path], rules.Language(*language), settings, known) {
			fmt.Fprintf(printed, "%s:%d: warning: %s [%s]\n", path, finding.Line, finding.Text,
				finding.Rule)
		}
	}
	return printed.Flush()
}

// compiled is what clang-query needs to look at a source file.
type compiled struct {
	tool, database, root, depfile string
	directories, arguments        values
}

// isBelow reports whether path is in directory, at any depth.
func isBelow(path, directory string) bool {
	relative, err := filepath.Rel(directory, path)
	return err == nil && relative != ".." && !strings.HasPrefix(relative, "../")
}

// headers returns the files with code to check that the source includes.
func (c compiled) headers(file, directory string) ([]string, error) {
	depfile, err := os.ReadFile(c.depfile)
	if err != nil {
		return nil, err
	}
	var headers []string
	for _, path := range facts.Dependencies(string(depfile), directory) {
		isChecked := slices.ContainsFunc(c.directories, func(d string) bool { return isBelow(path, d) })
		if isChecked && path != file && !isBelow(path, c.database) {
			headers = append(headers, path)
		}
	}
	return headers, nil
}

// findNames returns what clang-query adds to the names of file, which ctags listed as
// listed, and of the headers that it includes. It only runs if one of them needs it.
func (c compiled) findNames(file string, listed []tags.Name, isCXX bool) (map[string][]tags.Name, error) {
	directory, err := os.Getwd()
	if err != nil {
		return nil, err
	}
	headers, err := c.headers(file, directory)
	if err != nil {
		return nil, err
	}
	code, err := os.ReadFile(file)
	if err != nil {
		return nil, err
	}
	isNeeded := isCXX && facts.HasUnlisted(code) || slices.ContainsFunc(listed, func(n tags.Name) bool {
		return n.Kind == "local" && facts.IsCounterName(n.Name)
	})
	for _, header := range headers {
		if isNeeded {
			break
		}
		// What the compiler couldn't find is in the list as it was written.
		code, err := os.ReadFile(header)
		if errors.Is(err, fs.ErrNotExist) {
			continue
		} else if err != nil {
			return nil, err
		}
		isNeeded = facts.HasCounterName(code) || isCXX && facts.HasUnlisted(code)
	}
	if !isNeeded {
		return nil, nil
	}

	arguments := append([]string{"-p", c.database}, c.arguments...)
	arguments = append(arguments, facts.Options(c.root, filepath.Join(c.database, "_deps"))...)
	printed, err := facts.Run(c.tool, append(arguments, file))
	if err != nil {
		return nil, err
	}
	read := map[string][]string{}
	found, err := facts.Read(bytes.NewReader(printed), directory, func(path string) ([]string, error) {
		if lines, isRead := read[path]; isRead {
			return lines, nil
		}
		// A #line can name a file that isn't there, which has no names to look at.
		code, err := os.ReadFile(path)
		if err != nil && !errors.Is(err, fs.ErrNotExist) {
			return nil, err
		}
		read[path] = strings.Split(string(code), "\n")
		return read[path], nil
	})
	if err != nil {
		return nil, err
	}

	// Some of these are in what ctags lists too. Their findings are the same, which the
	// report makes one of.
	names := facts.Names(found)
	for path := range names {
		if path != file && !slices.Contains(headers, path) {
			delete(names, path)
		}
	}
	return names, nil
}

// splitNames prints the words of each name of input.
func splitNames(arguments []string, input io.Reader, output io.Writer) error {
	var prefixes, suffixes, modules values
	flags := flag.NewFlagSet("split", flag.ContinueOnError)
	flags.Var(&prefixes, "prefix", "a prefix to remove")
	flags.Var(&suffixes, "suffix", "a suffix to remove")
	flags.Var(&modules, "module-prefix", "a module prefix to remove")
	if err := parse(flags, arguments); err != nil {
		return err
	}
	affixes := split.Affixes{Prefixes: prefixes, Suffixes: suffixes, Modules: modules}

	lines := bufio.NewScanner(input)
	printed := bufio.NewWriter(output)
	for number := 1; lines.Scan(); number++ {
		kind, name := split.Other, lines.Text()
		if before, after, found := strings.Cut(name, "\t"); found {
			known := false
			if kind, known = kinds[before]; !known {
				return fmt.Errorf("line %d: there is no kind %q", number, before)
			}
			name = after
		}
		fmt.Fprintln(printed, strings.Join(split.Words(name, kind, affixes), " "))
	}
	if err := lines.Err(); err != nil {
		return err
	}
	return printed.Flush()
}

// writeIndex merges the word files and writes the index of them.
func writeIndex(arguments []string) error {
	var own values
	flags := flag.NewFlagSet("index", flag.ContinueOnError)
	tagger := flags.String("tagger", "", "the word file of the tagger")
	flags.Var(&own, "words", "a file of CMakeItSo's words")
	project := flags.String("project-words", "", "the project's words")
	output := flags.String("output", "", "the index to write")
	if err := parse(flags, arguments); err != nil {
		return err
	}
	if *tagger == "" || *output == "" {
		return fmt.Errorf("--tagger and --output are needed\n%s", usage)
	}

	file, err := os.Open(*tagger)
	if err != nil {
		return err
	}
	defer file.Close()
	lexicon, err := words.ReadTagger(*tagger, file)
	if err != nil {
		return err
	}
	// CMakeItSo's words are one layer, and the project's the next.
	var ownEntries []words.Entry
	for _, path := range own {
		entries, err := readEntries(path)
		if err != nil {
			return err
		}
		ownEntries = append(ownEntries, entries...)
	}
	lexicon.Apply(ownEntries)
	if *project != "" {
		entries, err := readEntries(*project)
		if err != nil {
			return err
		}
		lexicon.Apply(entries)
	}

	index, err := os.Create(*output)
	if err != nil {
		return err
	}
	if err := lexicon.WriteIndex(index); err != nil {
		index.Close()
		return err
	}
	return index.Close()
}

func readEntries(path string) ([]words.Entry, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer file.Close()
	return words.ReadEntries(path, file)
}
