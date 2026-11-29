# Molterra for iPhone: interface standard

`Molterra/DesignSystem.swift` owns the shared typography and materials.
Use its named styles and components before adding screen-specific treatments.

## Typography

- Bundled Inter: page titles, meeting headlines, quotations, labels, controls, names, and paragraphs.
- SF Symbols retain their native glyphs and sizing; monograms use Inter.
- `display` and `title` establish the page hierarchy; `quote` is the smaller reading accent.
- `section` is a restrained semibold heading. It should not compete with the page title.
- `reading` and `ReadingText` provide the main paragraph style and five-point additional leading.
- `row`, `body`, `metadata`, and `caption` separate controls, supporting text, and source details.
- Let titles wrap naturally. Avoid hard-coded line breaks and letter spacing in body text.
- Use tabular digits for durations and timestamps, with normal letterforms for labels.
- Inter styles scale relative to native Dynamic Type text styles. The decorative wordmark has a bounded scale;
  recording controls stack vertically at accessibility sizes.

## Layout

Primary pages have 24-point horizontal gutters. Surfaces use 20-point inner
padding and a shared 16-point corner radius. The recording panel can be broader
and more prominent. Lists group related rows instead of putting every name in
its own floating card. Dividers align with row text and render at one physical
pixel. Whitespace separates paragraphs; a rule is reserved for an actual section
or row boundary. Primary action buttons have a 56-point minimum height and grow
with their text. Compact controls and secondary actions use 44-point minimum tap targets.

## Copy and identity

Always write the product name as **Molterra**, including the wordmark. Use sentence
case for interface labels and initial capitals for entity types such as Company
and Person. Use complete, punctuated sentences for explanatory copy, and refer
to buttons by their exact displayed labels. Preserve user-entered names, source
quotations, and transcript wording.

Use direct labels: Meetings, Recent notes, Transcript, Insight notifications.
Avoid repeated slogans, all-caps section headings, unnecessary status badges,
and promises that every detail will be captured. Dates, company names, and
source labels are useful information, not decoration. Company logos belong to
the actual company; conferencing tools and people have distinct treatments.

Company marks retain their layout while loading. Reuse decoded logo thumbnails
and coalesce downloads; refreshes keep a mark only when its company evidence
is unchanged. Provider internals do not appear in ordinary status/error copy.
The recording waveform draws measured microphone history at 30 Hz, with short
interpolation and no invented activity in silence. Pause, backgrounding, Reduce
Motion and leaving the recorder stop its animation task.

## Visual review

Inspect actual simulator captures of Today, Meetings, notes, Memory, recording,
source details, sign-in, and account views. Include long personal/company names,
long meeting titles, email-code entry, and the largest accessibility text size.
A passing navigation test does not prove visual quality; inspect the captures
for clipped words, awkward wrapping, weak contrast, misaligned dividers, and
controls hidden by the keyboard or safe area. DEBUG fixtures are review data,
not evidence of production transcription accuracy.
