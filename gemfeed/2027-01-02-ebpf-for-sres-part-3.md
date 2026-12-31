# eBPF for SREs - Part 3: Kubernetes, overhead and LLMs

> Published at 2027-01-02T12:40:18+02:00

The application is running in Kubernetes, `/store` is slow and the container image doesn't even have a shell. Now what? This is where the static binary from part 2 comes in handy. I'll copy it into a debug container, have a look at the application's I/O and leave the application running.

[2026-12-31 eBPF for SREs - Part 1: what BPF is, and bpftrace](./2026-12-31-ebpf-for-sres-part-1.md)  
[2027-01-01 eBPF for SREs - Part 2: CO-RE and static Go binaries](./2027-01-01-ebpf-for-sres-part-2.md)  
[2027-01-02 eBPF for SREs - Part 3: Kubernetes, overhead and LLMs (You are currently reading this)](./2027-01-02-ebpf-for-sres-part-3.md)  

[![The cover slide of the talk](./ebpf-for-sres/01-cover.jpg "The cover slide of the talk")](./ebpf-for-sres/01-cover.jpg)  
[Slides, speaker notes and examples](https://github.com/snonux/ebpf-for-sres)  

## Table of Contents

* [⇢ eBPF for SREs - Part 3: Kubernetes, overhead and LLMs](#ebpf-for-sres---part-3-kubernetes-overhead-and-llms)
* [⇢ ⇢ One kernel, many namespaces](#one-kernel-many-namespaces)
* [⇢ ⇢ How slow is /store for the application?](#how-slow-is-store-for-the-application)
* [⇢ ⇢ The workflow: debug container plus static binary](#the-workflow-debug-container-plus-static-binary)
* [⇢ ⇢ ⇢ Gotchas](#gotchas)
* [⇢ ⇢ How storeiops filters](#how-storeiops-filters)
* [⇢ ⇢ ⇢ The user side](#the-user-side)
* [⇢ ⇢ Rehearsing it with podman](#rehearsing-it-with-podman)
* [⇢ ⇢ Measure the cost, and expect losses](#measure-the-cost-and-expect-losses)
* [⇢ ⇢ ⇢ Cost](#cost)
* [⇢ ⇢ ⇢ Drops](#drops)
* [⇢ ⇢ Where I use an LLM](#where-i-use-an-llm)
* [⇢ ⇢ ⇢ Where did that fsync come from?](#where-did-that-fsync-come-from)
* [⇢ ⇢ What is loaded on this box?](#what-is-loaded-on-this-box)
* [⇢ ⇢ Where to go from here](#where-to-go-from-here)

## One kernel, many namespaces

Where would you attach a tracepoint for a particular pod? All the containers on a Linux node share its kernel. If I attach a program to the entry of `write()`, it'll run for writes from the other pods on that node as well. I have to filter them out myself.

In this example I use the mount namespace of the application container. I also need permission to load the programs, access to the kernel's BTF and, for the syscall tracepoints, tracefs. A normal application container usually doesn't have all of that.

[![What changes when the target is a container](./ebpf-for-sres/23-containers.jpg "What changes when the target is a container")](./ebpf-for-sres/23-containers.jpg)  

## How slow is /store for the application?

Say I have an EFS volume (AWS's managed NFS service) mounted at `/store`. How long does the application spend in `write()`? What about `fsync()` and `close()`? And how much data does it get through in a second?

I wrote `storeiops` (example 13) to find out. Here's an example of its output with `-bycomm`. The numbers are illustrative.

```
16:02:11     PID COMM             OP         IOPS     MiB/s    AVG_us    MAX_us   ERR
               - java             write      1840      7.19      21.4    2210.9     0
               - java             read        310      1.21     812.3    9120.4     0
               - java             fsync        92      0.00    8410.2   41022.7     0
               - java             close        88      0.00    5120.6   30219.0     0
         total 2330 IOPS
```

I'd look at `fsync()` first. It's taking over 8 ms on average, whereas a `write()` takes about 21 microseconds. A buffered write can finish as soon as the kernel has copied the data into the page cache. On NFS you can then spend quite some time waiting for the data to be flushed on `fsync()` or `close()`.

By IOPS I mean the system calls the tool counted per second. That includes `close()`. A read may come entirely out of the page cache. I wouldn't compare that total directly with the EFS metrics.

[Example 13: storeiops](https://github.com/snonux/ebpf-for-sres/tree/main/examples/13-k8s-store-iops)  

## The workflow: debug container plus static binary

I use ephemeral containers (stable since Kubernetes 1.25) and a `kubectl` with the `sysadmin` debug profile. The container runtime has to support `--target` and I need permission to add a privileged debug container. I also check that the node has `/sys/kernel/btf/vmlinux`.

[Debug running pods (Kubernetes documentation)](https://kubernetes.io/docs/tasks/debug/debug-application/debug-running-pod/)  
[![The whole workflow on one slide](./ebpf-for-sres/24-k8s-workflow.jpg "The whole workflow on one slide")](./ebpf-for-sres/24-k8s-workflow.jpg)  

My pod is called `app-7d9f` and the container is called `app`. I've set the current kubectl namespace to the one the pod is running in.

```sh
kubectl debug -it pod/app-7d9f --target=app --profile=sysadmin \
    --image=docker.io/library/busybox:latest --container=ebpf-debug -- sh
```

`--target` asks the runtime to put the debug container in the app container's PID namespace. `--profile=sysadmin` makes the debug container privileged. I use BusyBox because it has a shell and `tar`, which `kubectl cp` needs.

I leave that shell open. In a second terminal, from the `examples` directory of the repository, I copy the binary across.

```sh
kubectl cp 13-k8s-store-iops/storeiops app-7d9f:/tmp/storeiops -c ebpf-debug
```

Back in the debug shell I check which PID belongs to the application. In this example it's 1. If the pod shares a PID namespace, PID 1 could be the pod's infrastructure process. In that case substitute the application's PID in both commands below.

```sh
ps
ls /proc/1/root/store           # the app's /store, seen from the debug container
```

If I can see the right files, I start the trace.

```sh
/tmp/storeiops -pid 1 -path /store -bycomm
```

When you press Ctrl-C and exit, the BPF programs are unloaded with the process. The ephemeral container stays in the pod spec as terminated until the pod is replaced. That's how Kubernetes works, there's nothing to delete.

### Gotchas

* Check `id` in the debug shell. I use an image that runs as root. The privileged profile alone doesn't change the user specified in the image.
* If tracefs is missing, `storeiops` tries to mount it so libbpf can look up the tracepoint IDs.
* A namespace enforcing the `baseline` or `restricted` Pod Security Standard rejects privileged debug containers. The node debugging example further down needs separate permissions.
* arm64 nodes (Graviton and friends) need an arm64 binary.

I count `read()`, `pread64()` and `readv()` as reads, and the corresponding writes as writes. The other rows cover `openat()`, `fsync()`, `fdatasync()` and `close()`. That leaves out quite a bit, e.g. `stat()`, `sendfile()` and `splice()`. With `mmap()` and `io_uring()` there may be no corresponding system call for an individual I/O at all.

## How storeiops filters

The kernel half gets two global variables from user space, the app's mount namespace and the device number of its `/store` file system:

```c
const volatile u64 target_mntns = 0;   // mount namespace inode, 0 = any
const volatile u32 target_dev = 0;     // kernel dev_t of the filesystem at -path
```

The first filter checks the inode number of the current task's mount namespace. That usually picks out the application container. A sidecar in the same pod can have a different mount namespace.

```c
static __always_inline bool in_target_container(struct task_struct *t)
{
    return !target_mntns || BPF_CORE_READ(t, nsproxy, mnt_ns, ns.inum) == target_mntns;
}
```

Next I need to know which file system a file descriptor belongs to. A file descriptor is an index into the process's table of open files. I follow it to the `struct file`, its inode and finally the superblock.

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

There's a catch here. `-path /store` selects the whole file system containing `/store`. If you forgot to mount the volume, you may end up counting I/O on the container's root file system! A bind mount of another directory on the same file system can match too.

For a `read()` I check both filters on entry and save a timestamp under the thread ID. On return I add the elapsed time to the totals for that PID and operation. With `openat()` I only have a file descriptor on return, so that's when I check the file system. Failed opens don't show up, even in the `ERR` column.

### The user side

So why pass `-pid 1` if I'm tracing a whole mount namespace? The Go program uses that PID to look up two things in `/proc`.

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

Once per interval the Go program reads and deletes the entries in the stats map. With `-bycomm` it groups the rows by name and operation before printing them. The program can miss updates while it's draining the map, and two threads can race when updating the maximum. I treat the numbers as a guide.

## Rehearsing it with podman

For a rehearsal I use a tmpfs and two local containers. That's enough to check the filters. I wouldn't draw any conclusions about NFS latency from a tmpfs, of course. Start in the root of the repository with the static binary from part 2.

```sh
cd examples/13-k8s-store-iops
sudo podman run -d --name app --mount type=tmpfs,destination=/store \
    registry.access.redhat.com/ubi9/ubi-minimal \
    sh -c 'while true; do dd if=/dev/zero of=/store/data bs=4k count=64 conv=fsync status=none; cat /store/data >/dev/null; cat /etc/os-release >/dev/null; sleep 0.1; done'
sudo podman run -d --name debug --privileged --pid=container:app \
    docker.io/library/busybox sleep 3600
sudo podman cp storeiops debug:/tmp/storeiops
sudo podman exec debug ps
sudo podman exec debug /tmp/storeiops -pid 1 -path /store -bycomm -duration 15s
sudo podman rm -f -t 0 --depend app   # removes debug too, it depends on app
```

Both `cat` commands run in the same container. Only the one reading `/store/data` should contribute to the read count. Have a look at `podman-demo.sh` in the same directory if you want to run the whole thing in one go.

[![podman-demo.sh: the app container, the debug container, and storeiops tracing only /store](./ebpf-for-sres/gif-13-storeiops.gif "podman-demo.sh: the app container, the debug container, and storeiops tracing only /store")](./ebpf-for-sres/gif-13-storeiops.gif)  

I also ran the real `kubectl` workflow, with the static arm64 binary on k3s on Amazon Linux 2023 (kernel 6.1) and an NFS 4.2 volume on `/store`.

## Measure the cost, and expect losses

Two questions come up every time: what does this cost, and can I trust the numbers?

[![Cost per program run, and dropped events](./ebpf-for-sres/28-overhead.jpg "Cost per program run, and dropped events")](./ebpf-for-sres/28-overhead.jpg)  

### Cost

How much time does the CPU spend running my BPF program? Linux can collect statistics for this. The setting is system-wide, so I save the old value and put it back afterwards.

```sh
(
    old=$(sysctl -n kernel.bpf_stats_enabled) || exit 1
    trap 'sudo sysctl -q "kernel.bpf_stats_enabled=$old"' EXIT
    sudo sysctl -q kernel.bpf_stats_enabled=1 || exit 1
    sleep 5
    sudo bpftool prog show      # look for run_time_ns and run_cnt
)
```

`overhead.sh` in example 10 runs a small workload and divides `run_time_ns` by `run_cnt` for programs with a non-zero count. If you're comparing two snapshots, divide the differences. On the 6.18 kernel my counting program took about 130 ns per run. At a million calls a second that's 0.13 seconds of CPU time every second.

That leaves out the cost of getting to the program in the first place. A uprobe, for example, involves a trap into the kernel. To find out what the application pays, run the same workload with and without the probe.

### Drops

What happens if I send an event for every system call and then take my time reading them? Example 10 has a `-slow` option for just that purpose. When the ring buffer fills up, the BPF program counts the failed reservations and carries on. It doesn't wait for the reader. Here are three seconds from the Rocky 9.9 VM.

```
received      385   dropped     7294 events/s
received      433   dropped     8385 events/s
received      420   dropped     8338 events/s
```

On my laptop I managed to lose quite a few more!

[![A slow reader: 700 to 900 events received per second, 150,000 to 290,000 dropped](./ebpf-for-sres/gif-10-drops.gif "A slow reader: 700 to 900 events received per second, 150,000 to 290,000 dropped")](./ebpf-for-sres/gif-10-drops.gif)  

I'd be very suspicious of a 99th percentile calculated from those few hundred events that made it through. What if most of the missing ones were from the busiest second? If I only need a histogram, I keep it in a map in the kernel. That saves me streaming every event. I still have to check for failed map updates, e.g. when a hash map fills up.

[Example 10: overhead and drops](https://github.com/snonux/ebpf-for-sres/tree/main/examples/10-overhead-drops)  

I try these tools on a staging box first. For tracing I'll usually need root or capabilities such as `CAP_BPF` and `CAP_PERFMON`. Mounting tracefs and accessing another process's files have their own permission checks.

## Where I use an LLM

I used an LLM to write the examples. It saved me quite a bit of typing, especially for the Go loader and the build scripts. What I find particularly useful is giving it the verifier log together with the C code.

Of course, I still had to run the examples on the kernels I was interested in. Just compiling the code wouldn't have told me about the problem with the syscall tracepoints on Rocky 9 from part 2.

What about going in the other direction? Given a trace and the source code, where would I start looking?

### Where did that fsync come from?

My I/O tracer `ior` uses libbpfgo, syscall tracepoints and CO-RE as well. I build a static binary on Rocky 9, so I can copy it into a debug container just like `storeiops`.

[Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  

[I/O Riot NG](https://git.buetow.org/ior)  

Be careful with `-pid` here. `storeiops` looks the PID up in the debug container's `/proc`. The PID filter in ior uses the PID as seen on the node. If I pass `-pid 1` to ior I could be tracing the node's init process! I use a node debug pod for this example and check the PID there. First I set `NODE` to the name of the node running the app.

```sh
kubectl debug "node/$NODE" -it --profile=sysadmin \
    --image=docker.io/library/busybox:latest -- sh
```

`kubectl` prints the name of the new debugger pod. In the second terminal I set `DEBUG_POD` to that name and copy my static ior binary across.

```sh
kubectl cp ior "$DEBUG_POD:/tmp/ior"
```

In the debug shell I check whether tracefs is already mounted and find the Java process. There may be several. Check the command line and `/proc/PID/cgroup` against the pod you're interested in before using the node PID. Here I'll use 48213 as an example.

```sh
test -d /sys/kernel/tracing/events || mount -t tracefs tracefs /sys/kernel/tracing
ps | grep java
PID=48213
cat "/proc/$PID/cgroup"
/tmp/ior -pid "$PID" -path /store/ -plain -duration 60 > /tmp/store.csv
```

I keep the debug shell open until I've copied the file out from the second terminal. Then I delete the debug pod.

```sh
kubectl cp "$DEBUG_POD:/tmp/store.csv" store.csv
kubectl delete pod "$DEBUG_POD"
```

Here are the first two events from a small shell loop writing to `/store`. The durations are in nanoseconds. The `-path` filter depends on the paths ior can associate with the calls, so it can give different results from the device filter in `storeiops`.

```
durationToPrevNs,durationNs,comm,pid.tid,name,ret,file
00000000,00032067,sh,1367274.1367274,openat,3,"/store/data%(3,O_WRONLY|O_CREAT|O_TRUNC)"
00006252,00008235,sh,1367274.1367274,write,2,"/store/data%(1,O_WRONLY|O_CREAT|O_TRUNC)"
```

Now suppose I see lots of `fsync()` calls in the full trace. With a local model I can give it the relevant source files and a sanitised excerpt from `store.csv` and ask something like this.

```
Which code paths could account for these fsync calls? Show me the
call sites and suggest how I could check which one it was.
```

A system call and a timestamp don't give me a source line. I take the suggestions as places to look. If there are two likely callers, I can put a uprobe on each one and check which one runs when the calls occur.

## What is loaded on this box?

While example 11 is running, try this in a second terminal.

```sh
sudo bpftool prog show name count_writes         # program ID, type and maps
sudo bpftool map dump name counts                # read a map from the outside
sudo bpftool perf show                           # perf event attachments
sudo bpftool prog dump xlated name count_writes  # the bytecode the verifier accepted
```

On my Rocky 9.9 test box 12 of the 14 loaded programs were systemd's own cgroup programs. That's why I filter by name. With these examples the loader closes its links when it exits. In general a program stays loaded as long as something holds a reference to it, e.g. a link, an open file descriptor or a pin in `/sys/fs/bpf`.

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

[2026-12-02 I/O Riot NG 1.3.1: beyond file I/O](./2026-12-02-ior-ng-1.3.1-beyond-file-io.md)  
[2026-05-17 Unveiling I/O Riot NG — Part 3: under the hood](./2026-05-17-unveiling-ior-ng-part-3.md)  
[2026-05-11 Unveiling I/O Riot NG — Part 2: install and compile once, run everywhere](./2026-05-11-unveiling-ior-ng-part-2.md)  
[2026-05-08 Unveiling I/O Riot NG — Part 1: a guided tour](./2026-05-08-unveiling-ior-ng-part-1.md)  
[2018-06-01 Realistic load testing with I/O Riot for Linux](./2018-06-01-realistic-load-testing-with-ioriot-for-linux.md)  

E-Mail your comments to `paul@nospam.buetow.org` :-)

[Back to the main site](../)  
