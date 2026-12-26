# R7RS-small in the Irundykue dialect: design

Status: design. Nothing in this document is implemented.

## 1. Goal

Implement R7RS-small in the dialect, and use it to run the worm chemotaxis
experiment (`experiments/worm_chemotaxis` in `zombiebubble-boids`, branch
`feature/worm_test`) with the same conclusions as the Python reference.

## 2. Starting point

- The kernel echoes the inserted source. It has no inner or outer interpreter.
- The dialect fixes wraparound and checked arithmetic (`ARITHMETIC.md`) and the
  THROW codes and `CO-EXECUTE` (`EXCEPTIONS.md`).
- gforth already runs the library words (`make host-check`).

## 3. What "the same" means

The Python run cannot be matched bit for bit with other random numbers, so there
are three levels.

| Level | Input | Criterion |
| --- | --- | --- |
| G1 functions | fixed arguments | salt field, gradient, pirouette rate: relative error at most 1e-12 |
| G2 trajectories | random numbers recorded by the reference, 200 steps | positions within 1e-6 mm without forces, 1e-2 mm with forces (the engine uses 32-bit floats) |
| G3 statistics | own random numbers, all 26 conditions, 40 plates | at most 3 conditions differ from the reference by more than the combined 95 % interval, and the attraction outcomes of H0 to H3 are unchanged |

## 4. Layers

| Layer | Content | Written in |
| --- | --- | --- |
| L0 | inner and outer interpreter, dictionary | AArch64 assembly |
| L1 | Forth core subset, floating point, `CATCH`/`THROW`, `CO-EXECUTE` as specified | assembly and dialect |
| L2 | values, heap, garbage collector, event reader, tree builder, printer | `.irundykue` |
| L3 | compiler from Scheme to threaded code | `.irundykue` |
| L4 | standard libraries | Scheme, with primitives in the dialect |
| L5 | the experiment | Scheme |

The entry stream is a `.tatatina` file and the definitions are `.irundykue`
files, as the manifest rules require. The last word of the Forth stream hands
the rest of the inserted image to the Scheme reader.

L2 to L5 are developed on gforth first, with a host shim like
`test/gforth-shim.4th`. L0 is needed only to run them in the kernel, so the two
tracks can proceed in parallel.

## 5. Decisions

**D1. NaN-boxed values.** A value is one 64-bit cell. A double is stored as
itself; other types use the quiet NaN space with a tag and a 48-bit payload.
Floating-point arithmetic then allocates nothing. NaN results are canonicalised.

**D2. Numbers.** Exact integers are 48-bit; inexact numbers are doubles. There
are no exact rationals or complex numbers, which section 6.2.3 of the report
permits. `(/ 3 4)` is `0.75`. An exact result out of range throws `-11`. Exact
division by zero throws `-10`; inexact division follows IEEE 754.

**D3. Own control stack.** Scheme frames live on a stack in the heap area, not
on the Forth return stack. A tail call reuses the frame, which gives proper tail
recursion. `call/cc` copies the stack, and `dynamic-wind` keeps a list of
winders beside it.

**D4. Precise copying collector.** Two semispaces (Cheney). The roots are the
control stack, the globals, the symbol table and the constants. No Scheme value
may stay on the Forth data stack across an allocation.

**D5. Errors.** `raise`, `guard` and `with-exception-handler` are built on
`CATCH`/`THROW`. A wrong argument type throws `-12`, exhausted memory `-59`.
`CO-EXECUTE` keeps its specified meaning. New codes go into `EXCEPTIONS.md`.

**D6. Transcendental functions.** `(scheme inexact)` must be complete if
offered. `sqrt` is an instruction; the others are primitives that call Zig's
`std.math`, which the kernel build already provides.

**D7. Random numbers.** R7RS-small has none. A library `(irundykue random)`
provides a 64-bit generator written in the dialect, normal deviates, and a
replay mode that reads recorded numbers (for G2).

**D8. Memory.** `boot.S` leaves the MMU off. Before the heap is used in the
kernel, map RAM as cacheable normal memory; until then all accesses must be
aligned.

**D9. License.** The flocking forces are rewritten in Scheme. `math.zig` of
`zombiebubble-boids` is GPL-3.0 and is not linked into the MPL-2.0 kernel.

## 6. The reader state and `.nanduti`

A `.nanduti` node is `(P_i, S_i, R_i)`, and `NANDUTI.md` leaves the execution
state `S_i` open. For a program that comes from Scheme text, the state of the
sequential reader is a candidate for it. It has two parts:

- the depth: the number of forms that are open;
- the head: the first element of the innermost open form, which tells whether a
  nested list is a call, a binding list or data.

The same shape fits a command word. In Piet a command is selected by the change
from one block to the next, so decoding the next command needs the block before
it. In both cases the state holds what the next step needs from what came before.

Rules for such a state:

1. **A cache, not a source.** It is a function of the text before the node, and
   it may be dropped and rebuilt by reading that text again.
2. **Resumable.** It can be saved at any point. Reading from a saved state gives
   what a complete reading gives from that point on. A node can then be entered
   without reading from the start; a checkpoint every K events bounds the replay.
3. **No recursion.** The depth is limited by `RD-MAXDEPTH` (1024), not by the
   32 KiB return stack.
