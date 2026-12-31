# AMS Form Check: specification

Version 0.1 (1), 31 December 2026. iPhone, iPad and Mac (iOS 26, iPadOS 26, macOS 26), one target.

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
- **Film**: countdown 3, 5 or 10 s; length 5, 8, 12 or 20 s; 240 or 120 pictures a second; tones; "I press" for whoever holds the iPhone. Not on the Mac.
- **Bring in**: from Photos, or a file. Also as a model clip.
- **Clip**: play at 1/8, 1/4, 1/2, 1; step one picture; cut; key moment (impact, hand entry, foot strike); lines; figure; star; details; Beside; Opinion.
- **Beside**: last time, a model clip or one he picks; side by side or on top; one shared clock that is 0 at the key moment; Earlier and Later shift the second clip one picture.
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

## 5. Stick figure
Found on the device by Apple's Vision, in the picture shown. Nothing is sent anywhere. It needs the whole body in view.

## 6. Opinion
- Sends up to 8 still pictures, the clip's details and its note to Anthropic, only when he presses the button. No person's name is added.
- His own key, kept in the Keychain. Limit 2, 5 or 10 dollars a month, per device.
- A question whose worst case would pass the limit is not sent. A question that ends without a price is counted at its worst case.

## 7. Colours
Golf green, Swim blue, Run amber, own movements purple; people indigo, lines pink, stick figure olive, opinion plum, storage grey. Red is for alarms only. No teal.

## 8. Starting for pictures and tests
`-demo` shows invented clips and never touches real data; `-uiTesting` as well, with nothing sent. `-open <page>`, `-sheet <name>`, `-look light|dark`, `-person <id>`.

## 9. Owed
Pictures in How it works (paused for all apps until 31 December 2026).
