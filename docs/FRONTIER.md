# The frontier

Status: `lib/frontier.irundykue` and `lib/taps.irundykue` are implemented and
tested on a host Forth (gforth). The kernel does not run them yet.

## 1. One structure, two ends

A frontier is a bounded double-ended queue. It is a stack at one end and a queue
at the other, and the word that takes an item decides which:

| Word | End | Takes | Behaves as |
| --- | --- | --- | --- |
| `FR-PUSH` | bottom | adds the newest item | both |
| `FR-POP` | bottom | the newest item | stack, depth first |
| `FR-STEAL` | top | the oldest item | queue, breadth first |

There is no mode to switch and no key to compute it from. This is the deque of
work stealing: the owner pushes and pops at the bottom, and others steal from the
top.

Why no key. `quiver-yakitori/python/test/keys.py` measures how much of the
nullity `nu` a key explains. The stack/queue mode derived from the Golay weight
explains 1.9 % of it (a shuffled baseline gives 0.2 %); the size bit of `CAP`
explains 36 %. That is information about `nu`, not a gain in traversal, and
nothing here measured such a gain. Until it is measured, the mode follows the
role of the caller.

## 2. Discarding

The capacity is fixed when the frontier is created. A push to a full frontier
discards one item, chosen by the policy:

- `FR-REFUSE` (default): the new item.
- `FR-EVICT`: the oldest item, and the new one is stored. The frontier then holds
  the last `cap` items: a sliding window.

Nothing is lost silently. `FR-PUSH` returns true if an item was discarded,
`FR-DROPPED` counts the discards, and the hook set with `FR-ON-DROP` receives
each discarded item.

A saved state can be rebuilt (`SCHEME.md`, section 6). A discarded item of that
kind is therefore not lost for good: the hook lets the caller keep it as the
residue `R_i` of a `.nanduti` node, and expand it again later.

A variant that throws instead of returning a flag would need two dialect codes.
They are proposed and not defined: `-259` for a full frontier and `-260` for an
empty one. Defining them means changing `Taxonomy.idr`, `lib/errors.irundykue` and
`EXCEPTIONS.md` together, and passing `make errors-check`.

## 3. The window as the edge of a convolution

A convolution at position `t` of data `x` with taps `w` is

    y(t) = w0 * x(t) + w1 * x(t-1) + ... + w(k-1) * x(t-k+1)

The last `k` items are a frontier of capacity `k` with the `FR-EVICT` policy, and
`FR-PEEK j` is `x(t-j)`. The edges of the convolution are then states of the
frontier:

| Edge | In the frontier |
| --- | --- |
| no padding (valid) | produce `y` only when `FR-FULL?` |
| zero padding at the start | a window that is not full reads 0 past its items (`FR-PEEK`) |
| zero padding at the end (full) | push `k-1` zeros after the data |
| circular | start with the last `k-1` items of the data pushed |
| other paddings | start with other items; `FR-CHARGE` repeats one item |

Tested against `numpy.convolve` for the first three rows and against the
definition for the circular row (section 5). The other paddings follow from the
same mechanism and are not tested. Two dimensions (line buffers), strides and
dilation are not done.

## 4. Data as code: `TAPS`

`TAPS` reads `k` weights and a name, and defines a word with the weights built
into its code:

    1 2 3 3 TAPS smooth      \ smooth ( fr -- y )

The generated word reads only the window. A weight of 0 gives no code, and a
weight of 1 gives no multiplication. The macro does not depend on the table: each
use makes a word of its own. A table that comes from elsewhere, such as trained
weights, can be turned into such a word in the same way. How the weights are
learned is not part of this.

Limits:

- `TAPS` reads a name from the input, like `CREATE`; use it outside definitions.
- At most `TAPS-MAX` (32) weights.
- It needs `:`, `POSTPONE` and `LITERAL` to work from inside a definition, which the
  dialect's interpreter must provide.
- `DOT-TAPS` reads the weights of the last use of `TAPS`, so a comparison with the
  generated word has to run before the next use.

## 5. Evidence

- `test/frontier.tatatina` (golden output, `make host-check`): the two ends, the
  two policies and the hook, the three paddings, and the agreement of five
  generated words with the loop.
- Scratch checks (not in the repository): 600 random programs of 60 operations
  against Python's `collections.deque`; 300 random windows with 1 to 8 taps, zero
  and negative weights, against `numpy.convolve` (valid, full) and the circular
  definition. No difference in either. Of four deliberate faults, three were
  found; the fourth (a head index that is not wrapped) does not change behaviour,
  because `FR-SLOT` takes the modulus.

## 6. Not done

- Concurrent use. The words assume one owner. A deque that several workers use
  needs atomic operations and barriers, and the kernel runs one core.
- The throwing variant and its two codes.
- Measurements: stack end, queue end and deque on the tracing of the collector
  and on the propagation over a `.nanduti` network, by time and by the peak size
  of the frontier.
