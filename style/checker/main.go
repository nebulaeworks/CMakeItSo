// Command style-checker checks how the names and comments of a project's code read. CMake
// builds it where a style rule needs it: see ../checker.cmake. So far it only splits names
// into words:
//
//	style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]...
//
// Each line of standard input is a name, which may be preceded by its kind,
// template-parameter or c-type-alias, and a tab. The words of each name are printed on a
// line of their own, separated by spaces.
package main

import (
	"bufio"
	"flag"
	"fmt"
	"io"
	"os"
	"strings"

	"github.com/nebulaeworks/CMakeItSo/style/checker/split"
)

const usage = "usage: style-checker split [--prefix P]... [--suffix S]... [--module-prefix M]..."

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
	if len(arguments) == 0 || arguments[0] != "split" {
		fmt.Fprintln(errors, usage)
		return 2
	}
	if err := splitNames(arguments[1:], input, output); err != nil {
		fmt.Fprintf(errors, "style-checker: %v\n", err)
		return 2
	}
	return 0
}

// splitNames prints the words of each name of input.
func splitNames(arguments []string, input io.Reader, output io.Writer) error {
	var prefixes, suffixes, modules values
	flags := flag.NewFlagSet("split", flag.ContinueOnError)
	flags.SetOutput(io.Discard)
	flags.Var(&prefixes, "prefix", "a prefix to remove")
	flags.Var(&suffixes, "suffix", "a suffix to remove")
	flags.Var(&modules, "module-prefix", "a module prefix to remove")
	if err := flags.Parse(arguments); err != nil {
		return fmt.Errorf("%w\n%s", err, usage)
	}
	if flags.NArg() > 0 {
		return fmt.Errorf("unknown argument %q\n%s", flags.Arg(0), usage)
	}
	affixes := split.Affixes{Prefixes: prefixes, Suffixes: suffixes, Modules: modules}

	lines := bufio.NewScanner(input)
	words := bufio.NewWriter(output)
	for number := 1; lines.Scan(); number++ {
		kind, name := split.Other, lines.Text()
		if before, after, found := strings.Cut(name, "\t"); found {
			known := false
			if kind, known = kinds[before]; !known {
				return fmt.Errorf("line %d: there is no kind %q", number, before)
			}
			name = after
		}
		fmt.Fprintln(words, strings.Join(split.Words(name, kind, affixes), " "))
	}
	if err := lines.Err(); err != nil {
		return err
	}
	return words.Flush()
}
