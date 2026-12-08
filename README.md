# rKTs

Code of [rKTs](https://www.rkts.org) (Resources for Kanjur & Tanjur Studies) and its Mongolian dictionary
([rkts.org/mng/](https://www.rkts.org/mng/)), packaged as Docker containers. The site is read-only: it shows the data,
nobody logs in or edits anything through it.

The code lives here, the data in two separate repositories:

| Repository | Content |
|---|---|
| [rktsistb/rkts_code](https://github.com/rktsistb/rkts_code) (this one) | pages, scripts, PHP, container setup |
| [rktsistb/rkts_data](https://github.com/rktsistb/rkts_data) | rKTs data: catalogs, collections, etexts, notes, … (~7 GB on disk) |
| [rktsistb/mng_data](https://github.com/rktsistb/mng_data) | dictionary data: entries, indices, grammar (~1 GB on disk) |

The page scans of the dictionaries (about 4 GB) are not in a repository: on the server they are a plain folder.

```
browser → nginx (pages, data files, scans) → php-fpm (the PHP pages)
                    └── data: read-only checkouts of rkts_data and mng_data, the scans folder
```

## What is where

| Path | Content |
|---|---|
| `src/` | the site: `index.html`, `pages/`, `tools/`, `more/`, the dictionary in `mng/` |
| `vendor/` | list of third-party libraries (Bootstrap, Leaflet, fonts, …), served from `/vendor/` |
| `docker/` | configuration of nginx, PHP and the data sync |
| `docker-compose.yml` | the stack; `docker-compose.override.yml` adds the parts for local development |
| `tests/` | smoke tests |

## Running it locally

Needs [Git](https://git-scm.com/) and Docker: on Windows and macOS
[Docker Desktop](https://www.docker.com/products/docker-desktop/), on Linux Docker Engine with the compose plugin.
About 10 GB of free disk space for the two data repositories.

Clone the three repositories next to each other, and create an empty folder `mng_scans` for the page scans (without
scans the dictionary works, it just shows no page images). `core.autocrlf=false` keeps the files exactly as they are
in git (on Windows, git would otherwise change line endings).

Linux / macOS:

```sh
mkdir rkts && cd rkts
git clone -c core.autocrlf=false https://github.com/rktsistb/rkts_code.git
git clone -c core.autocrlf=false https://github.com/rktsistb/rkts_data.git
git clone -c core.autocrlf=false https://github.com/rktsistb/mng_data.git
mkdir mng_scans
cd rkts_code
cp env/example_docker.env .env
```

Windows (PowerShell):

```powershell
mkdir rkts; cd rkts
git clone -c core.autocrlf=false https://github.com/rktsistb/rkts_code.git
git clone -c core.autocrlf=false https://github.com/rktsistb/rkts_data.git
git clone -c core.autocrlf=false https://github.com/rktsistb/mng_data.git
mkdir mng_scans
cd rkts_code
Copy-Item env\example_docker.env .env
```

The copied `.env` already points to these three folders (`RKTS_DIR`, `MNG_DIR`, `MNG_SCANS_DIR`, relative to
`rkts_code`). Change the paths only if yours are elsewhere (forward slashes also on Windows).

Then, on both systems:

```sh
docker compose up --build
```

The site runs at http://127.0.0.1:8092/, the dictionary at http://127.0.0.1:8092/mng/. Stop it with `Ctrl+C`, or
`docker compose down` from another terminal.

### Working on the code

The local setup mounts the site's files into the containers (`docker-compose.override.yml`): changes to
`index.html`, `pages/`, `tools/`, `more/`, the dictionary's pages and the nginx configuration show up on the next
reload, without a rebuild. If a change doesn't show up, run `docker compose restart` (some editors replace a file
when saving, which a container doesn't notice for single mounted files). Rebuild (`docker compose up --build`)
after changing anything in `vendor/`, `docker/php/` or the `Dockerfile`, or after adding a new file outside those
folders.

New PHP pages have to be allowed in `docker/nginx/nginx.conf` (one `location = /path/page.php` line, like the
existing ones); every other `.php` URL answers 404. Files that are only included by other PHP files need no entry.

### Third-party libraries (`/vendor/`)

The site loads no scripts, styles or fonts from other servers (CDNs); the browser blocks them. Every library in
`vendor/package.json` is copied whole into `/vendor/<package>/`, so a CDN path maps directly:
`https://cdn.jsdelivr.net/npm/<package>@<version>/<path>` becomes `../vendor/<package>/<path>`.

To add or update a library, change `<package>@<version>` and run the command below, then commit
`vendor/package.json` and `vendor/package-lock.json` and rebuild. No local Node.js needed.

Linux / macOS:

```sh
docker run --rm -v "$PWD/vendor:/v" -w /v node:26-trixie-slim npm install --package-lock-only --save-exact <package>@<version>
```

Windows (PowerShell):

```powershell
docker run --rm -v "${PWD}\vendor:/v" -w /v node:26-trixie-slim npm install --package-lock-only --save-exact <package>@<version>
```

### Updating the data

The data checkouts are ordinary git repositories: `git pull` in `rkts_data` or `mng_data` and reload the page.
Changes to the data are made and committed there, not here. Scans are plain files: put them into `mng_scans`, one
folder per dictionary (`Bawden/`, `Lessing/`, …).

## Tests

Smoke tests: they check that the site is up, not what it shows. Status codes, every PHP page runs without errors,
every `/vendor/` file the pages use exists, and the stack's own rules (unknown PHP files 404, GET only, security
headers). No content checks, so changing the pages doesn't break them.

There are two ways to run them. They are shell scripts: on Linux and macOS they run directly, on Windows in WSL
(Windows Subsystem for Linux).

| | `tests/smoke.sh <url>` | `tests/run.sh` |
|---|---|---|
| tests | a stack that is already running, e.g. your local one | images built from your working tree, in a stack set up like a server |
| setup | yours: dev mounts, real data | production compose file, empty data directories, own port; removed afterwards |
| use | quick check while working | before pushing; CI runs it on every push |

```sh
tests/smoke.sh http://127.0.0.1:8092      # your running local stack
tests/run.sh                              # builds the images, tests them, cleans up
```

On Windows, set up WSL once:

1. In PowerShell as administrator: `wsl --install` (installs Ubuntu), then restart Windows and create the Linux user
   it asks for.
2. In Docker Desktop: *Settings → Resources → WSL integration*, switch on Ubuntu.
3. Open *Ubuntu* from the Start menu. Your Windows drives are under `/mnt/`, e.g.:

```sh
cd /mnt/c/Users/<you>/rkts/rkts_code
tests/run.sh
```

CI runs the same test on every push. On `main` it then pushes the tested images to Docker Hub as
`rktsistb/rkts-istb:{nginx,php,sync}-<commit>`.

## Running it on a server

`docker-compose.yml` is a Docker Swarm stack file; its variables are described in `env/example_docker.env`. `sync`
clones `rkts_data` and `mng_data` into two empty directories owned by `RKTS_SYNC_UID` (default 10002:10002) and
keeps them up to date. The scans folder only has to be readable.

```sh
set -a; . ./stack.env; set +a          # docker stack deploy does not read .env files
docker stack deploy -c docker-compose.yml rkts
```
