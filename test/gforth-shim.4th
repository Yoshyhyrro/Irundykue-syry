\ SPDX-License-Identifier: MPL-2.0
\ ==============================================================================
\ gforth-shim.4th
\ Irundykue-syry : stand-in for CO-EXECUTE on a host Forth (gforth)
\ ==============================================================================
\
\ "make host-check" inserts this file before the tests named in test/HOST. It
\ is never inserted into the kernel. gforth has CATCH and THROW, but no
\ CO-EXECUTE, so the word is approximated here.
\
\ What the stand-in does, for a primary path with the effect ( m x -- y ):
\   - it copies the two inputs and runs the primary path on the copies;
\   - if the primary path throws e, the two originals are still on the stack,
\     and e is pushed on top of them before the recovery path runs;
\   - otherwise the copies and the code 0 are dropped and y stays.
\
\ Limits. It handles only a primary path of two inputs and one result. It does
\ not model the exception vectors, the orthogonal stack, or hardware
\ transactions, and gforth throws -10 itself on a division by zero. A test that
\ needs more than this is not a host test and must not be listed in test/HOST.
\ The result of "make host-check" says that the expected output matches the
\ meaning of the words on a host. It does not say that the kernel agrees.

\ Stack: ( m x xt1 xt2 -- y | e-result )
: CO-EXECUTE
  >R >R 2DUP R> CATCH
  DUP IF
    >R 2DROP R> R> EXECUTE
  ELSE
    DROP NIP NIP R> DROP
  THEN
;
