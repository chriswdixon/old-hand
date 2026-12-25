# Old Hand

Put an old tablet back to work as a button board for your Mac. Old Hand is a small menu bar app. It serves a page of buttons and widgets to any browser on your network, and does what you tap.

![A board with a clock, media keys, a microphone button and a volume slider](docs/board.jpg)

Everything is free and MIT licensed. There is no account, no cloud service and no telemetry.

## Install

You need macOS 13 or later and the Xcode command line tools (`xcode-select --install`).

```bash
git clone https://github.com/chriswdixon/old-hand.git
cd old-hand
scripts/build-app.sh
open dist
```

Drag **Old Hand** to Applications and open it. A small window appears, and a hand in the menu bar. If the menu bar is too full to show the hand, open the app again: the window has everything the menu has, under **More**.

There is no prebuilt download yet, because the app is not notarized by Apple.

## Pair a tablet

1. Choose **Pair a Device**, in the window or from the hand.
2. On the tablet, open the address it shows, such as `http://your-mac.local:7420`.
3. Type the six digits.

For a full screen board on an iPad, use Share > Add to Home Screen *before* you pair. iOS gives home screen pages their own storage, so a pairing made in Safari does not carry over. The board keeps the screen on by itself, starting with your first tap after it loads. Over plain HTTP it does this by playing a silent video, which can pause music on the tablet. If a tablet still goes dark, set Auto-Lock to Never.

## Make it yours

Choose **Edit Board** from the menu. Add pages, drag tiles, pick a theme, and save. Paired tablets update in about a second.

**Rearranging on the tablet.** Press and hold any button until the tiles wobble, as on a phone's home screen. Drag tiles to move them, drag a corner to resize, or drop one on a page name to send it there. What is in the way moves over, and a full page gets another row when you make a tile bigger. Each change saves as you let go. Tap **Undo** to take back one change at a time, **Theme** to change the look, and the blue **Done** button when finished. (Resting a finger on a slider only moves the slider.) A tablet can only rearrange: adding, removing or changing what a button does still takes the editor on the Mac.

| Buttons | Widgets |
| --- | --- |
| Play, next, previous | Clock, for any time zone |
| Volume, mute speakers, mute microphone, switch sound output | Now playing, with a track bar you can drag (Spotify) |
| Open or quit an app, open a folder or a link | Volume slider |
| Press a keyboard shortcut, type text | Timer |
| Run a Shortcut from the Shortcuts app | Focus timer with breaks |
| Dark mode, keep awake, lock, sleep, screen off, brightness, hide other apps, screenshots | CPU, memory and battery |
| Go to another page | Weather |
| Join your next meeting | Calendar |

**Volume.** When a tablet changes the volume or mutes the speakers, a small display in the corner of the Mac shows the new level.

**Weather.** Type a place the way you would say it: `Chicago, IL`, `Paris, France` or a ZIP code. Coordinates like `41.88,-87.63` work too. Tap the tile to open the Weather app on your Mac.

Swipe left or right to change page, or tap its name at the bottom.

**Pages that follow your Mac.** In the editor, list apps under **Show while using these apps**, such as `Firefox, Safari`. When one of them comes to the front on your Mac, tablets turn to that page, and turn back when you leave it. Turn to another page by hand and it stays there until you switch apps. To stop a tablet from following, tap **Following** at the bottom left. Tablets are told which page to show, never which app you are using.

**App icons.** Type `app` in a tile's Icon box to use the icon of the app it opens or controls. New "Open an app" tiles do this already. A link can borrow an app's logo too: name the app under "Use the logo of this app".

**Your own images.** Under Icon, choose **Or use your own image**. It is shrunk and stored on your Mac, next to your board.

**Spotify player.** Cover art, a track bar, and back, play and skip in one tile. Give it at least 3 by 2.

**Microphone level.** The slider changes how loud you are, and never turns a muted microphone back on.

**Live microphone meter.** Shows how loud you are right now. macOS asks once whether Old Hand may use the microphone. It listens only while the meter is on a tablet's screen, and nothing is recorded. With a Bluetooth headset it waits until a call is using the microphone, because listening would drop your music to phone quality.

**On/off buttons.** Tick **On/off button** to give a button a second press that does something else. It lights up while on. Old Hand goes by its own presses, so it cannot tell if you switched the thing off some other way.

**Focus.** Switches Do Not Disturb, like the moon key on an Apple keyboard. macOS does not tell other apps whether it is on, so the button does not light up.

**Batteries.** Your Mac, plus AirPods (each ear and the case) and other Bluetooth devices while they are connected.

**Big logos.** Set a button's Icon size to **Whole button** to fill it with its icon and drop the label.

**Ready-made buttons.** Lower in the "Does" menu are buttons for editing (copy, paste, undo), browser tabs, windows, Mission Control and the screen saver. Pick one and it fills in the shortcut, the icon and the label.

