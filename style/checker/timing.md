# The time of the style checker for one file

The checker for the naming rules is to be a Go program that runs once for each source file,
after `ctags` and, where needed, `clang-query`. These figures were taken before it was
written, to choose how it stores its words.

## Results

- **Index format:** one file, sorted in byte order, read whole into memory and searched by
  halving. Each line is a word, then the lemma and tag of each reading, all separated by
  tabs. Tags can contain `:`, so `:` can't separate them.
- **A run under 50 ms: yes**, as an estimate. Loading the index and looking up 500 words
  takes 4.0 ms and reading the `ctags` output 2.7 ms, which leaves over 40 ms for reading
  comments and applying the rules.
- **20,000 names under 1 second: yes.** Loading, splitting them into 50,249 words and looking
  those up takes 42 ms.
- A map built from the whole word file at each run can't stay under 50 ms: it takes 55 ms
  before any rule.

**The whole check of one file is much slower than the checker.** `clang-query` takes 1.3 s
and `clang-tidy` 1.2 s, so about 2.4 s for a file that needs both. Nearly all of it is
parsing, done twice: a parse alone takes 1.1 s with the sample's fifteen standard headers,
and 0.19 s with only `<string>` and `<vector>`. The word index makes no difference to this.

## Figures

Each is the median of five runs, in wall time and CPU time, including starting the program.

| Step | Wall | CPU |
| --- | --- | --- |
| `ctags` on the file | 8.3 ms | 8.1 ms |
| `clang-query`, the three matchers | 1.29 s | 1.28 s |
| `clang-tidy`, `readability-identifier-naming` | 1.15 s | 1.15 s |
| `clang++ -fsyntax-only`, for comparison | 1.12 s | 1.11 s |
| The same with two headers and no code | 194 ms | 186 ms |
| Reading the `ctags` output in Go | 2.7 ms | 2.7 ms |
| Preparing the sorted and split indexes, done once | 255 ms | 318 ms |

| Index format | 500 words | 20,000 names | Size |
| --- | --- | --- | --- |
| Map built from the word file at each run | 55 ms | 66 ms | 9.1 MB, the file itself |
| **Sorted file, read and searched** | **4.0 ms** | **42 ms** | **8.7 MB** |
| Sorted file, mapped into memory and searched | 3.5 ms | 44 ms | 8.7 MB |
| Split by the first two letters | 5.0 ms | 39 ms | 1,840 files, 15 MB on disk |

Reading the sorted file was chosen over the other two fast formats. Mapping it saves too
little to be worth a call that depends on the system, and splitting it gains nothing that
matters for many more files. Turning the garbage collector off doesn't rescue the map
(53 ms).

## Conditions

- AMD Ryzen 7 7840HS, 16 threads, Linux 7.3, files in memory (tmpfs).
- On battery, in the `low-power` platform profile. On mains power it is likely to be faster.
- After a minute idle, this machine is 2.5 to 3 times slower for the first few seconds, so
  the script does some work before it measures.
- Clang 23.1.7, Universal Ctags 6.2.1, Go 1.27.5.

Not measured: the rules, reading comments, a cold disk cache, and many runs side by side.

## Running it again

Save the four files below in an empty directory outside the repository and run `sh run.sh`
there. It needs `curl`, Go, Clang with `clang-query` and `clang-tidy`, and Universal Ctags.
It downloads the word file, which is LGPL-2.1 and not part of this repository.

### run.sh

