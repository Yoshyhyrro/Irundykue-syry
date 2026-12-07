-- SPDX-License-Identifier: MPL-2.0
module Irundykue.Typed

import Data.So
import Irundykue.Exception.Taxonomy
import Irundykue.Types.Integer

%default total

-- Typed integer instructions and the meaning of CO-EXECUTE.
--
-- A program has a stack effect `TypedInstr in out`, where `in` and `out` are the
-- types of the cells on the stack. Wraparound operations (`AddWrap`, `MulWrap`)
-- reduce the result modulo 2^w and never throw. A checked operation
-- (`AddChecked`, `MulChecked`) returns no result when the exact result is out of
-- range: it throws -11 (the code of `ContractionDefect`, docs/ARITHMETIC.md).
--
-- CO-EXECUTE (primary : s -> r) (recovery : (ThrowCode, s) -> r):
--   * if the primary succeeds, its output is used and the recovery is not run;
--   * if the primary throws, the stack of before the primary is restored and the
--     recovery runs on the original input with the THROW code on top;
--   * if the recovery succeeds it leaves the same output types as the primary;
--   * a THROW of the recovery propagates outwards.
-- The model has the data stack only. The return stack and the orthogonal stack
-- are restored in the same way by the runtime.

-- The type of a THROW code: a signed cell.
public export
ThrowCode : IntType
ThrowCode = I64

-- -11, from the taxonomy.
public export
RangeCode : Integer
RangeCode = cast (tokenValue ContractionDefect)

-- The result of running a program: an output, or a THROW code and no output.
public export
data Outcome : Type -> Type where
  Ok    : a -> Outcome a
  Threw : Integer -> Outcome a

-- A stack whose cells have the given types. The value of a cell is an Integer
-- that lies in the range of its type.
public export
data Stack : List IntType -> Type where
  SNil  : Stack []
  SCons : Integer -> Stack s -> Stack (t :: s)

public export
data TypedInstr : List IntType -> List IntType -> Type where
  Seq        : TypedInstr a b -> TypedInstr b c -> TypedInstr a c
  PushInt    : (t : IntType) -> (n : Integer) -> {auto 0 ok : So (fits t n)} -> TypedInstr s (t :: s)
  Drop       : TypedInstr (u :: s) s
  AddWrap    : (t : IntType) -> TypedInstr (t :: t :: s) (t :: s)
  MulWrap    : (t : IntType) -> TypedInstr (t :: t :: s) (t :: s)
  AddChecked : (t : IntType) -> TypedInstr (t :: t :: s) (t :: s)
  MulChecked : (t : IntType) -> TypedInstr (t :: t :: s) (t :: s)
  CoExecute  : TypedInstr s r -> TypedInstr (ThrowCode :: s) r -> TypedInstr s r

-- The THROW codes that CO-EXECUTE catches: the codes of the three singularity
-- tokens (-10, -9 and -11), as in ERR-SINGULARITY? of lib/errors.irundykue. Every
-- other code passes through CO-EXECUTE unchanged.
public export
singularityCodes : List Integer
singularityCodes = map (cast . tokenValue) [DivByZeroResidue, TranslationAbort, ContractionDefect]

public export
catches : Integer -> Bool
catches c = elem c singularityCodes

-- The meaning of a program, for a predicate `h` that says which THROW codes
-- CO-EXECUTE catches. The properties of CO-EXECUTE below hold for every `h`.
public export
evalWith : (h : Integer -> Bool) -> TypedInstr a b -> Stack a -> Outcome (Stack b)
evalWith h (Seq p q) st =
  case evalWith h p st of
    Ok st'  => evalWith h q st'
    Threw c => Threw c
evalWith h (PushInt t n) st = Ok (SCons n st)
evalWith h Drop (SCons _ st) = Ok st
evalWith h (AddWrap t) (SCons y (SCons x st)) = Ok (SCons (wrapTo t (x + y)) st)
evalWith h (MulWrap t) (SCons y (SCons x st)) = Ok (SCons (wrapTo t (x * y)) st)
evalWith h (AddChecked t) (SCons y (SCons x st)) =
  if fits t (x + y) then Ok (SCons (x + y) st) else Threw RangeCode