**Calendar.** Your next meetings, from the Calendar app on your Mac, so it works with any account you have added there (Google, iCloud, Exchange). Type calendar names to show only those. The tile lights up five minutes before a meeting, and a **Join** button appears ten minutes before if the invitation has a Zoom, Meet, Teams, Webex, Slack or similar link. Tap anywhere else to open Calendar. Meetings you declined and all-day events are left out. macOS asks once whether Old Hand may see your calendars. It never changes them.

**Meetings.** The "Does" menu has ready-made buttons for Zoom, Teams, Google Meet and Slack huddles. They press each app's default Mac shortcut, so if you changed yours, change the tile too.

- Zoom, Teams and Slack come to the front first, because that is where they listen. If the app is not open, nothing is pressed.
- Meet lives in a browser tab, so bring that tab to the front yourself.
- These buttons cannot tell whether you are muted. The Microphone button can, because it mutes the Mac's own microphone.

Any "Press a shortcut" tile can name an app this way.

Themes: Bench, Chalk, Linen, Tide, Ink, Walnut, Adder, Phosphor, Blueprint, Gazette, Sherbet and Arcade. Ink is true black with the highest contrast. For your own, pick **Custom** and write `~/Library/Application Support/OldHand/custom.css`. Copy a theme from [themes.css](Sources/OldHandCore/Web/themes.css) to start from. The board itself is `board.json` in the same folder.

## Use HTTPS

Old Hand uses plain HTTP until you choose **Use HTTPS** in the menu. That is fine on a home network you trust. Turn HTTPS on if you share the network.

1. Choose **Use HTTPS**. Every paired tablet is forgotten, because its old key has crossed the network unencrypted.
2. On the tablet, open the same `http://` address as before. It now shows setup steps, and nothing else.
3. Install the certificate. Compare its SHA-256 fingerprint with the one in the Pair a Device window. This matters, because the certificate itself arrives over plain HTTP.
4. Open the `https://` address and pair.

Your Mac makes the certificate itself. The authority behind it signs that one certificate, and then its private key is deleted, so it can never vouch for another site. The certificate lasts a little over two years. When it runs out, or if you rename your Mac, Old Hand makes a new one and tablets install it again.

On macOS 13 and 14, the certificate's key is also kept in your login keychain, and macOS may ask about it after you rebuild the app.

## Permissions

Old Hand needs one switch: **Accessibility**, for keyboard shortcuts, typing and Focus. Click **Open the Switch...** in its window and turn Old Hand on. If it is not in the list, drag it in from the Finder window that opens. Screenshots work either way: without the switch, they open the Mac's own Screenshot bar. Everything else works without it.

If you use Spotify, macOS also asks once whether Old Hand may control it.

An unsigned local build gets a new identity each time you rebuild, so macOS forgets its permissions. If Old Hand is already switched on in the list but still asks, remove it with the minus button and allow it again. To avoid that, run `scripts/make-signing-cert.sh` once. It adds a self-signed certificate to your login keychain, and later builds use it. If you have your own, build with `SIGN_ID="Your Identity" scripts/build-app.sh`.

## Which devices work

The pad page is written in ES5 with no CSS grid or custom properties, aiming at iOS 9 Safari and later. CI checks the syntax, but **it has not yet been tried on a real iOS 9 device**, and neither has installing the HTTPS certificate. If you have one, please open an issue and say how it went.

## Security

- Pairing is closed until you open it from the menu. Each code works once, lasts five minutes, and dies after five wrong guesses.
- A tablet can only press buttons that exist on your board. It never receives the shortcut, text, link or app name behind a button, only an app's icon if you chose to show it.
- The calendar tile sends tablets the title and times of your next meetings, and nothing else about them. The Mac opens the link itself, and only a secure link to a known meeting service.
- The editor answers only to the Mac itself, with a key that changes every launch.
- Requests from other websites, and hostnames that are not local, are refused.
- **Traffic is plain HTTP unless you turn on HTTPS.** Without it, someone who can watch your network could copy a paired tablet's key and press your buttons.
- With HTTPS on, tablets cannot fall back to HTTP. If HTTPS fails to start, they are refused.
- Do not put passwords in "Type some text" tiles. They are saved as plain text on your Mac.

Only two things leave your network, and only if you add their tiles. The Spotify player fetches cover art from Spotify. Weather looks up its place: [Open-Meteo](https://open-meteo.com) gets the coordinates of the place. If you typed a name instead of coordinates, Apple is asked where it is each time Old Hand starts.

## Develop

```bash
swift test
swift run OldHand --headless --dry-run --loopback
```

Dry run prints each action instead of doing it. `OldHandCore` holds the server, the rules and the web pages. `OldHand` holds the parts that touch macOS. There are no dependencies.

Keyboard shortcuts use US key positions, so some symbols land elsewhere on other layouts.

## Credit

The idea came from [dustyPad](https://dustypad.com), a polished commercial app that does this and more. Old Hand is a separate project with its own code, design and artwork, and is not affiliated with it. If you want something ready to download, go and buy theirs.

## License

[MIT](LICENSE)
