# Bash Golf Part 5

This is the fifth blog post about my Bash Golf series. This series is random Bash tips, tricks, and weirdnesses I have encountered over time. 

[2021-11-29 Bash Golf Part 1](./2021-11-29-bash-golf-part-1.md)  
[2022-01-01 Bash Golf Part 2](./2022-01-01-bash-golf-part-2.md)  
[2023-12-10 Bash Golf Part 3](./2023-12-10-bash-golf-part-3.md)  
[2025-09-14 Bash Golf Part 4](./2025-09-14-bash-golf-part-4.md)  

```

    '\       '\        '\        '\        '\                   .  .        |>18>>
      \        \         \         \         \              .         ' .   |
     O>>      O>>       O>>       O>>       O>>         .                 'o |
      \       .\. ..    .\. ..    .\. ..    .\. ..   .                      |
      /\    .  /\     .  /\     .  /\     .  /\    . .                      |
     / /   .  / /  .'.  / /  .'.  / /  .'.  / /  .'    .                    |
jgs^^^^^^^`^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^
                        Art by Joan Stark, mod. by Paul Buetow
```


## Table of Contents

* [⇢ Bash Golf Part 5](#bash-golf-part-5)
* [⇢ ⇢ `$RANDOM` in a subshell: Bash vs. zsh](#random-in-a-subshell-bash-vs-zsh)
* [⇢ ⇢ Collapsing functions](#collapsing-functions)
* [⇢ ⇢ Pseudo multi-dimensional arrays](#pseudo-multi-dimensional-arrays)
* [⇢ ⇢ Regular expressions with `=~` and `BASH_REMATCH`](#regular-expressions-with--and-bashrematch)
* [⇢ ⇢ Cleaning up on exit with `trap`](#cleaning-up-on-exit-with-trap)
* [⇢ ⇢ Sending all output to a log file with `exec`](#sending-all-output-to-a-log-file-with-exec)
* [⇢ ⇢ Better `set -x` traces with `PS4`](#better-set--x-traces-with-ps4)
* [⇢ ⇢ Tracing to a separate file with `BASH_XTRACEFD`](#tracing-to-a-separate-file-with-bashxtracefd)
* [⇢ ⇢ Quoting and transforming with `${var@...}`](#quoting-and-transforming-with-var)
* [⇢ ⇢ Timing with `SECONDS` and `EPOCHREALTIME`](#timing-with-seconds-and-epochrealtime)
* [⇢ ⇢ Keeping variables from pipelines with `lastpipe`](#keeping-variables-from-pipelines-with-lastpipe)
* [⇢ ⇢ Waiting for the next job with `wait -n`](#waiting-for-the-next-job-with-wait--n)
* [⇢ ⇢ Prompts with a timeout: `read -t`](#prompts-with-a-timeout-read--t)
* [⇢ ⇢ Two-way pipes with `coproc`](#two-way-pipes-with-coproc)
* [⇢ ⇢ Commands with commas](#commands-with-commas)
* [⇢ ⇢ Further reading](#further-reading)

## `$RANDOM` in a subshell: Bash vs. zsh

This one confused me for a while. Put `$RANDOM` into a command substitution inside a function and call it a few times. In Bash, you get a new number every time:

```bash
❯ bash -c 'foox() { echo $( echo $RANDOM ); }; foox; foox; foox'
2585
11777
26535
```

Now the same in zsh:

```
❯ zsh -c 'foox() { echo $( echo $RANDOM ); }; foox; foox; foox'
14980
14980
14980
```

Is zsh caching `$( ... )`? Nope. The subshell gets a copy of the parent's random number generator state, uses it, and throws it away. The parent never advanced its own state, so the next subshell starts from exactly the same spot again. Bash reseeds the generator in each subshell, zsh doesn't. The zsh manual even says so:

> The values of RANDOM form an intentionally-repeatable pseudo-random sequence; subshells that reference RANDOM will result in identical pseudo-random values unless the value of RANDOM is referenced or seeded in the parent shell in between subshell invocations.

So touching `$RANDOM` in the parent between the calls "fixes" it in zsh:

```
❯ zsh -c 'foox() { echo $( echo $RANDOM ); }; foox; : $RANDOM; foox; : $RANDOM; foox'
11717
16881
27041
```

Keep that in mind when you port a script from one shell to the other. And if you want proper randomness in Bash ≥5.1, use `$SRANDOM`. It's 32-bit and comes from the system's random source, not from a seeded generator:

```bash
❯ echo $SRANDOM
36752192
```

## Collapsing functions

A function can redefine itself when it runs. The Bash Hackers Wiki calls that a "collapsing function". Use it when a decision only has to be made once, e.g. whether to be verbose or not:

```bash
#!/usr/bin/env bash

