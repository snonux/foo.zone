# eBPF for SREs - Part 2: CO-RE and static Go binaries

> Published at 2027-01-01T00:00:00+02:00

Part 1 ended with a catch: bpftrace runs a compiler on the host you're debugging, every time. This part is about the alternative I want to steer you towards: small tools as one static Go binary with the BPF program embedded, compiled once and running on any kernel that describes its own types. You build and test it ahead of time, and on the production host there's nothing to install.

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries (You are currently reading this)](./2027-01-01-ebpf-for-sres-part-2.md)  
[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-03-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  
[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  

## Table of Contents

* [⇢ eBPF for SREs - Part 2: CO-RE and static Go binaries](#ebpf-for-sres---part-2-co-re-and-static-go-binaries)
* [⇢ ⇢ Every host runs a different kernel](#every-host-runs-a-different-kernel)
* [⇢ ⇢ BTF: the kernel describes its own types](#btf-the-kernel-describes-its-own-types)
* [⇢ ⇢ CO-RE: one binary, two kernels, both correct](#co-re-one-binary-two-kernels-both-correct)
* [⇢ ⇢ ⇢ What it looks like in the code](#what-it-looks-like-in-the-code)
* [⇢ ⇢ The anatomy of a tool: BPF C in the kernel, Go in user space](#the-anatomy-of-a-tool-bpf-c-in-the-kernel-go-in-user-space)
* [⇢ ⇢ Three ways the two halves talk](#three-ways-the-two-halves-talk)
* [⇢ ⇢ Streaming events: DNS latency of any program](#streaming-events-dns-latency-of-any-program)
* [⇢ ⇢ The other examples](#the-other-examples)
* [⇢ ⇢ One static binary, built ahead of time](#one-static-binary-built-ahead-of-time)

## Every host runs a different kernel

If you compile ahead of time, the binary meets kernels you've never seen. Three things differ between them:

* Function names change, so kprobes fail to attach. Tracepoints are the stable answer, which is why my tools use them.
* Struct layouts change, so a hard-coded offset reads garbage.
* Features arrive over time. Red Hat backports a lot into its 5.14 kernel, so probe for a feature rather than comparing version numbers.

Here's a real example of the struct problem, which I hit with ior and again with these examples. RHEL 9 backports a patch that makes the type `trace_event_raw_sys_enter` 8 bytes wider than what a syscall tracepoint program really gets. The verifier then rejects such programs with EACCES on a stock Rocky 9. Every example in the repository uses `struct syscall_trace_enter` instead, like bcc does.

[The same fix in bcc](https://github.com/iovisor/bcc/pull/4920)  

Compiling on each host, as bpftrace does, sidesteps the struct problem. To build once you need another answer, and that's CO-RE ("compile once, run everywhere").

## BTF: the kernel describes its own types

First the kernel has to tell us where things are. That's BTF, the BPF Type Format: a compact description of every type in the running kernel, every struct and every field with its offset. It's a file, `/sys/kernel/btf/vmlinux`. Rocky and RHEL 9 ship it on by default, so you need neither kernel-devel nor debuginfo packages.

You can read it with bpftool. This is `task_struct`, the kernel's process structure, on the 6.18 kernel I wrote the examples on (trimmed to two fields):

```
$ bpftool btf dump file /sys/kernel/btf/vmlinux | grep -A250 "STRUCT 'task_struct'"
[114] STRUCT 'task_struct' size=3264 vlen=248
    'pid'          type_id=68  bits_offset=10112
    'real_parent'  type_id=115 bits_offset=10240
```

Bit offset 10240 is byte 1280. So on this kernel a process's parent pointer sits at byte 1280 of `task_struct`. On Rocky 9.9 the same field is at byte 2760, and on my laptop with kernel 7.3 it's at byte 2952.

bpftrace reads the same file when you write `curtask->real_parent`. And bpftool turns it into `vmlinux.h`, the one kernel header the BPF C files in the examples need.

## CO-RE: one binary, two kernels, both correct

The binary is built once. The BPF object inside it doesn't contain the byte offset of `real_parent`. clang left a relocation there that names the field: `task_struct.real_parent`.

When that binary starts, libbpf looks the field up by name in the BTF of the kernel it's running on and patches the real offset into the instruction, before the verifier sees it. On the 6.18 kernel that's 1280, on Rocky 9.9 it's 2760. Each kernel gets a program that's correct for it.

[![The same binary on two kernels: libbpf fills in the offset at load time](./ebpf-for-sres/17-core-diagram.jpg "The same binary on two kernels: libbpf fills in the offset at load time")](./ebpf-for-sres/17-core-diagram.jpg)  

Without CO-RE, the offset from the build machine is compiled in. On another kernel the program reads the wrong field, or the verifier rejects it.

If a field really disappears, the program doesn't load at all: libbpf replaces the access with an invalid instruction, and the verifier rejects it. You can handle that case in the code with `bpf_core_field_exists`. What you need for all of this: a kernel with BTF (Rocky and RHEL since 8.2, most distros since 2020), clang, libbpf and a `vmlinux.h` that's generated once.

### What it looks like in the code

Example 12 reports every program that gets started, with its parent PID. In bpftrace it's one line:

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

Now the bpftrace counting one-liner from part 1, written as a tool. bpftrace generated the map, the lookup and the increment for us. Here they're spelled out. This is example 11, which counts `write()` calls per PID.

The kernel half is a map declaration and a function. The `SEC` name says where to attach it:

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

Note the `if (n)`. Leave it out and the verifier refuses the program, because the lookup can fail.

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

`bpfrun.Load` is a small helper that all the examples share. It makes three libbpfgo calls:

* `bpf.NewModuleFromBuffer` parses the object. Nothing is in the kernel yet.
* `BPFLoadObject` creates the maps, applies the CO-RE relocations and sends the bytecode to the kernel. The verifier runs here, and this is where you get its log if it refuses.
* `AttachPrograms` attaches every program to the hook its `SEC()` names. Only now do the programs start to run.

The same directory also has a short C program that loads the same object with plain libbpf, so you can compare the two.

[Example 11: one BPF object, loaded from C and from Go](https://github.com/snonux/ebpf-for-sres/tree/main/examples/11-count-writes)  

## Three ways the two halves talk

Every BPF tool is two programs that never call each other. The kernel half runs on every event. The user half runs whenever it likes. They meet in kernel memory that both sides can reach (we mentioned most of those already in the first part of this blog post series):

* A map. The BPF side bumps a counter, user space reads the totals every few seconds or at the end. The cheapest channel, because only the summary crosses.
* A ring buffer. The BPF side writes one record per event, user space receives it. It costs more and can drop events when the reader is slow.
* Global variables. User space sets them before loading, like a target PID. Declared as `const volatile`, they're constants for the verifier, so the filter costs next to nothing.

[![Map, ring buffer and global variables](./ebpf-for-sres/20-talk.jpg "Map, ring buffer and global variables")](./ebpf-for-sres/20-talk.jpg)  

A few more details: per-CPU maps give you lock-free counters on hot paths, and maps can be pinned in `/sys/fs/bpf` to outlive the loader. And every bpftrace `@variable` is a map.

## Streaming events: DNS latency of any program

Example 07 streams events instead of counting them. It hooks `getaddrinfo` in libc with a uprobe, so every program that resolves names through the host's glibc shows up with its lookup latency. Slow DNS is a classic hidden cause of slow requests, and you don't have to touch the traced program at all.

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

Here it runs while a loop in another terminal calls `getent ahosts` for localhost and example.com. I filtered the output with grep, because the tool reports the lookups of every program on the machine:

[![dnslat showing the latency of each DNS lookup](./ebpf-for-sres/gif-07-dnslat.gif "dnslat showing the latency of each DNS lookup")](./ebpf-for-sres/gif-07-dnslat.gif)  

libbpf attaches automatically from the section name and finds `libc.so.6` on its own (in `/usr/lib64` on Rocky). It doesn't see everything, though. Statically linked binaries, which means most Go programs, don't call libc's `getaddrinfo`. And a container has its own libc file, which this probe isn't attached to.

[Example 07: DNS latency with a uprobe](https://github.com/snonux/ebpf-for-sres/tree/main/examples/07-dns-latency-uprobe)  

## The other examples

Once you've read examples 07 and 11, most of the others look familiar. Each one is a BPF C file and a Go file of 30 to 50 lines plus comments, and most have the bpftrace script they re-implement in the same directory. They differ in the hook and in how the data comes back: a map read at the end, a histogram array, or a ring buffer that's drained continuously. The exception is example 13, which is bigger. It gets its own section in part 3. (08 and 09 are plain shell scripts.)

[![All Go examples, the bpftrace script each replaces, and how the data gets to user space](./ebpf-for-sres/22-go-gallery.jpg "All Go examples, the bpftrace script each replaces, and how the data gets to user space")](./ebpf-for-sres/22-go-gallery.jpg)  

## One static binary, built ahead of time

The build is the boring part that takes the longest to get right. Each Go example has a magefile with build, static, test and clean targets, and they all call one shared helper:

```sh
cd examples/01-opens-per-process
mage                      # build
sudo ./opens -duration 5s
sudo -E mage test         # run under load, check the output
mage static               # fully static binary
```

The first `mage` run clones libbpfgo (pinned to the version ior uses), builds a static libbpf from it and dumps `vmlinux.h` from the kernel's BTF. Then clang compiles the BPF C, and `go build` embeds the object:

[![From the BPF C file to one Go binary](./ebpf-for-sres/build-steps.svg "From the BPF C file to one Go binary")](./ebpf-for-sres/build-steps.svg)  
[Mage](https://magefile.org/)  

For a fully static binary you need static versions of libelf and zstd, and Rocky 9 doesn't package them. So there's a Containerfile that builds both from source:

```sh
cd examples
podman build -t ebpf-static -f Containerfile.static .
podman run --rm -v "$PWD:/src:z" -w /src/13-k8s-store-iops ebpf-static mage static
file 13-k8s-store-iops/storeiops    # ... statically linked
```

[![The build steps, and what you get out of them](./ebpf-for-sres/19-go-build.jpg "The build steps, and what you get out of them")](./ebpf-for-sres/19-go-build.jpg)  

The result is one file of about 6 MB with the BPF object inside. You can copy it to any host or container of the same architecture and run it, as long as the kernel has BTF (and is 5.8 or newer for the examples with a ring buffer). There's no compiler, no headers and no packages on the production host, and the tool is already tested when the incident starts.

I wrote about the same build for ior in more detail:

[Unveiling I/O Riot NG - Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  

Part 3 uses exactly such a binary in a Kubernetes debug container.

Read the next post of this series:

[eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-03-ebpf-for-sres-part-3.md)  

Other related posts:

[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](./2027-01-03-ebpf-for-sres-part-3.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries (You are currently reading this)](./2027-01-01-ebpf-for-sres-part-2.md)  
[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
