# The accessibility contract

This is what Pod is for. A notch overlay is a small, transient, hover-driven
surface floating above every other window — which is to say it is the shape of
UI most likely to be unusable for anyone not driving it with a mouse and a
clear look at the screen. Pod exists to be the same idea built the other way
round.

The list below is a contract, not a wish list. Where a line can be asserted in
code it is, and the test is named; where it cannot, the manual check is written
out so it can actually be repeated.

---

## 1. The island is reachable from the keyboard

A borderless `NSPanel` returns `false` from `canBecomeKey` by default. That one
default is the root of most of the problem: with no key window there is no
first responder, so there is no focus ring, nothing for Tab to land on, and
nothing for VoiceOver to navigate into. The overlay becomes decoration that
only a pointer can touch.

- `IslandPanel` overrides `canBecomeKey` to `true`, and leaves `canBecomeMain`
  `false` — Pod is an agent and should never become the active app.
- `.nonactivatingPanel` means taking key focus does not drag the user out of
  whatever they were working in.
- The panel never takes the keyboard while the screen is locked, even when the
  island is allowed on the lock screen: the password field keeps it.
  *Test: "The island never takes the keyboard on the lock screen".*
- `GlobalHotKey` registers Control-Option-Space through Carbon, which needs no
  accessibility permission. An event tap would need one, and gating the
  keyboard path behind a permission dialog is backwards. The volume and
  brightness keys do use one (`LevelKeyTap`), but only to spare the user a second
  display of the same level: refused, the keys work as they always have.
- Every control carries an explicit `.focusable()`, so Tab reaches it whether
  or not Full Keyboard Access is switched on.
- Escape dismisses, through both `cancelOperation` on the panel and the root
  view, matching every other transient macOS surface.

## 2. A screen reader gets sentences, not fragments

- Collapsed is one button with a summary label, so VoiceOver reads a sentence
  about the machine's state rather than stepping through three unlabelled
  glyphs — and pressing it expands the island, from VoiceOver or the pointer
  alike.
- Expanded is a container (`children: .contain`), because now there are
  controls, and each needs its own label and focus stop.
- The spoken strings are built on the models — `NowPlaying.accessibilityDescription`,
  `BatteryStatus.accessibilityDescription` — not concatenated in the view, so
  what a VoiceOver user hears is covered by tests.
  *Tests: "Now playing descriptions", "Battery status".*
- The panel is named, and carries the floating subrole it actually has.

## 3. Announcements do not talk over the user

A HUD updates constantly: progress ticks, volume nudges, battery percentages.
Posting each one turns VoiceOver into a stream that speaks over whatever the
user is actually doing.

- `AnnouncementCoalescer` drops repeats inside a short window, and drops low
  priority chatter inside a quiet period.
- High priority is never withheld, repeat or not.
- Reopening the island resets the history, because the user has moved on.
  *Tests: "Screen reader announcement coalescing".*
- A low battery is an event when it happens, not with every reading after.
  The island comes out, with a high-priority announcement, when the battery
  becomes low (20 percent) and once more at 10 and at 5 percent — not for
  every percent it loses. Connecting the charger, or the level climbing back
  past 23 percent, re-arms it for the next discharge.
  *Tests: "Successive low readings warn once, not on every percent lost",
  "Each deeper step warns once", "Charging re-arms it, so a later discharge
  warns again", "A reading wavering just above the threshold does not warn
  again".*

## 4. The island is never taken away on a timer the user is losing

The most common defect in this class of app. Four seconds is ample if you
glanced at it; it is nothing if a screen reader is still on the second line, or
if reaching the trackpad takes you a moment.

- `DismissPolicy` derives the timeout instead of hardcoding it.
- While the panel holds keyboard focus, there is no timeout at all — dismissing
  it would drop the user's place in the focus order with no warning.
- A deliberate keyboard summon never expires.
- Assistive use multiplies the timeout; a preference change reschedules the
  timeout already in flight, so switching VoiceOver on while the island is up
  extends the presentation the user is in, not merely the next one.
- `never` and `fixed` user preferences outrank all of it.
  *Tests: "Dismiss timing", "Island controller".*

## 5. Reduce Motion removes the motion

