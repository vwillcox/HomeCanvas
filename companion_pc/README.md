# Links from the panel, on a computer

With the **PC control** add-on on the panel, touch **Send to…** on a post, a
news story or an open page, pick this computer, and the page opens in your
browser here, with a notification saying where it came from. The panel can
also switch this computer off, put it to sleep and wake it.

`homecanvas-links` asks the panel for links over the port paired devices
use, a request at a time held open until there is one. Each link is sealed on
the panel to this computer's own key, so nothing in between can read it.

It runs on Linux, Windows and macOS. **Only Linux has been tried on a real
computer**: the Windows and macOS builds are made and tested by GitHub's
build machines, and are unsigned.

## Getting it

Download the one for your computer from the
[latest release](https://github.com/vwillcox/HomeCanvas/releases/latest):

| Computer | File |
|---|---|
| Linux, most PCs | `homecanvas-links-linux-x64` |
| Linux, ARM | `homecanvas-links-linux-arm64` |
| Windows | `homecanvas-links-windows-x64.exe` |
| Mac, Apple silicon | `homecanvas-links-macos-arm64` |
| Mac, Intel | `homecanvas-links-macos-x64` |

On Linux and macOS, make it runnable: `chmod +x homecanvas-links-…`. A Mac
also needs `xattr -d com.apple.quarantine homecanvas-links-…`, as it isn't
signed; Windows may ask whether to run it anyway.

Linux needs `xdg-open` and `notify-send` (in `libnotify`).

## Setting it up

Install **PC control** from the panel's Add-ons page. Then, in the panel's
**Settings → Sharing → Paired devices**, pair the computer by name and copy
its token. With the file you downloaded:

```sh
./homecanvas-links-linux-x64 setup http://192.168.1.40:8081 TOKEN
./homecanvas-links-linux-x64 install
```

The address is the panel's own on the home network, or whatever reaches it
from outside, the same one the phone app uses. A third argument to `setup`
names the computer in the panel's list; otherwise it is the host name. It
prints the computer's key id, and the panel lists the same one under
"Receiving links".

`install` copies it into place and has it start whenever you sign in:

| System | Where it goes | How it starts | What it says |
|---|---|---|---|
| Linux | `~/.local/bin/homecanvas-links` | a systemd user service | `journalctl --user -u homecanvas-links -f` |
| macOS | `~/Library/Application Support/homecanvas-links/` | a launch agent | `~/Library/Logs/homecanvas-links.log` |
| Windows | `%LOCALAPPDATA%\HomeCanvas\` | the sign-in Run key | `homecanvas-links.log` beside it |

`uninstall` takes it off again. `--once` collects what is waiting and stops,
for trying it.

**Coming from the Python receiver** (HomeCanvas 2.0) on Linux: skip `setup`
and run `install`. It keeps the pairing, takes the old one's place, and the
panel sees the same computer.

## What it does

Only web pages are opened: a link that is anything else is refused, whoever
sealed it. The one other thing it acts on is a sealed *switch off* from the
panel ("hey canvas, turn the PC off"). It shows a notice for 30 seconds
with **Keep it on**, then shuts the computer down — or puts it to sleep,
when the panel says to. A *switch off* more than two minutes old when it
arrives, because it waited while the computer was off, is dropped.

## Building it yourself

With the [Dart SDK](https://dart.dev/get-dart) (Flutter's will do):

```sh
cd companion_pc
dart pub get
dart test
dart compile exe bin/homecanvas_links.dart -o homecanvas-links
```

## Switching it on from the panel

"Turn the PC on" sends a Wake-on-LAN packet to the hardware address the
receiver reports (`X-Device-Wake`, from the network card the default route
leaves by). For that:

On Windows, also allow the network card to wake the computer (Device
Manager → the card → Power Management); on a Mac, turn on *Wake for network
access*. On Linux:

1. Turn Wake-on-LAN on in the firmware. It's often called *Power On by
   PCI-E* or *Wake on LAN*, and *ErP* must be off, or the card loses power
   when the computer is off.
2. Turn it on for the card, so it stays on across reboots:

   ```sh
   nmcli connection modify "Wired connection 1" 802-3-ethernet.wake-on-lan magic
   ```

   It takes effect the next time the connection comes up, for example at the
   next boot.
3. Mind the router. A broadcast doesn't cross from one network to another,
   so if the panel and the computer are on different subnets, the packet
   arrives only as a direct (unicast) one, which works while the router still
   has the computer's address cached. If that fails, connect the panel to the
   computer's network as well (a second cable or its Wi-Fi). Then the
   packet's broadcast to that network reaches the computer whatever the
   router does.

Only addresses on a home network are kept (10/8, 172.16/12, 192.168/16): a
request reaching the panel from outside isn't anyone's computer to wake.

To see whether the packet arrives, run this on the computer while saying
"turn the PC on" from elsewhere (it only shows anything if the computer is
up, so it tests the route, not the waking):

```sh
sudo tcpdump -ni any 'udp and (port 9 or port 7)'
``` The key, settings and where it got up to are in
`~/.config/homecanvas-links/`, readable by you alone.