evalWith h (MulChecked t) (SCons y (SCons x st)) =
  if fits t (x * y) then Ok (SCons (x * y) st) else Threw RangeCode
evalWith h (CoExecute p q) st =
  case evalWith h p st of
    Ok out  => Ok out
    Threw c => if h c then evalWith h q (SCons c st) else Threw c

-- The meaning of a program: CO-EXECUTE catches the singularities.
public export
eval : TypedInstr a b -> Stack a -> Outcome (Stack b)
eval p st = evalWith catches p st

-- ---------------------------------------------------------------------------
-- Properties of the operations
-- ---------------------------------------------------------------------------

-- A wraparound operation never throws.
export
addWrapOk : (t : IntType) -> (x, y : Integer) -> (st : Stack s) ->
  eval (AddWrap t) (SCons y (SCons x st)) = Ok (SCons (wrapTo t (x + y)) st)
addWrapOk t x y st = Refl

export
mulWrapOk : (t : IntType) -> (x, y : Integer) -> (st : Stack s) ->
  eval (MulWrap t) (SCons y (SCons x st)) = Ok (SCons (wrapTo t (x * y)) st)
mulWrapOk t x y st = Refl

-- A checked operation returns the exact result when it fits, and throws -11
-- without any result when it does not.
export
addCheckedFits : (t : IntType) -> (x, y : Integer) -> (st : Stack s) -> fits t (x + y) = True ->
  eval (AddChecked t) (SCons y (SCons x st)) = Ok (SCons (x + y) st)
addCheckedFits t x y st prf = rewrite prf in Refl

export
addCheckedOverflow : (t : IntType) -> (x, y : Integer) -> (st : Stack s) -> fits t (x + y) = False ->
  eval (AddChecked t) (SCons y (SCons x st)) = Threw RangeCode
addCheckedOverflow t x y st prf = rewrite prf in Refl

export
mulCheckedFits : (t : IntType) -> (x, y : Integer) -> (st : Stack s) -> fits t (x * y) = True ->
  eval (MulChecked t) (SCons y (SCons x st)) = Ok (SCons (x * y) st)
mulCheckedFits t x y st prf = rewrite prf in Refl

export
mulCheckedOverflow : (t : IntType) -> (x, y : Integer) -> (st : Stack s) -> fits t (x * y) = False ->
  eval (MulChecked t) (SCons y (SCons x st)) = Threw RangeCode
mulCheckedOverflow t x y st prf = rewrite prf in Refl

-- ---------------------------------------------------------------------------
-- Properties of CO-EXECUTE
-- ---------------------------------------------------------------------------