The springy morph out of the notch is the signature of this kind of UI, and
also the effect most likely to provoke vestibular symptoms. By default the
island grows out of the housing on a spring that overshoots a little, and
shrinks back on one that does not — it never bounces past the housing it is
returning into, and goes faster when a click elsewhere sent it away. Each state
has an explicit size, so it is the island's own frame that springs between
them. The open content grows down out of the housing, coming into focus as it
fades in, and leaves the same way. Reduce Motion replaces all of it with a fade
in place rather than merely shortening it: no spring, no scale, no travel, the
shape takes its new size at once, and the hover lift and the press dip are
gone.
*Tests: "Reduce Motion replaces the morph with a fade in place", "Reduce Motion
fades every transition in place and drops the hover lift", "Reduce Motion drops
the dip as well as the lift", "Content comes into focus from the top edge, and
under Reduce Motion only fades", "Opening springs out with a bounce, closing
settles without one", "A click elsewhere sends the island away faster, still
without a bounce", "The open island is pinned to the housing grown, whatever
its content measures".*

Nothing is ever animated at the window level, for anyone. The island's two
panels are a fixed canvas: they are placed once, never resized to follow the
island, and AppKit's own window animation is switched off. The island morphs
inside the canvas, so how it moves is decided by the style alone.
*Test: "Neither panel lets AppKit animate it: the island's motion is the style's
alone".*

## 6. Contrast does not depend on the wallpaper

The island is flat black — the camera housing grown outward — so light text on
it has the same contrast over any wallpaper. Nothing translucent is drawn
behind the text. What Reduce Transparency and Increase Contrast take away is
the soft shadow that lifts the island off the desktop, and the blur of the
desktop around the open island: with either on, the island's edge is exactly
where its fill ends. Increase Contrast also adds a
border, drawn inside the outline so the island's footprint does not change.
*Test: "Increase Contrast adds a border and drops the blur".*

## 7. Colour is never the only cue

A red battery bar is not a cue for anyone who cannot pick red out. Every state
carries a glyph and a word as well: the badge shows an icon, a number, and the
literal word "Low". This holds whether or not Differentiate Without Colour is
switched on — the setting only makes the lapse visible.
*Tests: "Colour is never the only state cue…" over all 16 preference
combinations, and "The low state carries a cue that is not colour".*

## 8. Targets are reachable

Every control in the open island sits on a 48 by 46 point tile, above the 44pt
floor however small its glyph is drawn, with `.contentShape(Rectangle())` so the
tile is hittable rather than decorative. The sliders are thin but take the
pointer over 24 points.

The collapsed island is the exception, and on purpose. It is out for as long as
music plays, so it is the housing's height and two points rather than 44, or it
would hang over the window below. It is hundreds of points wide, and it lies
against the display's edge, which the pointer cannot overshoot. On a display
without a housing it keeps the 44pt floor.
*Tests: "Content shorter than the hit floor still gets a reachable target",
"Collapsed, the island hangs a sliver below the housing; without one it keeps
the hit floor".*

## 9. Text is cut short only where the whole of it is a step away

The island has a fixed size for each thing it shows, so text does not wrap.
macOS has no system-wide text size that apps receive, so nothing the user chose
is being ignored — but a long title does not fit. It ends in an ellipsis, never
shrinks, and is read in full by VoiceOver, because every label is built from the
model and not from what is drawn.
*Tests: "Now playing descriptions", "The island's size is clamped to the
display".*

## 10. Nothing readable hides behind the camera housing

`NotchGeometry.occlusion(in:)` reports the band the physical housing covers,
and `topInsetClearingHousing(in:)` gives the inset that clears it. On a display
without a housing both resolve to nothing, so the same layout code works on an
external monitor. Collapsed, the island's content sits in two ears either side
of the housing with the housing's width left empty between them; open, the
content starts below the housing's band.
*Tests: "The occluded band matches the housing height", "There is nothing to
clear on a display without a housing".*

## 11. The pointer is the extra, and it follows the hover rules

Clicking the island expands it. Resting the pointer on it only lifts it a few
points, to show the pointer has been noticed — nothing opens under a pointer
parked at the top of the screen. Opening on hover is a switch,
`ExpandIslandOnHover`, off by default. Whatever the pointer brings up has to
meet WCAG 2.2's 1.4.13, *Content on Hover or Focus*:

- **Hoverable and persistent.** While the pointer is over the island it is never
  dismissed on a timer — the rule keyboard focus already had, user preference
  included.
  *Tests: "The pointer resting on the island holds it open", "A fixed preference
  still yields to the pointer", "The pointer holds an expanded island open past
  its timeout".*
