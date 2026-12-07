# License Notice

Irundykue-syry changes its license from the BSD 3-Clause License to the Mozilla Public
License 2.0 (MPL-2.0).

## What changes, and when

- Releases up to and including `v0.1.1.alpha.1` were published under the BSD 3-Clause
  License. The recipients of those versions keep the rights that this license gave them.
- The next release, and every later one, is published under MPL-2.0, and so is every
  commit from the one that replaces `LICENSE`.
- A contribution that is made after this notice is accepted under MPL-2.0.

## Why MPL-2.0

- The repository holds a model of the exception mechanism, a dialect of Piet that is meant
  to become an IR, and the code that implements them. The file-level copyleft of the MPL
  keeps changes to these files shared. Programs written in the dialect, and larger works
  that use the files, are not covered (MPL 2.0 FAQ, Q11).
- The MPL has an explicit grant of patent rights from every contributor.
- The MPL has no network clause. Offering `irundykue-gen` as a service is not
  distribution (FAQ, Q17), so this question does not have to be decided now.
- The sibling project hatsu-yakitori plans to use MPL-2.0 from its v0.5.0, and the
  experiments of this project are done there.

## What it means

- Using the kernel and the tools, in any way, requires nothing (FAQ, Q5).
- Distributing an unmodified executable, such as the ELF and BIN images of a release,
  requires that the recipients are told where the source is and under which license
  (Section 3.2). The License section of the `README.md` gives the address.
- Distributing a modified covered file requires that the modification is available
  under MPL-2.0.
- A file that contains no covered code may stay under another license, also in the same
  program (FAQ, Q11 and Q13). The Exhibit B notice is not used, so the files can be combined
  with GPL software under Section 3.3 (FAQ, Q14).

## Notices of other works

- Idris 2, Zig, QEMU, gforth and Chez Scheme are tools. They are not part of this
  repository and not covered by this license. If you distribute `irundykue-gen`, or the C
  code that Idris 2 generates from it, keep the notice of the Idris 2 license.
- The specification of Piet belongs to its author. `docs/NANDUTI.md` describes the dialect in
  its own words. Do not add text or images from the specification, or the programs of others,
  without checking their license.

## Not decided yet

- Whether the files that `irundykue-gen` generates carry a license line. The boilerplate that
  the generator writes into them comes from covered files.
- Whether the text of a specification, such as `docs/NANDUTI.md`, gets a license of its own.
- `test/*.expected`, `test/XFAIL`, `test/HOST`, `test/*.needs` and `project.syryaml` carry no
  SPDX line: tests compare them byte for byte, and the generator writes the manifest. The
  `LICENSE` file covers them.
