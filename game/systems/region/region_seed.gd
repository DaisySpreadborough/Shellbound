class_name RegionSeed
extends RefCounted
## Seeds players can read out and share. A fresh seed is a six-letter code such as
## "KT4-MZ8" (no 0/O or 1/I to mix up), but any text works: "daisy" is a seed too.
## The same text always builds the same map, on every machine.

const ALPHABET := "ABCDEFGHJKMNPQRSTVWXYZ23456789"


## A new random code, formatted "ABC-DEF".
static func random_code() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var out := ""
	for i in 6:
		out += ALPHABET[rng.randi_range(0, ALPHABET.length() - 1)]
	return format(out)


## Tidy typed text: upper case, spaces and dashes dropped, then "ABC-DEF" if it's a code.
static func format(text: String) -> String:
	var t := text.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if t.length() == 6:
		return t.substr(0, 3) + "-" + t.substr(3)
	return t


## The number the generator runs on: 32-bit FNV-1a over the tidied text, so it doesn't
## depend on the engine's own string hash.
static func to_int(text: String) -> int:
	var t := format(text).replace("-", "")
	var h := 0x811c9dc5
	for b in t.to_utf8_buffer():
		h = ((h ^ b) * 0x01000193) & 0xffffffff
	return h


static func is_valid(text: String) -> bool:
	return not format(text).replace("-", "").is_empty()