-- A successful primary decides the result; the recovery is not run.
export
coExecuteSucceeds : (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (out : Stack r) ->
  eval p st = Ok out -> eval (CoExecute p q) st = Ok out
coExecuteSucceeds p q st out prf = rewrite prf in Refl

-- A throwing primary: the recovery runs on the original input, with the code on top.
export
coExecuteRecoversWith : (h : Integer -> Bool) ->
  (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (c : Integer) ->
  evalWith h p st = Threw c -> h c = True ->
  evalWith h (CoExecute p q) st = evalWith h q (SCons c st)
coExecuteRecoversWith h p q st c prf caught =
  rewrite prf in rewrite caught in Refl

export
coExecuteRecovers : (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (c : Integer) ->
  eval p st = Threw c -> catches c = True ->
  eval (CoExecute p q) st = eval q (SCons c st)
coExecuteRecovers p q st c = coExecuteRecoversWith catches p q st c

-- A code that CO-EXECUTE does not catch passes through unchanged.
export
coExecutePassesThroughWith : (h : Integer -> Bool) ->
  (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (c : Integer) ->
  evalWith h p st = Threw c -> h c = False ->
  evalWith h (CoExecute p q) st = Threw c
coExecutePassesThroughWith h p q st c prf notCaught =
  rewrite prf in rewrite notCaught in Refl

export
coExecutePassesThrough : (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (c : Integer) ->
  eval p st = Threw c -> catches c = False ->
  eval (CoExecute p q) st = Threw c
coExecutePassesThrough p q st c = coExecutePassesThroughWith catches p q st c

-- A THROW of the recovery propagates outwards.
export
recoveryThrowPropagates : (p : TypedInstr s r) -> (q : TypedInstr (ThrowCode :: s) r) ->
  (st : Stack s) -> (c, d : Integer) ->
  eval p st = Threw c -> catches c = True -> eval q (SCons c st) = Threw d ->
  eval (CoExecute p q) st = Threw d
recoveryThrowPropagates p q st c d prf caught inner =
  trans (coExecuteRecovers p q st c prf caught) inner

-- The three singularities are caught by the same mechanism: -10, -9 and -11.
export
sameMechanism : (catches (-10) = True, catches (-9) = True, catches RangeCode = True)
sameMechanism = (Refl, Refl, Refl)

-- Is the exception a singularity, that is, a code that CO-EXECUTE can absorb?
public export
isSingularity : CoreException -> Bool
isSingularity (Unabsorbed _) = True
isSingularity _              = False

-- CO-EXECUTE catches exactly the singularities of the taxonomy. The proof is a case
-- split over every exception, so an exception that is added to the taxonomy, or a
-- change of the set above, must be reflected here before the package builds.
export
catchesExactlySingularities : (e : CoreException) ->
  catches (cast (toThrowCode e)) = isSingularity e
catchesExactlySingularities AbortExplicit                  = Refl
catchesExactlySingularities AbortWithMessage               = Refl
catchesExactlySingularities DictionaryOverflow             = Refl
catchesExactlySingularities ReadOnlyFault                  = Refl
catchesExactlySingularities AlignmentFault                 = Refl
catchesExactlySingularities (Unabsorbed DivByZeroResidue)  = Refl
catchesExactlySingularities (Unabsorbed TranslationAbort)  = Refl
catchesExactlySingularities (Unabsorbed ContractionDefect) = Refl
catchesExactlySingularities TmeConflict                    = Refl
catchesExactlySingularities PacViolation                   = Refl
catchesExactlySingularities Sve2DimensionError             = Refl

-- ---------------------------------------------------------------------------
-- Checked by evaluation
-- ---------------------------------------------------------------------------

-- The recovery value of test/neuron.tatatina wraps: -10 * -2^63 is 0.
export
wrapCollision : eval (MulWrap I64) (SCons (-9223372036854775808) (SCons (-10) SNil)) = Ok (SCons 0 SNil)
wrapCollision = Refl

-- The checked multiplication throws -11 and returns no result instead.
export
checkedCollision : eval (MulChecked I64) (SCons (-9223372036854775808) (SCons (-10) SNil)) = Threw (-11)
checkedCollision = Refl

-- A guarded checked multiplication: the recovery discards the code and both
-- operands and leaves 0.
public export
guarded : TypedInstr [I64, I64] [I64]
guarded = CoExecute (MulChecked I64) (Seq Drop (Seq Drop (Seq Drop (PushInt I64 0))))

export
guardedFits : eval Typed.guarded (SCons 4 (SCons 3 SNil)) = Ok (SCons 12 SNil)
guardedFits = Refl

export
guardedRecovers : eval Typed.guarded (SCons (-9223372036854775808) (SCons (-10) SNil)) = Ok (SCons 0 SNil)
guardedRecovers = Refl

-- Wraparound on the boundary values of the 8-bit types: every result fits, and
-- the values that already fit are unchanged.
export
wrapBoundaries : map (wrapTo I8) [-257, -256, -129, -128, -1, 0, 1, 127, 128, 255, 256, 257]
               = [-1, 0, 127, -128, -1, 0, 1, 127, -128, -1, 0, 1]
wrapBoundaries = Refl

export
wrapBoundariesU : map (wrapTo U8) [-257, -256, -129, -128, -1, 0, 1, 127, 128, 255, 256, 257]
                = [255, 0, 127, 128, 255, 0, 1, 127, 128, 255, 0, 1]
wrapBoundariesU = Refl