4. **Not the operand depth.** The compiler derives the number of pending operands,
   the index `sd` of `Main.idr`, from the structure; it is related to the depth
   of the forms but is a different number.
5. **Reclaimable.** A saved state is a weak entry. The collector may drop it, and
   the reader rebuilds it by replay from the nearest saved state before it, so
   only the time of the replay is lost.

The frontier that the collector or a propagation walks is described in
`FRONTIER.md`; it discards by a policy, and a discarded item can be re-derived.

Counters in a state. A count that only grows, such as the nodes reached or the
arguments seen, can live in the capped semiring. `CAP` makes the natural numbers
a finite commutative semiring of 2m elements (the Boolean semiring for m = 1),
and the size bit says that a count has left the exact region, which is the
frontier. The exactness index of `Irundykue.Capped` tells whether the count may
be trusted.

A count that also shrinks cannot live there:

- The normal form of `CAP` wraps, so it cannot be decremented. For m = 4, the
  numbers 4 and 8 have the same normal form, and their predecessors have not.
- The depth of the forms is the unmatched-open count of a bracket text. The
  summaries of such texts compose associatively, as pairs (unmatched closes,
  unmatched opens), and form the bicyclic monoid. Every homomorphic image of
  that monoid is cyclic or a copy of it, so no finite quotient keeps the depth.
  Equivalently, no recogniser with n states accepts balanced brackets up to
  depth n.

Hence the depth is exact up to `RD-MAXDEPTH` and an error beyond it. A shrinking
count that may pass a frontier is a sticky count, as in limited-field reference
counting: it stops at the frontier, ignores later changes, and is restored by a
trace. Stopping at the frontier is safe; wrapping is not. In
`quiver-yakitori/python/test/cap_frontier_check.py`, with m = 16, a wrapped count
reached zero too early for 3247 of 100000 objects, and a sticky count for none.

`lib/scheme/reader.irundykue` (M1a) is this reader. Whether `S_i` carries more,
such as the previous command, is left to the design of `.nanduti` itself.

## 7. The target program

The experiment needs `(scheme base)`, `(scheme inexact)`, `(scheme write)` and
`(irundykue random)`. It needs no user macros, strings beyond output, or files;
results leave as CSV over the UART.

One step has five phases, in this order, which G2 depends on:

1. salt concentration and `dC/dt` for every agent;
2. optional Laplacian diffusion of `dC/dt`;
3. curving and pirouette;
4. flocking forces, computed for all agents from the positions at the start of
   the step and the headings left by phase 3, and only then applied;
5. movement and reflection at the rim.

```scheme
;; Phase 3 for agent i at step k.  radians, noise, pirouette-draw and
;; new-heading are helper procedures of the program.
(define (steer! i k)
  (let* ((th    (vector-ref heading i))
         (perp  (- (* (cos th) (vector-ref grad-y i))
                   (* (sin th) (vector-ref grad-x i))))
         (curve (+ (noise k i) (* valence 12.7 perp)))
         (rate  (+ 0.0033
                   (/ 0.023 (+ 0.40 (exp (* 140.0 valence (vector-ref dcdt i))))))))
    (vector-set! heading i
                 (if (< (pirouette-draw k i) (* rate dt))
                     (new-heading k i)
                     (+ th (radians (* curve speed dt)))))))
```

## 8. Performance

Measured on an x86-64 host for 1e6 agent-steps of the single-agent model:

| Implementation | Time |
| --- | --- |
| Zig, native | 0.09 s |
| Zig, AArch64 bare metal under QEMU 8.2.2 (TCG) | 1.16 s |
| gforth 0.7.3, threaded code, native | 0.27 to 0.34 s |

The full experiment has 62.4e6 agent-steps. If threaded code costs 3 to 4 times
native under QEMU too, and Scheme costs 2 to 5 times Forth, it needs about 7 to
25 minutes plus the neighbour loops. The two factors under QEMU are assumptions,
and the neighbour loops were not measured. An interpreter is therefore the first
target; a native-code back end is reconsidered after the measurement in M4.

## 9. Milestones

| Step | Content | Done when |
| --- | --- | --- |
| M0 | L0 and L1 in the kernel | the tests in `test/XFAIL` pass |
| M1a | event reader with explicit state (`lib/scheme/reader.irundykue`) | `test/scheme-reader` passes on gforth and agrees with an independent reference reader |
| M1b | values, heap and collector (L2) on gforth | a collection preserves live data |
| M1c | tree building, `read` and `write` | a round trip of the text of the standard examples |
| M2 | L3: core forms, closures, tail calls, `call/cc` | 1e7 tail calls run in constant space; `ctak` is correct |
| M3 | the needed subset of L4, and the experiment | G1 |
| M4 | replay mode | G2; time per agent-step measured |
| M5 | full run | G3 |
| M6 | complete R7RS-small: all of `(scheme base)`, `syntax-rules`, `define-library` | the R7RS tests of chibi-scheme pass, apart from listed restrictions |

M3 to M5 use a subset of the language. The implementation is not called
R7RS-small before M6, because the report requires the whole base library.

## 10. Where the files go

`Irundykue-syry` holds the implementation, the Scheme experiment and recorded
data as plain text. Python stays in `zombiebubble-boids`, including the script
that records random numbers and reference trajectories.

## 11. Open decisions

- Whether 48-bit exact integers are enough, or bignums are wanted later.
- Whether M0 or the gforth track starts first.
