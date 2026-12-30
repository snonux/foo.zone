# eBPF for SREs - Part 3: Kubernetes, overhead and LLMs

> Published at 2027-01-03T00:00:00+02:00

In part 2 I built a static Go binary with a BPF program inside. This last part uses one where it pays off most for me: tracing a single pod in Kubernetes from a debug container, when the app image has no shell and you can't install anything on the node. After that it's about what BPF costs, why you have to expect lost events, and how LLMs change the work of writing these tools and reading their output.

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  
[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs (You are currently reading this)](./2027-01-03-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  
[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  

## Table of Contents

* [⇢ eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](#ebpf-for-sres---part-3-kubernetes-overhead-and-llms)
* [⇢ ⇢ One kernel, many namespaces](#one-kernel-many-namespaces)
* [⇢ ⇢ The question: how slow is /store for this pod?](#the-question-how-slow-is-store-for-this-pod)
* [⇢ ⇢ The workflow: debug container plus static binary](#the-workflow-debug-container-plus-static-binary)
* [⇢ ⇢ ⇢ Gotchas](#gotchas)
* [⇢ ⇢ How storeiops filters](#how-storeiops-filters)
* [⇢ ⇢ ⇢ The user side](#the-user-side)
* [⇢ ⇢ Rehearsing it with podman](#rehearsing-it-with-podman)
* [⇢ ⇢ Measure the cost, and expect losses](#measure-the-cost-and-expect-losses)
* [⇢ ⇢ ⇢ Cost](#cost)
* [⇢ ⇢ ⇢ Drops](#drops)
* [⇢ ⇢ BPF + SRE + LLM](#bpf--sre--llm)
* [⇢ ⇢ ⇢ From /store syscalls to the line of code](#from-store-syscalls-to-the-line-of-code)
* [⇢ ⇢ What is loaded on this box?](#what-is-loaded-on-this-box)
* [⇢ ⇢ Where to go from here](#where-to-go-from-here)

## One kernel, many namespaces

BPF runs in the node's kernel and has no idea what a container is. A probe sees every process on the node. To trace one container you filter on what a container is made of: its mount namespace, its PID namespace or its cgroup.

Running a BPF tool inside a container needs privileges, plus access to the kernel's BTF and to tracefs, and both are often missing in a container's view of `/sys`. On top of that, modern app images are distroless: no shell, no package manager, nothing to work with.

[![What changes when the target is a container](./ebpf-for-sres/23-containers.jpg "What changes when the target is a container")](./ebpf-for-sres/23-containers.jpg)  

## The question: how slow is /store for this pod?

The example I use is a pod with an EFS volume (NFS, managed by AWS) mounted at `/store` that feels slow. I want to know how many IOPS, how much throughput and what latency this one pod sees on that volume. Without restarting the pod, and without installing anything on the node.

`storeiops` (example 13) answers that. It's one static binary with the BPF object embedded, and its output looks like this (illustrative numbers):

```
16:02:11     PID COMM             OP         IOPS     MiB/s    AVG_us    MAX_us   ERR
               - java             write      1840      7.19      21.4    2210.9     0
               - java             fsync        92      0.00    8410.2   41022.7     0
               - java             close        88      0.00    5120.6   30219.0     0
               - java             read        310      1.21     812.3    9120.4     0
         total 2330 IOPS
```

Here `fsync` and `close` are the slow operations. That's what you'd expect on NFS, because that's when dirty data goes to the server. The `write()` calls themselves only fill the page cache.

[Example 13: storeiops](https://github.com/snonux/ebpf-for-sres/tree/main/examples/13-k8s-store-iops)  

## The workflow: debug container plus static binary

You need Kubernetes 1.25 or newer (for ephemeral containers), kubectl 1.30 or newer (for `--profile=sysadmin`), a namespace whose Pod Security level allows privileged containers, and node kernels with BTF.

[Debug running pods (Kubernetes documentation)](https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/)  
[![The whole workflow on one slide](./ebpf-for-sres/24-k8s-workflow.jpg "The whole workflow on one slide")](./ebpf-for-sres/24-k8s-workflow.jpg)  

First, attach a debug container to the running pod:

```sh
kubectl debug -it pod/app-7d9f --target=app --profile=sysadmin \
    --image=docker.io/library/busybox:latest --container=ebpf-debug -- sh
```

`--target` puts it into the app container's PID namespace, so it sees the app's processes. `--profile=sysadmin` makes it privileged, which loading BPF needs. The image is plain busybox: it runs as root and has a shell and `tar`. The app image has neither.

Second, copy the binary in from another terminal:

```sh
kubectl cp 13-k8s-store-iops/storeiops app-7d9f:/tmp/storeiops -c ebpf-debug
```

Third, in the debug shell, find the app and check that you can see its volume:

```sh
ps                              # PID 1 is usually the app
ls /proc/1/root/store           # the app's /store, seen from the debug container
```

Fourth, trace:

```sh
/tmp/storeiops -pid 1 -path /store -bycomm
```

When you press Ctrl-C and exit, the BPF programs are unloaded with the process. The ephemeral container stays in the pod spec as terminated until the pod is replaced. That's how Kubernetes works, there's nothing to delete.

### Gotchas

* The debug image must run as root. `--profile=sysadmin` keeps the image's user, and a non-root user has no capabilities even in a privileged container. Chainguard's busybox runs as `nonroot`, for example. `--custom` with a `runAsUser: 0` security context fixes it (kubectl 1.31 or newer).
* Containers don't have tracefs mounted, and libbpf needs it to attach tracepoints. storeiops mounts it when it's missing.
* Namespaces with the `baseline` or `restricted` Pod Security level reject privileged ephemeral containers. With node access, `kubectl debug node/<node> -it --profile=sysadmin` is the alternative. Then you pass the app's host PID.
* arm64 nodes (Graviton and friends) need an arm64 binary.

storeiops doesn't see all I/O. `sendfile`, `splice` and metadata calls like `stat` are missing, but each of them would only be one more pair of tracepoints in the BPF file. I/O through `mmap` and `io_uring` is harder, because there's no syscall per read or write to hook.

## How storeiops filters

The kernel half gets two global variables from user space, the app's mount namespace and the device number of its `/store` file system:

```c
const volatile u64 target_mntns = 0;   // mount namespace inode, 0 = any
const volatile u32 target_dev = 0;     // kernel dev_t of the filesystem at -path
```

On every read, write, open, fsync or close, it first checks the mount namespace. All processes of one container share one mount namespace, and every namespace has a unique inode number:

```c
static __always_inline bool in_target_container(struct task_struct *t)
{
    return !target_mntns || BPF_CORE_READ(t, nsproxy, mnt_ns, ns.inum) == target_mntns;
}
```

That throws away everything outside the app container in a few instructions. Then it turns the file descriptor into the file system it lives on. A file descriptor is an index into the process's table of open files, so the program follows that table to the `struct file`, its inode and the superblock:

```c
static __always_inline u32 fd_dev(struct task_struct *t, long fd)
{
    struct fdtable *fdt = BPF_CORE_READ(t, files, fdt);
    struct file **fds, *f = NULL;

    // Bounds check before indexing the table, as the kernel itself does.
    if (fd < 0 || fd >= BPF_CORE_READ(fdt, max_fds))
        return 0;
    fds = BPF_CORE_READ(fdt, fd);
    // Read one pointer, the fd-th entry of the array, from kernel memory.
    bpf_core_read(&f, sizeof(f), &fds[fd]);
    if (!f)
        return 0;
    return BPF_CORE_READ(f, f_inode, i_sb, s_dev);
}
```

All of these are CO-RE reads (see part 2), so the same binary works on Rocky 9's 5.14 kernel and on newer ones.

Only if both filters match does the entry handler record a start time. (An `open` has no file descriptor yet, so its file system is checked on return.) The exit handler computes the latency and adds it to a stats entry per PID and operation in a hash map. There's no ring buffer, so a slow reader can't cause drops, and the cost stays low even for a busy app.

### The user side

The Go half is mostly plumbing. Because the debug container shares the app's PID namespace, `/proc/1` is the app:

* `stat` of `/proc/1/ns/mnt` gives the inode number of the mount namespace.
* `stat` of `/proc/1/root/store` gives the device of the app's `/store` mount, even though the debug container has no such mount itself.

User space and the kernel encode device numbers differently, so the tool converts one into the other. Both values go into the BPF object before it's loaded:

```go
m, err := bpfrun.Load(bpfObj, "storeiops.bpf.o", func(m *bpf.Module) error {
	if err := m.InitGlobalVariable("target_mntns", mntns); err != nil {
		return err
	}
	return m.InitGlobalVariable("target_dev", dev)
})
```

After that it reads and clears the stats map once per interval and prints it.

## Rehearsing it with podman

You don't need a cluster to try this. Once you have the static binary from part 2, these commands reproduce the setup on one Rocky 9 box: an app container writing to a `/store` volume, a privileged debug container in the app's PID namespace, a copy of the binary, and then the trace.

```sh
cd examples/13-k8s-store-iops
sudo podman run -d --name app --mount type=tmpfs,destination=/store \
    registry.access.redhat.com/ubi9/ubi-minimal \
    sh -c 'while true; do dd if=/dev/zero of=/store/data bs=4k count=64 conv=fsync status=none; done'
sudo podman run -d --name debug --privileged --pid=container:app \
    docker.io/library/busybox sleep 3600
sudo podman cp storeiops debug:/tmp/storeiops
sudo podman exec debug ps
sudo podman exec debug /tmp/storeiops -pid 1 -path /store -bycomm -duration 15s
sudo podman rm -f -t 0 --depend app   # removes debug too, it depends on app
```

`ps` in the debug container shows only the app's processes and its own. The trace shows nothing from the host or from other containers, only the app's I/O on `/store`. `podman-demo.sh` in the same directory runs the same steps.

[![podman-demo.sh: the app container, the debug container, and storeiops tracing only /store](./ebpf-for-sres/gif-13-storeiops.gif "podman-demo.sh: the app container, the debug container, and storeiops tracing only /store")](./ebpf-for-sres/gif-13-storeiops.gif)  

I also ran the real `kubectl` workflow, with the static arm64 binary on k3s on Amazon Linux 2023 (kernel 6.1) and an NFS 4.2 volume on `/store`.

## Measure the cost, and expect losses

Two questions come up every time: what does this cost, and can I trust the numbers?

[![Cost per program run, and dropped events](./ebpf-for-sres/28-overhead.jpg "Cost per program run, and dropped events")](./ebpf-for-sres/28-overhead.jpg)  

### Cost

The kernel can count runs and nanoseconds per BPF program once you enable `bpf_stats`:

```sh
sudo sysctl kernel.bpf_stats_enabled=1
sudo bpftool prog show      # look for run_time_ns and run_cnt
```

`run_time_ns` divided by `run_cnt` is the average cost per run. `overhead.sh` in example 10 does this for you. On the 6.18 kernel I wrote the examples on, a program that counts syscalls by process name cost about 130 nanoseconds per run. Multiply that by the event rate and you know what the program costs you.

That's the lower limit, though, because the kernel only measures the program itself and not the way into it. The way in is the most expensive for uprobes. Each hit traps into the kernel, and that takes much longer than a small program like this one. If you need the real number, measure the traced application with and without the probe.

### Drops

BPF never blocks the traced process. If user space doesn't read fast enough, events are dropped. The Go program in example 10 makes that visible: it reads the ring buffer slowly on purpose and counts the failed reservations. This is from the test run on the Rocky 9.9 VM:

```
received      385   dropped     7294 events/s
received      433   dropped     8385 events/s
received      420   dropped     8338 events/s
```

On real hardware the gap is much bigger. This is the same program on my laptop:

[![A slow reader: 700 to 900 events received per second, 150,000 to 290,000 dropped](./ebpf-for-sres/gif-10-drops.gif "A slow reader: 700 to 900 events received per second, 150,000 to 290,000 dropped")](./ebpf-for-sres/gif-10-drops.gif)  

bpftrace prints "Lost N events" in the same situation. A tool that streams every event must report its drops, and I look at them before I trust a latency percentile. That's also why I aggregate in the kernel wherever I can: a counter in a map can't be dropped.

[Example 10: overhead and drops](https://github.com/snonux/ebpf-for-sres/tree/main/examples/10-overhead-drops)  

Apart from that: loading BPF needs root, or `CAP_BPF` plus `CAP_PERFMON`. So treat it like any other root tool, and run it on staging first.

## BPF + SRE + LLM

BPF used to have a steep learning curve: the verifier, CO-RE, and all the build and deployment glue. LLMs flatten it. They write the BPF C and the loader from a plain description, they know the verifier's rules and can fix its error messages, and they handle the build plumbing that usually eats my afternoon.

All examples in the repository were written that way and then tested on a real kernel, including the fix for the RHEL 9 tracepoint quirk from part 2. I'm still the one responsible for what runs on production, of course.

The other half is analysis. An LLM that gets both a syscall trace and the source code can tell you which code path produces the pattern you see.

### From /store syscalls to the line of code

ior, my I/O syscall tracer, is built on the same ideas as the examples in this series: libbpfgo, syscall tracepoints, CO-RE and a static binary built on Rocky 9. So it runs in a debug container, too.

[I/O Riot NG](https://git.buetow.org/ior)  

There's one difference to storeiops. ior filters by PID and not by mount namespace, and BPF sees the PID on the node, not the one inside the pod. With `-pid 1` in the pod's debug container, ior would wait for events from the node's PID 1 and record nothing from the app. So use a debug container on the node instead, which sees the node's PIDs:

```sh
kubectl debug node/<node> -it --profile=sysadmin \
    --image=docker.io/library/busybox:latest -- sh
```

It prints the name of the debugger pod. Upload the static ior binary from another terminal:

```sh
kubectl cp ior <debugger-pod>:/tmp/ior
```

Then trace the app for a minute. Unlike storeiops, ior doesn't mount tracefs for you:

```sh
mount -t tracefs tracefs /sys/kernel/tracing
ps | grep java                  # the app's PID on the node
/tmp/ior -pid <PID> -path /store/ -plain -duration 60 > /tmp/store.csv
```

And copy the file out. The debugger pod stays around until you delete it:

```sh
kubectl cp <debugger-pod>:/tmp/store.csv store.csv
kubectl delete pod <debugger-pod>
```

Every line is one file syscall with its duration in nanoseconds and its file. This is from a small shell loop writing to `/store`:

```
durationToPrevNs,durationNs,comm,pid.tid,name,ret,file
00000000,00032067,sh,1367274.1367274,openat,3,"/store/data%(3,O_WRONLY|O_CREAT|O_TRUNC)"
00006252,00008235,sh,1367274.1367274,write,2,"/store/data%(1,O_WRONLY|O_CREAT|O_TRUNC)"
```

Then I hand `store.csv` and the application's source tree to an LLM with a prompt like this:

```
Here is 60 s of file I/O on /store and the app's source tree. Which code
paths cause the fsync calls, and how would you batch them?
```

There's an alternative to matching the trace against the source afterwards. A more complex program could attach uprobes to the application's own functions, remember which function a thread is in, and tag every syscall with it. Then the trace itself names the code path. That's more work to build and it needs the app's symbols, so for a quick incident the LLM route is the cheaper first step.

## What is loaded on this box?

Sooner or later you want to know what BPF is running on a machine, yours or somebody else's. bpftool asks the kernel:

```sh
sudo bpftool prog show name count_writes         # type, load time, maps, who loaded it
sudo bpftool map dump name counts                # read a map from the outside
sudo bpftool perf show                           # which process attached to which probe
sudo bpftool prog dump xlated name count_writes  # the bytecode the verifier accepted
```

On my Rocky 9.9 test box 12 of the 14 loaded programs were systemd's own cgroup programs, so filter by name. Monitoring agents and security tools load BPF programs too. Programs disappear when their loader exits, unless they were pinned under `/sys/fs/bpf`. bpftool is one package on Rocky 9, and unlike bpftrace it needs no compiler.

## Where to go from here

Two books and a few sites:

* Liz Rice's "Learning eBPF" is short. It explains the mechanics from this series, including the verifier, maps and CO-RE.
* Brendan Gregg's "BPF Performance Tools" is the reference for what to measure and which tool answers which question.

[Brendan Gregg's eBPF page](https://www.brendangregg.com/ebpf.html)  
[ebpf.io](https://ebpf.io/)  
[The kernel's BPF documentation](https://docs.kernel.org/bpf/)  
[bpftrace](https://bpftrace.org/)  
[libbpfgo](https://github.com/aquasecurity/libbpfgo)  

The examples are self-testing on Rocky Linux 9:

```sh
git clone https://github.com/snonux/ebpf-for-sres && cd ebpf-for-sres/examples
sudo ./setup-rocky9.sh --all
sudo GO=1 ./run-all.sh
```

Run them on a staging box and take one apart.

Read the previous post of this series:

[eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  

Other related posts:

[2027-01-03 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs (You are currently reading this)](./2027-01-03-ebpf-for-sres-part-3.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  
[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
