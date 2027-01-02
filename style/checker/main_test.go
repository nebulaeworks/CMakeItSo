package main

import (
	"strings"
	"testing"
)

func TestRun(t *testing.T) {
	tests := []struct {
		about     string
		arguments []string
		input     string
		status    int
		output    string
		errors    string // a part of what is printed
	}{
		{
			about:     "a line for each name",
			arguments: []string{"split"},
			input:     "HTTPServer\n42\nuserIDs\n",
			output:    "http server\n\nuser ids\n",
		},
		{
			about:     "kinds",
			arguments: []string{"split"},
			input:     "template-parameter\tElement_T\nc-type-alias\tframe_t\nframe_t\n",
			output:    "element\nframe\nframe t\n",
		},
		{
			about: "affixes and module prefixes",
			arguments: []string{"split", "--prefix", "m_", "--suffix", "_M", "--module-prefix", "hal",
				"--module-prefix", "mad"},
			input:  "m_madClock\nHAL_SIZE_M\n",
			output: "clock\nsize\n",
		},
		{about: "no subcommand", status: 2, errors: "usage:"},
		{about: "an unknown subcommand", arguments: []string{"join"}, status: 2, errors: "usage:"},
		{
			about:     "an unknown flag",
			arguments: []string{"split", "--infix", "x"},
			status:    2,
			errors:    "-infix",
		},
		{
			about:     "a name as an argument",
			arguments: []string{"split", "HTTPServer"},
			status:    2,
			errors:    `unknown argument "HTTPServer"`,
		},
		{
			about:     "an unknown kind",
			arguments: []string{"split"},
			input:     "frame\nenum\tframe\n",
			status:    2,
			errors:    `line 2: there is no kind "enum"`,
		},
	}
	for _, test := range tests {
		var output, errors strings.Builder
		status := run(test.arguments, strings.NewReader(test.input), &output, &errors)
		if status != test.status {
			t.Errorf("%s: status %d, want %d: %s", test.about, status, test.status, errors.String())
		}
		if test.status == 0 && output.String() != test.output {
			t.Errorf("%s: printed %q, want %q", test.about, output.String(), test.output)
		}
		if !strings.Contains(errors.String(), test.errors) {
			t.Errorf("%s: errors %q, want %q in them", test.about, errors.String(), test.errors)
		}
	}
}
