# Error codes of Irundykue-syry (scope v1)

This table is the complete set of THROW codes that Irundykue-syry generates. The
source of truth is `src/Irundykue/Exception/Taxonomy.idr`: the Idris compiler
checks there that no two conditions share a code, that every code decodes back
to its condition, that standard conditions use only numbers in `-255 ... -1` and
dialect conditions only numbers in `-4095 ... -256`, and that a singularity keeps
its standard code whether it is thrown or absorbed. The Forth names of the codes are in
`lib/errors.irundykue`, the counterpart of `errno.h`; `make errors-check` compares that file
with the Idris module. This document must be updated together with both.

## Rules

1. Forth 2012, section 9.3.1: values in `-255 ... -1` are used only as assigned by
   the standard (Table 9.1), values in `-4095 ... -256` only as assigned by a
   system, and programs must not define values in `-4095 ... -1`.
2. Section 9.3.4: a system that throws on a condition listed in Table 9.1 uses the
   listed code. A condition of Table 9.1 therefore keeps its number here.
3. A condition that Table 9.1 does not list gets a system code in `-4095 ... -256`.
4. A failure is described by the packet `F = (e, x, w_u, w_v, rho)`: `e` is a THROW code
   of this table, `x`, `w_u` and `w_v` are the operands (as in `test/neuron.tatatina`), and
   `rho` is the residue (`docs/NANDUTI.md`). In this version the value that `CO-EXECUTE`
   hands to a recovery operator is `e` (for example `-10`), not the raw `ESR_EL1` value. A
   singularity outside `CO-EXECUTE` is thrown with the same code.
5. The standard does not require a system to throw every code. This table is
   deliberately partial, and it is the documentation of "values used by CATCH and
   THROW" that section 9.4.1.1 asks for.

## Generated codes

