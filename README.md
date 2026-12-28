# Entropy

![Entropy for macOS showing storage growth over 24 scans and two package caches ready for review](docs/entropy.png)

*The preview uses fictional data and simplified window controls.*

Coding agents leave behind package caches, browser downloads, worktrees and long-running processes. Entropy shows what grew between scans, what might still be in use and what it would cost to rebuild.

## Install the Mac app and CLI

Build locally with macOS 26 and Xcode 26. The build signs the app locally for this Mac.

```sh
git clone https://github.com/noeltock/entropy.git
cd entropy
make install
make install-check
open ~/Applications/Entropy.app
```

The command lives at `~/.local/bin/entropy`. Add `~/.local/bin` to your shell’s PATH if needed. The app and CLI share a scanner and local receipts. Installing them leaves your agent skills alone.

## Review a scan

Choose **Scan Mac**. Select a source in the chart to isolate it, or click a point to compare scans. In **Worktrees**, measure private storage before estimating how much space a checkout occupies on its own.

Select one package cache and choose **Review plan → Check & move…**. Entropy checks the saved evidence, path, size, ownership, open files and recent changes. After you confirm the exact folder on your Mac, Entropy checks it again before moving it to Trash.

The app and CLI support eligible npm, pip, Yarn, Bun and CocoaPods caches. Other findings stay available for inspection. You can copy a review request for an agent without moving anything.

**Trash still uses disk space.** Receipts show the original location, the Trash destination when available and observed free space. Restore an item from Trash if needed. Entropy never empties Trash.

## Inspect disk usage

The app and CLI share five read-only diagnostics. Each command emits JSON. Reports can include local paths, project names and mount sources. Keep them private.

| View | Command | What it measures |
| --- | --- | --- |
| OrbStack | `entropy inspect containers` | Local container writable layers, volume usage, unique image bytes and unshared build cache. The Mac virtual disk includes guest data. Never add it to guest totals. |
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

## Install the standalone skill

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
