# AMS Form Check: specification

Version 0.2 (2), 31 December 2026. iPhone, iPad and Mac (iOS 26, iPadOS 26, macOS 26), one target.

## 1. Purpose
Film a swim stroke, a golf swing or a run. See it slowly, beside last time, with lines drawn on.

## 2. Data
- One file, `formcheck.json`, in the app's iCloud Drive folder (`iCloud.com.schabbauer.AMSFormCheck`), with a copy on each device and a safety copy for each day of use.
- Records: persons, movements, clips. Each is merged on its own; the newest change wins, and a removal is remembered.
- A clip is merged in groups, each by its own time: lines and whether they are hidden; cut and key moment; opinion; everything else. A line drawn on the iPad and a star set on the iPhone both survive.
- Videos stay in Photos. A clip holds the iCloud name of its video. Right after filming, Photos may not have that name yet; the clip then holds a name only this device knows and is asked again later.
- Starter list: Martin, Anna; Driver, Iron, Wedge, Putt; Freestyle; From the side, From behind. It has fixed identifiers and enters the file only when something in it is changed.
- A file from a newer version, or one that cannot be read, is never written over.

## 3. Pages
- **Home**: person switch, movements by sport with number of clips and newest day, clips older than 3 months, Film, Add a movement.
- **Movement**: that person's clips, newest first; model clips; Film; Bring in.
- **Film**, three ways to start: Countdown, 10 in a row, I press. Countdown 3, 5 or 10 s; length 5, 8, 12 or 20 s; 240 or 120 pictures a second; tones; "I press" for whoever holds the iPhone. Not on the Mac.
- **10 in a row**: countdown, take, save, then a pause (10, 15, 20 or 30 s from one saved to the next filmed, countdown included), ten times. Stop in the pause or countdown ends the row; Stop while filming keeps that film and ends the row. A take that cannot be saved ends the row and is kept. Leaving the app or a call ends the row; what is saved stays.
- **Bring in**: from Photos, or a file. Also as a model clip.
- **Clip**: play at 1/8, 1/4, 1/2, 1; step one picture; cut; key moment (impact, hand entry, foot strike); lines; figure; star; details; 4 stills (golf); Beside; Opinion.
- **4 stills** (golf): start, top, impact, finish of this clip and of the one beside it (as in Beside). Tap a picture, then Earlier or Later moves it one picture of the video. Moving Impact moves the clip's key moment.
- **Beside**: last time, a model clip or one he picks, also another person's; side by side or on top; one shared clock that is 0 at the key moment; Earlier and Later shift the second clip one picture.
- **Older than 3 months**: Keep or Remove, one by one or all.
- **Settings**: people, movements, filming, Opinion (key and limit), How it works, What's new, safety copies, version.

## 4. Rules
- "Last time" is the same person's newest own clip of the same movement taken before this one; for the oldest clip it is the nearest newer one. Never a model clip.
- Without any other own clip, Beside opens with the newest model clip.
- A video that is not on this device is never removed, and its clip stays on the list.
- A film is kept in the app's own folder until Photos has taken it. If that fails, or the app is closed in between, the Film page offers it again: Save it or Remove it.
- A video that has not reached this device says so and offers Try again. Taking a clip off the list asks first.
- Without a key moment, clips are lined up at the middle of the played part.
- A cut is at least 0.2 s. It never changes the video in Photos.
- Offered for removal: no star, not a model, and both filmed and added more than 3 months ago. "Keep" asks again after 3 months. Nothing is removed by itself.
- A video in Photos is not removed while another clip still uses it.
- Lines: straight, angle with degrees, circle, freehand, arrow; six colours; positions are kept as a share of the picture, so they fit on every screen size.

## 4a. The hit
- Golf only, and only with the switch in Settings on (default on) and the microphone allowed.
- While filming, the loudness is noted in steps of 5 ms on the camera's clock; no sound is kept and none is in the film.
- A hit is at least 6 times louder than the usual loudness of the 0.28 s before it, above 2 % of full loudness, and down to a third within 60 to 140 ms. The first 1.2 s are left out (the start tone). The last 0.3 s are left out too (a finger on Stop). Of several, the loudest counts. 8 ms are taken off for the way of the sound (about 3 m).
- The clip then plays from 2.5 s before to 1.7 s after the hit, and its key moment is the hit. The video stays whole.
- No hit heard, or the microphone not allowed: the clip stays whole, and the page says so; after a row it says how many of each.

