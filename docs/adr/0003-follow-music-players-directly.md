# 3. Follow the music players directly, not the system's Now Playing

- **Status:** accepted
- **Date:** 2026-12-22

## Context

macOS keeps one system-wide record of what is playing, but only the private
MediaRemote framework reads it, and since macOS 15.4 it answers only Apple's own
processes. The known ways round that run the request inside a process macOS
takes for one of Apple's. They depend on a check Apple can tighten in any
update, and on Pod passing itself off as something it is not.

Music and Spotify each announce their changes to any app that listens, and take
commands through their scripting dictionaries, with the user's permission.

## Decision

Follow Music and Spotify through their own notifications, and control them with
Apple events. `PlayerBoard` picks which one the island follows when both have
something on.

## Consequences

- Supported API only, and it keeps working across macOS updates.
- Audio from browsers and other players does not show.
- macOS asks once per player before Pod may control it. Refused, tracks still
  show as they change, and the buttons do nothing.
- Another player is one more case in `MusicPlayer`, if it offers both routes.