```sh
#!/bin/sh
# Run in a directory outside the repository that holds this file, gen.go,
# index.go and median.go.
set -eu

commit=4255da53c1d3
curl -sSfL -o english-tagger.txt \
    "https://raw.githubusercontent.com/languagetool-org/english-pos-dict/$commit/tagger-dict/english-tagger.txt"
echo "4eca8c5e22ba9d9c2074adcd95f2ac4a81b44f0bbbeab8b75593910425ce4540  english-tagger.txt" |
    sha256sum -c -

for program in gen index median; do
    CGO_ENABLED=0 go build -trimpath -o "$program" "$program.go"
done
./gen english-tagger.txt .
mkdir -p idx
./index prepare english-tagger.txt idx
printf '#include <string>\n#include <vector>\n' > few.cpp

ctags_flags='--output-format=json --fields=+aSt --kinds-C=+pl --kinds-C++=+pl'
tidy_config='{Checks: "-*,readability-identifier-naming", CheckOptions: {
    readability-identifier-naming.ClassCase: lower_case,
    readability-identifier-naming.FunctionCase: lower_case,
    readability-identifier-naming.VariableCase: lower_case}}'
ctags --options=NONE $ctags_flags -o - sample.cpp > tags.json
clang-query --extra-arg=-w -p . -f query.txt sample.cpp | grep 'matches\.$'

# A machine that saves power is slow for the first seconds of work.
for run in 1 2 3 4 5 6 7 8; do clang++ -std=c++20 -fsyntax-only -w sample.cpp; done

./median ctags ctags --options=NONE $ctags_flags -o - sample.cpp
./median clang-query clang-query --extra-arg=-w -p . -f query.txt sample.cpp
./median clang-tidy clang-tidy --quiet --extra-arg=-w --config="$tidy_config" -p . sample.cpp
./median "parse only" clang++ -std=c++20 -fsyntax-only -w sample.cpp
./median "parse, two headers" clang++ -std=c++20 -fsyntax-only -w few.cpp

for format in map:english-tagger.txt sorted:idx/sorted.txt mmap:idx/sorted.txt split:idx/split; do
    name=${format%%:*} path=${format#*:}
    ./median "$name, 500 words" ./index words "$name" "$path" words500.txt
    ./median "$name, 20000 names" ./index names "$name" "$path" names.txt
done
GOGC=off ./median "map, no GC, 500 words" ./index words map english-tagger.txt words500.txt
./median "read ctags output" ./index tags tags.json
./median "prepare indexes" ./index prepare english-tagger.txt idx
du -k idx/sorted.txt
du -sk idx/split
ls idx/split | wc -l
```

### gen.go

```go
// gen writes the inputs for the timing: a C++ file, its compile database, the
// clang-query script, 20,000 names and 500 words.
//
// Usage: gen WORDFILE OUTDIR
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"strings"
)

const headers = `#include <algorithm>
#include <array>
#include <chrono>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <numeric>
#include <optional>
#include <set>
#include <sstream>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>
`

// One block of code; @ is replaced with the block's number.
const block = `
struct shape_base_@ {
    virtual ~shape_base_@() = default;
    virtual int get_area() const { return 0; }
    virtual void set_label(std::string label) { label_ = std::move(label); }
    std::string label_;
};

struct square_@ : shape_base_@ {
    int get_area() const override { return side_length_ * side_length_; }
    void set_label(std::string label) { label_ = label + "!"; }
    int side_length_ = @;
};

template <typename value_T>
value_T sum_values_@(const std::vector<value_T>& values) {
    value_T total{};
    for (std::size_t i = 0; i < values.size(); ++i) {
        total += values[i];
    }
    return total;
}

inline void count_areas_@(std::map<std::string, int>& area_counts) {
    auto shapes = std::vector<std::unique_ptr<shape_base_@>>{};
    shapes.push_back(std::make_unique<square_@>());
    for (auto it = shapes.begin(); it != shapes.end(); ++it) {
        const auto area = (*it)->get_area();
        area_counts["square"] += area;
    }
    auto numbers = std::vector<int>(16);
    std::iota(numbers.begin(), numbers.end(), @);
    std::sort(numbers.begin(), numbers.end(), std::greater<>{});
    const auto total = sum_values_@(numbers);
    std::cout << total << '\n';
}
`

const query = `set output diag
match varDecl(isExpansionInMainFile(), anyOf(hasType(autoType()), hasType(references(autoType())), hasType(pointsTo(autoType()))))
match forStmt(isExpansionInMainFile(), hasLoopInit(declStmt(forEach(varDecl().bind("counter")))))
match cxxMethodDecl(isExpansionInMainFile(), isOverride())
`

func check(err error) {
	if err != nil {
		panic(err)
	}
}

func write(dir, name, text string) {
	check(os.WriteFile(filepath.Join(dir, name), []byte(text), 0o644))
}

// plainWords returns the distinct words of small letters only, in file order.
func plainWords(path string) []string {
	file, err := os.Open(path)
	check(err)
	defer file.Close()
	var words []string
	seen := map[string]bool{}
	lines := bufio.NewScanner(file)
	for lines.Scan() {
		word, _, _ := strings.Cut(lines.Text(), "\t")
		plain := len(word) >= 2 && len(word) <= 12 &&
			strings.Trim(word, "abcdefghijklmnopqrstuvwxyz") == ""
		if plain && !seen[word] {
			seen[word] = true
			words = append(words, word)
		}
	}
	check(lines.Err())
	return words
}

func name(random *rand.Rand, vocabulary []string) string {
	parts := make([]string, 1+random.IntN(4))
	for i := range parts {
		parts[i] = vocabulary[random.IntN(len(vocabulary))]
	}
	capital := func(word string) string { return strings.ToUpper(word[:1]) + word[1:] }
	switch random.IntN(4) {
	case 0:
		return strings.Join(parts, "_")
	case 1:
		for i := 1; i < len(parts); i++ {
			parts[i] = capital(parts[i])
		}
		return strings.Join(parts, "")
	case 2:
		for i := range parts {
			parts[i] = capital(parts[i])
		}
		return strings.Join(parts, "")
	}
	return strings.ToUpper(strings.Join(parts, "_"))
}

func main() {
	wordFile, out := os.Args[1], os.Args[2]
	random := rand.New(rand.NewPCG(1, 2))

	var code strings.Builder
	code.WriteString(headers)
	for number := 1; strings.Count(code.String(), "\n") < 1000; number++ {
		code.WriteString(strings.ReplaceAll(block, "@", fmt.Sprint(number)))
	}
	write(out, "sample.cpp", code.String())
	write(out, "query.txt", query)

	directory, err := filepath.Abs(out)
	check(err)
	database, err := json.Marshal([]map[string]string{{
		"directory": directory,
		"file":      "sample.cpp",
		"command":   "clang++ -std=c++20 -c sample.cpp",
	}})
	check(err)
	write(out, "compile_commands.json", string(database))

	words := plainWords(wordFile)
	random.Shuffle(len(words), func(i, j int) { words[i], words[j] = words[j], words[i] })
	write(out, "words500.txt", strings.Join(words[:500], "\n")+"\n")

	var names strings.Builder
	for range 20000 {
		names.WriteString(name(random, words[:3000]) + "\n")
	}
	write(out, "names.txt", names.String())
}
```

