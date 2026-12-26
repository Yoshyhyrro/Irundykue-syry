# Irundykue-syry

A Forth dialect for Armv8-A / Armv9-A, generated from an Idris 2 front end that
checks stack discipline at compile time. The generator emits AArch64 assembly,
Zig assembles and links it into a bare-metal kernel, and QEMU runs the result.

Forth 2012 compatibility is a design goal of the dialect. Conformance has not
been assessed yet, and no claim is made.

**Status: early prototype (package version 0.1.0).** The type-level front end and the
build pipeline work end to end. The Forth inner interpreter and the real
dictionary do not exist yet; the kernel boots, prints a banner and then parks the
core or, when a source file was inserted, echoes it and powers off. See
[Status](#status) for the exact scope.

## How it works

```
[ Idris 2 (irundykue.ipkg) ]
        |  type-checks data stack depth, orthogonal stack depth,
        |  Ext^1 recovery paths and transaction state; checks the typed
        |  integer and capped-number models and the THROW codes
        v
[ irundykue-gen (host executable) ]
        |  emits AArch64 assembly: a placeholder dictionary (banner and
        |  echo of the inserted file)
        v
[ Zig build system (build.zig) ]
        |-- assembles boot.S and vectors.S (EL1 setup, FP/ASIMD/SVE enable, vectors)
        |-- assembles the emitted dictionary (generated/forth_dict.S)
        '-- links with linker.ld for aarch64-freestanding
        v
[ irundykue-syry.elf / .bin (bare-metal AArch64 kernel) ]
        |
        v
[ QEMU virt machine ]
```

## Quick start

```sh
idris2 --build irundykue.ipkg   # type-checks and builds build/exec/irundykue-gen
zig build                       # runs the generator, assembles and links the kernel
zig build run                   # boots the kernel in QEMU
```

Expected output from `zig build run`:

```
irundykue-syry: cold boot at EL1
```

The kernel parks in a `WFE` loop afterwards. Press `Ctrl-A` then `X` to leave
QEMU.

`zig build run` keeps QEMU's default network device, which needs the option ROM
`efi-virtio.rom` (package `ipxe-qemu` on Debian and Ubuntu). `make run` passes
`-nic none` and does not need it.

`zig build` runs `idris2 --build` itself, so the first command is only needed
when you want to type-check without building the kernel.

### Make targets

The `Makefile` is the entry point for everything around the kernel. It needs GNU
make and bash; `make help` lists the targets.

| Target                | What it does                                                                 |
|-----------------------|------------------------------------------------------------------------------|
| `make kernel`         | Build `zig-out/bin/irundykue-syry.elf` and `.bin` (runs `zig build`)         |
| `make typecheck`      | Type-check and build the Idris 2 package                                     |
| `make manifest`       | Generate `project.syryaml` (`VERSION=x.y.z`, `GEN_ARGS="--name ..."`)        |
| `make manifest-check` | Compare `project.syryaml` with the generator and check the files it names (run `make scaffold` first on a fresh clone) |
| `make scaffold`       | Create the directories and placeholder files that the manifest names         |
| `make run`            | Run the kernel under QEMU; `FILES="a.4th b.tatatina"` inserts source files   |
| `make check-insertion`| Check that an inserted file reaches the kernel intact                        |
| `make test`           | Run the golden-output tests in `test/`                                       |
| `make test-list`      | List the tests                                                               |
| `make dist`           | Assemble `dist/irundykue-syry-VERSION.tar.gz` with its checksums             |
| `make errors-check`   | Check `lib/errors.irundykue` against the Idris taxonomy                      |
| `make host-check`     | Run the tests named in `test/HOST` with gforth (`REQUIRE_HOST=1`: fail if it is missing) |
| `make diagram`        | Render `docs/ARCHITECTURE.dot` with Graphviz; fails until that file is committed |
| `make premerge`       | Check what must be right before merging into main                            |
| `make clean`          | Remove test results, images and the bundle (`distclean` also removes more)   |

Variables such as `QEMU`, `ZIG`, `IDRIS2`, `MEMORY`, `TIMEOUT` and `KERNEL` can
be overridden on the command line.

### Inserting a Forth file

The kernel has no file system. `make run FILES=...` hands source files to it
through guest memory: the files are concatenated, a 16-byte header is prefixed
and QEMU's generic loader places the image at `0x41000000` before the first
instruction runs.

```sh
make run FILES=program.4th                   # insert one file and run
make run FILES="a.4th b.tatatina"            # files are concatenated in order
make run                                     # no input: the kernel parks (Ctrl-A, then X, leaves QEMU)
make run FILES=notes.txt ANY_EXT=1           # accept another extension
```

Accepted extensions are `.4th`, `.tatatina` and `.irundykue`; the payload may be
at most 1 MiB; file names must not contain spaces. Carriage returns are removed,
so files saved with CRLF line endings behave like LF files. The run stops after `TIMEOUT`
seconds (30 by default, `TIMEOUT=0` disables the limit) when files are inserted.

| Offset | Size | Content                                  |
|--------|------|------------------------------------------|
| 0      | 8    | Magic `SYRYIN01`                         |
| 8      | 8    | Payload length, little endian            |
| 16     | n    | Payload (Forth source text)              |

At the moment the kernel only echoes the inserted text to the UART and powers
the machine off through PSCI, so QEMU exits with status 0. The outer interpreter
that will consume the same buffer is not written yet.

### Tests

A test is `NAME.tatatina` with the expected output in `NAME.expected` in the same
directory (`TEST_DIR`, `test` by default). The kernel's boot banner is removed
from the output and trailing white space is ignored before the comparison.
`make test` prints `PASS`, `FAIL`, `XFAIL` or `XPASS` per test and fails if any
test failed or passed unexpectedly.

A file named `XFAIL` in the test directory lists tests that are known to fail
(one name per line, `#` starts a comment). Such a test is reported as `XFAIL`
while its output differs (`VERBOSE=1` shows the difference), and as `XPASS`,
which counts as an error, once it passes, so the list cannot go stale. Failures
of the setup itself (QEMU missing, no boot banner, timeout) are never hidden by
`XFAIL`.

`test/neuron.tatatina` and `test/cap.tatatina` are listed in `test/XFAIL` for now:
their expected output is written down in `test/neuron.expected` and
`test/cap.expected`, but the kernel only echoes the source until the interpreter
exists.

A file `NAME.needs` lists the files that a test depends on: one path per line,
relative to the repository root, `#` starts a comment. The runner inserts them in
that order before the test, so a test can use the definitions of `lib/` instead
of copying them. A path that does not exist is a failure of the setup, which
`XFAIL` does not hide. `test/cap.needs` lists `lib/cap.irundykue`.

A file named `HOST` in the test directory lists the tests that a host Forth can
run. `make host-check` runs them with gforth (`test/gforth-shim.4th` stands
in for `CO-EXECUTE`) and compares the output with `NAME.expected`. It needs no
kernel, so it checks the words and the expected output while the interpreter does
not exist; it does not show that the kernel agrees. Without gforth the target is
skipped, and `REQUIRE_HOST=1` turns that into an error (CI sets it).

### Release bundle

`make dist` builds the kernel, generates `project.syryaml` and writes
`dist/irundykue-syry-VERSION.tar.gz` (and its `.sha256`). The bundle holds the
kernel (`.elf` and `.bin`), `project.syryaml`, `LICENSE`, `README.md`, the
`Makefile`, the tests, the library files of `lib/`, a generated launcher `irundykue`
and `SHA256SUMS`. The
build stops if `LICENSE` is missing. The bundle does not contain `src/`, `docs/` or
`LICENSE_NOTICE.md`; the [License](#license) section of the bundled README states
where the sources are.

After extracting the archive, the kernel can be tried without any sources:

```sh
./irundykue test/neuron.tatatina    # insert a file and run it
make test                           # run the tests
make check-insertion
```

The launcher passes its arguments to `make run`, so it needs `make` and QEMU. Use
a `.tar.gz` for releases: GitHub's artifact `.zip` files do not preserve the
executable bit of the launcher.

### Using the generator directly

```sh
./build/exec/irundykue-gen                                # print the sample program as Forth text
./build/exec/irundykue-gen --emit-asm generated/forth_dict.S   # write the dictionary assembly
```

The sample program in `src/Main.idr` compiles to:

```forth
10 0 [: / ;] [: EXT1 DROP DROP DROP DROP 9999 ;] CO-EXECUTE 1 2 3 4 >ORTHO [H CL-CONTRACT ]H ORTHO>
```

The text uses quotation words (`[:` and `;]`) and words defined by this dialect
(`CO-EXECUTE`, `EXT1`, `>ORTHO`, `ORTHO>`, `CL-CONTRACT`, `[H`, `]H`).

## Prerequisites

| Tool                  | Purpose                                  | Verified with                          |
|-----------------------|------------------------------------------|----------------------------------------|
| Idris 2               | Front end and host-side generator        | 0.8.0 (used by CI)                     |
| A C compiler          | Required by the `refc` Idris 2 backend   | GCC                                    |
| Zig                   | Cross assembler, linker and build driver | 0.14.1, 0.15.2, 0.16.0, 0.17.0         |
| `qemu-system-aarch64` | Running the kernel image                 | 8.2.2                                  |
| GNU make and bash     | Manifest, run, test and release targets  | make 4.3                               |
| `gforth` (optional)   | `make host-check`                        | 0.7.3                                  |

Idris 2 is built from source with a Chez Scheme bootstrap (`make bootstrap
SCHEME=chezscheme`); on Debian and Ubuntu you need `chezscheme`, `libgmp-dev`
and `make`. See the [Idris 2 installation guide](https://idris2.readthedocs.io)
for details.

`build.zig` resolves CPU feature names and the `ObjCopy` format at compile time,
so the same file builds on Zig 0.14 and newer. Versions older than 0.14 are not
supported.

## The type-level model

In `src/Main.idr`, every Forth word is a constructor of one indexed type:

```idris
data Forth : (sd : Nat) -> (od : Nat) -> (tx : Bool) ->
             (sd' : Nat) -> (od' : Nat) -> (tx' : Bool) -> Type
```

| Index | Meaning                                     |
|-------|---------------------------------------------|
| `sd`  | Data stack depth                            |
| `od`  | Orthogonal (SVE2) stack depth               |
| `tx`  | Transaction state: `True` while inside `[H` |

A value of type `Forth sd od tx sd' od' tx'` is a program that starts in state
`(sd, od, tx)` and ends in state `(sd', od', tx')`. Sequencing (`>>>`) only
type-checks when the end state of the left program equals the start state of
the right one.

| Constructor            | Emitted text  | Effect on the indices                                                    |
|------------------------|---------------|--------------------------------------------------------------------------|
| `Push n`               | `n`           | `sd + 1`                                                                 |
| `Drop`                 | `DROP`        | `sd - 1`                                                                 |
| `Add`                  | `+`           | `sd - 1` (consumes two, produces one)                                    |
| `Div`                  | `/`           | `sd - 1` (consumes two, produces one)                                    |
| `Ext1`                 | `EXT1`        | `sd + 1` (the residue slot)                                              |
| `CoExecute xt1 xt2`    | `CO-EXECUTE`  | Both branches must end at the same depth; `xt2` starts one item deeper   |
| `ToOrtho`              | `>ORTHO`      | Moves exactly four items from the data stack to the orthogonal stack     |
| `FromOrtho`            | `ORTHO>`      | Moves exactly four items back                                            |
| `ClContract`           | `CL-CONTRACT` | No change to depths                                                      |
| `TxBegin`              | `[H`          | `tx` must be `False`, becomes `True` (no nesting)                        |
| `TxEnd`                | `]H`          | `tx` must be `True`, becomes `False`                                     |
| `Raw s`                | `s`           | No change; emits `s` verbatim                                            |

### Recovery with `CoExecute`

`CoExecute xt1 xt2` pairs a primary operator with a recovery operator. In the
specification (`src/Irundykue/Typed.idr`), when the primary throws a singularity
(`-9`, `-10` or `-11`), `xt2` runs on the restored stack with the THROW code on top
as the residue, which is why `xt2` begins with one extra item. Every other code
passes through. The type forces both paths to converge to the same depth, so the
code that follows never needs to know which path ran. The assembly handler does
not implement this specification yet (see [Known limitations](#known-limitations)).

The sample program is written to divide 10 by 0 and fall back to 9999:

```idris
CoExecute Div (Ext1 >>> Drop >>> Drop >>> Drop >>> Drop >>> Push 9999)
```

The recovery branch starts at depth 3 (two operands plus the residue) and must
end at depth 1, the depth the primary branch leaves.

### Integer types and the meaning of `CO-EXECUTE`

`src/Irundykue/Types/Integer.idr` defines the integer types (signed or unsigned, 8 to
64 bits; the two kinds are different types at every width), their ranges and the
wraparound `wrapTo`. `src/Irundykue/Typed.idr` defines typed instructions and their
meaning with `eval`: `AddWrap` and `MulWrap` wrap around and never throw;
`AddChecked` and `MulChecked` return the exact result when it fits and otherwise
throw `-11` without a result.

`CoExecute primary recovery` runs the primary; if it succeeds its output is used and
the recovery is not run. If it throws a singularity code (`-9`, `-10` or `-11`), the
stack of before the primary is restored and the recovery runs on the original input
with the THROW code on top; a recovery that succeeds leaves the same output types as
the primary, and a THROW of the recovery propagates outwards. Any other code passes
through unchanged. This model is separate from the AST in `src/Main.idr`, and the
generator does not use it. The Idris compiler checks these statements, the overflow
behaviour of the checked operations, and examples (including the wraparound
collision of `test/neuron.tatatina`). The model covers the data stack; the return
stack and the orthogonal stack are restored by the runtime in the same way.

### Capped numbers and the exactness index

`src/Irundykue/Capped.idr` is a typed model of the two words of `lib/cap.irundykue`.
A capped number `y` of the modulus `m` stands for a true number `x`, and its type says
how much of `x` is known. `Exact` means that `y` is the normal form of `x`
(`cap m x = y`). `Approx` means only that `x = y + k * m`, without the guard `m <= y` of
the shift, so a small `y` may stand for a large `x`. `CAP` returns an `Exact` number, and
`CAPPED-BIG?` returns a size bit that is as exact as its input. A false bit of an
`Approx` number says nothing, and an `Approx` bit cannot be used as a number: the compiler
refuses such a program (`failing` blocks in the file). The cells carry their proofs, as
`PushInt` does. The index is a type: the Forth words do not store it and the interpreter
does not check it. The model computes `cap` by repeated subtraction, so that its proofs
need no division theorem, and a table (`m` from 0 to 9, `x` from 0 to 80) compares it with
the reference `x` if `x < m`, and `x mod m + m` otherwise. For `m >= 1` this is what the
word computes; for `m = 0` the word throws `-10`. Note that `Exact` does not mean that
`y` equals `x`: a number that reached the modulus is still `Exact`.

## Runtime conventions

| Item                         | Convention                                                                   |
|------------------------------|------------------------------------------------------------------------------|
| Entry                        | `_start` in `boot.S`, running at EL1                                         |
| Data stack                   | `SP_EL0`, 32 KiB, top at `__forth_dstack_top`                                |
| Return / exception stack     | `SP_EL1`, 32 KiB, top at `__forth_rstack_top`                                |
| Memory map                   | The linker script uses 128 MiB at `0x40000000`; QEMU is started with 512 MiB |
| Inserted file                | Image at `0x41000000`, loaded by QEMU before reset; at most 1 MiB of payload |
| Arithmetic                   | `+` and `*` wrap around at the cell width; signed and unsigned are different types; a checked operation out of range throws `-11` and returns no result (`docs/ARITHMETIC.md`) |
| Vector table                 | `el1_vector_table`, 16 entries of 128 bytes, aligned to 2 KiB                |
| Recovery token               | `x28` holds the address of `xt2`, or 0 when no `CO-EXECUTE` is active        |
| Recovery path                | A synchronous exception at EL1 with `SP_ELx` (vector offset `0x200`) loads `ELR_EL1` from `x28`, passes `ESR_EL1` in `x0`, clears `x28` and executes `ERET` (prototype; differs from the specification) |
| Fatal path                   | Any other exception, or a synchronous exception with `x28 = 0`, parks in `WFE` |
| Boot hand-off                | `boot.S` jumps to `forth_cold_boot`, which the generated dictionary defines  |

`boot.S` enables FP, ASIMD and SVE/SVE2 without trapping (`CPACR_EL1`), installs
the vector base, sets up both stacks and clears `x28` before the first word
runs.

## Project manifest

`project.syryaml` is a minimal, Alire-inspired manifest. It names the project,
its main executable, its source directories, its hardware target and its legacy
dependencies:

```yaml
name: irundykue_app
description: AArch64 bare-metal Forth kernel with singularity resolution
version: 0.1.0
licenses: BSD-3-Clause
authors:
  - "Irundykue-syry Team"
executable: src/main.tatatina
source-dirs:
  - src
  - lib
target:
  arch: aarch64-none-elf
  features: [sve2, pac, tme]
dependencies:
  - vendor/compat.4th
```

The `licenses` value is the generator's default, which predates the change to
MPL-2.0 and does not describe the license of this repository (see
[License](#license)). The named executable and dependency are not in the
repository; `make scaffold` creates placeholders for them.

The file is generated, not written by hand. `configuration_file_Generate.idr`
validates the configuration and renders the manifest; `make manifest` builds that
generator into `.cache/` and runs it.

```sh
make manifest                          # write project.syryaml (rebuilt when its inputs change)
make manifest VERSION=0.2.0            # override the version
make manifest GEN_ARGS="--name my_app --features sve2,pac"
make manifest-check                    # the manifest matches the generator and the files exist
make scaffold                          # create missing referenced files as placeholders
```

The generator accepts more options, such as `--description`, `--license`,
`--author`, `--source-dir` and `--dependency`; its executable is
`.cache/configuration_file_Generate/exec/configuration_file_Generate` and
`--help` lists them. `.cache/` is listed in `.gitignore`.

### File extensions

| Extension     | Kind                           | Checked by the generator                |
|---------------|--------------------------------|-----------------------------------------|
| `.syryaml`    | Project manifest               | Not checked; `make manifest` names the file |
| `.tatatina`   | Main executable stream         | `executable` must end in this extension |
| `.irundykue`  | Definitions and specifications | Searched under `source-dirs`            |
| `.4th`        | Legacy Forth asset             | Every `dependencies` entry              |
| `.nanduti`    | Symbolic Piet dialect          | Registered in the extension registry; see `docs/NANDUTI.md` |

The extension of an executable or dependency is part of its type in the
generator, so a manifest that names `src/main.4th` as its executable cannot be
produced. Paths must be relative, use only `A-Z a-z 0-9 _ . / -`, and contain no
empty, `.` or `..` segments. Every problem found is reported at once.

The manifest lists `tme` as a CPU feature, and the generator prints a note about
it: Zig 0.17.0 has no `tme` feature and QEMU 8.2.2 does not emulate FEAT_TME (see
[Known limitations](#known-limitations)). `build.zig` does not read the manifest
yet; its CPU features are still set in `build.zig` itself.

## Repository layout

```
.github/workflows/ci.yml              Continuous integration
LICENSE                               Mozilla Public License 2.0 text
LICENSE_NOTICE.md                     Change from BSD-3-Clause to MPL-2.0
irundykue                             Shell front end; run and manifest fail without untracked helpers
build/                                Committed Idris 2 build output (rewritten by builds)
project.syryaml                       Project manifest, generated by make manifest
Makefile                              Manifest, run, test and release targets
configuration_file_Generate.idr       Manifest generator (Idris 2), built by make
irundykue.ipkg                        Idris 2 package description
build.zig                             Zig build graph
src/Main.idr                          Generator entry point and the prototype AST
src/Irundykue/AST.idr                 Indexed Forth AST (planned home, currently a stub)
src/Irundykue/Codegen/AArch64.idr     AArch64 assembly emission (placeholder dictionary)
src/Irundykue/Types/Singularity.idr   Type-level singularity machinery (stub)
src/Irundykue/Types/Integer.idr       Integer types, ranges and wraparound
src/Irundykue/Typed.idr               Typed instructions and the meaning of CO-EXECUTE
src/Irundykue/Capped.idr              Typed model of CAP and CAPPED-BIG? with the exactness index
src/Irundykue/CapAff.idr              Typed model of AFF-UNIT, AFF-GEN and AFF*
src/Irundykue/Exception/Taxonomy.idr  THROW codes with proofs of range and distinctness
src/arch/aarch64/boot.S               Reset entry: CPACR_EL1, VBAR_EL1, stacks
src/arch/aarch64/vectors.S            EL1 exception vector table and recovery handler
src/arch/aarch64/linker.ld            Memory map for the QEMU virt machine
lib/errors.irundykue                  Names, range predicates and messages of the THROW codes
lib/cap.irundykue                     Capped numbers: UMOD, CAP and CAPPED-BIG? (size bit and residue)
lib/capaff.irundykue                  Capped affine summaries of words of types (needs cap.irundykue)
lib/frontier.irundykue                Bounded double-ended queue, also used as a window
lib/taps.irundykue                    Macro that turns a table of weights into code (needs frontier.irundykue)
lib/scheme/reader.irundykue           Event reader of Scheme text with explicit state
lib/ml/                               Fixed-point echo state network and recursive least squares
generated/                            Output of irundykue-gen (git-ignored)
.cache/                               Build cache of the manifest generator (git-ignored)
docs/EXCEPTIONS.md                    THROW codes of the dialect (scope v1)
docs/ARITHMETIC.md                    Arithmetic of the dialect (wraparound, checked operations)
docs/NANDUTI.md                       Specification of the .nanduti dialect
docs/REFERENCES.md                    Design background and upstream correspondence
docs/SCHEME.md                        Design of an R7RS-small implementation in the dialect
docs/FRONTIER.md                      The frontier, its use as a window, and TAPS
docs/ML.md                            The words of lib/ml: formats, evidence and limits
test/                                 Golden-output tests: NAME.tatatina, NAME.expected, NAME.needs, XFAIL, HOST
test/gforth-shim.4th                  Stand-in for CO-EXECUTE on gforth (host-check only)
test/data/                            Generated model and input streams of the esn-fixed test
```

## Continuous integration

The workflow in `.github/workflows/ci.yml` runs on pushes to `main` and to `feature/**`,
`bugfix/**` and `hotfix/**` branches, on pull requests to `main`, and on manual
dispatch. The job `verify-and-build`:

1. installs QEMU, Chez Scheme, Clang and GMP, and sets up Zig (pinned to 0.17.0);
2. builds Idris 2 from source (cached) and type-checks the package;
3. runs `zig build` and inspects the ELF;
4. boots the kernel in QEMU for five seconds and requires the banner
   `cold boot at EL1` and a timeout exit status (124);
5. runs `make check-insertion`, `make test` and `make errors-check`;
6. runs `make dist` (when `configuration_file_Generate.idr` is in the repository)
   and uploads the release bundle;
7. uploads `irundykue-syry.elf` and `irundykue-syry.bin` as artifacts.

On pull requests the workflow also runs `make premerge`.

A second job, `host-forth-check`, installs gforth and runs `make host-check`. It
does not wait for the Idris 2 bootstrap, and while the kernel does not interpret
Forth it is the only check that the words of `lib/` and the expected output agree.

The workflow calls only tracked files: `make` targets, `zig build` and
`idris2`. Local helper scripts are not needed by CI.

The smoke test uses `-M virt` without `virtualization=on`, because QEMU enters
the kernel at EL2 when virtualization is enabled while `boot.S` expects EL1. It
also passes `-nic none`; the default network device needs the `efi-virtio.rom`
option ROM from the `ipxe-qemu` package, which is not installed with
`--no-install-recommends`. If `zig build run` fails with `failed to find romfile
"efi-virtio.rom"` on your machine, install `ipxe-qemu` or add `-nic none` to the
QEMU arguments in `build.zig`.

## Status

Working:

- the indexed `Forth` AST, the `>>>` combinator and compilation to Forth text;
- `--emit-asm`, which writes a placeholder dictionary defining
  `forth_cold_boot`;
- the EL1 boot path, vector table and recovery handler, assembled and linked
  by Zig;
- booting under QEMU and printing the banner and the current exception level
  over the PL011 UART;
- inserting Forth source files into guest memory and echoing them back
  (`make run`);
- a golden-output test runner (`make test`) and a release bundle (`make dist`),
  both run in CI;
- typed integer instructions with the semantics of `CO-EXECUTE`
  (`src/Irundykue/Typed.idr`) and the capped-number model
  (`src/Irundykue/Capped.idr`), both checked by the Idris 2 compiler;
- the THROW-code taxonomy and its Forth names (`make errors-check`);
- the words of `lib/cap.irundykue`, tested on gforth (`make host-check`).

Not implemented yet:

- the Forth inner interpreter, the outer interpreter that would read the
  inserted source, and the real dictionary;
- the Forth 2012 core word set and any conformance testing;
- a `CO-EXECUTE` word and an exception handler that follow the specification;
- a connection between the typed models and the code generator;
- the split of `src/Main.idr` into `Irundykue.AST`, `Irundykue.Codegen.AArch64`
  and `Irundykue.Types.Singularity` (the prototype AST still lives in `Main`);
- passing kernel tests: `test/neuron.tatatina` and `test/cap.tatatina` are known
  failures until the interpreter exists.

## Known limitations

- **Division by zero does not trap.** AArch64 `SDIV` and `UDIV` return 0 for a
  zero divisor without raising an exception. The `/` word has to test the
  divisor and raise an exception explicitly for `CO-EXECUTE` recovery to
  trigger.
- **The exception handler differs from the specification.** `sync_handler`
  catches every synchronous exception while `x28` is set, passes the raw
  `ESR_EL1` value instead of a THROW code, restores no stack and supports only
  one recovery token. See "Not implemented yet" in
  [`docs/EXCEPTIONS.md`](docs/EXCEPTIONS.md).
- **TME cannot be assembled or run with the current toolchain.** Zig 0.17.0 has
  no `tme` CPU feature and QEMU 8.2.2 with `-cpu max` reports
  `ID_AA64ISAR0_EL1.TME = 0`. `TxBegin` and `TxEnd` are type-checked and emitted
  as text only. Older Zig releases (0.14 to 0.16 were checked) do list `tme`,
  and `build.zig` enables it when the running Zig provides it. Arm has
  [withdrawn FEAT_TME](https://developer.arm.com/documentation/102105/lb-05/)
  from the A-profile architecture, and LLVM 22 removed support for it.
- **The AST types check shape, not meaning.** In `src/Main.idr`, `CoExecute`
  enforces that both paths end at the same stack depth. It does not yet express that the recovery result
  is independent of the failure that triggered it, nor that it distinguishes
  exactly the failures it should.
- **Non-nesting of transactions is an implementation rule.** The `Bool` index
  forbids nested `[H`, which is a discipline of this dialect and not a property
  taken from the background material.
- **Builds modify tracked files.** `build/exec/irundykue-gen` and its C source
  are committed, so a build leaves the working tree modified.

## Error codes

The THROW codes that the dialect generates are fixed in `docs/EXCEPTIONS.md` (scope
v1) and, as the source of truth, in `src/Irundykue/Exception/Taxonomy.idr`. Codes of
Forth 2012 Table 9.1 keep their numbers; conditions of the dialect use `-256` and
below.

`lib/errors.irundykue` gives the codes their Forth names (`ERR-DIV-BY-ZERO`, ...), range
predicates and messages, as the counterpart of `errno.h`. `make errors-check` compares it
with the Idris module, and CI runs the check.

## Architecture

`make diagram` renders `docs/ARCHITECTURE.dot` to `docs/ARCHITECTURE.svg` with Graphviz,
but the source file is not in the repository yet. `docs/NANDUTI.md` describes the intended
scope of the `.nanduti` dialect; nothing in it is implemented.

## Background

The design draws on a set of Agda notes about recovering information lost by a
coarse map with a second operator, and about Clifford and Heisenberg structures
over Cayley-Dickson algebras. The relation between those notes and the words of
this dialect is a set of analogies, not a formal derivation. Each construct is
classified (for example as analogy, name only, mismatch or open) in
[`docs/REFERENCES.md`](docs/REFERENCES.md), together with the upstream
statements it corresponds to.

## License

Irundykue-syry is licensed under the Mozilla Public License, version 2.0
(MPL-2.0); see [`LICENSE`](LICENSE). Releases up to and including
`v0.1.1.alpha.1` were published under the BSD 3-Clause License; see
[`LICENSE_NOTICE.md`](LICENSE_NOTICE.md).

The source code of the tools and of the ELF and BIN kernel images is available at
<https://github.com/Yoshyhyrro/Irundykue-syry>. Whoever distributes these images
must tell the recipients where the source is and under which license it is
provided (MPL-2.0, Section 3.2).