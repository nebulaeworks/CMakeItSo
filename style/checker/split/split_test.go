package split

import (
	"strings"
	"testing"
)

func TestWords(t *testing.T) {
	member := Affixes{Prefixes: []string{"m", "m_"}, Suffixes: []string{"_"}}
	macro := Affixes{Suffixes: []string{"_M"}}
	modules := Affixes{Modules: []string{"mad", "HAL_", "MadNet"}}
	letters := Affixes{Prefixes: []string{"k"}, Suffixes: []string{"t"}}
	tests := []struct {
		name    string
		kind    Kind
		affixes Affixes
		words   string // separated by spaces
	}{
		// 1. Remove configured affixes,
		{name: "m_frame_count_", affixes: member, words: "frame count"},
		{name: "BUFFER_SIZE_M", affixes: macro, words: "buffer size"},
		{name: "frame_count", affixes: member, words: "frame count"},
		{name: "_M", affixes: macro, words: "m"},
		// only where a word ends or starts,
		{name: "kMaxSize", affixes: letters, words: "max size"},
		{name: "k2Size", affixes: letters, words: "size"},
		{name: "key", affixes: letters, words: "key"},
		{name: "count", affixes: letters, words: "count"},
		{name: "framePtr", affixes: Affixes{Suffixes: []string{"Ptr"}}, words: "frame"},
		// module prefixes,
		{name: "mad_clock_init", affixes: modules, words: "clock init"},
		{name: "MadClock", affixes: modules, words: "clock"},
		{name: "HAL_INIT", affixes: modules, words: "init"},
		{name: "HALInit", affixes: modules, words: "init"},
		{name: "madNetOpen", affixes: modules, words: "open"},
		{name: "madden", affixes: modules, words: "madden"},
		{name: "set_mad_clock", affixes: modules, words: "set mad clock"},
		{name: "mad", affixes: modules, words: "mad"},
		// the _T and _V of template parameters,
		{name: "Element_T", kind: TemplateParameter, words: "element"},
		{name: "buffer_size_V", kind: TemplateParameter, words: "buffer size"},
		{name: "Element_T", words: "element t"},
		// and _t at the end of a C type alias.
		{name: "frame_count_t", kind: CTypeAlias, words: "frame count"},
		{name: "frame_count_t", words: "frame count t"},

		// 2. Cut out IPv4, IPv6, 2d and 3d as words.
		{name: "IPv4Address", words: "ipv4 address"},
		{name: "parseIPv6", words: "parse ipv6"},
		{name: "IPV4_ADDRESS", words: "ipv4 address"},
		{name: "ipv4Address", words: "ipv4 address"},
		{name: "IPv4Addresses", words: "ipv4 addresses"},
		{name: "localIPv4s", words: "local ipv4s"},
		{name: "vector2d", words: "vector 2d"},
		{name: "Vector3DList", words: "vector 3d list"},
		{name: "draw3dModel", words: "draw 3d model"},
		{name: "u32Data", words: "u32 data"},
		{name: "x32DMA", words: "x32 dma"},
		{name: "a2dpSink", words: "a2dp sink"},
		{name: "zipv4", words: "zipv4"},
		// So are I2C and I2S, which the split at capitals would break up.
		{name: "I2CBus", words: "i2c bus"},
		{name: "HALI2SPort", words: "hal i2s port"},
		{name: "i2cBus", words: "i2c bus"},

		// 3. Split at _,
		{name: "frame_count", words: "frame count"},
		{name: "__frame__count__", words: "frame count"},
		// between a small letter or digit and a capital,
		{name: "frameCount", words: "frame count"},
		{name: "FrameCount", words: "frame count"},
		{name: "u16Value", words: "u16 value"},
		// and between an acronym and the word after it.
		{name: "HTTPServer", words: "http server"},
		{name: "parseURL", words: "parse url"},
		{name: "isASet", words: "is a set"},
		// A plural acronym stays whole.
		{name: "userIDs", words: "user ids"},
		{name: "userIDsByName", words: "user ids by name"},
		{name: "URLsSeen", words: "urls seen"},

		// 4. Keep digits with their letters.
		{name: "u16", words: "u16"},
		{name: "utf8_text", words: "utf8 text"},
		{name: "SHA256Hash", words: "sha256 hash"},
		{name: "channel2", words: "channel2"},

		// 5. A number on its own is skipped.
		{name: "version_2_name", words: "version name"},
		{name: "x86_64", words: "x86"},
		{name: "_1", words: ""},
		{name: "", words: ""},
	}
	for _, test := range tests {
		words := strings.Join(Words(test.name, test.kind, test.affixes), " ")
		if words != test.words {
			t.Errorf("Words(%q, %d) = %q, want %q", test.name, test.kind, words, test.words)
		}
	}
}

// Step 4: the whole word is looked up, and only then without its trailing number.
func TestFind(t *testing.T) {
	known := map[string]bool{"u16": true, "u": true, "channel": true}
	tests := []struct {
		word, found string
		ok          bool
	}{
		{word: "u16", found: "u16", ok: true},
		{word: "channel2", found: "channel", ok: true},
		{word: "widget2"},
		{word: "64"},
	}
	for _, test := range tests {
		found, ok := Find(test.word, func(word string) bool { return known[word] })
		if found != test.found || ok != test.ok {
			t.Errorf("Find(%q) = %q, %t, want %q, %t", test.word, found, ok, test.found, test.ok)
		}
	}
}
