# Entropy for Mac

**[Download Entropy for macOS](https://github.com/noeltock/entropy/releases/download/v0.4/Entropy-0.4-universal.dmg)** · macOS 26 or later · Apple silicon and Intel

Entropy is a Mac disk usage analyser and cache cleanup tool for developers using Claude Code, Codex and other coding agents. It shows which projects grew, which dev servers are still running and how much space Docker is using in OrbStack.

![Entropy for macOS showing storage growth over 24 scans and two package caches ready for review](docs/entropy.png)

*The preview uses fictional data and simplified window controls.*

## Install Entropy on macOS

Open the downloaded DMG, drag **Entropy** to **Applications** and open the app. The download is signed and notarised. You don’t need Xcode.

The CLI is bundled with the app. To use the examples below, add its directory to your current shell session.

```sh
export PATH="/Applications/Entropy.app/Contents/Helpers:$PATH"
entropy --help
```

## Build the Mac app and CLI from source

Build locally with macOS 26 and Xcode 26. The build signs the app locally for this Mac.

```sh
git clone --branch main https://github.com/noeltock/entropy.git
cd entropy
make install
make install-check
open ~/Applications/Entropy.app
```

The command lives at `~/.local/bin/entropy`. Add `~/.local/bin` to your shell’s PATH if needed. The app and CLI share a scanner and local receipts. Installing them leaves your agent skills alone.

## Explore this Mac

The source build opens on **This Mac**. Strata puts the largest measured groups on the left and the largest items in each group at the top. Click a block to inspect its source. Follow a folder into Storage Atlas or an OrbStack resource into its type. Use the breadcrumb to return, or press **⌘0** to go home.

Capacity and OrbStack’s virtual disk are sampled locally. Other groups come from the saved scan. The blocks compare observed sizes, including shared data, so their percentages refer to the chart alone. They cannot account for the entire drive or predict how much a cleanup will recover. **Modified** refers to a filesystem timestamp. **Last used** appears when the engine provides a usage timestamp.

## Where did my disk space go?

**Available in the source build on main.** The downloadable 0.4 release has the original Disk changes list. Build from source for the waterfall, private cache measurements and agent session receipts.

Open **Disk changes** after two scans. Pick an earlier scan to compare with the latest one. The waterfall shows free space before and after, the change in allocated swap, the net effect of matched folders and an unexplained balance. Hatching marks the part the measurements cannot account for. The app reads saved snapshots on demand. There’s no background monitor.

In the waterfall, a negative number consumes free space. In the folder list, a positive number means a folder grew. The list can include overlapping paths. The waterfall counts each matched directory once, excludes nested paths and skips changed, missing or ambiguous targets. Shared blocks and other activity can still skew estimates. A missing swap measurement stays unknown.

```sh
entropy inspect changes
entropy inspect changes --since RUN
```

Replace `RUN` with an earlier scan ID from the same Mac. The JSON includes the two scan IDs in `diagnosis.dates`. When both reports are available, `diagnosis.flux` includes the signed effects in decimal GB and the keys used in the calculation.

## How much data did an agent leave behind?

In the source build, declare one existing local scratch directory under your home folder before the agent starts work. Use a dedicated directory for each session.

```sh
entropy session begin "$HOME/dev/example/scratch"
entropy session status ID
entropy session finish ID
entropy session list
```

Replace `ID` with the UUID returned by `begin`. Status measures the folder again while the session is open. Finish records one final observation. **Receipts → Agent sessions** compares the recorded sizes. List reads saved records without walking the folders. An open record has no final measurement.

A session records the folder’s net allocation change, including other writers. It cannot tell who wrote a file, how large the folder got between checks or what is safe to delete. Missing and replaced folders have no final size. Paths stay in local receipts. The session commands don’t read conversations or remove files.

## Which caches can I safely move to Trash?

Choose **Scan Mac**. Select a source in the chart to isolate it, or click a point to compare scans. In **Worktrees**, measure private storage before estimating how much space a checkout occupies on its own.

In the source build, open **Clean up** and choose **Clean…** beside a package cache. Entropy checks the saved evidence, path, size, ownership, open files and recent changes. After you confirm the exact folder on your Mac, Entropy checks it again before moving it to Trash.

The app and CLI support eligible npm, pip, Yarn, Bun and CocoaPods caches. Other findings stay available for inspection. You can copy a review request for an agent without moving anything.

The source build also reports APFS private file data during the live check when available. The receipt separates this estimate from the observed change in free space during the move. Concurrent activity can change that number in either direction.

**Trash still uses disk space.** Receipts show the original location, the Trash destination when available and observed free space. Restore an item from Trash if needed. Entropy never empties Trash.

## What’s taking up disk space on my Mac?

In **Projects**, Strata gives each checkout a column. The wider it is, the more space its measured folders occupy. Hover over a block for the folder name and size. In the source build, **OrbStack** opens with all measured resources on one scale. Each column represents a type of storage. Use the filters to isolate volumes, images, containers or build cache. The Containers filter groups writable layers by Compose project.

The app and CLI share five read-only diagnostics. Each command emits JSON. Reports can include local paths, project names and mount sources. Keep them private.

| View | Command | What it measures |
| --- | --- | --- |
| OrbStack | `entropy inspect containers` | Local container writable layers, volume usage, unique image bytes and unshared build cache. On main, the image total includes shared or unassigned layers once. The Mac virtual disk includes guest data. Never add it to guest totals. |
| Disk changes | `entropy inspect changes` | Signed differences for paths measured in both of the last two scans. Choose an older baseline in the app. |
| Projects | `entropy inspect projects ~/dev` | Git metadata, dependencies and common build folders at the root of each checkout. |
| Regrowth | `entropy inspect regrowth` | Increase above the observed low over up to 28 scans. A confirmed Trash receipt switches the row to current size. A restore can also explain its return. |
| Storage atlas | `entropy inspect atlas ~/Downloads` | Allocated blocks for immediate files and directory trees. Select a tile to explore a directory or reveal a file. |

Tile area represents each item's share of the visible measured total. Bars compare against the largest visible item. Unknown values have no area. A large allocation alone says nothing about whether it is safe to remove.

Folder inspection stays on local storage under your home directory. It checks up to 120 directories in name order and Atlas includes up to 120 largest regular files. Directories have a five-second measurement timeout within a 35-second scheduling budget. Shared filesystem blocks can appear more than once. OrbStack inspection requires its local context and socket. It never switches engines or prunes resources.

## Use the CLI from an agent

```sh
entropy scan
entropy status
entropy list --reviewable
```

Commands return JSON. Use the current `run` and a row marked `cleanup_supported`. IDs change between scans. In this example, replace both values with ones from the same scan.

```sh
run=1758106800
row=E1
entropy show  --run "$run" "$row"
entropy plan  --run "$run" "$row"
entropy check --run "$run" "$row"
```

`check` runs live checks without moving anything. After reviewing the plan, request approval on the Mac.

```sh
entropy clean --run "$run" "$row"
entropy receipts
```

`clean` accepts one eligible row from the latest scan, less than 24 hours old. There is no unattended approval flag. If evidence is stale or uncertain, scan again and review the new row.

## Install the standalone skill for Claude Code or Codex

![An example agent session showing the /entropy skill and a user picking two package caches](docs/terminal.png)

*Illustrative session with fictional data. The skill recommends two caches and leaves the choice to you.*

```sh
npx skills add noeltock/entropy --skill entropy -g
```

Run `/entropy` in Claude Code or Codex. Reply with the IDs of the rows you want to clean, or `safe` for the recommended rows only.

The [standalone skill](skills/entropy) works without the [Mac app and CLI](apps/macos). **The skill can clear caches permanently** using each package manager’s own commands. The app and CLI move approved caches to Trash. See the [skill guide](skills/entropy/README.md) before choosing rows.

## Privacy

The Mac app and CLI keep scan history and receipts under `~/.local/state/entropy`. Reports and JSON can contain hostnames, project names, process arguments and paths. Keep them out of public issues, screenshots and commits. To protect additional worktrees, put one project name per line in `~/.config/entropy/protected-projects`.

## Verify a build

`make verify` runs the app, CLI and scanner checks with test data. To exercise an actual move to Trash with a disposable cache, run `make -C apps/macos fixture`.
