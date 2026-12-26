# Fixed-point echo state network and online adaptation

Status: `lib/ml/` is implemented and tested on a host Forth, with 64-bit and with
32-bit cells. The kernel does not run it yet, and it has not run on a microcontroller.

## 1. Purpose

An actuator with hysteresis, such as an artificial muscle, needs a different command
for the same position depending on its history. The words here compute that command
from the desired trajectory with a small echo state network (ESN), and adapt the
linear readout of the network to one device, sample by sample, by recursive least
squares (RLS). Only the readout is learned; there is no backpropagation.

The model, the training and the evaluation are in the Python project
`muscle-hysteresis`. **All devices there are simulated.** Nothing here was measured on
a real muscle.

## 2. Files

| File | Content |
| --- | --- |
| `lib/ml/fixed.irundykue` | exact double-cell products, rounding shift, reciprocal, ADC and DAC conversion |
| `lib/ml/esn.irundykue` | `ESN-USE`, `ESN-RESET`, `ESN-STEP`, `READOUT` |
| `lib/ml/rls.irundykue` | `RLS-ALLOT`, `RLS-RESET`, `RLS-UPDATE` |
| `test/data/esn100.irundykue` | generated: a network of 100 units as Forth data |
| `test/data/esn100-stream.irundykue` | generated: two simulated input streams |
| `test/esn-fixed.tatatina` | the bit-exactness test |

## 3. Use

```forth
MODEL-N MODEL-PTR MODEL-COL MODEL-VAL MODEL-WIN MODEL-BIN MODEL-TANH MODEL-BETA MODEL-LEAK
ESN-USE  RLS-ALLOT

ESN-RESET                          \ at the start of a trajectory
( count ) ADC>FX ESN-STEP          \ the position wanted 5 samples from now
READOUT FX>DAC                     \ the command, 0..1023

1342177280 RLS-RESET               \ once: P = 10 I, that is 2^27 / tau with tau = 0.1
( count ) ADC>FX ESN-STEP          \ to adapt: the position measured 5 samples later
( code )  DAC>FX RLS-UPDATE        \ and the command that was applied
```

The look-ahead of 5 samples belongs to the model. When adapting, the command must
therefore be delayed by 5 samples against the measurement.

## 4. Formats

A number with `f` fractional bits is the integer `x` standing for `x / 2^f`.

| Quantity | Fraction bits | Bits used, of 31 |
| --- | --- | --- |
| state, input, feature, output, error | 28 | 28 to 29 |
| pre-activation (argument of `tanh`) | 28 | 30 |
| readout `beta` | 24 | 30 |
| covariance `P` | 27 | 31 |
| `V = P phi` | 23 | 27 |
| gain `K` | 28 | 29 |
| denominator `1 + phi . V` | 19 | 23 |

"Bits used" is the largest magnitude seen in the runs of section 5. Two margins are
thin, and nothing in the words checks them:

- `P` starts at `1 / tau` = 10 in a format that ends at 16, so `tau` must be above 1/16.
- The largest pre-activation seen is 3.85. The table of `tanh` ends at 4; beyond it the
  argument is limited, which costs at most 7e-4 in `tanh`.

Every shift is at most 31, so that the source is valid for a 32-bit cell.

## 5. Evidence

- **Bit exactness.** `test/esn-fixed.expected` is written by an integer model in Python,
  not by a Forth. gforth 0.7.3 reproduces it with 64-bit cells, and a build of gforth
  0.7.3 for i386 (indirect threaded engine) with 32-bit cells. In a longer check outside
  the repository, `beta` and all 10,404 entries of `P` agree after 24,000 samples of
  RLS, for two devices, in both cell sizes.
- **Inference.** The RMSE of the command differs from the floating-point model by at most
  0.0003 of full scale (mean of five networks, two test sets).
- **RLS.** After 24,000 samples the RMSE is 0.999 to 1.001 times that of the
  floating-point solution, in 8 cases (4 devices, 2 networks). It falls from 0.108 with
  the readout common to all devices to 0.048.

## 6. Cost

Multiplications per sample, counted from the formats and not measured: about 1,400 for
inference; 16,065 and one division for RLS. At 100 samples per second that is 0.14
million per second, and 1.75 million with RLS at every sample. `P` takes 40.6 KiB in
32-bit cells; the network and its state take about 13 KiB, of which the weights, the
column indices and the table can stay in read-only memory.

These are 32 x 32 -> 64 bit products. A processor without such an instruction, such as
an Arm Cortex-M0+, needs several multiplications for each.

## 7. Not done

- A run on a microcontroller, and any timing there.
- Forgetting, drift of a device, and streams longer than 24,000 samples. Without
  forgetting `P` only shrinks; with it, `P` can grow out of its format.
- Limits on the command and on its rate. **Do not drive a real actuator from these words
  without independent limits on current and temperature.**
- Packing: every number takes a cell, including the column indices.
