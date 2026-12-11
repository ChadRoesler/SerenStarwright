# Seren Starwright

The thing that builds the vessel that sails by the Lodestar.

A TUI installer for the Seren stack - pick what you want, watch it install.
Works over SSH on a headless node - Jetson, DGX Spark or a NUC - which is the whole point.

```bash
bash starwright.sh
```

```
powershell -ExecutionPolicy Bypass -File .\starwright.ps1
```

It bootstraps its own venv, so there's nothing to install first.

---

## What's in here

| Path | What |
| --- | --- |
| `SerenStarwright/seren_starwright/` | the TUI |
| `SerenStarwright/services/` | per-service installers (memory, loci, margin, …), bash and PowerShell |
| `SerenStarwright/nodes/` | node preparation (Xavier / Orin Nano / DGX Spark) |
| `SerenStarwright/verify-powershell.ps1`, `test-starwright.py` | the checks CI runs |

Every script in `services/` and `nodes/` runs **standalone**. Starwright is a
front-end, not a gatekeeper - if you'd rather install one service by hand on a
box at 2am, do that:

```bash
bash services/bash/seren-memory-setup.sh --pypi --mcp --service
```

---

## One file, if you want it

```bash
bash build-starwright.sh        # -> dist/starwright.pyz  (~2.6MB)
```

A zipapp with Textual, Rich, **and every installer script** inside it. Copy that
one file to a bare machine with nothing but `python3` and run it:

```bash
python3 starwright.pyz
```

If there's a checkout nearby it uses those scripts (so your edits count). If
there isn't, it unpacks its bundled copy to `~/.seren-starwright/…` - a real,
printed, editable path, because the whole objection to bundling scripts into a
binary is losing the ability to read them when a box is misbehaving.

Needs a `python3` on the target. It does **not** bundle the interpreter, and
doesn't need to: every installer here already requires Python 3.10+, so a
machine without one can't install anything anyway.

---

## How Starwright knows what exists

There is **no service list in the TUI**. It runs `--describe` on every installer
it finds and builds the grid from the answers:

```console
$ bash services/bash/seren-memory-setup.sh --describe
{"schema_version":1,"name":"seren-memory","display":"Seren Memory",
 "description":"Episodic short, near, and long term memory","group":"brain",
 "accent":"#ff6e8a","default_port":7420,"extras":["corp","mcp"],
 "flags":["corp","host","mcp","port",...],"requires":[]}
```

Write a new `seren-symposium-setup.sh` that answers `--describe` and it appears
in the grid with **zero edits to Starwright**. That's deliberate: the previous
TUI carried a hardcoded table and it was wrong about `seren-margin`'s extras
within a day of them landing.

The same trick powers the rest of it - dependency resolution and install
ordering come from `requires`, the card colours come from `accent` (each taken
from that service's own web viewer, so the card you tick matches the UI you land
on), and the flag list is derived from the installer's own argument parser
rather than declared twice.

`recommends` sits beside `requires` for a service that is better with another
but works without it. The Corpus Callosum recommends Memory and Loci: either
alone works, both is best ("im a warning message not a cop"). A recommended
service is wired when it is installed or ticked, never pulled into a run, and
when none is there a yellow line under the group says so - Next still works.

### The two contracts

| Flag | Promise |
| --- | --- |
| `--describe` | one line of JSON on stdout, exit 0, **zero side effects** - no venv, no network, no Python required |
| `--json` | JSON Lines events on stdout while installing; human log to stderr; exit code unchanged |

Both are opt-in and invisible unless asked for. Run any installer normally and
it behaves exactly as it always did.

---

## One box, no cluster

A work computer with a Memory and a Loci on it does not need a Lodestar to stay
up to date. Add the Observatory and tick **just this box** on its row (it is
already ticked when everything the setup has listens on loopback): it listens on
this machine only, makes itself a token, and its viewer's **Updates** tab keeps
the services beside it current. From a shell it is `--just-this-box`
(`-JustThisBox`). Behind a proxy, tick corporate TLS too. Leave it off on a node
a Lodestar should see.

---

## Node preparation

```bash
bash nodes/seren-prepare-node.sh --all          # detect platform, install everything
bash nodes/seren-prepare-node.sh -l -k -d       # llama + kokoro + chromadb
bash nodes/seren-prepare-node.sh --platform spark -l
bash nodes/seren-prepare-node.sh -w --whisper-model small.en   # speech to text
bash nodes/seren-prepare-node.sh -l --llama-model qwen2.5-7b-q4_k_m.gguf
```

**Whisper** (`-w`) is whisper.cpp's `whisper-server`, staged from the release
like llama-server (SystemPrebuilts builds it with `--whisper`). It answers
OpenAI-style multipart POSTs at `/v1/audio/transcriptions` on port 8081. The
default model follows the box - base.en on an Orin Nano, small.en on a Xavier,
large-v3-turbo on a Spark - and `--whisper-model` picks another. It is the first
node service that writes `~/start_whisper.sh` / `~/stop_whisper.sh` and a
service manifest, so the node's Observatory (and Lodestar through it) can start,
stop and watch it.