- **Gone when the pointer goes.** An island the pointer opened closes as soon as
  the pointer leaves it. One summoned from the keyboard, or holding the keyboard
  focus, does not: that is not the pointer's to take away. With assistive
  technology in use, or a timeout the user chose, leaving restarts the clock
  instead, because a pointer that slips off is not a decision to close. So does
  leaving an island an event brought out.
  *Tests: "The pointer leaving closes an island it opened, at once", "The pointer
  leaving does not close what the keyboard summoned or holds", "With a screen
  reader or a chosen timeout, leaving only restarts the clock", "Leaving an
  island an event brought out restarts its timeout".*
- **Dismissible.** Control-Option-Space closes it without moving the pointer,
  and so does Escape once the panel has focus.
- **Not by accident.** By default the pointer never opens the island; a click
  does, at once, and is announced like the hotkey. With `ExpandIslandOnHover`
  on, hover opens it only after the pointer has rested for 0.25s, so crossing
  the notch on the way to the menu bar still does not.
  *Tests: "By default resting the pointer only lifts the island; a click opens
  it", "With hover-to-open on, resting the pointer expands it after the intent
  delay", "Passing over the island does not expand it", "A click expands at
  once, from hidden, and says so", "An explicit dismiss outranks a hover that
  was about to expand".*
- **Never takes the keyboard.** Hovering does not make the panel key, so typing
  elsewhere keeps working. Only a click or the hotkey hands the panel focus, and
  before the island goes back to rest the panel gives the keyboard back.
- **Invisible and harmless at rest.** While hidden, the island stays as a black
  shape exactly over the camera housing. The display has no pixels there, so
  nobody sees it, but the pointer can rest on it and VoiceOver finds a "Show
  Pod" button. On a display without a housing there is no resting target at
  all, because it would cover part of the menu bar — the hotkey is the way in
  there.
  *Test: "At rest the island is the housing exactly, so it draws nowhere the
  display has pixels".*
- **Only the island, never the space around it.** The panels are a canvas
  larger than the island, and the canvas lets the pointer through wherever
  nothing is drawn; the shadow lives in a second panel that never takes the
  pointer at all. Hover is tracked over the island's own shape, with a few
  points of slack to leave by so the hover lift cannot flicker it.
  *Tests: "The content panel takes the pointer only where it draws; the
  backdrop never does", "The pointer enters only over the island itself",
  "Once in, the pointer may drift a little before it counts as gone".*
- **Acknowledged, then opened.** While the pointer rests on the island it grows
  a few points, so the pointer is seen to have been noticed; a held click dips
  it back a little, and the release opens it — except under Reduce Motion,
  where the island does not move until it opens. The trackpad gives a light tap
  as the pointer arrives; the `HapticFeedback` switch turns it off.
  *Tests: "A held click dips the lifted island 8 by 5 points, on a soft spring",
  "The pointer gets a short springy lift, which settles back almost without a
  bounce", "Pressing the island only records the press; the release
  is what opens it", "A held click holds off the hover that was about to open
  the island".*
- **Closed by clicking elsewhere.** A click anywhere but the island closes an
  open island, like any other transient surface.
- **Out for as long as the music.** While music plays the collapsed island stays
  beside the housing, and three seconds into a pause, longer for someone using
  assistive technology. It hangs two points into the screen, so it covers
  nothing but menu bar. Escape or a swipe up sends it away until the next track.
  *Tests: "Staying out for music".*
- **What moves also has words.** A new track is announced as its name slides out,
  which stays while the pointer is on it. Collapsed, the cover and the playing
  bars are one button with one sentence. The play button that takes the bars'
  place under the pointer is only a shortcut to the one in the open island, and
  is hidden from VoiceOver. Under Reduce Motion the covers cross-fade, and the
  bars, the cover and the island hold still. The bars are never the only sign of
  sound, and Pod does not listen to it while they hold still.
  *Tests: "A new track is named for a moment, and said once", "Under the pointer
  a track's name stays until the pointer leaves".*
- **The sliders are not only for dragging.** The position and the volume take the
  arrow keys and VoiceOver's adjust gestures, and speak where they are.