chatter() {
    if [[ -n $VERBOSE ]]; then
        chatter() { echo "$@"; }
    else
        chatter() { :; }
    fi
    chatter "$@"
}

chatter 'first call'
declare -f chatter
chatter 'second call'
```

The first call checks `$VERBOSE`, replaces `chatter` with the right implementation, and then calls the new version with the original arguments. All later calls go straight to the new body, with no more checks:

```
❯ VERBOSE=1 ./chatter.sh
first call
chatter ()
{
    echo "$@"
}
second call
❯ ./chatter.sh
chatter ()
{
    :
}
```

The same trick works for lazy initialisation, e.g. a function that loads an expensive config only on its first call.

[Collapsing functions (Bash Hackers Wiki)](https://flokoe.github.io/bash-hackers-wiki/howto/collapsing_functions/)  

## Pseudo multi-dimensional arrays

Bash has no multi-dimensional arrays, but an associative array (Bash ≥4) takes any string as a key. And `0,1` is a perfectly fine string:

```bash
declare -A matrix
matrix[0,0]=10
matrix[0,1]=20
matrix[1,0]=30
matrix[1,1]=40

echo "Matrix element [1,1]: ${matrix[1,1]}"

for ((row = 0; row < 2; row++)); do
    for ((col = 0; col < 2; col++)); do
        printf '%4d' "${matrix[$row,$col]}"
    done
    echo
done
```

Output:

```
Matrix element [1,1]: 40
  10  20
  30  40
```

Don't forget the `declare -A`. Without it, Bash creates a normal indexed array and evaluates `0,1` arithmetically (the comma operator returns the last value), so `matrix[0,1]` and `matrix[1,1]` end up in the same slot!

## Regular expressions with `=~` and `BASH_REMATCH`

No need to call `grep` or `sed` to match a regex. `[[ ... =~ ... ]]` does POSIX extended regular expressions, and the capture groups end up in the `BASH_REMATCH` array:

```bash
log_entry='Error: Connection timed out at 14:25:30'
if [[ $log_entry =~ Error:\ (.+)\ at\ ([0-9:]+) ]]; then
    echo "Message: ${BASH_REMATCH[1]}"
    echo "Time: ${BASH_REMATCH[2]}"
fi
```

Output:

```
Message: Connection timed out
Time: 14:25:30
```

`BASH_REMATCH[0]` holds the whole match. All the escaped spaces are ugly, though. It's cleaner to put the regex into a variable. But don't quote the variable on the right side, because a quoted right side is matched as a literal string and not as a regex:

```bash
re='^Error: (.+) at ([0-9:]+)$'
[[ $log_entry =~ $re ]] && declare -p BASH_REMATCH
[[ $log_entry =~ "$re" ]] || echo 'quoted: no match'
```

Output:

```
declare -a BASH_REMATCH=([0]="Error: Connection timed out at 14:25:30" [1]="Connection timed out" [2]="14:25:30")
quoted: no match
```

## Cleaning up on exit with `trap`

I used `trap` already for the `mkdir` lock in part 4, but it deserves its own section. A trap on `EXIT` runs whenever the script ends: normal end, `exit`, an error with `set -e`, and in Bash also when you press Ctrl-C or `kill` the script. Only `kill -9` gets around it:

```bash
#!/usr/bin/env bash
set -e

tmp=$(mktemp)
trap 'rm -f "$tmp"; echo cleaned up >&2' EXIT

echo hi > "$tmp"
false        # set -e terminates the script here
echo never
```

Output:

```
cleaned up
```

The exit status of the script is still 1. One gotcha: a second `trap ... EXIT` doesn't add to the first one, it replaces it:

```bash
❯ bash -c 'trap "echo one" EXIT; trap "echo two" EXIT'
two
```

So keep all your cleanup in a single function and trap that one.

## Sending all output to a log file with `exec`

`exec` without a command doesn't replace the shell, it only applies the redirections to the shell itself. Combined with `tee` and process substitution (see parts 1 and 4), all further output of the script goes to the terminal and to a log file:

```bash
#!/usr/bin/env bash
exec > >(tee ./myscript.log) 2>&1

