# eBPF for SREs - Part 2: CO-RE and static Go binaries

> Published at 2027-01-01T20:00:00+02:00

I don't fancy installing a compiler on a busy production machine during an incident. I'd much rather copy a single binary across and run it. That's what I do with my I/O tracer `ior`. There's a snag, though. I hardly ever build it on the machine I'm going to trace.

[Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries (You are currently reading this)](./2027-01-01-ebpf-for-sres-part-2.md)  
[2027-01-02 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-02-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  
[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  

## Table of Contents

* [⇢ eBPF for SREs - Part 2: CO-RE and static Go binaries](#ebpf-for-sres---part-2-co-re-and-static-go-binaries)
* [⇢ ⇢ What if the kernel is different?](#what-if-the-kernel-is-different)
* [⇢ ⇢ BTF: the kernel describes its own types](#btf-the-kernel-describes-its-own-types)
* [⇢ ⇢ How CO-RE finds the right field](#how-co-re-finds-the-right-field)
* [⇢ ⇢ ⇢ What it looks like in the code](#what-it-looks-like-in-the-code)
* [⇢ ⇢ The anatomy of a tool: BPF C in the kernel, Go in user space](#the-anatomy-of-a-tool-bpf-c-in-the-kernel-go-in-user-space)
* [⇢ ⇢ Three ways the two halves talk](#three-ways-the-two-halves-talk)
* [⇢ ⇢ How long does a name lookup take?](#how-long-does-a-name-lookup-take)
* [⇢ ⇢ The other examples](#the-other-examples)
* [⇢ ⇢ One static binary, built ahead of time](#one-static-binary-built-ahead-of-time)

## What if the kernel is different?

There are three things I have to watch out for.

* A kernel function can disappear or change its name. I prefer a tracepoint if there's one for the event I'm interested in.
* Struct layouts change, so a hard-coded offset reads garbage.
* Features arrive over time. Red Hat backports a lot into its 5.14 kernel, so probe for a feature rather than comparing version numbers.

I ran into a nasty variation of the second problem with ior and then again with these examples. On the Rocky 9 kernel I tested, a RHEL backport had shifted fields in `trace_event_raw_sys_enter` by eight bytes compared with the record passed to the syscall tracepoint. The verifier rejected the access with EACCES. Where I need the syscall arguments I now use `struct syscall_trace_enter`, as bcc does.

[The same fix in bcc](https://github.com/iovisor/bcc/pull/4920)  

Even compiling on the target machine won't help if I pick the wrong struct. For the more usual problem, where the right field has simply moved, there's CO-RE (Compile Once, Run Everywhere).

## BTF: the kernel describes its own types

How do I find out where the kernel keeps the parent process pointer? On Rocky 9 I can ask the running kernel. It exposes type information in `/sys/kernel/btf/vmlinux`. BTF stands for BPF Type Format. For this I don't have to install kernel headers or debuginfo packages.

Here's what `bpftool` told me about `task_struct` on the 6.18 build machine. I've left out all but two fields.

```
$ bpftool btf dump file /sys/kernel/btf/vmlinux | grep -A250 "STRUCT 'task_struct'"
[114] STRUCT 'task_struct' size=3264 vlen=248
    'pid'          type_id=68  bits_offset=10112
    'real_parent'  type_id=115 bits_offset=10240
```

Bit offset 10240 is byte 1280. So on this kernel a process's parent pointer sits at byte 1280 of `task_struct`. On Rocky 9.9 the same field is at byte 2760, and on my laptop with kernel 7.3 it's at byte 2952.

bpftrace can use the same type information when you write `curtask->real_parent`. I also use `bpftool` to generate `vmlinux.h` from it when I build the C examples.

## How CO-RE finds the right field

So which offset does Clang put in the BPF object? The one from the `vmlinux.h` I compiled against. The important bit is that it also records how it got there. A CO-RE relocation describes the type and the field access, in this case `task_struct.real_parent`.

When I start the tool on Rocky, libbpf matches that field against the running kernel's BTF and changes the offset in the instruction from 1280 to 2760. By the time the verifier sees the instruction, it already has the right offset.

I took a shortcut on the slide below. The question mark stands for the offset that libbpf will adjust. If you disassemble the object with `llvm-objdump -d`, you'll already see a number there.

[![How libbpf adjusts the offset at load time](./ebpf-for-sres/17-core-diagram.jpg "How libbpf adjusts the offset at load time")](./ebpf-for-sres/17-core-diagram.jpg)  

Without CO-RE, the offset from the build machine is compiled in. On another kernel the program reads the wrong field, or the verifier rejects it.

What if the field has disappeared altogether? If the program still tries to read it, the verifier rejects the unresolved access. I can check for it with `bpf_core_field_exists` and take another path. CO-RE can't supply a missing helper or tracepoint either.

[How libbpf loads a BPF object and applies CO-RE relocations](https://docs.kernel.org/bpf/libbpf/libbpf_overview.html)  

### What it looks like in the code

Example 12 prints the parent PID when a process successfully executes a new program. Here's the bpftrace version.

```
tracepoint:sched:sched_process_exec
{
    printf("%-7d %-7d %-16s %s\n", pid, curtask->real_parent->tgid, comm, str(args.filename));
}
```

In the C version the parent PID is one macro call:

```c
e->ppid = BPF_CORE_READ(task, real_parent, tgid);   // relocated at load time
```

In plain C that would be `task->real_parent->tgid`: follow the pointer to the parent's `task_struct` and read its process ID. `BPF_CORE_READ` does the same, but every step is a checked read of kernel memory, and every field offset is looked up by name when the program is loaded.

[Example 12: execsnoop with CO-RE](https://github.com/snonux/ebpf-for-sres/tree/main/examples/12-execsnoop-core)  

## The anatomy of a tool: BPF C in the kernel, Go in user space

Remember the `openat()` one-liner in part 1? In example 11 I use the same idea to count calls to `write()` per PID. This time I have to declare the map, look up the counter and increment it myself.

The kernel half is a map declaration and a function. The section name in `SEC()` tells libbpf where to attach the function.

```c
#include "vmlinux.h"          // all kernel types, generated from BTF
#include <bpf/bpf_helpers.h>  // SEC(), map macros, bpf_*() helpers

// Hash map shared with user space: PID -> number of write() calls.
struct {
    __uint(type, BPF_MAP_TYPE_HASH);
    __uint(max_entries, 10240);
    __type(key, u32);     // PID
    __type(value, u64);   // write() calls
} counts SEC(".maps");

SEC("tracepoint/syscalls/sys_enter_write")
int count_writes(void *ctx) {
    // Upper 32 bits of pid_tgid: the process ID.
    u32 pid = bpf_get_current_pid_tgid() >> 32;
    // Pointer to this PID's counter inside the map, or NULL if there is none.
    u64 one = 1, *n = bpf_map_lookup_elem(&counts, &pid);
    if (n) __sync_fetch_and_add(n, 1);                         // atomic increment
    else   bpf_map_update_elem(&counts, &pid, &one, BPF_ANY);  // first write(): start at 1
    return 0;
}

char LICENSE[] SEC("license") = "GPL";
```

Remember the NULL pointer in part 1? That's why there's an `if (n)` before I increment the counter.

There's a small race in this deliberately short example. Two threads can both find no entry for their PID and both set the counter to one. The atomic increment only helps once the entry exists. In example 13 I use `BPF_NOEXIST` for the initial insertion and look the entry up again.

The user half in Go embeds the compiled object into the binary, loads it, waits, and reads the map (slightly trimmed here):

```go
//go:embed count_writes.bpf.o
var bpfObj []byte

func main() {
	flag.Parse()
	m, err := bpfrun.Load(bpfObj, "count_writes.bpf.o", nil)
	bpfrun.Must(err)
	defer m.Close()

	// The kernel counts. This process only waits.
	bpfrun.Wait()

	counts, err := m.GetMap("counts")
	bpfrun.Must(err)
	fmt.Printf("\n%-8s %-16s %s\n", "PID", "COMM", "WRITES")
	for it := counts.Iterator(); it.Next(); {
		key := it.Key()
		val, err := counts.GetValue(unsafe.Pointer(&key[0]))
		if err != nil {
			continue
		}
		pid := binary.NativeEndian.Uint32(key)
		fmt.Printf("%-8d %-16s %d\n", pid, comm(pid), binary.NativeEndian.Uint64(val))
	}
}
```

`bpfrun.Load` wraps the libbpfgo calls I need in each of the Go examples.

* `bpf.NewModuleFromBuffer` parses the object. Nothing is in the kernel yet.
* `BPFLoadObject` creates the maps, applies the CO-RE relocations and sends the bytecode to the kernel. The verifier runs here, and this is where you get its log if it refuses.
* `AttachPrograms` attaches every program to the hook its `SEC()` names. Only now do the programs start to run.

The same directory also has a short C program that loads the same object with plain libbpf, so you can compare the two.

[Example 11: one BPF object, loaded from C and from Go](https://github.com/snonux/ebpf-for-sres/tree/main/examples/11-count-writes)  

## Three ways the two halves talk

If I only want to know how many times a process called `write()`, why send a message to user space for every single call? Here's how I choose what to pass between the two halves.

* For a count or a histogram I update a map in the kernel. The Go program reads the totals at the end or once per interval.
* If I want to see individual calls, I put a record in a ring buffer for each one. The reader has to keep up.
* Sometimes it's the other way round. I want to tell the BPF program which process to trace. I set a `const volatile` global before loading the program.

[![Map, ring buffer and global variables](./ebpf-for-sres/20-talk.jpg "Map, ring buffer and global variables")](./ebpf-for-sres/20-talk.jpg)  

On a busy machine I can keep a separate counter per CPU and add them up in user space. I can also pin a map in `/sys/fs/bpf` if I want it to outlive the loader.

## How long does a name lookup take?

I called example 07 `dnslat`, which is a bit misleading. It times `getaddrinfo()` in libc. Try looking up `localhost`. You'll see a result even if the answer came straight from `/etc/hosts` and there wasn't a single DNS packet on the wire.

What I want to know first is how long the application had to wait. If that took half a second, I can still go and investigate what the resolver did.

The entry probe remembers the start time and the pointer to the host name, per thread. The return probe builds the event directly inside the ring buffer and submits it:

```c
SEC("uretprobe/libc.so.6:getaddrinfo")
int BPF_URETPROBE(getaddrinfo_exit, int ret)
{
    u32 tid = (u32)bpf_get_current_pid_tgid();
    struct call *c = bpf_map_lookup_elem(&calls, &tid);
    if (!c)
        return 0;   // we did not see this call start
    struct event *e = bpf_ringbuf_reserve(&events, sizeof(*e), 0);
    if (e) {
        e->pid = bpf_get_current_pid_tgid() >> 32;
        e->ret = ret;
        e->usecs = (bpf_ktime_get_ns() - c->ts) / 1000;
        bpf_get_current_comm(&e->comm, sizeof(e->comm));
        bpf_probe_read_user_str(&e->host, sizeof(e->host), c->host);
        bpf_ringbuf_submit(e, 0);
    }
    bpf_map_delete_elem(&calls, &tid);
    return 0;
}
```

If the ring buffer is full, `bpf_ringbuf_reserve` returns NULL and the event is lost. That's the price of never blocking the traced process, and part 3 comes back to it.

On the Go side, libbpfgo delivers each record on a channel as a byte slice, and the program decodes it into a struct with the same layout as the C one:

```go
ch := make(chan []byte, 256)
rb, err := m.InitRingBuf("events", ch)
bpfrun.Must(err)
rb.Poll(300)
defer rb.Stop()
```

Here I'm running `getent ahosts` in a loop for localhost and example.com in another terminal. I piped the output of `dnslat` through grep to pick out `getent`.

[![Time spent in getaddrinfo() for each lookup](./ebpf-for-sres/gif-07-dnslat.gif "Time spent in getaddrinfo() for each lookup")](./ebpf-for-sres/gif-07-dnslat.gif)  

libbpf finds `libc.so.6` from the section name (in `/usr/lib64` on Rocky). The probe only sees calls to that copy of the function. A Go binary using Go's own resolver bypasses it, as does a process using a different copy of libc in a container.

[Example 07, timing getaddrinfo() with uprobes](https://github.com/snonux/ebpf-for-sres/tree/main/examples/07-dns-latency-uprobe)  

## The other examples

Have a look at the `.bt` files next to the Go and C versions. It's quite amusing how much code it takes me to replace a one-liner. Examples 08 and 09 are shell scripts. I've left the biggest example, number 13, for part 3.

[![All Go examples, the bpftrace script each replaces, and how the data gets to user space](./ebpf-for-sres/22-go-gallery.jpg "All Go examples, the bpftrace script each replaces, and how the data gets to user space")](./ebpf-for-sres/22-go-gallery.jpg)  

## One static binary, built ahead of time

Getting the build right took me longer than writing some of the tools. Each Go example has a magefile which calls the same build helper. Starting in the root of the repository, I can build and try the first example like this.

```sh
cd examples/01-opens-per-process
mage                      # build
sudo ./opens -duration 5s
sudo -E mage test         # run under load, check the output
mage static               # if the static libraries are installed
```

On a fresh checkout the first `mage` run clones libbpfgo (pinned to the version ior uses), builds a static libbpf from it and dumps `vmlinux.h` from the kernel's BTF. Then clang compiles the BPF C, and `go build` embeds the object:

[![From the BPF C file to one Go binary](./ebpf-for-sres/build-steps.svg "From the BPF C file to one Go binary")](./ebpf-for-sres/build-steps.svg)  
[Mage](https://magefile.org/)  

For the static build I also needed `libelf.a` and `libzstd.a`. I couldn't get those from the Rocky 9 packages I used, so I put the build in a Containerfile. Start again in the root of the repository for this one.

```sh
cd examples
podman build -t ebpf-static -f Containerfile.static .
podman run --rm -v "$PWD:/src:z" -w /src/13-k8s-store-iops ebpf-static mage static
file 13-k8s-store-iops/storeiops    # ... statically linked
```

[![The build steps, and what you get out of them](./ebpf-for-sres/19-go-build.jpg "The build steps, and what you get out of them")](./ebpf-for-sres/19-go-build.jpg)  

The resulting `storeiops` binary is about 6 MB. I can copy it into a container without installing a compiler, headers or shared libraries there. I still need the right CPU architecture, permission to load the programs and a kernel with the BTF, tracepoints, maps and helpers they use. For example, the tools that stream via a BPF ring buffer need ring buffer support.

I wrote about the same build for ior in more detail:

[Unveiling I/O Riot NG - Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  

Part 3 uses exactly such a binary in a Kubernetes debug container.

Read the next post of this series:

[eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-02-ebpf-for-sres-part-3.md)  

Read the previous post of this series:

[eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  

Other related posts:

[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
