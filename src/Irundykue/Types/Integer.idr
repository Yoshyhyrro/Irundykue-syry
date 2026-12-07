-- SPDX-License-Identifier: MPL-2.0
module Irundykue.Types.Integer

import Data.So

%default total

-- Integer types of the dialect.
--
-- Signed and unsigned integers are different types, also when they have the
-- same bit width (docs/ARITHMETIC.md). A cell holds a value of one such type.

public export
data Signedness = Signed | Unsigned

public export
data IntWidth = W8 | W16 | W32 | W64

public export
record IntType where
  constructor MkIntType
  signedness : Signedness
  width      : IntWidth

public export
Eq Signedness where
  Signed   == Signed   = True
  Unsigned == Unsigned = True
  _        == _        = False

public export
Eq IntWidth where
  W8  == W8  = True
  W16 == W16 = True
  W32 == W32 = True
  W64 == W64 = True
  _   == _   = False

public export
Eq IntType where
  MkIntType s1 w1 == MkIntType s2 w2 = s1 == s2 && w1 == w2

public export
bitWidth : IntWidth -> Nat
bitWidth W8  = 8
bitWidth W16 = 16
bitWidth W32 = 32
bitWidth W64 = 64

public export
pow2 : Nat -> Integer
pow2 Z     = 1
pow2 (S k) = 2 * pow2 k

-- 2^w, the number of values of a type of width w.
public export
modulus : IntType -> Integer
modulus t = pow2 (bitWidth (width t))

public export
minValue : IntType -> Integer
minValue (MkIntType Unsigned _) = 0
minValue (MkIntType Signed w)   = negate (pow2 (minus (bitWidth w) 1))

public export
maxValue : IntType -> Integer
maxValue (MkIntType Unsigned w) = pow2 (bitWidth w) - 1
maxValue (MkIntType Signed w)   = pow2 (minus (bitWidth w) 1) - 1

-- The value lies in the range of the type.
public export
fits : IntType -> Integer -> Bool
fits t n = minValue t <= n && n <= maxValue t

-- Reduction modulo 2^w into the range of the type: what a fixed-width cell
-- holds after a wraparound operation. `mod` is non-negative for a positive
-- modulus, so a negative value is brought back into the range as well.
public export
wrapTo : IntType -> Integer -> Integer
wrapTo t n =
  let u = n `mod` modulus t
  in case signedness t of
       Unsigned => u
       Signed   => if u > maxValue t then u - modulus t else u

public export
I8, U8, I16, U16, I32, U32, I64, U64 : IntType
I8  = MkIntType Signed W8
U8  = MkIntType Unsigned W8
I16 = MkIntType Signed W16
U16 = MkIntType Unsigned W16
I32 = MkIntType Signed W32
U32 = MkIntType Unsigned W32
I64 = MkIntType Signed W64
U64 = MkIntType Unsigned W64

-- Signed and unsigned never coincide, at any width.
export
signedIsNotUnsigned : (w : IntWidth) -> Not (MkIntType Signed w = MkIntType Unsigned w)
signedIsNotUnsigned _ Refl impossible