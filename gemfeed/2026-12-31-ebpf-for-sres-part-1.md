# eBPF for SREs - Part 1: what BPF is, and bpftrace

> Published at 2026-12-31T12:40:18+02:00

I recently gave a 50-minute talk on eBPF for SREs and got good feedback on it. So I thought I'd write it up here as well. You can find the slides, my speaker notes and all 13 examples in the same repository. I tested them on Rocky Linux 9.9.

I'll start with what the kernel lets you do and how it checks your programs. Then we'll have a look at bpftrace, a command-line tool that turns short scripts into eBPF programs. A single line is enough to count how often each program tries to open a file.

## What is eBPF and why should an SRE care?

Think of eBPF as a small virtual machine (VM) inside the Linux kernel. You can attach little programs to events, e.g. when a process enters and leaves the `read()` system call. Take a timestamp on the way in and another one on the way out and you know how long that particular read took.

Say one request in a thousand times out. I suspect the service occasionally spends ages reading a file, but there's nothing in the logs or metrics about file reads. With eBPF I can trace the running process, count how many reads take longer than 100 ms and, with a bit more work, find out which files are involved.

That's the bit I like as an SRE. I can add the observability I'm missing while the problem is still there, without changing a line of application code, recompiling or restarting the service.

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace (You are currently reading this)](./2026-12-31-ebpf-for-sres-part-1.md)  
[2026-12-31 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2026-12-31-ebpf-for-sres-part-2.md)  
[2026-12-31 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2026-12-31-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  

[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  
[The deck as a PDF](https://github.com/snonux/ebpf-for-sres/blob/main/presentation/ebpf-for-sres.pdf)  

## Table of Contents

* [⇢ eBPF for SREs - Part 1: what BPF is, and bpftrace](#ebpf-for-sres---part-1-what-bpf-is-and-bpftrace)
* [⇢ ⇢ What is eBPF and why should an SRE care?](#what-is-ebpf-and-why-should-an-sre-care)
* [⇢ ⇢ What about top, vmstat and iostat?](#what-about-top-vmstat-and-iostat)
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

## What about top, vmstat and iostat?

I still reach for `top`, `vmstat` and `iostat` first. `top` tells me which process is busy and `iostat` gives me an average for the whole device. But which file did the process have open when the request timed out? And how much time did it spend in `read()`?

Have a look at the histogram further down. Most reads took less than 128 microseconds. Two took over 4 milliseconds. I'd have missed those two looking at an average.

[![What the classic tools tell you, what they can't, and the BPF counterpart](./ebpf-for-sres/02-why-bpf.jpg "What the classic tools tell you, what they can't, and the BPF counterpart")](./ebpf-for-sres/02-why-bpf.jpg)  

## Small programs the kernel runs when something happens

To trace a system call I don't have to patch the kernel, load a kernel module or reboot. I can attach my program to a tracepoint that's already there.

The kernel checks the program before it'll let me load it. Once attached, the program runs whenever that tracepoint fires. On a busy box that can be quite often!

[ebpf.io](https://ebpf.io/)  

### BPF or eBPF?

The original Berkeley Packet Filter (BPF) was used to filter packets. `tcpdump` still compiles its filters to classic BPF. BPF has grown quite a bit since then, hence the 'e' in eBPF. Whenever I write BPF in this series I mean eBPF on Linux.

### The VM

A loader in user space passes the bytecode to the kernel via the `bpf()` system call. The verifier checks it and, on the machines I use, a just-in-time compiler (JIT) turns it into native machine code.

[![The loader, the BPF virtual machine, hooks, helpers and maps](./ebpf-for-sres/04-vm.jpg "The loader, the BPF virtual machine, hooks, helpers and maps")](./ebpf-for-sres/04-vm.jpg)  

I can ask the kernel for the current process ID by calling a helper. To keep data between calls and share it with user space I use a map.

Maps hold totals and state, like counters and histograms. One special map type, the ring buffer, streams one record per event. That's how you get file names or request details out, and not only numbers. Global variables go the other way: user space sets them (a PID to filter on, for example) and the program reads them.

I compile the program once, load it and attach it. From then on the little bit of code that runs for each event can be as simple as incrementing a counter.

### What you write it in

I write the kernel part in C. There's no libc, the stack is tiny and the verifier has to be able to work out that the program terminates. You can also use Rust with Aya. With bpftrace I get away with a few lines of its own scripting language.

Where does Go come in? I use it for the user space part. Clang compiles the C code to BPF bytecode. The Go program loads it and reads the results. You can use cilium/ebpf for this or, as I do in `ior` and in these examples, libbpfgo, a Go wrapper around libbpf.

[Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[libbpfgo](https://github.com/aquasecurity/libbpfgo)  
[Aya](https://aya-rs.dev/)  
[ior](https://git.buetow.org/ior)  

## What the verifier checks, and what it doesn't

Say I look up a counter in a hash map. What happens if this is the first time I've seen the process and there's no counter yet? The lookup can return NULL. If I go ahead and increment the counter through that pointer, the verifier refuses to load my program. We'll see the C code in part 2.

The verifier tracks what values registers can hold and which memory accesses are valid along the paths it explores. What it can't tell me is whether I can afford to run the program on a busy database server. These all cost me something.

* Attaching a probe to a frequently called function.
* Allocating a map with millions of entries.
* Making all CPUs fight over one lock or one shared counter.

[![What the verifier checks before a program runs, and what isn't its job](./ebpf-for-sres/06-verifier.jpg "What the verifier checks before a program runs, and what isn't its job")](./ebpf-for-sres/06-verifier.jpg)  

### The limits

I keep a few limits in mind when writing these tools.

* The 4096-instruction limit applies to unprivileged programs where those are allowed. For privileged programs the verifier can process up to a million instructions during analysis. It may visit the same instruction many times.
* No loops at first, bounded loops since 5.3, and a `bpf_loop` helper since 5.17 for longer ones.
* I stick to a 512-byte stack budget for portability and put larger buffers in maps. Some newer JITs allow up to 2 KiB.
* Tail calls let one BPF program jump to another. The kernel limits how many times you can do that in a row.
* Ring buffers arrived in Linux 5.8. If there's no space for my event, reserving a record fails. It's up to me to count the loss.

[Kernel BPF design questions and answers](https://docs.kernel.org/bpf/bpf_design_QA.html)  

Rocky 9 has a 5.14 kernel with lots of backports. I try the feature on the actual kernel. Anyway, I prefer to keep the kernel half small, filter and count there, and do the rest in user space.

### Helpers

Which helpers you can call depends on the BPF program type. See `man bpf-helpers` for the details. The kernel also exposes selected functions to BPF as kfuncs. Their interfaces can change between kernels. I don't use any in these examples.

[The kernel documentation about kfuncs](https://docs.kernel.org/bpf/kfuncs.html)  

A typical I/O tracer uses a handful of helpers:

* `bpf_get_current_pid_tgid`: which process and thread is running.
* `bpf_ktime_get_ns`: a timestamp, for latencies.
* `bpf_get_current_comm` gives me the current thread's short name, often the name of the program.
* `bpf_probe_read_user_str`: safely copy a string (a file name) out of the process.
* The map helpers: store a value when a syscall starts, look it up when it returns, delete it again.
* `bpf_ringbuf_reserve` and `bpf_ringbuf_submit`: send one event to user space.

By the way, BPF programs can do more than observe. Cilium, for example, uses BPF to rewrite and redirect network packets. Some tracing helpers can even change the behaviour of the program you're debugging. For example, `bpf_override_return` can make a kernel function marked for error injection return an error without running it. Passing the verifier tells you very little about whether you'd want to run somebody else's tool on a production box. The examples here only observe.

## Where you can attach a program

For tracing I mostly use tracepoints and kprobes in the kernel, and uprobes and USDT probes in user space.

BPF isn't only for tracing. XDP and tc programs handle packets, and LSM and cgroup programs enforce security policy. I leave those out here.

[![Where you can attach a program](./ebpf-for-sres/09-hooks.jpg "Where you can attach a program")](./ebpf-for-sres/09-hooks.jpg)  

### Tracepoints

A tracepoint is a hook kernel developers put in the code deliberately, e.g. `trace_block_rq_issue` when a block request goes to the device. They try to keep the names and arguments stable. There are a few thousand events on my laptop, covering system calls, the scheduler, block I/O, networking and file systems.

Here's the order in which I look for a place to attach.

* Look for a nearby tracepoint.
* `fentry` and `fexit` for the entry and return of kernel functions that support them. These need type information for the function.
* A `kprobe` or `kretprobe` if the function can be probed that way.
* A kprobe at an offset inside a function. Precise, but valid for one kernel build only.

The further down you go, the more your tool depends on kernel internals.

Where does bpftrace get the argument names from? Example 08 compares the tracepoint format in tracefs with what bpftrace prints. Run these commands in a root shell.

```sh
T=/sys/kernel/tracing
wc -l < $T/available_events                              # how many tracepoints
cat $T/events/syscalls/sys_enter_openat/format           # arguments of one tracepoint
bpftrace -lv 'tracepoint:syscalls:sys_enter_openat'      # the same through bpftrace
grep -E '^vfs_(read|write)\b' $T/available_filter_functions   # ftrace functions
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
```

[Example 08: where probes come from](https://github.com/snonux/ebpf-for-sres/blob/main/examples/08-list-probes/list-probes.sh)  

### uprobes and USDT

For user space I can put a uprobe on an instruction in an executable or a shared library. With symbols I can look up a function by name. If the compiler inlined it, there may be no separate call left to trace.

One probe on `getaddrinfo` in libc can catch calls from many different programs. They all have to use that same libc file. A container with its own copy needs a separate probe. I'll come back to this in part 2.

One trap with Go is that a uretprobe can crash the very program you're trying to debug. The probe changes the return address on the stack. When the Go runtime walks or moves a goroutine's stack it can stumble over that address and abort with "unknown caller pc". I avoid uretprobes on Go functions.

[runtime: ebpf uretprobe support (Go issue 22008)](https://github.com/golang/go/issues/22008)  

With a JIT the machine code for the method I'm interested in may only exist at run time. I can still trace the runtime itself. Some runtimes even have markers compiled in for this purpose, called USDT (User Statically Defined Tracing) probes.

If you've used DTrace on Solaris you may already be familiar with them. Incidentally, Oracle's current DTrace implementation on Linux uses eBPF itself.

[DTrace on Oracle Linux](https://docs.oracle.com/en/operating-systems/oracle-linux/dtrace-relnotes/about.html)  

HotSpot has probes for garbage collection, class loading, threads and compilation. CPython can include probes when built with `--with-dtrace`. The function probes broke in Python 3.11, so check the build you have. `bpftrace -l` lists the probes in a binary.

[Instrumenting CPython with DTrace and SystemTap](https://docs.python.org/3/howto/instrumentation.html)  
[Some DTrace probes are broken in 3.11 (CPython issue 98894)](https://github.com/python/cpython/issues/98894)  

A uprobe hit involves a trap into the kernel. I'd think twice before putting one on `malloc()` in a busy process.

## bpftrace: one line, one question

If you've used AWK, the little scripts below will look familiar. On my Rocky 9.9 box I installed bpftrace with `dnf install bpftrace`.

[The bpftrace documentation](https://bpftrace.org/docs)  

Pick a probe, optionally add a filter and say what to do when it fires. Here I count calls to `openat()` by `comm`. This includes failed attempts and groups threads with the same name together. Press Ctrl-C to see the counts.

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

What files were they trying to open? I can print the pathname passed to `openat()` instead of counting calls.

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

`args.filename` is the pointer passed by the caller. `str()` copies the string from user space, up to bpftrace's string length limit.

[![The same one-liner with a filter on the process name cat](./ebpf-for-sres/gif-02-opensnoop.gif "The same one-liner with a filter on the process name cat")](./ebpf-for-sres/gif-02-opensnoop.gif)  

Those are the two patterns everything else builds on: aggregate in the kernel, or stream events to user space.

### Filters and histograms

A filter goes between slashes. In example 04 I only count `read()` calls that returned at least one byte. A read at end of file returns zero.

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

Example 06 uses the same idea with `kprobe:vfs_read` and `kretprobe:vfs_read` in place of the two tracepoints. It measures inside the kernel, on a function that may be renamed in the next kernel version.

The repository has all of these as `.bt` files, and `run-all.sh` runs every example under a small workload and prints PASS, FAIL or SKIP.

[All 13 examples](https://github.com/snonux/ebpf-for-sres/tree/main/examples)  

The Rocky 9.9 VM had bpftrace 0.26. It warned that the 5.14 kernel was older than the supported minimum of 5.15. The examples passed on that VM. I'd still read the warnings before reaching for `--no-warnings`.

If you don't want to write anything yourself: the bcc-tools package has ready-made tools like `execsnoop`, `opensnoop`, `biolatency` and `runqlat`. On Rocky they live in `/usr/share/bcc/tools`, which is not in `$PATH`. Example 09 runs a few of them.

[bcc and its tools](https://github.com/iovisor/bcc)  

## The catch: bpftrace compiles on the host you're debugging

Run the first one-liner with `-d all` and page through the output. On bpftrace 0.26 I add `--dry-run` so it exits as soon as the probes have attached.

```sh
sudo bpftrace --dry-run -d all -e 'tracepoint:syscalls:sys_enter_openat { @[comm] = count(); }' 2>&1 | less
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

I only asked it to count calls and here I am looking at LLVM's intermediate representation (IR). Each time I start a script like this, bpftrace parses it, works out the types and compiles it on the machine I'm debugging.

[![What bpftrace does on every start](./ebpf-for-sres/14-bpftrace-inside.jpg "What bpftrace does on every start")](./ebpf-for-sres/14-bpftrace-inside.jpg)  

Most of the time that's very convenient. There are a couple of things I don't like about it on production hosts, though.

* On my Rocky 9.9 setup bpftrace pulled in about 250 MB of LLVM and Clang libraries. The one-liner peaked at about 160 MB of memory.
* In an incident I don't want to start by installing packages and compiling on the box that's in trouble. In a distroless container (an image without a shell and a package manager) I can't.

If bpftrace is already installed I'll happily use it to try out an idea. For a tool I keep coming back to, I'd prefer to compile it once and take a single binary along. Which brings me to part 2. What happens if the machine I compiled it on runs a different kernel?

Read the next post of this series:

[eBPF for SREs - Part 2: CO-RE and static Go binaries](./2026-12-31-ebpf-for-sres-part-2.md)  

Other related posts:

[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
