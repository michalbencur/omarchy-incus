# Incus for the Omarchy bar

Create, start, pause, stop and remove local [Incus](https://linuxcontainers.org/incus/) containers and virtual
machines from the [Omarchy](https://omarchy.org/) bar.

Community project, not affiliated with Omarchy or the Incus project.

## Features

- Lists the local instances with their state
- Start, stop, force stop, pause, resume and remove, with a confirmation before removing
- Create containers and VMs from a searchable image list, with CPU, memory and disk limits
- Download and unpack progress while an instance is created, and a notification when it is done
- Open a shell in an instance; a VM without a working agent opens its console instead
- Keyboard and mouse control

It manages the local server only, not remote servers.

## Requirements

- An Omarchy release with shell plugin support (developed on 4.5)
- A running, initialized local Incus server and the `incus` command: see the
  [Incus installation guide](https://linuxcontainers.org/incus/docs/main/installing/)
- Permission for your user to use Incus, through the `incus-admin` group

> **Membership of `incus-admin` is effectively root access to your machine.** The plugin does not change groups,
> install packages or ask for elevated privileges.

It also uses `bash`, `timeout`, `uname`, `notify-send` and `omarchy-launch-tui`, which come with Omarchy.

## Install

```bash
omarchy plugin add https://github.com/michalbencur/omarchy-incus.git --enable
```

Update it with `omarchy plugin update io.github.michalbencur.incus`.

## Use

Click the bar icon to open the panel. Middle-click refreshes.

| Key | Action |
| --- | --- |
| Arrows | Move |
| Enter | Open a shell, start or resume, depending on the state |
| `s` | Start or stop |
| `p` | Pause or resume |
| `t` | Open a shell |
| `n` | New instance |
| `x` | Remove |
| `r` | Refresh |
| Esc | Close |

## Settings

| Setting | Default | Meaning |
| --- | --- | --- |
| `refreshIntervalSec` | 30 | Seconds between background refreshes |
| `defaultCpu` | 2 | CPUs filled in for a new instance |
| `defaultMemoryGiB` | 2 | Memory filled in for a new instance |
| `defaultDiskGiB` | 20 | Disk filled in for a new instance |

## What it runs

- `incus list local:` every 30 seconds, or every 3 seconds while the panel is open.
- `incus query` every second, only while an instance is being created.
- `incus image list images:` when the create form opens, at most once an hour. Incus then contacts its `images:`
  remote. The list shows the latest release of each distribution, plus desktop variants, without cloud images.
- `incus launch`, which downloads the chosen image, and the other `incus` actions, only when you ask for them.

Removing an instance permanently deletes its disk and snapshots.

## Remove

```bash
omarchy plugin remove io.github.michalbencur.incus
```

Your Incus instances and images are left untouched.

## Development

```bash
node --test tests/
omarchy plugin validate .
```

## License

[MIT](LICENSE). `ImageDropdown.qml` is adapted from Omarchy, also MIT.
