# Rebuild Dunder

Run from the repository root on ARM64/macOS, ARM64/Linux, or x86-64/Linux.

```sh
dunder_bin="$(./tools/bootstrap.sh)"
"$dunder_bin" run examples/hello.ddr
```

The script verifies the SHA-256 of the host's seed and unpacks it. The seed
builds `selfhost/main.ddr`. The new compiler then builds the same source with
an automatic job count. If the binaries differ, a third build is performed.
Two consecutive builds must be byte-identical before the script
atomically replaces `build/selfhost/<host-target>/dunder`.
[Work budget and compiler jobs](../docs/tasks.md#the-compiler-as-a-task-consumer)

Rebuilding can run offline with a POSIX shell, gzip, a SHA-256 checker,
and standard file utilities. The Linux compilers use the system glibc.
Programs that only use Dunder's native runtime can still be built
as standalone ELF binaries.

## Origin of the seeds

The three seeds come from Dunder source revision `64a7d713ae9b4c4a428ea0ee642d94c46d19e909`
(Git tree `a994004270d53b64c916bb3eaa873c86455195fc`). Run
`./tools/bootstrap.sh` on that revision to reproduce
the unpacked compiler from the preceding seed.
Compression is `gzip -9 -n`.
The table lists the SHA-256 for the **unpacked** compiler. The sibling
`*.sha256` files verify the compressed files.

| Host | Entry file | SHA-256 |
| --- | --- | --- |
| ARM64/macOS | `selfhost/main.ddr` | `b11b6aaf3a3f3f8afff65fb297ebb532604d780760cb0c05f08c630270a73f13` |
| ARM64/Linux | `selfhost/main.ddr` | `69bb26eb14d874f0980ebfca18e5b7df191e8f5a6c41b55789eaf9e5932b3220` |
| x86-64/Linux | `selfhost/main.ddr` | `6d4628172a8061e1f3a4069efebfcdd8310c59a7e8dbebcdb7909bc7626921a8` |

The ARM64/macOS seed was verified with a byte-identical self-build from the updated seed,
and the ARM64/Linux and x86-64/Linux seeds were cross-built directly from the fixed-point-verified
ARM64/macOS compiler.