### index.go

```go
// index prepares and reads the word indexes being compared.
//
// Usage:
//
//	index prepare WORDFILE OUTDIR
//	index words   FORMAT INDEX WORDS
//	index names   FORMAT INDEX NAMES
//	index tags    TAGS
//
// FORMAT is map (INDEX is the word file itself), sorted, mmap (INDEX is the
// sorted file) or split (INDEX is the directory of shards).
package main

import (
	"bufio"
	"bytes"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"syscall"
	"unicode"
)

func check(err error) {
	if err != nil {
		panic(err)
	}
}

// readMap builds a map of word to readings from the whole word file.
func readMap(path string) map[string][]string {
	data, err := os.ReadFile(path)
	check(err)
	words := make(map[string][]string, 340000)
	for line := range strings.Lines(string(data)) {
		word, rest, _ := strings.Cut(strings.TrimSuffix(line, "\n"), "\t")
		words[word] = append(words[word], rest)
	}
	return words
}

// merged returns one line for each word, in byte order: the word, then the
// lemma and tag of each reading, all separated by tabs, with the plain-verb
// tags (VB, VBP) renamed.
func merged(path string) []string {
	words := readMap(path)
	keys := make([]string, 0, len(words))
	for word := range words {
		keys = append(keys, word)
	}
	slices.Sort(keys)
	lines := make([]string, len(keys))
	for i, word := range keys {
		readings := make([]string, len(words[word]))
		for j, rest := range words[word] {
			lemma, tag, _ := strings.Cut(rest, "\t")
			if tag == "VB" || tag == "VBP" {
				tag = "X" + tag
			}
			readings[j] = lemma + "\t" + tag
		}
		lines[i] = word + "\t" + strings.Join(readings, "\t") + "\n"
	}
	return lines
}

func shardName(word string) string {
	return hex.EncodeToString([]byte(word[:min(2, len(word))]))
}

func prepare(wordFile, out string) {
	lines := merged(wordFile)
	check(os.WriteFile(filepath.Join(out, "sorted.txt"), []byte(strings.Join(lines, "")), 0o644))
	split := filepath.Join(out, "split")
	check(os.MkdirAll(split, 0o755))
	shards := map[string]*strings.Builder{}
	for _, line := range lines {
		word, _, _ := strings.Cut(line, "\t")
		name := shardName(word)
		if shards[name] == nil {
			shards[name] = &strings.Builder{}
		}
		shards[name].WriteString(line)
	}
	for name, shard := range shards {
		check(os.WriteFile(filepath.Join(split, name), []byte(shard.String()), 0o644))
	}
}

// search looks a word up in sorted lines that start "word<TAB>", by halving.
func search(data []byte, word []byte) bool {
	low, high := 0, len(data) // both are always the start of a line
	for low < high {
		middle := (low + high) / 2
		start := bytes.LastIndexByte(data[low:middle], '\n') + 1 + low
		end := start + bytes.IndexByte(data[start:], '\n') + 1
		tab := bytes.IndexByte(data[start:end], '\t')
		switch order := bytes.Compare(word, data[start:start+tab]); {
		case order == 0:
			return true
		case order < 0:
			high = start
		default:
			low = end
		}
	}
	return false
}

// open returns a function that says whether the index has a word.
func open(format, index string) func(string) bool {
	switch format {
	case "map":
		words := readMap(index)
		return func(word string) bool { return words[word] != nil }
	case "sorted":
		data, err := os.ReadFile(index)
		check(err)
		return func(word string) bool { return search(data, []byte(word)) }
	case "mmap":
		file, err := os.Open(index)
		check(err)
		info, err := file.Stat()
		check(err)
		data, err := syscall.Mmap(int(file.Fd()), 0, int(info.Size()), syscall.PROT_READ, syscall.MAP_PRIVATE)
		check(err)
		return func(word string) bool { return search(data, []byte(word)) }
	case "split":
		shards := map[string][]byte{}
		return func(word string) bool {
			name := shardName(word)
			data, loaded := shards[name]
			if !loaded {
				data, _ = os.ReadFile(filepath.Join(index, name)) // none: no such word
				shards[name] = data
			}
			return search(data, []byte(word))
		}
	}
	panic("unknown format " + format)
}

// splitName cuts a name into its words, in small letters.
func splitName(name string) []string {
	var parts []string
	for _, piece := range strings.Split(name, "_") {
		letters := []rune(piece)
		start := 0
		for i := 1; i < len(letters); i++ {
			after := unicode.IsUpper(letters[i]) && !unicode.IsUpper(letters[i-1])
			acronymEnd := unicode.IsUpper(letters[i]) && unicode.IsUpper(letters[i-1]) &&
				i+1 < len(letters) && unicode.IsLower(letters[i+1])
			if after || acronymEnd {
				parts = append(parts, strings.ToLower(string(letters[start:i])))
				start = i
			}
		}
		if start < len(letters) {
			parts = append(parts, strings.ToLower(string(letters[start:])))
		}
	}
	return parts
}

func forLines(path string, each func(string)) {
	file, err := os.Open(path)
	check(err)
	defer file.Close()
	lines := bufio.NewScanner(file)
	for lines.Scan() {
		each(lines.Text())
	}
	check(lines.Err())
}

func main() {
	switch os.Args[1] {
	case "prepare":
		prepare(os.Args[2], os.Args[3])
	case "tags":
		count := 0
		forLines(os.Args[2], func(line string) {
			var tag struct{ Name, Kind, Typeref, Signature, Access, Scope string }
			check(json.Unmarshal([]byte(line), &tag))
			count++
		})
		fmt.Println("tags", count)
	case "words", "names":
		has := open(os.Args[2], os.Args[3])
		found, missing := 0, 0
		forLines(os.Args[4], func(line string) {
			words := []string{line}
			if os.Args[1] == "names" {
				words = splitName(line)
			}
			for _, word := range words {
				if has(word) || has(strings.TrimRight(word, "0123456789")) {
					found++
				} else {
					missing++
				}
			}
		})
		fmt.Println("found", found, "missing", missing)
	default:
		panic("unknown command " + os.Args[1])
	}
}
```

### median.go

```go
// median runs a command five times and prints the median wall time and the
// median CPU time (user and system), in milliseconds.
//
// Usage: median LABEL COMMAND [ARGUMENT...]
package main

import (
	"fmt"
	"os"
	"os/exec"
	"slices"
	"time"
)

func main() {
	var wall, cpu []float64
	for range 5 {
		command := exec.Command(os.Args[2], os.Args[3:]...)
		command.Stderr = os.Stderr
		start := time.Now()
		if err := command.Run(); err != nil { // output is discarded
			fmt.Fprintln(os.Stderr, os.Args[1], err)
			os.Exit(1)
		}
		wall = append(wall, float64(time.Since(start).Microseconds())/1000)
		state := command.ProcessState
		cpu = append(cpu, float64((state.UserTime()+state.SystemTime()).Microseconds())/1000)
	}
	slices.Sort(wall)
	slices.Sort(cpu)
	fmt.Printf("%-22s wall %8.1f ms   cpu %8.1f ms\n", os.Args[1], wall[2], cpu[2])
}
```