| Code   | Name                  | Forth name (`lib/errors.irundykue`) | Meaning (Table 9.1 wording for standard codes) | Raised by                                              | First testable when                          |
|--------|-----------------------|---------------------|-------------------------------------------------|--------------------------------------------------------|----------------------------------------------|
| `-1` | `AbortExplicit` | `ERR-ABORT` | ABORT                                           | the word `ABORT`                                       | the interpreter exists                       |
| `-2` | `AbortWithMessage` | `ERR-ABORT-MESSAGE` | ABORT"                                          | the word `ABORT"`                                      | the interpreter exists                       |
| `-8` | `DictionaryOverflow` | `ERR-DICT-OVERFLOW` | dictionary overflow                             | allocation beyond the reserved dictionary region       | the dictionary exists                        |
| `-9` | `TranslationAbort` | `ERR-INVALID-ADDRESS` | invalid memory address                          | a data abort, absorbed by `CO-EXECUTE` or thrown       | the MMU is configured (`boot.S` does not yet)|
| `-10` | `DivByZeroResidue` | `ERR-DIV-BY-ZERO` | division by zero                                | an explicit divisor test in every division word of the core set: `/`, `MOD`, `/MOD`, `*/`, `*/MOD`, `FM/MOD`, `SM/REM`, `UM/MOD` (AArch64 `SDIV` and `UDIV` do not trap) | a division word exists (`/` first) |
| `-11` | `ContractionDefect` | `ERR-RESULT-RANGE` | result out of range                             | a checked arithmetic operation whose result is out of range (`docs/ARITHMETIC.md`) | checked arithmetic exists |
| `-20` | `ReadOnlyFault` | `ERR-READ-ONLY` | write to a read-only location                   | a permission fault                                     | page tables exist                            |
| `-23` | `AlignmentFault` | `ERR-ALIGNMENT` | address alignment exception                     | an alignment fault                                     | alignment checking is enabled                |
| `-256` | `TmeConflict` | `ERR-TME-ABORT` | hardware transaction aborted (system code)      | a non-zero failure status of `TSTART`                  | not with QEMU 8.2.2 or Zig 0.17.0 (no FEAT_TME) |
| `-257` | `PacViolation` | `ERR-PAC-FAILURE` | pointer authentication failed (system code)     | a failed authentication; hardware dependent            | pointer authentication is enabled            |
| `-258` | `Sve2DimensionError` | `ERR-ORTHO-SIZE` | orthogonal stack transfer is not exactly four cells (system code) | a transfer to or from the orthogonal stack | the interpreter exists                       |

Notes on single codes:

- `-256`: the failure status of `TSTART` has many bits and the code has one value,
  so the map from status to code is many-to-one and cannot be inverted. Keep the
  raw status in a separate cell if it is needed. Compare the quotient reading in
  `docs/REFERENCES.md`, where the upstream notes show `Cl_N(2)` to be a quotient of
  AC4 and not a cover.
- `-257`: with FEAT_FPAC a failed authentication raises a synchronous exception;
  without it the corrupted pointer is expected to fault later as an invalid
  address (`-9`). This is to be confirmed on the target hardware.
- `-258`: the rule that a transfer moves exactly four cells is the type of `ToOrtho`
  and `FromOrtho`. The phrase "a multiple of 4" of the first draft is kept only as
  the hardware reason (SVE vector lengths are multiples of 128 bits, that is, four
  32-bit lanes). It is not a statement about kernel dimensions: upstream, the
  kernels of single seeds `e_i + e_j` on `CD 4` have dimension 4 and at levels 5
  and 6 multiples of 4, but intersecting two seeds gives dimension 2 or 0.

## Derived words

A word that is defined from other words raises no code of its own: it raises what the
words in its definition raise. The table lists the words of `lib/cap.irundykue`,
which `test/cap.tatatina` tests.

| Word          | Codes it can raise | Reason                                                                 |
|---------------|--------------------|------------------------------------------------------------------------|
| `UMOD`        | `-10`              | the divisor is zero and `UM/MOD` throws. The high cell of the dividend is 0, so the quotient always fits and `-11` does not arise. |
| `CAP`         | `-10`              | the modulus `m` is zero. For every other `m` the result is at most `x` (it is `x` if `x < m`, and `x mod m + m <= x` otherwise), so it always fits: the final `+` does not wrap around and `-11` does not arise. |
| `CAPPED-BIG?` | none               | a comparison only.                                                     |

`CAP` therefore needs no new code, and `lib/errors.irundykue` and the Idris module are
unchanged. A bounded frontier that is built on these words would need a code for a full
frontier and one for an empty frontier. None is defined in this version. The standard
has `-3` and `-4` for stack overflow and underflow, which are not generated (see below).

## Not generated

Every other code of Table 9.1 is out of scope for this version, for example stack
overflow and underflow (`-3` to `-6`), undefined word (`-13`), compile-only word
(`-14`), control structure mismatch (`-22`) and the block, file, floating-point
and search-order codes. The standard allows a system not to throw on these
conditions (section 9.4.1.1 asks for the behaviour to be documented). The
behaviour of the system for these conditions is not specified in this version. The
arithmetic that produces `-11`, and what else is left open, is in `docs/ARITHMETIC.md`.

## Not implemented yet

`src/Irundykue/Typed.idr` is the specification of `CO-EXECUTE`. The exception path in
`src/arch/aarch64/vectors.S` (`sync_handler`) is a prototype, and the two disagree in the
four points below. `make test` does not show the differences yet: the kernel does not
interpret Forth, and `test/neuron.tatatina` and `test/cap.tatatina` are listed in `test/XFAIL`.

| Point                       | Specification                                                                                     | `sync_handler` today |
|-----------------------------|---------------------------------------------------------------------------------------------------|----------------------|
| Which exceptions are caught | Exactly the three singularity codes `-10`, `-9` and `-11` (`catchesExactlySingularities`). Any other code passes through. | Every synchronous exception at EL1 with `SP_ELx`, whenever `x28` is not 0. The class in `ESR_EL1` is not examined. |
| The value for the recovery  | The THROW code `e` (rule 4).                                                                      | The raw `ESR_EL1` value, in `x0`. No translation from the syndrome to a code exists. Such a translation would be many-to-one, like the one of `-256`. |
| The stacks                  | The stack of before the primary is restored, and the recovery runs on the original input with `e` on top (`coExecuteRecovers`). | Nothing is restored. The handler loads `ELR_EL1` from `x28`, clears `x28` and returns. The primary of `MAC-NORMAL` in `test/neuron.tatatina` drops `w_v` and then divides `x` by `w_u`, so the recovery would find none of its inputs. |
| The token                   | One token for each `CO-EXECUTE`, installed on entry and removed when the primary succeeds.       | One register, `x28`. The handler clears it, so a nested fault is fatal. Nothing clears it when the primary succeeds, because the word `CO-EXECUTE` does not exist yet, and an inner `CO-EXECUTE` cannot restore the token of an outer one. |

Division by zero does not depend on the handler: `SDIV` and `UDIV` do not trap, so `-10` is
thrown by an explicit divisor test in the division words. The handler matters for the codes
that the hardware raises, `-9` for example.

Two decisions are open.

- Where the syndrome becomes a code: in the handler, or in the first word of the recovery
  path. If the mapping is many-to-one, the raw syndrome stays in a separate cell, as for `-256`.
- How the inputs come back: `CO-EXECUTE` saves a copy of the inputs of the primary, and their
  number has to come from the stack effect of the primary, or a rule forbids the primary to
  write below its start. The model assumes that the original stack is available.