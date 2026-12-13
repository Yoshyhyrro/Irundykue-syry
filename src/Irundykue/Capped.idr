-- SPDX-License-Identifier: MPL-2.0
module Irundykue.Capped

import Data.Nat
import Irundykue.Exception.Taxonomy
import Irundykue.Typed

%default total

-- Typed model of the words of lib/cap.irundykue, CAP and CAPPED-BIG?, with an
-- index that says whether the size of a capped number is exact.
--
-- A capped number y of the modulus m stands for a true number x:
--
--   Exact   cap m x = y.        Size and residue of x are known.
--   Approx  x = y + k * m.      Only the residue of x is known. The guard of the
--                               shift  x ~ x + m  (m <= x)  is not required, so a
--                               small y may stand for a large x.
--
-- Hence the size bit of y, "m <= y", can be trusted in two ways:
--
--   Exact   it is the size bit of x:   (m <= y)  iff  (m <= x).
--   Approx  a true bit still means m <= x, a false bit means nothing.
--
-- The cells of the stack carry these facts as proofs, in the same way as
-- PushInt of Irundykue.Typed carries  So (fits t n). The true number x is a
-- ghost: it exists in the types and is erased at run time.
--
-- This index is the first of its kind in the typed model. The `throws` index
-- of the exception model is a design (docs/EXCEPTIONS.md), not yet code.
--
-- The model proves the typing rules. It does not prove that lib/cap.irundykue
-- computes cap: the test test/cap.tatatina and the table at the end of this
-- file compare the two on finite sets of numbers.

public export
data Exactness = Exact | Approx

----------------------------------------------------------------------
-- Small facts about the order
----------------------------------------------------------------------

lteTrans : LTE a b -> LTE b c -> LTE a c
lteTrans LTEZero     _           = LTEZero
lteTrans (LTESucc p) (LTESucc q) = LTESucc (lteTrans p q)

-- n <= r + n
lteAddLeft : (n, r : Nat) -> LTE n (r + n)
lteAddLeft n r = rewrite plusCommutative r n in lteAddRight n

----------------------------------------------------------------------
-- Division with remainder, with its proof
----------------------------------------------------------------------