echo 'to stdout'
echo 'to stderr' >&2
```

Both lines show up on the terminal and in `myscript.log`. Use `tee -a` to append instead of overwriting the log. I'd use that for cron jobs or long-running provisioning scripts, where you want to look at the log afterwards.

There's one catch, which I only noticed while testing this post: `tee` runs in the background, and Bash doesn't wait for it. So the script can exit before `tee` has written everything. You see that when the output appears after your prompt is already back, or when the log is still incomplete right after the script finished. `$!` holds the PID of the process substitution, so with Bash ≥4.4 you can wait for it at the end:

```bash
#!/usr/bin/env bash
exec > >(tee ./myscript.log) 2>&1
tee_pid=$!

echo 'to stdout'
echo 'to stderr' >&2

# Close our end of the pipe, so tee sees EOF, and let it finish
exec >&- 2>&-
wait "$tee_pid"
```

## Better `set -x` traces with `PS4`

`set -x` prints every command before running it (see part 2). The `+` at the start of each line is the value of `PS4`, and `PS4` gets expanded before each line. So you can put the script name, line number and function into it:

```bash
#!/usr/bin/env bash
PS4='+ ${BASH_SOURCE##*/}:${LINENO}:${FUNCNAME[0]:-main}: '
set -x

greet() {
    local name=$1
    echo "Hello $name"
}

greet Paul
```

Output:

```
+ greet.sh:10:main: greet Paul
+ greet.sh:6:greet: local name=Paul
+ greet.sh:7:greet: echo 'Hello Paul'
Hello Paul
```

Much better for debugging a longer script than a wall of plain `+` lines. Mind the single quotes, so the variables expand at trace time and not when `PS4` is set.

## Tracing to a separate file with `BASH_XTRACEFD`

The `set -x` output goes to stderr by default, mixed with real error messages. Set `BASH_XTRACEFD` to a file descriptor, and the trace goes there instead:

```bash
#!/usr/bin/env bash
exec 5>./trace.log
BASH_XTRACEFD=5
set -x

echo 'normal output'
ls /nonexistent 2>/dev/null || true
```

The terminal shows only `normal output`, and `trace.log` contains:

```
+ echo 'normal output'
+ ls /nonexistent
+ true
```

## Quoting and transforming with `${var@...}`

Bash ≥4.4 has parameter transformation operators. They're like little built-in filters for variables. The ones for upper and lower case (`@U`, `@u` and `@L`) came later, with Bash 5.1:

```bash
file="my file's name.txt"
echo "${file@Q}"        # quoted for re-use as shell input
name=paul
echo "${name@U} ${name@u}"
upper=PAUL
echo "${upper@L}"
tabbed='col1\tcol2'
echo "${tabbed@E}"      # expand backslash escapes like $'...'
declare -a arr=(a 'b c')
echo "${arr[@]@Q}"
x=5
echo "${x@A}"           # an assignment statement recreating x
declare -i n=3
echo "${n@a}"           # the variable's attributes
```

Output:

```
'my file'\''s name.txt'
PAUL Paul
paul
col1	col2
'a' 'b c'
x='5'
i
```

I'd use `@Q` when printing a command for the user to copy and paste, or when passing something through `ssh`. `printf '%q'` does a similar job and works with older Bash versions too:

```bash
❯ printf '%q\n' "my file's name.txt"
my\ file\'s\ name.txt
```

## Timing with `SECONDS` and `EPOCHREALTIME`

`SECONDS` counts the seconds since the shell started. You can also assign to it, and it keeps counting from there. So for a quick stopwatch, there's no need to call `date`:

```bash
SECONDS=0
sleep 2
echo "took ${SECONDS}s"
```

Output:

```
took 2s
```

For more precision, Bash ≥5 has `EPOCHREALTIME`, the Unix time with microseconds (e.g. `1765612345.123456`). Bash can't do floating point (see part 1), but stripping the decimal separator gives you an integer in microseconds:

```bash
start=${EPOCHREALTIME/[^0-9]/}
sleep 0.25
end=${EPOCHREALTIME/[^0-9]/}
echo "took $(( (end - start) / 1000 ))ms"
```

Output:

```
took 251ms
```

Why `[^0-9]` and not just the dot? Because the separator depends on the locale, and with a German one it's a comma. `${EPOCHREALTIME/./}` then strips nothing, and Bash takes the comma in `1765612345,123456` as the comma operator and only calculates with the microseconds part. The result looks right until the clock ticks over to the next second!

## Keeping variables from pipelines with `lastpipe`

This is a classic:

```bash
count=0
printf 'a\nb\nc\n' | while read -r line; do ((count++)); done
echo "without lastpipe: $count"
```

It prints `0`, because each part of a pipeline runs in a subshell, the `while` loop included. The loop increments its own copy of `count`. `shopt -s lastpipe` runs the last part of the pipeline in the current shell instead:

```bash
shopt -s lastpipe
count=0
printf 'a\nb\nc\n' | while read -r line; do ((count++)); done
echo "with lastpipe: $count"
```

Output:

```
with lastpipe: 3
```

It only takes effect when job control is off, which is the default in scripts. In an interactive shell, use `while ... done < <(command)` instead.

## Waiting for the next job with `wait -n`

A plain `wait` waits for all background jobs. `wait -n` (Bash ≥4.3) returns as soon as any one of them finishes, and `$?` is that job's exit status:

```bash
#!/usr/bin/env bash
for secs in 3 1 2; do
    { sleep "$secs"; exit "$secs"; } &
