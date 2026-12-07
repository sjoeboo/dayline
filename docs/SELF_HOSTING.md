# Self-hosting Dayline Server

Dayline syncs through iCloud by default. If you'd rather keep your tasks on a server you run, Dayline Server is a
single container that holds each account's data and syncs the apps (PROJECT.md D47, §9). It can also give AI
assistants access to your tasks over MCP, if you turn that on.

- **Accounts are private.** Several people can have accounts on one server, but nobody can see anyone else's tasks.
- **Calendars stay on your devices.** The server never sees your calendars.
- **One file.** Everything lives in a SQLite file, `dayline.sqlite`, in the data volume.

## Run it

CI publishes a multi-arch image (amd64 and arm64) for every build of `main`:
`ghcr.io/sjoeboo/dayline-server`, tagged `latest`, with the build number (the same as the TestFlight build of the apps,
so you can pair them) and as `sha-<commit>`. Pin a build number in production and upgrade on purpose.

```bash
docker compose up -d        # from the repository root (or just compose.yaml); pulls the image
docker compose logs dayline # shows a one-time link that creates the administrator
```

Open that link within 24 hours and choose the administrator's username and password. If you'd rather set them up
front, set `DAYLINE_ADMIN_USERNAME` and `DAYLINE_ADMIN_PASSWORD` before the first start (they're only used while
there are no accounts).

Without Compose:

```bash
docker run -d --name dayline -p 8080:8080 -v dayline-data:/data \
  -e DAYLINE_PUBLIC_URL=https://dayline.example.com ghcr.io/sjoeboo/dayline-server:latest
```

To build the image yourself instead: `docker build -f Server/Dockerfile -t dayline-server .` from the repository root
(or `docker compose build`).

Upgrading: `docker compose pull && docker compose up -d`. The server migrates its database on start; back up first
([Back up](#back-up)).

### Put it behind HTTPS

The apps only sign in over HTTPS (plain HTTP works only for addresses on your own network, such as `localhost`,
`.local` names and private IP addresses), so put the server behind a reverse proxy that handles TLS. With
[Caddy](https://caddyserver.com):

```
dayline.example.com {
    reverse_proxy localhost:8080
}
```

Set `DAYLINE_PUBLIC_URL` to that address so invite links point at it.

`compose.yaml` publishes the server on `127.0.0.1` only, so a proxy on the same machine can reach it and nothing
else can: it speaks plain HTTP, and passwords and tokens must not cross the internet unencrypted. If the proxy runs
on another machine, or you only use Dayline on your own network, set `DAYLINE_BIND=0.0.0.0` in `.env`.

A [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) works too, and
needs no open ports. Cloudflare serves HTTPS, so keep secure cookies on. With `cloudflared` on the same machine,
pick any free port in a `.env` file next to `compose.yaml` (it's published on localhost only, as above):

```
DAYLINE_HOST_PORT=8787
DAYLINE_PUBLIC_URL=https://dayline.example.com
```

and point the tunnel's public hostname at `http://localhost:8787`. (If `cloudflared` runs in Compose, put it in the
same file and point it at `http://dayline:8080`; then the server needs no published port at all.)

## Settings

| Variable | Default | |
|---|---|---|
| `DAYLINE_PUBLIC_URL` | (from the request) | The address people use, for invite links and the MCP address |
| `DAYLINE_DATA_DIR` | `/data` | Where `dayline.sqlite` lives |
| `DAYLINE_PORT` / `DAYLINE_HOST` | `8080` / `0.0.0.0` | Where it listens |
| `DAYLINE_SECURE_COOKIES` | `true` | Set `false` only to try the web pages over plain HTTP on localhost |
| `DAYLINE_ADMIN_USERNAME` / `DAYLINE_ADMIN_PASSWORD` | | The first administrator (first start only) |
| `LOG_LEVEL` | `info` | `debug` logs every request |

## Use it

- **Add people:** Administration → Create invite link, and send them the link. Each link works once, for 7 days.
- **Connect the apps:** in Dayline, Settings → Sync & Privacy → Sync With → Dayline Server, then reopen Dayline and
  sign in with the server's address, or paste an invite link there to create the account. Each device syncs when it
  opens or comes to the front, a few seconds after a change, and every few minutes while it's open.
- **Devices:** the Account page lists signed-in devices and browsers; revoke one to sign it out.
- **Assistants (MCP):** an administrator turns on assistant access (Administration → Server). Then each person can
  create a token on their Account page, read-only or allowed to change tasks, and give it with the MCP address
  (`<public URL>/mcp`) to their assistant. See [Assistants](#assistants-mcp) below.

## Moving from iCloud

Your tasks come with you. Dayline keeps one store on each device whichever sync you use, so when a device first syncs
with the server it uploads everything it has: tasks, lists, folders, tags, completions and synced settings. Other
devices then merge with it by each item's identity, so nothing is duplicated.

1. On one device, ideally the one you use most, choose Settings → Sync & Privacy → Sync With → Dayline Server, reopen
   Dayline and sign in. Wait for "Synced".
2. Do the same on each other device. Switch them all: a device left on iCloud keeps syncing with iCloud only, and the
   two sets drift apart.

On a device's first sync, where the server already has a value for a setting, a tag list or subtasks, the server's
value wins; tasks and lists keep whichever edit is newest. Your iCloud copy stays as it was, so switching back later
picks up iCloud's data, not the server's changes since.

## Assistants (MCP)

The endpoint speaks MCP over Streamable HTTP. Give your assistant the address and the token as a bearer token, for
example:

```bash
claude mcp add --transport http dayline https://dayline.example.com/mcp --header "Authorization: Bearer dlm_…"
```

| Tool | Does | Token |
|------|------|-------|
| `list_tasks` | Open tasks for today, overdue, upcoming (14 days), inbox or all; or completed ones. Optionally one list | read |
| `search_tasks` | The app's search: words, `#list`, `@tag`, `!1`–`!3`, `due:week`, `is:done`… | read |
| `list_lists` | Folders, lists with open counts, tags | read |
| `add_task` | Quick-add text, as typed in the app: `Call mom tomorrow 5pm #Family !2 every week` | write |
| `complete_task` | Completes a task; a repeating task moves to its next date | write |
| `reschedule_task`, `move_task`, `set_priority`, `tag_task` | What they say | write |
| `undo_change` | Takes back a change by its `change_id` | write |

Pass your time zone (`timezone`, e.g. `Europe/London`) so "today" is yours. Assistants can't delete anything. Each
change is listed on your Account page under Recent assistant changes, with an Undo button; undoing keeps any edit made
since, by you or another device. Revoking the token stops the assistant at once.

## Back up

Back up the data volume. For a consistent copy while the server runs, use SQLite's backup command:

```bash
docker compose exec dayline sh -c 'sqlite3 /data/dayline.sqlite ".backup /data/backup.sqlite"'
```

(The image doesn't include the `sqlite3` tool; copying the volume while the container is stopped works too.) Each
person can also export their own tasks from the app (Settings → Data → Export).

## What's stored

Per account: every change the account's devices have synced (the operation log), a log of assistants' changes (for
undo), plus the account's username, its bcrypt-hashed password and hashes of its tokens. Changes are kept, not compacted, so the file grows slowly over
time. Deleting an account deletes all of it.

## Develop

```bash
swift test --package-path Server
docker build -f Server/Dockerfile --target test .   # the same tests on Linux
DAYLINE_DATA_DIR=/tmp/dayline DAYLINE_SECURE_COOKIES=false swift run --package-path Server dayline-server
```