-- x = r + k * (S m') and r < S m'. The fuel is larger than x, so it never runs out.
public export
DivMod : (m', x : Nat) -> Type
DivMod m' x = (r : Nat ** k : Nat ** (x = r + k * S m', LT r (S m')))

public export
divModF : (fuel, m', x : Nat) -> LT x fuel -> DivMod m' x
divModF Z       m' x lt = absurd lt
divModF (S f)   m' x lt =
  case isLT x (S m') of
    Yes small => (x ** Z ** (sym (plusZeroRightNeutral x), small))
    No  big   =>
      let ge  : LTE (S m') x
          ge  = notLTImpliesGTE big
          x'  : Nat
          x'  = minus x (S m')
          eq  : x' + S m' = x
          eq  = plusMinusLte (S m') x ge
          -- x' < x, because x = x' + S m'
          step1 : LTE (x' + 1) (x' + S m')
          step1 = plusLteMonotoneLeft x' 1 (S m') (LTESucc LTEZero)
          step2 : LTE (S x') (x' + S m')
          step2 = replace {p = \t => LTE t (x' + S m')} (plusCommutative x' 1) step1
          below : LTE (S x') x
          below = replace {p = LTE (S x')} eq step2
          lt' : LT x' f
          lt' = lteTrans below (fromLteSucc lt)
      in case divModF f m' x' lt' of
           (r ** k ** (p, rlt)) =>
             (r ** S k ** (step x x' r k eq p, rlt))
  where
    -- x = x' + S m' and x' = r + k * S m'  give  x = r + S k * S m'
    step : (x, x', r, k : Nat) -> x' + S m' = x -> x' = r + k * S m' -> x = r + S k * S m'
    step x x' r k eq p =
      sym (trans (cong (r +) (plusCommutative (S m') (k * S m')))
            (trans (plusAssociative r (k * S m') (S m'))
                   (trans (cong (+ S m') (sym p)) eq)))

----------------------------------------------------------------------
-- cap
----------------------------------------------------------------------

-- cap m x = x if x < m, else x mod m + m.   (For m = 0 it is the identity; the
-- word CAP throws -10 before it gets there.)
-- The facts that come with it: x = y + k * m; a small x stays; from m on, m <= y;
-- and y < 2m unless m = 0.
public export
CapFacts : (m, x, y : Nat) -> Type
CapFacts m x y = ( (k : Nat ** x = y + k * m)
                 , (LT x m -> y = x)
                 , (Not (LT x m) -> LTE m y)
                 , (LT 0 m -> LT y (m + m)) )

public export
capPair : (m, x : Nat) -> (y : Nat ** CapFacts m x y)
capPair Z x =
  (x ** ((Z ** sym (plusZeroRightNeutral x)), \_ => Refl, \_ => LTEZero, \pos => absurd pos))
capPair (S m') x =
  case isLT x (S m') of
    Yes small => (x ** ((Z ** sym (plusZeroRightNeutral x)), \_ => Refl, \nlt => absurd (nlt small)
                       , \_ => lteTrans small (lteAddRight (S m'))))
    No  big   =>
      case divModF (S x) m' x (LTESucc (reflexive {x})) of
        (r ** Z ** (p, rlt)) =>
          -- x = r + 0 * S m' = r < S m', against  not (x < S m')
          absurd (big (rewrite p in rewrite plusZeroRightNeutral r in rlt))
        (r ** S k ** (p, rlt)) =>
          ((r + S m') ** ((k ** shift x r k p)
                         , \lt => absurd (big lt)
                         , \_ => lteAddLeft (S m') r
                         , \_ => plusLteMonotone rlt (reflexive {x = S m'})))
  where
    -- x = r + S k * S m'  gives  x = (r + S m') + k * S m'
    shift : (x, r, k : Nat) -> x = r + S k * S m' -> x = (r + S m') + k * S m'
    shift x r k p = trans p (plusAssociative r (S m') (k * S m'))

public export
cap : (m, x : Nat) -> Nat
cap m x = fst (capPair m x)

-- x = cap m x + k * m
export
capSplit : (m, x : Nat) -> (k : Nat ** x = cap m x + k * m)
capSplit m x = fst (snd (capPair m x))

export
capSmall : (m, x : Nat) -> LT x m -> cap m x = x
capSmall m x = fst (snd (snd (capPair m x)))

export
capBig : (m, x : Nat) -> Not (LT x m) -> LTE m (cap m x)
capBig m x = fst (snd (snd (snd (capPair m x))))

export
capBound : (m, x : Nat) -> LT 0 m -> LT (cap m x) (m + m)
capBound m x = snd (snd (snd (snd (capPair m x))))

----------------------------------------------------------------------
-- The size bit
----------------------------------------------------------------------

public export
bigAux : Dec p -> Bool
bigAux (Yes _) = True
bigAux (No  _) = False

-- m <= y
public export
big : (m, y : Nat) -> Bool
big m y = bigAux (isLTE m y)

export
bigIntro : {m, y : Nat} -> LTE m y -> big m y = True
bigIntro {m} {y} lte = go (isLTE m y)
  where
    go : (d : Dec (LTE m y)) -> bigAux d = True
    go (Yes _)     = Refl
    go (No contra) = absurd (contra lte)

export
bigElim : {m, y : Nat} -> big m y = True -> LTE m y
bigElim {m} {y} eq = go (isLTE m y) eq
  where
    go : (d : Dec (LTE m y)) -> bigAux d = True -> LTE m y
    go (Yes lte) _  = lte
    go (No _)    eq = absurd eq

----------------------------------------------------------------------
-- What a capped number stands for
----------------------------------------------------------------------

-- Rep m e x y: the number y, capped for the modulus m, stands for the true number x.
public export
data Rep : (m : Nat) -> Exactness -> (x : Nat) -> (y : Nat) -> Type where
  RExact  : cap m x = y -> Rep m Exact x y
  RApprox : (k : Nat) -> x = y + k * m -> Rep m Approx x y

-- What the size bit b of y says about the true number x.
public export
SizeSound : (m : Nat) -> Exactness -> (x : Nat) -> (b : Bool) -> Type
SizeSound m Exact  x b = b = big m x
SizeSound m Approx x b = b = True -> LTE m x

-- Exact: the size bit of cap m x is the size bit of x.
export
sizeOfCap : (m, x, y : Nat) -> cap m x = y -> big m y = big m x
sizeOfCap m x y prf =
  case isLT x m of
    Yes lt  => cong (big m) (trans (sym prf) (capSmall m x lt))
    No  nlt => trans (bigIntro (replace {p = LTE m} prf (capBig m x nlt)))
                     (sym (bigIntro (notLTImpliesGTE nlt)))

-- Approx: a true size bit of y still means  m <= x,  because x = y + k * m.
export
sizeOfApprox : (m, x, y, k : Nat) -> x = y + k * m -> big m y = True -> LTE m x
sizeOfApprox m x y k eq h =
  lteTrans (bigElim h) (replace {p = LTE y} (sym eq) (lteAddRight y {m = k * m}))

-- An exact number can always be seen as an approximation.
export
exactToApprox : (m, x, y : Nat) -> Rep m Exact x y -> Rep m Approx x y
exactToApprox m x y (RExact prf) =
  case capSplit m x of
    (k ** eq) => RApprox k (replace {p = \t => x = t + k * m} prf eq)

----------------------------------------------------------------------
-- Typed cells, stack and words
----------------------------------------------------------------------

public export
data CTy : Type where
  Plain   : CTy                              -- a true number
  Modulus : (m : Nat) -> CTy                 -- a cell that holds the modulus m
  Capped  : (m : Nat) -> Exactness -> CTy    -- a capped number of the modulus m
  SizeBit : (m : Nat) -> Exactness -> CTy    -- the answer of CAPPED-BIG? for the modulus m

-- The cells carry their proofs. The true number x of a capped cell is a ghost;
-- the model keeps it so that the proofs can be stated and checked.
public export
data Cell : CTy -> Type where
  CPlain  : (x : Nat) -> Cell Plain
  CMod    : (m : Nat) -> Cell (Modulus m)
  CCapped : (m, x, y : Nat) -> Rep m e x y -> Cell (Capped m e)
  CSize   : (m, x : Nat) -> (b : Bool) -> SizeSound m e x b -> Cell (SizeBit m e)

public export
data CStack : List CTy -> Type where
  CNil  : CStack []
  CCons : Cell t -> CStack s -> CStack (t :: s)

public export
data CInstr : List CTy -> List CTy -> Type where
  CSeq       : CInstr a b -> CInstr b c -> CInstr a c
  PushNum    : (n : Nat) -> CInstr s (Plain :: s)
  PushMod    : (m : Nat) -> CInstr s (Modulus m :: s)
  CDrop      : CInstr (t :: s) s
  -- CAP ( m x -- y ): x is a true number, and y is its normal form. It is exact.
  CapI       : CInstr (Plain :: Modulus m :: s) (Capped m Exact :: s)
  -- CAPPED-BIG? ( m y -- flag ): the capped number must have the modulus m.
  -- The flag is as exact as the number.
  BigI       : CInstr (Capped m e :: Modulus m :: s) (SizeBit m e :: s)
  -- CAPPED-BIG? ( m x -- flag ) on a true number: the flag is exact.
  BigPlain   : CInstr (Plain :: Modulus m :: s) (SizeBit m Exact :: s)
  -- The size is forgotten: an exact number is used as an approximation.
  Forget     : CInstr (Capped m Exact :: s) (Capped m Approx :: s)
  -- Only an exact size bit can be used as a number (0 or 1).
  CommitSize : CInstr (SizeBit m Exact :: s) (Plain :: s)

export infixr 5 ~>

public export
(~>) : CInstr a b -> CInstr b c -> CInstr a c
(~>) = CSeq

-- The size bit cell for a representation: the bit of the stored number y.
sizeCell : (m, x, y : Nat) -> Rep m e x y -> Cell (SizeBit m e)
sizeCell m x y (RExact prf)   = CSize m x (big m y) (sizeOfCap m x y prf)
sizeCell m x y (RApprox k eq) = CSize m x (big m y) (sizeOfApprox m x y k eq)

-- The meaning of a program. A modulus 0 throws -10, as UM/MOD does in the word CAP.
public export
evalC : CInstr a b -> CStack a -> Outcome (CStack b)
evalC (CSeq p q) st =
  case evalC p st of
    Ok st'  => evalC q st'
    Threw c => Threw c
evalC (PushNum n) st = Ok (CCons (CPlain n) st)
evalC (PushMod m) st = Ok (CCons (CMod m) st)
evalC CDrop (CCons _ st) = Ok st
evalC CapI (CCons (CPlain x) (CCons (CMod Z) st)) =
  Threw (cast (tokenValue DivByZeroResidue))
evalC CapI (CCons (CPlain x) (CCons (CMod (S m')) st)) =
  Ok (CCons (CCapped (S m') x (cap (S m') x) (RExact Refl)) st)
evalC BigI (CCons (CCapped m x y r) (CCons (CMod _) st)) =
  Ok (CCons (sizeCell m x y r) st)
evalC BigPlain (CCons (CPlain x) (CCons (CMod m) st)) =
  Ok (CCons (CSize m x (big m x) Refl) st)
evalC Forget (CCons (CCapped m x y r) st) =
  Ok (CCons (CCapped m x y (exactToApprox m x y r)) st)
evalC CommitSize (CCons (CSize _ _ b _) st) =
  Ok (CCons (CPlain (if b then 1 else 0)) st)

----------------------------------------------------------------------
-- Examples, checked by evaluation
----------------------------------------------------------------------

-- The first number of a one-cell result.
firstPlain : Outcome (CStack [Plain]) -> Maybe Nat
firstPlain (Ok (CCons (CPlain n) CNil)) = Just n
firstPlain _                            = Nothing

storedValue : Outcome (CStack [Capped m e]) -> Maybe Nat
storedValue (Ok (CCons (CCapped _ _ y _) CNil)) = Just y
storedValue _                                   = Nothing

-- 6 16 CAP: x = 16 is above m = 6, and cap 16 = 16 mod 6 + 6 = 10.
capSixteen : CInstr [] [Capped 6 Exact]
capSixteen = PushMod 6 ~> PushNum 16 ~> CapI

capSixteenValue : storedValue (evalC Capped.capSixteen CNil) = Just 10
capSixteenValue = Refl

-- 6 6 16 CAP CAPPED-BIG?: the size bit of an exact number is exact.
bigOfCap : CInstr [] [SizeBit 6 Exact]
bigOfCap = PushMod 6 ~> PushMod 6 ~> PushNum 16 ~> CapI ~> BigI

-- ... and an exact bit can be used as a number.
bigAsNumber : CInstr [] [Plain]
bigAsNumber = bigOfCap ~> CommitSize

bigAsNumberValue : firstPlain (evalC Capped.bigAsNumber CNil) = Just 1
bigAsNumberValue = Refl

-- The same after the size was forgotten: the bit is approximate.
bigOfForgotten : CInstr [] [SizeBit 6 Approx]
bigOfForgotten = PushMod 6 ~> PushMod 6 ~> PushNum 16 ~> CapI ~> Forget ~> BigI

-- The modulus 0 throws -10.
capZero : CInstr [] [Capped 0 Exact]
capZero = PushMod 0 ~> PushNum 5 ~> CapI

capZeroThrows : storedValue (evalC Capped.capZero CNil) = Nothing
capZeroThrows = Refl

thrownCode : Outcome a -> Maybe Integer
thrownCode (Threw c) = Just c
thrownCode _         = Nothing

capZeroCode : thrownCode (evalC Capped.capZero CNil) = Just (-10)
capZeroCode = Refl

----------------------------------------------------------------------
-- What the types refuse
----------------------------------------------------------------------

-- A size bit that comes from an approximation is not exact: false means nothing.
-- It cannot be committed to a number.
failing "Mismatch between"
  commitApprox : CInstr [] [Plain]
  commitApprox = bigOfForgotten ~> CommitSize

-- A capped number of the modulus 6 cannot be read with the modulus 7.
failing "Mismatch between"
  wrongModulus : CInstr [] [SizeBit 6 Exact]
  wrongModulus = PushMod 7 ~> PushMod 6 ~> PushNum 16 ~> CapI ~> BigI

-- Forget needs an exact number, and an approximation cannot be made exact again:
-- no word has the type  Capped m Approx -> Capped m Exact.
failing "Mismatch between"
  forgetTwice : CInstr [Capped 6 Exact] [Capped 6 Approx]
  forgetTwice = Forget ~> Forget

failing "Mismatch between"
  noPromotion : CInstr [Capped 6 Approx] [Capped 6 Exact]
  noPromotion = Forget

----------------------------------------------------------------------
-- cap agrees with the reference  x mod m + m  on a finite table
----------------------------------------------------------------------

-- The word CAP of lib/cap.irundykue computes x if x < m, and x mod m + m otherwise,
-- with UM/MOD. The model above computes cap by repeated subtraction, so that
-- the proofs need no division theorem. The two are compared here for
-- m = 0..9 and x = 0..80. test/cap.tatatina and "make host-check" compare the Forth
-- word with a table in the same way.
capRef : (m, x : Nat) -> Nat
capRef Z     x = x
capRef (S m') x = if x < S m' then x else modNatNZ x (S m') ItIsSucc + S m'

tableOk : Bool
tableOk = all (\(m, x) => cap m x == capRef m x)
              (the (List (Nat, Nat)) [ (m, x) | m <- [0 .. 9], x <- [0 .. 80] ])

tableAgrees : Capped.tableOk = True
tableAgrees = Refl
