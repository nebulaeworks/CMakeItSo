package facts

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

// clang-query takes as long as compiling a file, so it only runs where the code has
// something that it is needed for.

// HasCounterName reports whether code has something that is named i, j or k, for which
// it matters whether it counts a loop.
func HasCounterName(code []byte) bool {
	for _, token := range tokens(code) {
		if IsCounterName(token) {
			return true
		}
	}
	return false
}

// HasUnlisted reports whether the C++ of code may have a name that ctags doesn't list:
// of a structured binding, the element of a range-for over a list in braces, a capture that
// declares a variable, a concept, or of a template parameter that isn't a plain typename or
// class. Too much is better than too little, as that only costs time.
func HasUnlisted(code []byte) bool {
	all := tokens(code)
	for n, token := range all {
		switch token {
		case "concept":
			return true
		case "auto":
			if isBinding(all[n+1:]) {
				return true
			}
		case "for":
			if isOverList(all[n+1:]) {
				return true
			}
		case "template":
			if hasUnlistedParameter(all[n+1:]) {
				return true
			}
		case "[":
			if (n == 0 || startsLambda(all[n-1])) && declaresInCapture(all[n+1:]) {
				return true
			}
		}
	}
	return false
}

// isBinding reports whether what comes after auto makes it a structured binding.
func isBinding(after []string) bool {
	for _, token := range after {
		switch token {
		case "&", "&&", "const", "volatile":
		default:
			return token == "["
		}
	}
	return false
}

// depth returns how much deeper token takes the code into brackets.
func depth(token string) int {
	switch token {
	case "(", "[", "{":
		return 1
	case ")", "]", "}":
		return -1
	}
	return 0
}

// isOverList reports whether what comes after for is a range-for over a list in braces.
func isOverList(after []string) bool {
	deep := 0
	for n, token := range after {
		deep += depth(token)
		if deep == 0 {
			return false
		}
		if deep == 1 && token == ":" {
			return n+1 < len(after) && after[n+1] == "{"
		}
	}
	return false
}

// hasUnlistedParameter reports whether what comes after template is a list of parameters
// with one that ctags may not list.
func hasUnlistedParameter(after []string) bool {
	if len(after) == 0 || after[0] != "<" {
		return false
	}
	angles, brackets := 0, 0
	for n, token := range after {
		brackets += depth(token)
		if brackets > 0 {
			continue
		}
		switch token {
		case "<":
			angles++
		case ">":
			angles--
		}
		if angles == 0 {
			return false
		}
		starts := angles == 1 && (token == "<" || token == ",") && n+1 < len(after)
		if !starts {
			continue
		}
		switch after[n+1] {
		case ">", "class":
		case "typename":
			// typename T::size_type N is a value.
			for _, later := range after[n+2:] {
				if later == "::" {
					return true
				}
				if later == "," || later == ">" || later == "=" {
					break
				}
			}
		default:
			return true
		}
	}
	return false
}

// startsLambda reports whether [ after before can start a lambda, rather than an index or
// the size of an array.
func startsLambda(before string) bool {
	switch before {
	case "return", "co_return", "co_yield":
		return true
	case ")", "]", "[":
		return false
	}
	first, _ := utf8.DecodeRuneInString(before)
	return !isNameRune(first)
}

// declaresInCapture reports whether what comes after the [ of a lambda declares a name: a
// variable in the capture, or template parameters after it.
func declaresInCapture(after []string) bool {
	deep := 1
	for n, token := range after {
		deep += depth(token)
		if deep == 0 {
			return n+1 < len(after) && after[n+1] == "<"
		}
		first, _ := utf8.DecodeRuneInString(token)
		if deep == 1 && isNameRune(first) && n+1 < len(after) {
			switch after[n+1] {
			case "=", "{", "(":
				return true
			}
		}
	}
	return false
}

// tokens returns the names, numbers and punctuation of C or C++ code, without its comments,
// strings and characters.
func tokens(code []byte) []string {
	var found []string
	text := string(code)
	for at := 0; at < len(text); {
		rest := text[at:]
		first, size := utf8.DecodeRuneInString(rest)
		switch {
		case unicode.IsSpace(first):
			at += size
		case strings.HasPrefix(rest, "//"):
			at += lengthTo(rest, "\n", 2)
		case strings.HasPrefix(rest, "/*"):
			at += lengthTo(rest, "*/", 2)
		case first == '"' || first == '\'':
			at += quotedLength(rest, byte(first))
		case isNameRune(first):
			end := size
			for end < len(rest) {
				next, width := utf8.DecodeRuneInString(rest[end:])
				// A ' separates the digits of a number.
				if !isNameRune(next) && !(next == '\'' && unicode.IsDigit(first)) {
					break
				}
				end += width
			}
			word := rest[:end]
			if end < len(rest) && rest[end] == '"' && strings.HasSuffix(word, "R") {
				at += end + rawLength(rest[end:])
				continue
			}
			found = append(found, word)
			at += end
		default:
			length := size
			for _, pair := range []string{"::", "&&", "->", "==", "!=", "<=", "||"} {
				if strings.HasPrefix(rest, pair) {
					length = len(pair)
				}
			}
			found = append(found, rest[:length])
			at += length
		}
	}
	return found
}

// lengthTo returns how many bytes of text there are up to the end of the first end after
// start, or all of it.
func lengthTo(text, end string, start int) int {
	if at := strings.Index(text[start:], end); at >= 0 {
		return start + at + len(end)
	}
	return len(text)
}

// quotedLength returns the length of the string or character that text starts with.
func quotedLength(text string, quote byte) int {
	for at := 1; at < len(text); at++ {
		switch text[at] {
		case '\\':
			at++
		case quote, '\n':
			return at + 1
		}
	}
	return len(text)
}

// rawLength returns the length of the raw string that text, from its quote on, starts with.
func rawLength(text string) int {
	delimiter, _, found := strings.Cut(text[1:], "(")
	if !found {
		return len(text)
	}
	return lengthTo(text, ")"+delimiter+`"`, 1)
}
