extends RefCounted
class_name DaiDaiMelody

## Melodic eating. Each bean that extends a chain (a same-color run or a
## mixed-color recipe in progress) plays the next note of a rising major
## pentatonic phrase, so the five beans that fire a combo always sing
## C D E G C'. A rainbow strums a full chord. Tones are synthesized once into
## AudioStreamWAV samples, which play through Web Audio on browsers as well.

const MIX_RATE := 16000
const NOTE_SECONDS := 0.4
const ATTACK_SECONDS := 0.006
const DECAY_SECONDS := 0.12
const RELEASE_SECONDS := 0.03
## C5 D5 E5 G5 C6: the fifth note resolves the phrase an octave up.
const PHRASE: Array[float] = [523.25, 587.33, 659.25, 783.99, 1046.5]
## C major pentatonic chord voicing (C5 E5 G5 C6 E6), strummed low to high.
const CHORD: Array[float] = [523.25, 659.25, 783.99, 1046.5, 1318.51]
const STRUM_SECONDS := 0.045


## How far the latest beans (oldest first, at most the last five) have come
## toward any five-bean trigger: five of a kind, rainbow, duet (A B A B A) or
## three-plus-two (A A A B B). Returns 0..5; 5 means this bean fires a combo.
## `same_color_run` is the player's same-color counter: five of a kind fires
## on it, not on the history (a lost life resets it but keeps the history), so
## a one-color tail longer than a three-plus-two start is capped by it.
static func chain_step(history: Array[int], same_color_run: int = DaiDaiRules.COMBO_THRESHOLD) -> int:
	var longest := 0
	var limit := mini(history.size(), DaiDaiRules.SEQUENCE_LENGTH)
	for length in range(1, limit + 1):
		var tail := history.slice(history.size() - length)
		if not fits_chain(tail):
			continue
		if length > 3 and length > same_color_run and tail.count(tail[0]) == length:
			continue
		longest = length
	return longest


## True when `tail` is the start of some five-bean trigger.
static func fits_chain(tail: Array[int]) -> bool:
	var n := tail.size()
	if n <= 1:
		return n == 1
	var same := true
	var distinct := {}
	for color_index in tail:
		same = same and color_index == tail[0]
		distinct[color_index] = true
	if same or distinct.size() == n:
		return true
	var duet := tail[0] != tail[1]
	for i in range(n):
		duet = duet and tail[i] == tail[i % 2]
	if duet:
		return true
	# Three plus two: A A A, then B (and B again).
	if n < 4 or tail[3] == tail[0]:
		return false
	for i in range(n):
		if tail[i] != (tail[0] if i < 3 else tail[3]):
			return false
	return true


## Phrase note for a chain step (1..5); steps past the phrase repeat its top.
static func note_for_step(step: int) -> float:
	return PHRASE[clampi(step, 1, PHRASE.size()) - 1]


## A soft mallet tone: sine with a quickly fading octave partial.
static func create_tone(frequency: float) -> AudioStreamWAV:
	var frames := int(MIX_RATE * NOTE_SECONDS)
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in range(frames):
		var t := float(i) / MIX_RATE
		var envelope := minf(1.0, t / ATTACK_SECONDS) * exp(-t / DECAY_SECONDS)
		envelope *= minf(1.0, (NOTE_SECONDS - t) / RELEASE_SECONDS)
		var phase := TAU * frequency * t
		var sample := (
			sin(phase)
			+ 0.3 * sin(2.0 * phase) * exp(-t / 0.05)
			+ 0.06 * sin(3.0 * phase)
		)
		data.encode_s16(i * 2, int(clampf(sample * envelope * 0.5, -1.0, 1.0) * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = MIX_RATE
	stream.stereo = false
	stream.data = data
	return stream