- **A level is a glance, and is spoken once.** A change of volume or brightness
  shows for a second and a half, three times that with assistive technology, as
  a symbol, a name, a bar and a figure. Muted crosses out the symbol, empties the
  bar, and is spoken as "muted". It is announced when it has held still for half
  a second, so holding a key says only where it ended up. It never takes the
  focus or closes an open island. The light sensor changing the brightness is not
  shown at all. Under Reduce Motion the bar jumps to its value.
  *Tests: "Levels", "Showing a level", "Telling the user's brightness changes from
  the sensor's".*
- **A swipe is only ever a shortcut.** With the pointer on the island, two
  fingers down open it and two fingers up close it. Everything a swipe does, a
  click, the hotkey and Escape do too. It takes effect only near the end of its
  travel, and letting go earlier undoes it. Opening this way is announced like
  a click. Sideways changes the track, like the previous and next buttons, and
  is announced. It waits for the fingers to let go, so it can be eased back out
  of. Under Reduce Motion the swipe still works, but nothing stretches,
  blurs or shades under the fingers. The `SwipeGestures` switch turns it off.
  *Tests: "Swipes", "A swipe opens the island like a click, and says so",
  "A swipe let go early changes nothing", "A sideways swipe taps once when it is
  far enough, then skips once and says so", "Under Reduce Motion the island does
  not follow the fingers".*

---

## What still needs a person

These cannot be asserted from a unit test, and should be walked through before
any release:

1. **VoiceOver, keyboard only.** Unplug the mouse. VO on (Command-F5).
   Control-Option-Space to summon. Confirm: the panel is announced as "Pod",
   its state is spoken, Tab reaches shuffle, the three transport controls, the output and the
   sliders in order, each
   is announced with its own label, Escape dismisses, and focus returns
   somewhere sensible.
2. **Reduce Motion.** Switch it on in Accessibility → Display and summon the
   island. Nothing should travel or scale; it should fade in place.
3. **Reduce Transparency and Increase Contrast.** Put a high-contrast wallpaper
   behind the notch and confirm the text stays legible with each on.
4. **Long titles.** Play a track with a long title and artist: both end in an
   ellipsis clear of the playing bars, and VoiceOver reads them in full.
5. **External display.** Run with the lid closed on a monitor with no housing,
   and confirm the island still places sensibly at the top centre.
6. **Accessibility Inspector.** Point it at the panel and confirm the element
   tree matches section 2 — one element collapsed, a container with three
   labelled buttons and the sliders expanded.
7. **Pointer.** Rest the pointer on the notch: the island lifts and stays
   lifted, but does not open. Press and hold: it dips. Release: it opens at
   once, and stays for as long as the pointer is on it. Move away: it closes at
   once. Open it with Control-Option-Space instead, and moving the pointer over
   it and away leaves it open. Hover while typing in
   another app: the typing still lands there, not in Pod. Click a window just
   below the open island: the click reaches that window, and the island
   closes. With `ExpandIslandOnHover` set, resting opens it after a beat, and
   sweeping across quickly does not.
8. **Swipe.** With the pointer on the notch, pull down slowly with two fingers:
   the island stretches after them. Let go early: it springs back. Pull further:
   it opens, with a tap. Swipe up slowly on the open island: it shortens, blurs
   and darkens from the top, then closes. Swipe sideways on the open island: the
   next or previous button leans over, there is a tap once it has gone far
   enough, and letting go changes the track. Scroll the window just below the
   island: Pod does nothing. Turn natural scrolling off and repeat: the
   directions still follow the fingers.
9. **Full screen and the lock screen.** Put an app in full screen: the island is
   still at the notch. Lock the screen: the island is gone, unless
   `ShowIslandOnLockScreen` is set, in which case it is there and typing still
   goes to the password field.

## Known gaps

- Only Music and Spotify show as playing; see
  [ADR 3](adr/0003-follow-music-players-directly.md). If macOS is told not to let
  Pod control a player, its buttons do nothing and the island does not say why.
- Screen reader detection is a heuristic — macOS exposes no public "is
  VoiceOver running" flag, so Pod looks for the process. It fails safe: a miss
  only returns the default timing, and the `never` preference still pins the
  island open.
- There is no settings UI yet. `DismissPolicy.UserPreference` is honoured by
  the controller but nothing writes it.
- The hotkey is fixed at Control-Option-Space and cannot be rebound.
- Opening on hover is a defaults switch (`ExpandIslandOnHover`), not yet in a
  settings UI.
