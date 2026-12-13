-- SPDX-License-Identifier: MPL-2.0
module Irundykue.CapAff

import Data.Fin
import Data.Nat
import Decidable.Equality
import Irundykue.Capped

%default total

-- Typed model of the words of lib/capaff.irundykue: AFF-UNIT, AFF-GEN and AFF*.
--
-- A word of types is summarised by the affine map  x -> a * x + b  over capped
-- numbers. A letter t stands for  x -> 4 x + t, so that for a word of length k
-- the true map is  a = 4^k  and  b = the radix-4 number formed by the letters.
--
-- A summary is indexed by the true map and stores  cap m a  and  cap m b. Both
-- cells are Exact, hence the size bit of the first cell is the size bit of a:
-- with  m = 4^L + 1  it is set exactly when the word is longer than L. The
-- general statements about separation are proved in CapAff.agda of the upstream
-- repository (hatsu-yakitori). This file proves that the words preserve Exact,
-- and checks separation and detection on finite tables.
--
-- The model works on natural numbers. The Forth words compute in 64-bit cells
-- and agree with it for  3 <= m <= 2^31, where no product wraps around.

----------------------------------------------------------------------
-- cap commutes with + and *
----------------------------------------------------------------------

notBelow : LTE m x -> Not (LT x m)
notBelow LTEZero     lt          = absurd lt
notBelow (LTESucc p) (LTESucc q) = notBelow p q

-- y + (m + r) = m + (y + r)
pull : (y, m, r : Nat) -> y + (m + r) = m + (y + r)
pull y m r =
  trans (plusAssociative y m r)
        (trans (cong (+ r) (plusCommutative y m)) (sym (plusAssociative m y r)))

-- Two numbers of the band [m, 2m) that differ by a multiple of m are equal.
band : (m, y, z, p, q : Nat) ->
       LTE m y -> LT y (m + m) -> LTE m z -> LT z (m + m) ->
       y + p * m = z + q * m -> y = z
band m y z Z Z _ _ _ _ eq =
  trans (sym (plusZeroRightNeutral y)) (trans eq (plusZeroRightNeutral z))
band m y z Z (S q) _ yhi zlo _ eq =
  let over : LTE (m + m) (y + 0)
      over = replace {p = LTE (m + m)} (sym eq) (plusLteMonotone zlo (lteAddRight m))
  in absurd (notBelow (replace {p = LTE (m + m)} (plusZeroRightNeutral y) over) yhi)
band m y z (S p) Z ylo _ _ zhi eq =
  let over : LTE (m + m) (z + 0)
      over = replace {p = LTE (m + m)} eq (plusLteMonotone ylo (lteAddRight m))
  in absurd (notBelow (replace {p = LTE (m + m)} (plusZeroRightNeutral z) over) zhi)
band m y z (S p) (S q) ylo yhi zlo zhi eq =
  band m y z p q ylo yhi zlo zhi
    (plusLeftCancel m (y + p * m) (z + q * m)
      (trans (sym (pull y m (p * m))) (trans eq (pull z m (q * m)))))

-- From m on, adding multiples of m does not change the normal form.
capShift : (m, z, k : Nat) -> LTE m z -> cap m (z + k * m) = cap m z
capShift Z z k _ =
  trans (cong (z +) (multZeroRightZero k)) (plusZeroRightNeutral z)
