// Command style-checker checks how the names and comments of a project's code read. CMake
// builds it where a style rule needs it: see ../checker.cmake. It checks the names of one
// file of code, splits names into words, and prepares the index of the words that it looks
// them up in:
//
//	style-checker check --file FILE --language C|CXX|H --tags FILE --settings FILE [--words FILE]
//	style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]...
//	style-checker index --tagger FILE [--words FILE]... [--project-words FILE] --output FILE
//
// For check, --tags is what Universal Ctags lists for the file, as JSON, or - for standard
// input, --settings says how the project writes names of the language, and --words is the
// index. H is the language of a .h header that may be C or C++. Each finding is printed as
// <file>:<line>: warning: <text> [<rule>]. It has no level: the report gives it one.
// Without --words, the rules that look words up aren't checked.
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
	"flag"
	"fmt"
	"io"
	"os"
	"slices"
	"strings"

	"github.com/nebulaeworks/CMakeItSo/style/checker/rules"
	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
	"github.com/nebulaeworks/CMakeItSo/style/checker/tags"
	"github.com/nebulaeworks/CMakeItSo/style/checker/words"
)

const (
	checkUsage = "style-checker check --file FILE --language C|CXX|H --tags FILE " +
		"--settings FILE [--words FILE]"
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
func run(arguments []string, input io.Reader, output, errors io.Writer) int {
	var err error
	switch {
	case len(arguments) > 0 && arguments[0] == "check":
		err = checkNames(arguments[1:], input, output)
	case len(arguments) > 0 && arguments[0] == "split":
		err = splitNames(arguments[1:], input, output)
	case len(arguments) > 0 && arguments[0] == "index":
		err = writeIndex(arguments[1:])
	default:
		fmt.Fprintln(errors, usage)
		return 2
	}
	if err != nil {
		fmt.Fprintf(errors, "style-checker: %v\n", err)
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
	if err := parse(flags, arguments); err != nil {
		return err
	}
	if *file == "" || *tagged == "" || *set == "" {
		return fmt.Errorf("--file, --tags and --settings are needed\n%s", usage)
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

	printed := bufio.NewWriter(output)
	for _, finding := range rules.Check(names, rules.Language(*language), settings, known) {
		fmt.Fprintf(printed, "%s:%d: warning: %s [%s]\n", *file, finding.Line, finding.Text,
			finding.Rule)
	}
	return printed.Flush()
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