**llama.cpp** (`-l`) and **Kokoro** (`-k`) register the same way:
`~/start_llama.sh` / `~/start_kokoro.sh`, their stop scripts, and manifests the
node's Observatory reads (llama on 8090 at `/v1/chat/completions`, Kokoro on
8880 at `/v1/audio/speech`). What llama serves is `~/seren-llama.env` -
`LLAMA_MODEL`, context, GPU layers, slots - written on first install and kept on
every reinstall, so swapping a model is an edit, not an install;
`--llama-model NAME|PATH` changes the model line (a bare name is looked up in
the models dir). Nothing is downloaded: put a `.gguf` in the models dir. These
are the BOX's services: their manifests live in `~/.seren/services`, which every
install's Observatory on the box reads beside its own roster.

Platform is auto-detected from `/etc/nv_tegra_release` (R35 → Xavier/jp5,
R36 → Orin Nano/jp6). The DGX Spark has no such file, so it's detected by other
signals - and since that detection is written from spec rather than from a
tested machine, **`--platform` overrides everything** and is the reliable path.

### Base prep is opt-in

The slow, machine-wide part - OS trim, CUDA, NVMe, swap, power profile, and the
`sudoers.d` drop-in - is **base prep**, and it is separate from installing a
component:

```bash
bash nodes/seren-prepare-node.sh -l -k -d --rename xavier-brain --trim-os --wipe-nvme   # first build of a box
bash nodes/seren-prepare-node.sh -m                               # add Ms.MoE, touch nothing else
bash nodes/seren-prepare-node.sh --prep                           # re-run prep on its own
```

The two irreversible parts of prep are opt-in by flag: `--trim-os` (remove the
desktop, docker and snap) and `--wipe-nvme` (wipe and reformat the NVMe,
whatever is on it). Without them prep skips the trim, keeps an ext4 NVMe as it
is and stops on a non-ext4 one. Prebuilt
artifacts come from the `SerenSystemPrebuilts` releases, tagged
`YYYYMMDD_<platform>` (`--tag 20260916_xavier-jp5` to pin one).

| | what happens |
| --- | --- |
| neither flag | prep runs **only** if this node has no record of ever being prepared |
| `--prep` | run it regardless |
| `--no-prep` | never run it, and say so loudly if the node has no prep record |

"Has this node been prepared" is read from state kept **on the machine**
(`~/.seren/node-state.json`), not from the checkout. It used to live in a
gitignored file next to the script, which meant it was absent from every fresh
clone and after every `.pyz` rebuild - so foundation re-ran in full and
`00_hostname` looked undone. Component phases still always re-run, on purpose:
you asked for them, so "make sure it's there" beats "skip work."

### Nothing renames your box unless you say so

**`--rename NAME` is the only thing that changes the hostname.** There used to be
no such flag: the name was *derived* from the service flags of that invocation,
so `-m` on a node called `xavier-llama-kokoro-chroma` computed `xavier-msmoe` and
applied it. Combined with the state file above, adding one component to a working
box renamed it.

`-H`/`--hostname` is now refused outright rather than silently ignored, so a
runbook still passing it fails loudly and tells you to use `--rename`.

### In the TUI: two doors, not one

The splash has **Install Node** and **Modify Node** where it used to have a
single "Prepare Node":

| | Install Node | Modify Node |
| --- | --- | --- |
| base prep | always runs | **not on the screen** |
| rename | optional field, blank = keep | **not on the screen** |
| components | yes | yes |
| emits | `--prep` (+ `--rename` if typed) | `--no-prep` |

Modify is greyed out on a node with no prep record, because Modify cannot create
one - the splash line tells you which state the node is in, so the choice is made
before any control is drawn.

That last part is the point. A mode picked *after* configuring still has to
render the dangerous widgets, and a checkbox left "rebuild the foundation of this
machine" one keystroke away from "add a component" on the same screen under the
same button. Modify cannot prep or rename because it has no control that says so.

---

## Development

```bash
bash starwright.sh --selftest                                    # the TUI suite
powershell -ExecutionPolicy Bypass -File .\verify-powershell.ps1  # PS checks
```

`test-starwright.py` drives the real TUI headless through Textual's pilot -
actual clicks, actual rendered geometry, no mocks. **Every test names the bug it
exists for**, and all of them shipped at least once.

`verify-powershell.ps1` checks parse, encoding, parameter shadowing, and the
`--describe` contract. Run it under `powershell.exe`, not `pwsh` - PowerShell 7
accepts syntax 5.1 rejects, so a pass under 7 proves nothing about 5.1.

### The quick dev loop

Every Seren checkout lives under one folder (`SerenCore/<Repo>/<Repo>/`).
`seren-dev-publish` builds all of them into one **dev wheelhouse** and every
card can install from it instead of a release:

```bash
bash seren-dev-publish.sh            # SerenCore/.dev-wheelhouse: one wheel per project,
                                     # starwright.pyz, SHA256SUMS, MANIFEST (git describe per wheel)
bash seren-dev-publish.sh --serve    # ...and serve it on :8765 for the nodes
.\seren-dev-publish.ps1 -Serve       # same thing from Windows

bash services/bash/seren-memory-setup.sh --local ../../.dev-wheelhouse     # a folder
bash services/bash/seren-memory-setup.sh --local http://devbox:8765        # over the LAN
```

In the TUI it is the *dev wheelhouse* field on the options screen; it beats a
release tag and PyPI. A card pointed at the house takes the newest wheel for
its own package and **pins every other `seren-*` wheel in the house** through a
pip constraints file, so a dev `seren-meninges` rides along with whichever
service you are testing. That pin is the whole trick: a dev build is a
pre-release (`2.4.1.dev3+g...`), which pip will not pick for a plain
`>=2.4.0` without `--pre`, and `--pre` would also drag in every third-party
release candidate on PyPI. An exact `==` on the dev version enables it for that
one package only.

Versions are whatever setuptools-scm says about the checkout - a dirty tree is
a `+d<date>` local version, a commit past the tag is a `.devN` - and nothing is
renamed to hide that. On a node, `starwright.pyz` from the served house plus
`--local http://devbox:8765` is the whole loop: pull, install, look, edit,
publish again.

### Two rules that are not style preferences

**`.sh` files must be LF.** CRLF in a shell script is a *parse error*, not a
tidiness issue. `.gitattributes` pins `*.sh text eol=lf`; `* text=auto` alone
does not, because it checks out native on Windows.

**`.ps1` files containing non-ASCII need a UTF-8 BOM.** Windows PowerShell 5.1
reads a BOM-less file as the ANSI codepage, and a multi-byte character inside a
quoted string terminates it early - the whole file fails to parse. Since the
banners here are full of box-drawing characters, this applies to nearly all of
them. `verify-powershell.ps1` catches it.

---

## License

AGPL-3.0-or-later. Same as the rest of the Seren stack.

Rip it and win. 🌭🔧

## What is already on this box

Every card records what it installed in `~/.seren/installed/<service>[@<instance>].json`:
version, port, venv, config, where it came from (PyPI, a release tag, a wheel, the dev
wheelhouse), never the token. Starwright reads that ledger and also scans `~/seren-*/`
for installs that predate it, deriving the same facts from the launcher every card has
always written. On the select screen each card says what is here (`installed v3.1.0 :7420`,
a second line per instance); the configure step warns when a port is held by something
already installed, says whether this run lands on top of an existing instance or beside it,
and fills in a dependency's address (the hippocampus gets the one installed Memory's url).

```bash
python seren-starwright.py --installed          # the ledger as a table
python seren-starwright.py --installed --json
```

The record also keeps the flags the card was run with (never a secret), so a
reinstall starts from them, and the account Windows says the service runs as,
which is not always the one that was asked for.

## What an install said

Every run from the TUI is kept, because "what did the service step print?" has
to have an answer the next day:

- **the run**, in `~/.seren/logs/install-<date>-<time>.log`: every card, in
  order, with each card's command line, its steps and warnings, its own output,
  and its exit code, a time on every line;
- **a copy of each card's part** in the logs folder of the install it belongs
  to (`<install root>/logs/`, or `<app dir>/logs/` in the old layout), beside
  that instance's service logs. One instance misbehaving is one folder to read.

The files hold exactly what the log pane showed: the same lines, with secrets
masked the same way. They are written as the run goes, so a crash mid-install
still leaves everything up to it. The last 20 of each are kept, and the run
ends by naming them. A log that cannot be written never stops an install.

## Setups

A setup is who or what a group of installs is for: your own brain, a local model's, a
project's. It has a name (the date when nobody gives one), an instance name its new
members take, a port base (each service sits at base plus its family offset, so two
setups never share a port), and its members. Setups live in `~/.seren/setups/<name>.json`
and every ledger record names the setup it belongs to.

On the select screen, tick **continue a previous setup** and pick one: the run becomes
"alter this setup". Members already installed reinstall in place with their flags
prefilled (tick vector on Loci to add sqlite-vec), new members get the instance, the port
and their wiring filled in. Leave the box unticked and name a new setup; on the family's
own band it is the default instance, on any other band the name becomes the instance so
it lives beside.

**Wiring feeds a dependent what it needs.** A card that depends on another is handed that
service's config path (`--memory-config`, `--loci-config`): the card reads the sibling's
url and bearer from the file itself, so no token ever crosses a command line. The sibling
is the one installed in the same run, else the setup's member, else the one installed
instance on the box. The callosum and the hippocampus cards take these on both engines.

**Recording what was found.** Installs the scan found under `~/seren-*/` but no installer
recorded show a **record N found installs** button: tick the ones that belong together,
name the setup, and they enter the ledger under it. The rest stay found and ignored.