capShift (S m') z k big =
  case (capSplit (S m') (z + k * S m'), capSplit (S m') z) of
    ((i ** ex), (j ** ez)) =>
      let xbig : Not (LT (z + k * S m') (S m'))
          xbig = notBelow (transitive big (lteAddRight z))
      in band (S m') (cap (S m') (z + k * S m')) (cap (S m') z) i (j + k)
           (capBig (S m') (z + k * S m') xbig)
           (capBound (S m') (z + k * S m') (LTESucc LTEZero))
           (capBig (S m') z (notBelow big))
           (capBound (S m') z (LTESucc LTEZero))
           (trans (sym ex)
             (trans (cong (+ k * S m') ez)
               (trans (sym (plusAssociative (cap (S m') z) (j * S m') (k * S m')))
                      (cong (cap (S m') z +) (sym (multDistributesOverPlusLeft j k (S m')))))))

capAbsorb : (m, x, z, k : Nat) -> x = z + k * m -> Either (k = 0) (LTE m z) ->
            cap m x = cap m z
capAbsorb m x z k eq (Left none) =
  cong (cap m) (trans eq (trans (cong (\n => z + n * m) none) (plusZeroRightNeutral z)))
capAbsorb m x z k eq (Right big) = trans (cong (cap m) eq) (capShift m z k big)

capIdem : (m, x : Nat) -> cap m (cap m x) = cap m x
capIdem m x =
  case isLT x m of
    Yes small => cong (cap m) (capSmall m x small)
    No  nlt   =>
      let (k ** eq) = capSplit m x
      in sym (capAbsorb m x (cap m x) k eq (Right (capBig m x nlt)))

-- (a + i m) + (b + j m) = (a + b) + (i + j) m
sumSplit : (m, x, y, a, b, i, j : Nat) ->
           x = a + i * m -> y = b + j * m ->
           x + y = (a + b) + (i + j) * m
sumSplit m x y a b i j ex ey =
  trans (cong2 (+) ex ey)
    (trans (sym (plusAssociative a (i * m) (b + j * m)))
      (trans (cong (a +) (pull (i * m) b (j * m)))
        (trans (plusAssociative a b (i * m + j * m))
               (cong ((a + b) +) (sym (multDistributesOverPlusLeft i j m))))))

export
capAdd : (m, x, y : Nat) -> cap m (x + y) = cap m (cap m x + cap m y)
capAdd m x y =
  case (isLT x m, isLT y m) of
    (Yes sx, Yes sy) =>
      sym (cong2 (\u, v => cap m (u + v)) (capSmall m x sx) (capSmall m y sy))
    (No nx, _) =>
      viaSplit (Right (transitive (capBig m x nx) (lteAddRight (cap m x))))
    (Yes _, No ny) =>
      viaSplit (Right (transitive (capBig m y ny)
                        (replace {p = LTE (cap m y)} (plusCommutative (cap m y) (cap m x))
                                 (lteAddRight (cap m y)))))
  where
    viaSplit : Either Void (LTE m (cap m x + cap m y)) ->
               cap m (x + y) = cap m (cap m x + cap m y)
    viaSplit (Left v)    = absurd v
    viaSplit (Right big) =
      case (capSplit m x, capSplit m y) of
        ((i ** ex), (j ** ey)) =>
          capAbsorb m (x + y) (cap m x + cap m y) (i + j)
                    (sumSplit m x y (cap m x) (cap m y) i j ex ey) (Right big)

-- Only 0 has the normal form 0.
capOnlyZero : (m, y : Nat) -> cap m y = 0 -> y = 0
capOnlyZero Z      y eq = eq
capOnlyZero (S m') y eq =
  case isLT y (S m') of
    Yes small => trans (sym (capSmall (S m') y small)) eq
    No  nlt   => absurd (replace {p = LTE (S m')} eq (capBig (S m') y nlt))

swapFactor : (i, m, y : Nat) -> (i * m) * y = (i * y) * m
swapFactor i m y =
  trans (sym (multAssociative i m y))
    (trans (cong (i *) (multCommutative m y)) (multAssociative i y m))

-- (a + i m) y = a b + (i b + x j) m,  where x = a + i m and y = b + j m
productSplit : (m, x, y, a, b, i, j : Nat) ->
               x = a + i * m -> y = b + j * m ->
               x * y = a * b + (i * b + x * j) * m
productSplit m x y a b i j ex ey =
  trans (cong (x *) ey)
    (trans (multDistributesOverPlusRight x b (j * m))
      (trans (cong2 (+)
                (trans (cong (* b) ex)
                  (trans (multDistributesOverPlusLeft a (i * m) b)
                         (cong ((a * b) +) (swapFactor i m b))))
                (multAssociative x j m))
        (trans (sym (plusAssociative (a * b) ((i * b) * m) ((x * j) * m)))
               (cong ((a * b) +)
                     (sym (multDistributesOverPlusLeft (i * b) (x * j) m))))))

atLeast : (m, u, v : Nat) -> LTE m u -> Not (v = 0) -> LTE m (u * v)
atLeast m u Z     _  some = absurd (some Refl)
atLeast m u (S v) lu _    =
  replace {p = LTE m} (sym (multRightSuccPlus u v)) (transitive lu (lteAddRight u))

-- At least one factor is large and neither normal form is 0.
mulLarge : (m, x, y : Nat) -> LTE m (cap m x * cap m y) ->
           cap m (x * y) = cap m (cap m x * cap m y)
mulLarge m x y big =
  case (capSplit m x, capSplit m y) of
    ((i ** ex), (j ** ey)) =>
      capAbsorb m (x * y) (cap m x * cap m y) (i * cap m y + x * j)
                (productSplit m x y (cap m x) (cap m y) i j ex ey) (Right big)

export
capMul : (m, x, y : Nat) -> cap m (x * y) = cap m (cap m x * cap m y)
capMul m x y =
  case (isLT x m, isLT y m) of
    (Yes sx, Yes sy) =>
      sym (cong2 (\u, v => cap m (u * v)) (capSmall m x sx) (capSmall m y sy))
    (No nx, _) =>
      case decEq (cap m y) 0 of
        Yes none =>
          cong (cap m)
            (trans (trans (cong (x *) (capOnlyZero m y none)) (multZeroRightZero x))
                   (sym (trans (cong (cap m x *) none) (multZeroRightZero (cap m x)))))
        No some => mulLarge m x y (atLeast m (cap m x) (cap m y) (capBig m x nx) some)
    (Yes _, No ny) =>
      case decEq (cap m x) 0 of
        Yes none =>
          cong (cap m)
            (trans (cong (* y) (capOnlyZero m x none))
                   (sym (cong (* cap m y) none)))
        No some =>
          mulLarge m x y
            (replace {p = LTE m} (multCommutative (cap m y) (cap m x))
                     (atLeast m (cap m y) (cap m x) (capBig m y ny) some))

----------------------------------------------------------------------
-- True affine maps
----------------------------------------------------------------------

-- x -> scale * x + offset
public export
record Affine where
  constructor MkAffine
  scale  : Nat
  offset : Nat

public export
identity : Affine
identity = MkAffine 1 0

-- compose f g  applies g first, then f.
public export
compose : Affine -> Affine -> Affine
compose f g = MkAffine (f.scale * g.scale) (f.scale * g.offset + f.offset)

public export
letter : Fin 4 -> Affine
letter t = MkAffine 4 (finToNat t)

public export
wordMap : List (Fin 4) -> Affine
wordMap []       = identity
wordMap (t :: w) = compose (letter t) (wordMap w)

composeIdentity : (f : Affine) -> compose CapAff.identity f = f
composeIdentity (MkAffine a b) =
  cong2 MkAffine (multOneLeftNeutral a)
                 (trans (plusZeroRightNeutral (1 * b)) (multOneLeftNeutral b))

composeAssoc : (f, g, h : Affine) -> compose (compose f g) h = compose f (compose g h)
composeAssoc (MkAffine a b) (MkAffine c d) (MkAffine e f) =
  cong2 MkAffine
    (sym (multAssociative a c e))
    (trans (cong (+ (a * d + b)) (sym (multAssociative a c f)))
      (trans (plusAssociative (a * (c * f)) (a * d) b)
             (cong (+ b) (sym (multDistributesOverPlusRight a (c * f) d)))))

export
wordMapAppend : (u, v : List (Fin 4)) -> wordMap (u ++ v) = compose (wordMap u) (wordMap v)
wordMapAppend []       v = sym (composeIdentity (wordMap v))
wordMapAppend (t :: u) v =
  trans (cong (compose (letter t)) (wordMapAppend u v))
        (sym (composeAssoc (letter t) (wordMap u) (wordMap v)))

----------------------------------------------------------------------
-- The words
----------------------------------------------------------------------

-- The two cells of a summary of the true map f, with their proofs.
public export
data Summary : (m : Nat) -> (f : Affine) -> Type where
  MkSummary : (a, b : Nat) ->
              Rep m Exact f.scale a -> Rep m Exact f.offset b -> Summary m f

public export
stored : Summary m f -> (Nat, Nat)
stored (MkSummary a b _ _) = (a, b)

-- AFF-UNIT ( -- a b ). The word pushes 1 0, which is cap for m >= 3.
public export
affUnit : (m : Nat) -> Summary m CapAff.identity
affUnit m = MkSummary (cap m 1) (cap m 0) (RExact Refl) (RExact Refl)

-- AFF-GEN ( t -- a b ). The word pushes 4 t, which is cap for m >= 3.
public export
affGen : (m : Nat) -> (t : Fin 4) -> Summary m (letter t)
affGen m t = MkSummary (cap m 4) (cap m (finToNat t)) (RExact Refl) (RExact Refl)

fixed : (m, x, y : Nat) -> cap m x = y -> cap m y = y
fixed m x y prf = replace {p = \t => cap m t = t} prf (capIdem m x)

-- AFF* ( m a1 b1 a2 b2 -- a b )
public export
affStar : {m : Nat} -> {f, g : Affine} ->
          Summary m f -> Summary m g -> Summary m (compose f g)
affStar (MkSummary a1 b1 (RExact p1) (RExact q1)) (MkSummary a2 b2 (RExact p2) (RExact q2)) =
  MkSummary (cap m (a1 * a2)) (cap m (a1 * b2 + b1))
            (RExact first) (RExact second)
  where
    first : cap m (f.scale * g.scale) = cap m (a1 * a2)
    first = trans (capMul m f.scale g.scale) (cong2 (\u, v => cap m (u * v)) p1 p2)

    inner : cap m (f.scale * g.offset) = cap m (a1 * b2)
    inner = trans (capMul m f.scale g.offset) (cong2 (\u, v => cap m (u * v)) p1 q2)

    second : cap m (f.scale * g.offset + f.offset) = cap m (a1 * b2 + b1)
    second =
      trans (capAdd m (f.scale * g.offset) f.offset)
        (trans (cong2 (\u, v => cap m (u + v)) inner q1)
          (sym (trans (capAdd m (a1 * b2) b1)
                      (cong (\v => cap m (cap m (a1 * b2) + v)) (fixed m f.offset b1 q1)))))

public export
affWord : (m : Nat) -> (w : List (Fin 4)) -> Summary m (wordMap w)
affWord m []       = affUnit m
affWord m (t :: w) = affStar (affGen m t) (affWord m w)

-- Summaries of two words compose to the summary of the concatenation.
export
affAppend : {m : Nat} -> (u, v : List (Fin 4)) ->
            Summary m (wordMap u) -> Summary m (wordMap v) -> Summary m (wordMap (u ++ v))
affAppend u v s t = rewrite wordMapAppend u v in affStar s t

-- CAPPED-BIG? on the first cell answers for the true scale, 4^(length of the word).
export
sizeBitExact : {m : Nat} -> {f : Affine} -> (s : Summary m f) ->
               big m (fst (stored s)) = big m f.scale
sizeBitExact (MkSummary a _ (RExact prf) _) = sizeOfCap m f.scale a prf

----------------------------------------------------------------------
-- Finite tables, m = 17 = 4^2 + 1
----------------------------------------------------------------------

letters : List (Fin 4)
letters = [0, 1, 2, 3]

ofLength : Nat -> List (List (Fin 4))
ofLength Z     = [[]]
ofLength (S n) = concatMap (\t => map (t ::) (ofLength n)) letters

upTo : Nat -> List (List (Fin 4))
upTo Z     = ofLength Z
upTo (S n) = upTo n ++ ofLength (S n)

images : Nat -> Nat -> List (Nat, Nat)
images m n = map (\w => stored (affWord m w)) (upTo n)

distinct : List (Nat, Nat) -> Bool
distinct []        = True
distinct (x :: xs) = not (elem x xs) && distinct xs

separatesShort : distinct (CapAff.images 17 2) = True
separatesShort = Refl

flagsLong : all (\w => big 17 (fst (stored (affWord 17 w))) == (length w > 2))
                (CapAff.upTo 3) = True
flagsLong = Refl

-- The order of the letters is kept.
orderFirst : stored (affWord 17 [0, 1]) = (16, 4)
orderFirst = Refl

orderSecond : stored (affWord 17 [1, 0]) = (16, 1)
orderSecond = Refl

-- With m = 4^L two different words have the same summary.
collisionAtPower : stored (affWord 16 [0, 0]) = stored (affWord 16 [0, 0, 0])
collisionAtPower = Refl

----------------------------------------------------------------------
-- What the types refuse
----------------------------------------------------------------------

-- The summary of one order is not the summary of the other.
failing "Mismatch between"
  swapped : Summary 17 (wordMap [0, 1])
  swapped = affWord 17 [1, 0]
