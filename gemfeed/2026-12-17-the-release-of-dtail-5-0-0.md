# The release of DTail 5.0.0

> Published at 2026-12-17T22:00:00+02:00

I have just released DTail 5.0.0. Since 4.0.0 in early 2022 there were only smaller 4.x releases (CSV support, configurable SSH algorithms, and a bunch of maintenance releases), so this is the first big one in a while. It's the biggest release since I started the project. There's a new wire protocol, `dtail` got an interactive mode, `dmap` got a query builder with Tab completion, the clients show how far they've read, and programs (including LLM agents) can drive a session through a JSON control channel. On top of that, a lot of things got faster. In my benchmarks against 4.3.4 it's between 5x and 29x faster, depending on the workload.

DTail (distributed tail) is the tool I wrote to follow, cat, grep and MapReduce log files on many servers at once over SSH. If you haven't heard of it, the first post below explains the idea.

[DTail - The distributed log tail program](./2021-04-22-dtail-the-distributed-log-tail-program.md)  

You can find the code and the release here:

[(official)](https://github.com/mimecast/dtail)  
[Release notes of v5.0.0](https://github.com/mimecast/dtail/releases/tag/v5.0.0)  
[(my personal fork)](https://github.com/snonux/dtail)  

```
                              ,_---~~~~~----._
                        _,,_,*^____      _____``*g*\"*,
  ____ _____     _ _   / __/ /'     ^.  /      \ ^@q   f
 |  _ \_   _|_ _(_) |   @f | @))    |  | @))   l  0 _/
 | | | || |/ _` | | |  \`/   \~____ / __ \_____/    \
 | |_| || | (_| | | |   |           _l__l_           I
 |____/ |_|\__,_|_|_|   }          [______]           I
                        ]            | | |            |
                        ]             ~ ~             |
                        |                            |
                         |                           |
```

## Table of Contents

* [⇢ The release of DTail 5.0.0](#the-release-of-dtail-500)
* [⇢ ⇢ Interactive dtail](#interactive-dtail)
* [⇢ ⇢ ⇢ Tab completion from the servers](#tab-completion-from-the-servers)
* [⇢ ⇢ The dmap query builder](#the-dmap-query-builder)
* [⇢ ⇢ Read progress](#read-progress)
* [⇢ ⇢ A JSON control channel for programs and agents](#a-json-control-channel-for-programs-and-agents)
* [⇢ ⇢ Letting an agent drive DTail](#letting-an-agent-drive-dtail)
* [⇢ ⇢ It's a lot faster](#it-s-a-lot-faster)
* [⇢ ⇢ Changes on the server side](#changes-on-the-server-side)
* [⇢ ⇢ ⇢ Shared reads](#shared-reads)
* [⇢ ⇢ ⇢ Journal reads](#journal-reads)
* [⇢ ⇢ ⇢ Scheduled jobs that don't lie](#scheduled-jobs-that-don-t-lie)
* [⇢ ⇢ ⇢ Connecting to many servers](#connecting-to-many-servers)
* [⇢ ⇢ Correctness and hardening](#correctness-and-hardening)
* [⇢ ⇢ Upgrading: what breaks](#upgrading-what-breaks)
* [⇢ ⇢ Documentation](#documentation)
* [⇢ ⇢ What's next?](#what-s-next)

## Interactive dtail

This is my favourite new feature. Until now, when I wanted to change the filter of a running `dtail`, I had to hit Ctrl-C and start it again, which reconnects to every server. With hundreds of servers, that takes a moment. Now `dtail` opens a small control prompt when it runs in a terminal, and the SSH sessions stay open while I change things:

```
% dtail --servers app01 --files /var/log/app.log --grep ERROR
:reload --grep WARN
:query from STATS select count($line) group by $hostname
:tail
```

`:reload` changes the workload with the same flags you'd give on the command line (`--files`, `--grep`, `--before`, `--after`, `--max` and so on). `:query` turns the running tail into a MapReduce query over the lines arriving from then on, and `:tail` goes back to following lines. `:show` prints what the session is currently doing, and `:quit` ends it. If a command is rejected (say, a query that doesn't parse), the running workload just carries on unchanged.

[![Interactive dtail: reload, query, tail and show](./the-release-of-dtail-5-0-0/dtail-interactive.gif "Interactive dtail: reload, query, tail and show")](./the-release-of-dtail-5-0-0/dtail-interactive.gif)  

Some details I like:

* Typing pauses the output, so log lines don't scroll away under the cursor. An empty line also pauses and resumes it.
* The prompt has history (Up and Down), syntax highlighting, and an optional vi mode with `--edit-mode vi`.
* Alt-E opens the current line in `$VISUAL` (or `$EDITOR`), which is handy for long queries.
* In a pipe, a redirection, cron or a script, nothing changes: `dtail` stays non-interactive there. `--no-interactive` turns it off in a terminal too.

`dcat`, `dgrep` and `dmap` can get the same session with `--interactive-query`. They then stay connected after the workload is done, and you can `:reload` them with other files or another regex.

### Tab completion from the servers

The prompt completes commands and flags, but the nicer part is that it asks the servers. Inside `--files`, Tab completes remote file paths (only the ones your user is allowed to read). In a query, Tab walks you through `from`, the table, `select`, `where`, `group by`, `order by` and `limit`, using the tables and fields that `dserver` found in your actual log files. `:fields` lists them with sample values, and `:probe` asks the servers again.

[![Tab completion of remote paths, :fields and a guided query](./the-release-of-dtail-5-0-0/interactive-completion.gif "Tab completion of remote paths, :fields and a guided query")](./the-release-of-dtail-5-0-0/interactive-completion.gif)  

Behind this is a new `PROBE` command in the protocol. The servers sample the files, run them through the log format parsers and report back what they found. While Tab waits for an answer, the output stays on hold, so the completion doesn't get mixed up with log lines.

## The dmap query builder

I never remember the exact field names of a log format, so I usually ended up running `dmap` three or four times until the query was right. Now, when you start `dmap` in a terminal without `--query`, it doesn't fail anymore. It opens a query builder instead:

```
% dmap --servers app01 --files /var/log/app.log
No query given: build one and press Enter to run it. Tab guides through the
query, :fields lists the tables and fields found, :help helps, :quit leaves
without running.
query>
```

Tab guides you through the query with the tables and fields of your logs. Enter runs it, and `dmap` exits with the result, as if you had passed it with `--query`. With `--no-interactive`, a missing query is still an error, so scripts behave as before.

[![The dmap query builder](./the-release-of-dtail-5-0-0/dmap-query-builder.gif "The dmap query builder")](./the-release-of-dtail-5-0-0/dmap-query-builder.gif)  

## Read progress

Grepping through a few hundred gigabytes of compressed logs takes a while, and so far DTail gave you no idea how long. Now every `dserver` reports how many bytes it has read, and the client adds up the reports of all servers. You see it in the `STATS` lines the client logs anyway, or with `--progress` as separate `PROGRESS` lines on stderr:

```
% dgrep --servers serverlist.txt --files '/var/log/app/*.log.gz' --regex ERROR \
    --plain --progress > errors.txt
PROGRESS|bar=[######--------------]|progress%=30.0|progress=1.20GiB/4.00GiB|rate=85.30MiB/s|eta=35s|files=3/10|reporting=2/2|bytes=1288490188|total=4294967296
...
PROGRESS|bar=[####################]|progress%=100.0|progress=4.00GiB/4.00GiB|rate=86.10MiB/s|eta=0s|files=10/10|reporting=2/2|bytes=4294967296|total=4294967296
```

Because the progress goes to stderr, stdout still only has the data. So you can pipe the matches into `wc -l` or a file and still watch the ETA. It works for `dcat`, `dgrep` and `dmap`, for compressed files (counted with their size on disk) and for logs that are still being written to. `dtail` following a file has no end, and `journal:` units and stdin have no known size, so those don't report progress.

[![dgrep with context lines, and --progress over gzip archives](./the-release-of-dtail-5-0-0/dgrep.gif "dgrep with context lines, and --progress over gzip archives")](./the-release-of-dtail-5-0-0/dgrep.gif)  

Here's `dmap`: first a normal query, then one that writes a CSV outfile, and then a query with `--progress` over about 330 MiB of gzip archives spread across six servers:

[![dmap with an outfile and with --progress](./the-release-of-dtail-5-0-0/dmap.gif "dmap with an outfile and with --progress")](./the-release-of-dtail-5-0-0/dmap.gif)  

And `dcat` during a rollout, to see which app version runs where:

[![dcat with --progress](./the-release-of-dtail-5-0-0/dcat.gif "dcat with --progress")](./the-release-of-dtail-5-0-0/dcat.gif)  

## A JSON control channel for programs and agents

The interactive mode is for people at a terminal. `--control json` gives the same features to a program. The program sends one JSON request per line and gets exactly one JSON line back for each, and the SSH connections stay open between requests. I built it mainly for LLM agents: an agent can ask for the fields of the logs, run a query, read the result as data and then refine the query, all in one session, without scraping terminal output.

```
% mkfifo ctl.in
% dmap --servers servers.txt --files '/var/log/app/*.log' --trustAllHosts \
    --control json --control-in ctl.in --control-out ctl.out > data.txt &
% echo '{"id":1,"cmd":"fields"}' > ctl.in
% echo '{"id":2,"cmd":"query","query":"from STATS select $hostname,max($goroutines) group by $hostname"}' > ctl.in
% echo '{"id":3,"cmd":"quit"}' > ctl.in
```

The response to request 2 looks like this (shortened):

```
{"id":2,"ok":true,"result":{"query":"from STATS select ...","columns":["$hostname","max($goroutines)"],
 "rows":[["web01","41"],["web02","38"]],"rowsTotal":2,"final":true,"status":0,
 "read":{"bytes":1288490188,"total":1288490188,"files":4,"filesTotal":4,"reporting":2,"servers":2}}}
```

There are also `list` (remote paths), `complete` (what Tab would do), `reload`, `tail`, `show`, `pause` and `resume`. Long queries send `progress` events in between. And a one-shot request doesn't even need a FIFO:

```
% echo '{"id":1,"cmd":"fields"}' | dmap --files app.log --control json 2>&1 >/dev/null
```

## Letting an agent drive DTail

The control channel is the plumbing. To make it usable from a coding agent, the repository ships a `dtail` agent skill in `docs/skill/dtail/`. Copy that directory into your agent's skills directory (for Claude Code that's `~/.claude/skills/`), and you can ask in plain words:

```
/dtail which services had the most 5xx responses today in /var/log/app/*.log on the servers in servers.txt?
/dtail grep the gzip archives on web01 to web04 for "timeout talking to db" and tell me when it started
/dtail what fields are in the STATS lines of /var/run/dserver/log/*.log?
/dtail set up a dserver on this box that lets the ops group read /var/log/nginx
```

Most of the skill is a list of rules for the agent:

* It asks first whether it should run the commands itself, or only tell you what to type. The second way keeps large outputs out of the agent's context (and your token bill).
* It doesn't guess which servers you mean. No `--servers` means serverless mode on the local machine, not "all hosts".
* It doesn't guess table and field names. It opens a `dmap --control json` session, asks for `fields`, then sends `query` requests and reads the results as JSON. A query that's wrong gets refined in the same session, without reconnecting.
* For long `dcat`, `dgrep` and `dmap` runs it passes `--progress`, runs the command in the background and shows you the progress bar and ETA about every 10 seconds, instead of going quiet for minutes.
* It bounds `dtail` with `--shutdownAfter` and passes `--no-interactive`, so it never leaves a client waiting for a terminal.
* Before it calls a result complete, it checks the exit status and the WARN lines, and it tells you which hosts and paths it queried and what failed. A subset of hosts answering isn't a fleet-wide answer.

The rest of the skill is reference material: every client flag, the query language, the log formats, `dserver` setup and configuration, scheduled jobs and how to develop DTail itself. The agent only loads the part it needs for the task.

[The dtail agent skill](https://github.com/mimecast/dtail/blob/master/docs/skill/dtail/SKILL.md)  

## It's a lot faster

I spent a good part of this release on the hot paths. The client's receive loop, the MapReduce line parser and the batching don't allocate per line anymore, `cat` and `grep` hand out borrowed line slices instead of copies, SSH output writes are coalesced, and the file logger batches its writes. `make pgo` builds with Profile-Guided Optimization, and the new `dtail-tools` binary runs benchmarks and collects CPU and memory profiles.

I measured 5.0.0 against the upstream 4.3.4 code on the same machine (8 CPUs, `GOMAXPROCS=4`), five runs each, caches dropped before every run. Medians in seconds:

```
Mode        Workload               4.3.4    5.0.0   Speedup
----------  ---------------------  -------  ------  -------
Serverless  Cat, 100 MiB            2.709   0.156    17.3x
Serverless  Cat, 1 GiB             26.018   1.200    21.7x
Serverless  Grep, low matches       1.085   0.142     7.6x
Serverless  Grep, high matches      1.162   0.118     9.9x
Serverless  Map aggregate           6.140   0.660     9.3x
SSH         Cat, 100 MiB            7.641   0.262    29.1x
SSH         Grep, low matches       1.408   0.162     8.7x
SSH         Grep, high matches      1.990   0.163    12.2x
SSH         Map count               6.196   0.540    11.5x
SSH         Map aggregate           6.256   0.674     9.3x
SSH         Follow, 10 MiB burst    0.812   0.155     5.2x
```

CPU time went down even more: the SSH cat of 100 MiB used about 19.8 CPU seconds with 4.3.4 and 0.75 with 5.0.0. Memory is about the same. These numbers are from one host, so take the ratios with a grain of salt. On a VM with a slow clock source, an earlier run showed even bigger differences. The full report with all the caveats is in the repository:

[Benchmark report: DTail 5.0.0 versus upstream](https://github.com/mimecast/dtail/blob/master/docs/reports/upstream-benchmark-2026-11-11.md)  

## Changes on the server side

### Shared reads

When ten people tail the same log file on the same server, `dserver` used to open it ten times. Now sessions following the same file share one reader. Each session still passes its own permission check and filters its lines itself. A slow session that falls too far behind gets its own reader and rejoins the shared one once it has caught up, so one slow client doesn't hold up the others. Scheduled jobs that start together on the same files share a one-shot read in the same way. If you don't want this, `Server.SharedReadsDisable: true` turns it off.

### Journal reads

On Linux with systemd, the clients can now read a unit's journal instead of a file:

```
% dcat --servers server1 --files 'journal:nginx.service'
```

A one-shot read (`dcat`, `dgrep`, `dmap`) reads the current journal once, and `dtail` follows it. The read permissions apply here too: a `readfiles` rule has to match the `journal:` target as a whole.

### Scheduled jobs that don't lie

Scheduled MapReduce jobs got quite a few fixes. A failed job doesn't write an empty or half-written outfile anymore, failed runs are retried with backoff, and DST changes and date placeholders in file names are handled correctly now. Jobs on the same files run in bounded waves instead of all at once.

### Connecting to many servers

When a client connects to many servers at once, some SSH handshakes fail now and then with an EOF or a timeout. The clients now adapt to that: on a transient failure they halve the number of concurrent connects, and then slowly raise it again. A one-shot `dcat`, `dgrep` or `dmap` also retries a host that failed transiently. It moves the host to the end of the queue, connects to the other servers first, and then tries it twice more. Authentication failures and host key problems are never retried.

## Correctness and hardening

Not everything in 5.0.0 is shiny. A lot of the work went into the plumbing, and some of it fixed bugs that were there for years:

* MapReduce: compound group keys could collide, and a delimiter inside a key or value could break the result. Both are fixed. `NaN` and `Inf` are rejected, `avg` and the percentiles compute what they should, quoted CSV fields stay intact, and groups are never silently dropped when a session ends. The query and log format parsers are fuzz-tested now.
* Lines over 1 MiB are split into pieces, and the client gets a warning. Follow reads drain a file before it gets rotated, gzip files can be followed, and file paths with spaces and commas work.
* Shutdown is graceful: the output is drained before a session is torn down, and the aggregate flushes are synchronized with the end of a session. I no longer wonder whether the last lines made it to my screen.
* A lot of I/O errors that were silently ignored are now reported. File logging is failure-safe now.
* SSH usernames are validated, and the auth-key fast reconnect is restricted to regular users.
* Under the hood, the global loggers and the global runtime configuration are gone, replaced by dependency injection. The server and client packages are decoupled, and the linter is enforced. That's more boilerplate here and there, but much easier to change without breaking things.
* Go 1.26 and updated dependencies, including `golang.org/x/crypto`.

## Upgrading: what breaks

5.0.0 is a major release, and a few things are not backwards compatible:

* The wire protocol is now 5.0, so upgrade the clients and all `dserver` instances together. A 5.0 client refuses a 4.x server. The new protocol escapes its frame delimiter, so a `0xAC` byte inside a UTF-8 log line no longer splits a message in two.
* `dcat` and `dgrep` have stricter exit statuses: `2` when a file couldn't be read (missing or not permitted), and `1` when a connection failed or a session was cut short. With several servers, the highest status wins. Note that `dgrep` still exits `0` when nothing matched, unlike `grep`.
* A changed SSH host key is now refused, even with `--trustAllHosts`. Pass `--trustChangedHostKeys` if you know why the key changed. Keys marked `@revoked` are never trusted.

[Exit statuses of dcat and dgrep](https://github.com/mimecast/dtail/blob/master/docs/exit-statuses.md)  

## Documentation

The docs got restructured, with a quick start, one page per topic (interactive mode, control channel, read progress, read permissions, scheduled jobs, client connections, exit statuses) and re-recorded GIFs. All the animations in this post come from there. If you want to try DTail, the quick start is the place to begin:

[DTail Quick Start](https://github.com/mimecast/dtail/blob/master/docs/quickstart.md)  
[DTail documentation](https://github.com/mimecast/dtail/blob/master/docs/README.md)  

## What's next?

Honestly, after this release I'd like to use DTail for a while rather than add more to it. The interactive mode and the control channel are new, so I expect some rough edges to show up once more people use them. If you find one, or if you have an idea or a patch, let me know.

E-Mail your comments to `paul@nospam.buetow.org` :-)

Other related posts are:

[2026-12-17 The release of DTail 5.0.0 (You are currently reading this)](./2026-12-17-the-release-of-dtail-5-0-0.md)  
[2023-09-25 DTail usage examples](./2023-09-25-dtail-usage-examples.md)  
[2022-10-30 Installing DTail on OpenBSD](./2022-10-30-installing-dtail-on-openbsd.md)  
[2022-03-06 The release of DTail 4.0.0](./2022-03-06-the-release-of-dtail-4.0.0.md)  
[2021-04-22 DTail - The distributed log tail program](./2021-04-22-dtail-the-distributed-log-tail-program.md)  

Thanks!

Paul

[Back to the main site](../)  
