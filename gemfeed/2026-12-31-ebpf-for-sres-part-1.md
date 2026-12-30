# eBPF for SREs - Part 1: what BPF is, and bpftrace

> Published at 2026-12-31T00:00:00+02:00

I put together a 50-minute talk about eBPF for SREs: what it is, why you can run it on production boxes, what it costs, and how to build small tools with it that are ready before the incident starts. This series is the written version. The slides, the speaker notes and 13 runnable examples are all in one repository, and every example is tested on Rocky Linux 9.9.

This first part covers the basics: what BPF is, what the verifier does and doesn't protect you from, where you can attach a program, and just enough bpftrace to read a one-liner. It ends with the catch that the other two parts are about.

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace (You are currently reading this)](./2026-12-31-ebpf-for-sres-part-1.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  
[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-03-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  

[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  
[The deck as a PDF](https://github.com/snonux/ebpf-for-sres/blob/main/presentation/ebpf-for-sres.pdf)  

## Table of Contents

* [⇢ eBPF for SREs - Part 1: what BPF is, and bpftrace](#ebpf-for-sres---part-1-what-bpf-is-and-bpftrace)
* [⇢ ⇢ The question](#the-question)
* [⇢ ⇢ Small programs the kernel runs when something happens](#small-programs-the-kernel-runs-when-something-happens)
* [⇢ ⇢ ⇢ BPF or eBPF?](#bpf-or-ebpf)
* [⇢ ⇢ ⇢ The VM](#the-vm)
* [⇢ ⇢ ⇢ What you write it in](#what-you-write-it-in)
* [⇢ ⇢ What the verifier checks, and what it doesn't](#what-the-verifier-checks-and-what-it-doesn-t)
* [⇢ ⇢ ⇢ The limits](#the-limits)
* [⇢ ⇢ ⇢ Helpers](#helpers)
* [⇢ ⇢ Where you can attach a program](#where-you-can-attach-a-program)
* [⇢ ⇢ ⇢ Tracepoints](#tracepoints)
* [⇢ ⇢ ⇢ uprobes and USDT](#uprobes-and-usdt)
* [⇢ ⇢ bpftrace: one line, one question](#bpftrace-one-line-one-question)
* [⇢ ⇢ ⇢ Filters and histograms](#filters-and-histograms)
* [⇢ ⇢ ⇢ Latency: pair the entry with the exit](#latency-pair-the-entry-with-the-exit)
* [⇢ ⇢ The catch: bpftrace compiles on the host you're debugging](#the-catch-bpftrace-compiles-on-the-host-you-re-debugging)

## The question

"What is this process doing right now, and why is it slow?" is what I ask myself on several occasions. I reach for `iostat`, `vmstat` and `top` first, and so should you: they're cheap and installed everywhere. But they read counters and print averages for the whole box or the whole device. They tell you that the disk is slow or the run queue is long. They don't tell you which process, which file or which request, and an average hides exactly the outliers that cause the timeouts.

BPF answers the question at the event level. You get distributions instead of averages, with the process, the file and the arguments attached.

[![What the classic tools tell you, what they can't, and the BPF counterpart](./ebpf-for-sres/02-why-bpf.jpg "What the classic tools tell you, what they can't, and the BPF counterpart")](./ebpf-for-sres/02-why-bpf.jpg)  

## Small programs the kernel runs when something happens

Think of it as JavaScript for the kernel. Instead of patching the kernel, loading a module or rebooting, you attach a small sandboxed program to an event.

The program only runs when its event fires. Before it runs for the first time, the verifier checks it, so it can't crash or hang the kernel. And a JIT (just-in-time compiler) turns it into native machine code, so it's fast. That's why you can use it on production machines.

[ebpf.io](https://ebpf.io/)  

### BPF or eBPF?

BPF was invented at Berkeley Lab in 1992 to filter packets cheaply, and `tcpdump` still compiles its filters to classic BPF. In 2014 Alexei Starovoitov's extended BPF landed in Linux 3.18 and turned it into a general-purpose VM inside the kernel. Nobody writes classic BPF any more, so BPF and eBPF mean the same thing today. I use both names in this series. Windows has a port in progress with different hooks, so everything here is Linux.

### The VM

The loader in user space hands bytecode to the kernel with the `bpf()` syscall. Inside the kernel it lands in a small virtual machine. The verifier checks the program first, and only then does the JIT turn it into machine code.

[![The loader, the BPF virtual machine, hooks, helpers and maps](./ebpf-for-sres/04-vm.jpg "The loader, the BPF virtual machine, hooks, helpers and maps")](./ebpf-for-sres/04-vm.jpg)  

The program touches the outside world in two ways. It can call helpers, a fixed list of kernel functions it's allowed to use. And it can read and write maps, memory it shares with user space.

Maps hold totals and state, like counters and histograms. One special map type, the ring buffer, streams one record per event. That's how you get file names or request details out, and not only numbers. Global variables go the other way: user space sets them (a PID to filter on, for example) and the program reads them.

I find it easiest to think of it in two phases. Once, at load time: compile, load, verify, JIT, attach. Then every time the event fires: the program runs, writes into a map or the ring buffer, and your tool reads it.

### What you write it in

Whatever you write, it ends up as the same BPF bytecode. On the kernel side that's C with a lot of restrictions: no standard library, a tiny stack, no unbounded loops, and the verifier has to be able to prove that every memory access is safe. The one real alternative for the kernel side is Rust, through Aya. bpftrace has its own little language and generates the bytecode for you.

Go is not an option for the kernel side, there's no Go-to-BPF compiler. Libraries like libbpfgo and cilium/ebpf load a program that was written in C and compiled with clang. On the user side any language that can make the `bpf()` syscall works. libbpf in C is the reference, and libbpfgo wraps it for Go. That's what I use in ior and in the examples of this series.

[libbpfgo](https://github.com/aquasecurity/libbpfgo)  
[Aya](https://aya-rs.dev/)  
[ior](https://git.buetow.org/ior)  

## What the verifier checks, and what it doesn't

The verifier is the reason BPF is safe enough for production, so it's worth knowing what it does. It simulates the program on every path. That's why loops must be bounded, and why big programs fail with a complexity error. It checks every memory access and forces you to handle a failed map lookup.

What it proves is that your program can't crash the kernel or hang it. It doesn't stop a correct program from being expensive. All of this is allowed:

* Attaching to a very hot event.
* Allocating a map with millions of entries.
* Making all CPUs fight over one lock or one shared counter.

Those are the ways BPF tools hurt production boxes in practice.

[![What the verifier checks before a program runs, and what isn't its job](./ebpf-for-sres/06-verifier.jpg "What the verifier checks before a program runs, and what isn't its job")](./ebpf-for-sres/06-verifier.jpg)  

### The limits

The sandbox is small on purpose. Hitting one of these limits is the most common surprise when you start writing your own programs:

* Program size was 4096 instructions originally. Since kernel 5.2 the verifier analyses up to one million instructions across all paths and then rejects the program as too complex. Without root it's still 4096.
* No loops at first, bounded loops since 5.3, and a `bpf_loop` helper since 5.17 for longer ones.
* The stack is 512 bytes, so larger buffers live in maps. Function calls nest 8 deep. The newest kernels raised both.
* Tail calls (jumping from one BPF program into another) chain 33 times.
* The ring buffer arrived in 5.8. You choose its size, and when it's full, events are dropped. The traced process is never blocked.

Every kernel generation raises the limits. Rocky 9 has a 5.14 kernel and Red Hat backports newer features into it, so test rather than assume. My rule stays the same anyway: keep the kernel half small, filter and count there, and do everything else in user space.

### Helpers

A BPF program can't call arbitrary kernel functions, only helpers, and each program type gets its own subset. There are more than two hundred (`man bpf-helpers` lists them all). New kernels don't add helpers any more but kfuncs, kernel functions that are explicitly opened up for BPF, without a promise to stay stable. I don't use any in this series.

[The kernel documentation about kfuncs](https://docs.kernel.org/bpf/kfuncs.html)  

A typical I/O tracer uses a handful of helpers:

* `bpf_get_current_pid_tgid`: which process and thread is running.
* `bpf_ktime_get_ns`: a timestamp, for latencies.
* `bpf_get_current_comm`: the process name.
* `bpf_probe_read_user_str`: safely copy a string (a file name) out of the process.
* The map helpers: store a value when a syscall starts, look it up when it returns, delete it again.
* `bpf_ringbuf_reserve` and `bpf_ringbuf_submit`: send one event to user space.

BPF is not read-only by nature, though. Networking programs rewrite and redirect packets, that's how Cilium works. `bpf_override_return` makes a kernel function return an error without running it (only functions the kernel has marked for that). `bpf_probe_write_user` writes into a process's memory, and its documentation warns that it can crash the system and running programs. A program can never write arbitrary kernel memory, but with these helpers a verified program can still break a service. Everything in this series only observes.

[Cilium](https://cilium.io/)  

## Where you can attach a program

For observability you mostly deal with tracepoints (events the kernel developers placed in the code on purpose), kprobes (nearly any kernel function, but tied to kernel internals), and uprobes and USDT (functions and markers in user-space binaries and libraries).

BPF isn't only for tracing. XDP and tc programs handle packets, and LSM and cgroup programs enforce security policy. I leave those out here.

[![Where you can attach a program](./ebpf-for-sres/09-hooks.jpg "Where you can attach a program")](./ebpf-for-sres/09-hooks.jpg)  

### Tracepoints

A tracepoint is a call that kernel developers put in the code deliberately, like `trace_block_rq_issue` when a block request goes to the device. They avoid changing its name and arguments (that's a convention, not a guarantee), and when nobody is attached the call is patched out and costs essentially nothing. There are a few thousand (2979 on my laptop) for syscalls, the scheduler, block I/O, network and the file systems.

If tracepoints cover your question, use them. If not, go down this ladder:

* Look for a nearby tracepoint.
* `fentry` and `fexit`: entry or return of any kernel function that isn't inlined. Cheap, and it works on Rocky 9.
* The classic `kprobe` and `kretprobe` on the same functions.
* A kprobe at an offset inside a function. Precise, but valid for one kernel build only.

The further down you go, the more your tool depends on kernel internals.

All the kernel probes that `bpftrace -l` lists are backed by files in tracefs and sysfs, which you can read without any BPF tool. Example 08 in the repository walks through them. Here is the short version:

```sh
T=/sys/kernel/tracing
wc -l < $T/available_events                              # how many tracepoints
cat $T/events/syscalls/sys_enter_openat/format           # arguments of one tracepoint
bpftrace -lv 'tracepoint:syscalls:sys_enter_openat'      # the same through bpftrace
grep -E '^vfs_(read|write)\b' $T/available_filter_functions   # functions kprobes can hook
ls -l /sys/kernel/btf/vmlinux                            # the kernel's type information
```

Here's what `bpftrace -lv` lists on Rocky 9.9. We'll use `filename` in a minute.

```
tracepoint:syscalls:sys_enter_openat
    int __syscall_nr
    int dfd
    const char * filename
    int flags
    umode_t mode
    .
    .
    .
```

[Example 08: where probes come from](https://github.com/snonux/ebpf-for-sres/blob/main/examples/08-list-probes/list-probes.sh)  

### uprobes and USDT

uprobes do the same for user space. You put a probe on any function in a binary or a shared library, with no code change and no restart. For compiled languages (C, C++, Rust, Go) that works on any function symbol, as long as the binary isn't stripped.

Shared libraries are the best place for them. One probe on `getaddrinfo` in libc covers every program on the box that uses this libc file (that's example 07, in part 2). Containers bring their own copy of libc, so they need their own probe. A probe on `SSL_write` in OpenSSL shows data before it's encrypted.

There's one trap with Go: don't use uretprobes on Go binaries. The return probe rewrites the return address on the stack. When Go grows and moves a goroutine stack, the runtime finds that address and kills the process with "unknown caller pc". The Go issue for it has been open since 2017. Put uprobes on the function's RET instructions instead.

[runtime: ebpf uretprobe support (Go issue 22008)](https://github.com/golang/go/issues/22008)  

For JIT-compiled and interpreted languages a uprobe has nothing stable to attach to, because the code is generated at run time. So the runtimes ship USDT probes, static markers that are compiled in (the same ones DTrace uses).

DTrace is a dynamic tracing framework originally written for Solaris, whereas on Linux you can use BPF to trace programs, filter packets and enforce security policies.

[How DTrace uses eBPF on Linux](https://blogs.oracle.com/linux/dtrace-powerful-tracing-made-easy)  

HotSpot has probes for GC, class loading, threads and compilation. CPython has function entry, function return and GC markers if it was built with `--with-dtrace`. The function ones broke in Python 3.11, though, and only work again since 3.15. `bpftrace -l` lists what a binary offers.

[Instrumenting CPython with DTrace and SystemTap](https://docs.python.org/3/howto/instrumentation.html)  
[Some DTrace probes are broken in 3.11 (CPython issue 98894)](https://github.com/python/cpython/issues/98894)  

And remember the cost: each uprobe hit is a trap into the kernel, which takes microseconds. So not on `malloc`.

## bpftrace: one line, one question

bpftrace is a scripting language inspired by AWK. You name an event, optionally filter it, and say what to do. On Rocky 9.9 it's one `dnf install bpftrace` away.

[The bpftrace documentation](https://bpftrace.org/docs)  

Every bpftrace program is a probe, an optional filter and an action. This one counts file opens per process name, and prints the map when you press Ctrl-C:

```sh
sudo bpftrace -e 'tracepoint:syscalls:sys_enter_openat { @[comm] = count(); }'
```

Here are the first few lines from the Rocky 9.9 test run with `workload.sh` running in the background.

```
@[sshd]: 1
@[locale]: 2
@[tr]: 4
@[sed]: 6
@[irqbalance]: 6
...
```

[Full output of the Rocky 9.9 test run](https://github.com/snonux/ebpf-for-sres/blob/main/examples/results/rocky-9.9-run.log)  

On a busy box that map gets long. An `END` block with `print(@, 10)` prints only the ten busiest entries:

```sh
sudo bpftrace -e 'tracepoint:syscalls:sys_enter_openat { @[comm] = count(); }
    END { print(@, 10); clear(@); }'
```

These are the last ten entries from the same run. `cat` alone made 7175 calls to `openat()`.

```
@[systemd-journal]: 68
@[systemd]: 79
@[ps]: 352
@[sshd-session]: 370
@[bash]: 557
@[sleep]: 690
@[ls]: 1288
@[head]: 4292
@[getent]: 4522
@[cat]: 7175
```

[![Counting file opens per process name for a few seconds](./ebpf-for-sres/gif-01-opens.gif "Counting file opens per process name for a few seconds")](./ebpf-for-sres/gif-01-opens.gif)  

The terminal recordings in this series are from my Fedora laptop (kernel 7.3, bpftrace 0.26) with the repository's `workload.sh` running in the background, not from the Rocky VM.

This one prints a line per event. It's `opensnoop` in one line:

```sh
sudo bpftrace -e 'tracepoint:syscalls:sys_enter_openat {
    printf("%-16s %s\n", comm, str(args.filename)); }'
```

So what was `getent` opening? Here's a snippet from the log.

```
getent           /etc/nsswitch.conf
getent           /etc/host.conf
getent           /etc/resolv.conf
getent           /etc/hosts
```

`comm` is the process name, `args.filename` is the syscall argument and `str()` copies the string out safely. (bpftrace before 0.19 writes `args->filename`.)

[![The same one-liner with a filter on the process name cat](./ebpf-for-sres/gif-02-opensnoop.gif "The same one-liner with a filter on the process name cat")](./ebpf-for-sres/gif-02-opensnoop.gif)  

Those are the two patterns everything else builds on: aggregate in the kernel, or stream events to user space.

### Filters and histograms

A filter goes between slashes. This is example 04, a histogram of the bytes that successful `read()` calls return:

```
tracepoint:syscalls:sys_exit_read
/args.ret > 0/
{
    @bytes = hist(args.ret);
}
```

Here's the histogram after Ctrl-C. The `[512, 1K)` line means 996 reads returned between 512 and 1023 bytes each.

```
@bytes:
[2, 4)                 2 |                                                    |
[4, 8)                 0 |                                                    |
[8, 16)              125 |@@@@@@                                              |
[16, 32)               3 |                                                    |
[32, 64)             144 |@@@@@@@                                             |
[64, 128)             24 |@                                                   |
[128, 256)           119 |@@@@@@                                              |
[256, 512)             4 |                                                    |
[512, 1K)            996 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@|
[1K, 2K)              43 |@@                                                  |
[2K, 4K)             665 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@                  |
[4K, 8K)               0 |                                                    |
[8K, 16K)            944 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@   |
[16K, 32K)             0 |                                                    |
[32K, 64K)             0 |                                                    |
[64K, 128K)          118 |@@@@@@                                              |
```

### Latency: pair the entry with the exit

For latency you store a timestamp per thread when the syscall starts, and subtract it when the syscall returns. This is example 05, and ior pairs its events the same way:

```
tracepoint:syscalls:sys_enter_read
{
    @start[tid] = nsecs;
}

tracepoint:syscalls:sys_exit_read
/@start[tid]/
{
    @usecs = hist((nsecs - @start[tid]) / 1000);
    delete(@start[tid]);
}

END
{
    clear(@start);
}
```

Most reads took less than 128 microseconds. Have a look at the last line, though. Two took at least 4096 microseconds (just over 4 ms).

```
@usecs:
[4, 8)               109 |@@@                                                 |
[8, 16)              572 |@@@@@@@@@@@@@@@@@@@@                                |
[16, 32)             740 |@@@@@@@@@@@@@@@@@@@@@@@@@@                          |
[32, 64)            1455 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@|
[64, 128)            967 |@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@@                  |
[128, 256)           329 |@@@@@@@@@@@                                         |
[256, 512)           104 |@@@                                                 |
[512, 1K)            106 |@@@                                                 |
[1K, 2K)              14 |                                                    |
[2K, 4K)               4 |                                                    |
[4K, 8K)               2 |                                                    |
```

[![The read() latency histogram in microseconds](./ebpf-for-sres/gif-05-readlat.gif "The read() latency histogram in microseconds")](./ebpf-for-sres/gif-05-readlat.gif)  

Example 06 is the same script with `kprobe:vfs_read` and `kretprobe:vfs_read` in place of the two tracepoints. It measures inside the kernel, on a function that may be renamed in the next kernel version.

The repository has all of these as `.bt` files, and `run-all.sh` runs every example under a small workload and prints PASS, FAIL or SKIP.

[All 13 examples](https://github.com/snonux/ebpf-for-sres/tree/main/examples)  

One note for Rocky 9.9: it ships bpftrace 0.26, which warns on every start that kernel 5.14 is older than its minimum of 5.15. Everything works, and `--no-warnings` hides it.

If you don't want to write anything yourself: the bcc-tools package has ready-made tools like `execsnoop`, `opensnoop`, `biolatency` and `runqlat`. On Rocky they live in `/usr/share/bcc/tools`, which is not in `$PATH`. Example 09 runs a few of them.

[bcc and its tools](https://github.com/iovisor/bcc)  

## The catch: bpftrace compiles on the host you're debugging

Run the first one-liner again with `-d all` and page through the output:

```sh
sudo bpftrace -d all -e 'tracepoint:syscalls:sys_enter_openat { @[comm] = count(); }' 2>&1 | less
```

See how `comm` turns up again in the LLVM IR? Here's a snippet from bpftrace 0.26.

```
AST after: parse
-------------------
tracepoint:syscalls:sys_enter_openat
{
  @[comm] = count();
}
...
LLVM IR before optimization
---------------------------
...
  %__builtin_comm = alloca [16 x i8], align 1
  call void @llvm.lifetime.start.p0(ptr %__builtin_comm)
  ...
  %get_comm = call i64 inttoptr (i64 16 to ptr)(ptr %__builtin_comm, i64 16)
  %1 = trunc i64 %get_comm to i32
  %2 = icmp sge i32 %1, 0
  br i1 %2, label %helper_merge, label %helper_failure
```

The syntax tree, the resolved types and the LLVM IR scroll by. bpftrace is a complete compiler. It parses the script, resolves types from the running kernel, and then LLVM compiles it to BPF, on the host you're tracing, every time you start a script.

[![What bpftrace does on every start](./ebpf-for-sres/14-bpftrace-inside.jpg "What bpftrace does on every start")](./ebpf-for-sres/14-bpftrace-inside.jpg)  

I don't like that on production hosts:

* Every host needs the toolchain. On Rocky 9.9 bpftrace pulls in about 250 MB of LLVM and Clang libraries, and the one-liner peaks at about 160 MB of memory.
* In an incident I don't want to start by installing packages and compiling on the box that's in trouble. In a distroless container (an image without a shell and a package manager) I can't.
* A compiler on a production host is more to patch and a gift to an attacker. Many hardening baselines forbid it.

bpftrace stays the right tool for exploring on a box where it's already installed. But what I need during an incident should be one binary that's built and tested ahead of time and runs everywhere. Part 2 is about what stands in the way of that, and how CO-RE removes it.

Read the next post of this series:

[eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  

Other related posts:

[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-03-ebpf-for-sres-part-3.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  
[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace (You are currently reading this)](./2026-12-31-ebpf-for-sres-part-1.md)  
[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