done

for _ in 1 2 3; do
    wait -n
    echo "a job finished with status $?"
done
```

Output:

```
a job finished with status 1
a job finished with status 2
a job finished with status 3
```

With that, you get a poor man's job pool which never runs more than `max_jobs` jobs at once:

```bash
#!/usr/bin/env bash
max_jobs=2

for host in alpha beta gamma delta; do
    while (( $(jobs -rp | wc -l) >= max_jobs )); do
        wait -n
    done
    { sleep 1; echo "done: $host"; } &
done
wait
```

That runs the four one-second jobs in about two seconds instead of four. Good enough for many cases where you'd otherwise reach for `xargs -P` or GNU `parallel`.

## Prompts with a timeout: `read -t`

`read -t` gives up after the given number of seconds and returns a non-zero status. That's for scripts which should ask, but not wait forever when nobody is around:

```bash
if read -r -t 10 -p 'Continue? [y/N] ' answer; then
    echo "got: $answer"
else
    echo
    echo 'timed out, assuming no'
fi
```

So a script you started in a `tmux` session and forgot about doesn't sit there all night waiting for a `y`. It's no problem in a cron job either. Standard input is usually empty there, so `read` fails right away without waiting for the timeout, and you end up in the same `else` branch.

## Two-way pipes with `coproc`

A pipe goes one way. `coproc` starts a background process and gives you two file descriptors to it: `${NAME[1]}` to write to it and `${NAME[0]}` to read from it. That way you can keep a long-running helper around instead of starting it for every request. Here, `bc` does the floating point math which Bash can't:

```bash
coproc BC { bc -l; }

echo 'scale=3; 22/7' >&"${BC[1]}"
read -r result <&"${BC[0]}"
echo "pi-ish: $result"

echo 'sqrt(2)' >&"${BC[1]}"
read -r result <&"${BC[0]}"
echo "sqrt(2): $result"

kill "$BC_PID"
```

Output:

```
pi-ish: 3.142
sqrt(2): 1.414
```

One `bc` process, many calculations. Watch out, though: if the coprocess buffers its output, the `read` blocks forever. `bc` writes each result right away, but many other tools only do that when talking to a terminal.

## Commands with commas

Not really Bash, but a neat trick I picked up: give your own scripts in `~/bin` names starting with a comma, like `,backup` or `,deploy`. The comma is allowed in command names and I don't know of any system command starting with one (there's none in `/usr/bin` on my Fedora laptop), so there are no name clashes. And typing `,` followed by TAB lists all your own commands.

[Start all of your commands with a comma](https://rhodesmill.org/brandon/2009/commands-with-comma/)  

## Further reading

Some more links I collected along the way:

[Why zsh? (with lots of Bash vs. zsh differences)](https://www.arp242.net/why-zsh.html)  
[Bash-Oneliner: a big collection of one-liners](https://onceupon.github.io/Bash-Oneliner/)  
[A bit of Unix history: wildcard expansion and /etc/glob](https://utcc.utoronto.ca/~cks/space/blog/unix/EtcGlobHistory)  
["Making Hard Things Easy" by Julia Evans (Strange Loop 2023)](https://www.youtube.com/watch?v=30YWsGDr8mA)  

Other related posts are:

[2025-09-14 Bash Golf Part 4](./2025-09-14-bash-golf-part-4.md)  
[2023-12-10 Bash Golf Part 3](./2023-12-10-bash-golf-part-3.md)  
[2022-01-01 Bash Golf Part 2](./2022-01-01-bash-golf-part-2.md)  
[2021-11-29 Bash Golf Part 1](./2021-11-29-bash-golf-part-1.md)  
[2021-06-05 Gemtexter - One Bash script to rule it all](./2021-06-05-gemtexter-one-bash-script-to-rule-it-all.md)  
[2021-05-16 Personal Bash coding style guide](./2021-05-16-personal-bash-coding-style-guide.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
