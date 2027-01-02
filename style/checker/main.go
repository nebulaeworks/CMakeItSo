// Command style-checker checks how the names and comments of a project's code read. CMake
// builds it where a style rule needs it: see ../checker.cmake. So far it splits names into
// words, and prepares the index of the words that it will look them up in:
//
//	style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]...
//	style-checker index --tagger FILE [--words FILE]... [--project-words FILE] --output FILE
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
	"strings"

	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
	"github.com/nebulaeworks/CMakeItSo/style/checker/words"
)

const (
	splitUsage = "style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]..."
	indexUsage = "style-checker index --tagger FILE [--words FILE]... " +
		"[--project-words FILE] --output FILE"
	usage = "usage: " + splitUsage + "\n       " + indexUsage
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