## 4b. Outline of last time
The newest own film of that person and movement, at the start of its swing (golf) or of its played part. The body is found on the device (Apple's Vision) and drawn as a dashed line over the live picture, before filming and between two of ten. Nobody found: the picture itself, faint. When the iPhone is held the other way round than last time, a line says so instead. It can be hidden; the choice is kept on the device.

## 4c. The four stills
Impact is the key moment (else the middle of the played part). The wrists are looked for about 13 times a second from 2.2 s before to 1.7 s after it. Top: where the hands were furthest from their place at impact, before it. Start: the last time before that they were near it. Finish: when they come to rest far away. Nobody found: 0.28 s before, 0.85 s before the top, 0.9 s after. What he moved by hand is stored with the clip (`stills`, part of the cut group; file format 2). Setting the impact anew by more than 0.1 s forgets it, and the pictures are looked for again.

## 4d. See each other's clips
- Two people, two Apple accounts. The one who invites has a zone "Together" in their private iCloud database and shares it with one Apple email, read and write; nobody else can open the link.
- Each side sends its own clips of the last 3 months and starred ones however old; no model clips, no clips of the other side. With each: a small copy of the played part (0.3 s room, no sound, no place), a still, and the clip's record without the opinion.
- Videos are sent on Wi-Fi only. A new cut sends the video again; a new line or note sends only the record.
- The other side sees them marked "Shared", can look, play, show the figure, the stills and put them beside its own, and cannot change them. They are never written to `formcheck.json`, never counted as older than 3 months.
- A clip that is removed, or that is older than 3 months without a star, is taken back. One a device does not know is left alone (another device may have sent it).
- With a clip go its lines, words and notes. Opening one of the other's clips fetches its small video on any connection and keeps it on the device until sharing ends or iOS needs the room.
- While the Film page is open nothing is sent.
- A clip that could not be made ready is tried again after ten minutes. A video that is not on this device is left to another device of the same person; the page says so.
- What comes in is brought into sound limits (length up to 4 hours, points inside the picture, 60 lines at most).
- Stop sharing: the owner removes the zone for both; the other one first takes their own clips out of it, then leaves. The fetched videos and stills go from the device. Everybody keeps their own clips. A Stop that could not be finished is remembered: nothing more is sent, and it is tried again until it is done.
- A person or movement that only came with the other's clips is put on one's own list as soon as an own clip uses it.
- The one who invited sees whether the invitation was opened, and when the other one has left.
- One link at a time: an invitation opened on a device that already shares is refused with a line saying what to do.
- Every device of a person finds the link by itself. It looks when the app comes to the front, after a save, and every minute.

## 5. Stick figure
Found on the device by Apple's Vision, in the picture shown. Nothing is sent anywhere. It needs the whole body in view.

## 6. Opinion
- Sends up to 8 still pictures, the clip's details and its note to Anthropic, only when he presses the button. No person's name is added.
- His own key, kept in the Keychain. Limit 2, 5 or 10 dollars a month, per device.
- A question whose worst case would pass the limit is not sent. A question that ends without a price is counted at its worst case.

## 7. Colours
Golf green, Swim blue, Run amber, own movements purple; people indigo, lines pink, stick figure olive, opinion plum, sharing brown, storage grey. Red is for alarms only. No teal.

## 8. Starting for pictures and tests
`-demo` shows invented clips and never touches real data; `-uiTesting` as well, with nothing sent. `-open <page>`, `-sheet <name>`, `-look light|dark`, `-person <id>`.

## 9. Owed
Pictures in How it works (paused for all apps until 31 December 2026).

## Search in long pick lists (0.2.1)

- `App/Sources/SearchPick.swift` is the shared list, copied unchanged from AMS-Claude-Rules.
- Beside a clip, Pick (`beside-pick`): the same clips in the same order and sections as before (own "Clips", each other person by name, "Model clips"; `ClipRules.beside`). A row reads day, time and club or pace; a starred clip has a star; the one shown is ticked. The player's keys wait while the list is open.
- First page, Film (`home-film`, iPhone and iPad): every movement as "Sport: name"; picking one opens the camera.
- Clip details, Movement (`info-movement`): same list; Cancel and Save wait while it is open.
- Not changed: Person (two or three names), Bring in (two choices).
- Tests: `Tests/SearchPickTests.swift` (no app needed), `BesideListTests` in Core, screen test `testFindingTheClipBeside`.
