# sml-free

[![CI](https://github.com/sjqtentacles/sml-free/actions/workflows/ci.yml/badge.svg)](https://github.com/sjqtentacles/sml-free/actions/workflows/ci.yml)

A **free monad** over a concrete instruction functor, with multiple
interpreters, in pure Standard ML — build a program as inert data, then run the
*same* program through a pure state interpreter or a logging interpreter.

No dependencies, no FFI, no threads, no clock, no randomness: the same inputs
always produce the same outputs under **MLton** and **Poly/ML**.

## The free monad + interpreter pattern

The free monad turns any functor `f` into a monad whose programs are just a
tree of instructions ending in a `Pure` value:

```sml
datatype 'a free = Pure of 'a | Free of ('a free) instr
```

Building a program *performs* nothing — `bind` only grows the tree. Meaning is
assigned later by an **interpreter** that folds the tree. The instruction
functor here is a small key/value + console DSL:

```sml
datatype 'next instr =
    GetKV of string * (string -> 'next)   (* read key k *)
  | PutKV of string * string * 'next       (* set k := v *)
  | DelKV of string * 'next                (* delete k *)
  | Log   of string * 'next                (* emit a console line *)
```

### The functor's `fmap` is supplied by hand

Standard ML has no higher-kinded types, so we cannot write `instance Functor f`
and have `bind` work for an abstract `f`. Instead the functor's map is an
ordinary function, `fmapI`, and `bind` is written once in terms of it:

```sml
fun fmapI g (GetKV (k, c))    = GetKV (k, fn s => g (c s))
  | fmapI g (PutKV (k, v, n)) = PutKV (k, v, g n)
  | fmapI g (DelKV (k, n))    = DelKV (k, g n)
  | fmapI g (Log (m, n))      = Log (m, g n)

fun bind (Pure a)    k = k a
  | bind (Free node) k = Free (fmapI (fn m => bind m k) node)
```

A new DSL is just a new datatype plus its `fmapI`; everything else
(`pure`/`bind`/`liftF`/`seq`) is reusable.

## API

```sml
structure Free : sig
  datatype 'next instr =
      GetKV of string * (string -> 'next)
    | PutKV of string * string * 'next
    | DelKV of string * 'next
    | Log   of string * 'next
  val fmapI : ('a -> 'b) -> 'a instr -> 'b instr

  datatype 'a free = Pure of 'a | Free of ('a free) instr
  val pure  : 'a -> 'a free
  val bind  : 'a free -> ('a -> 'b free) -> 'b free
  val >>=   : 'a free * ('a -> 'b free) -> 'b free
  val >>    : 'a free * 'b free -> 'b free
  val map   : ('a -> 'b) -> 'a free -> 'b free
  val liftF : 'a instr -> 'a free
  val seq   : 'a free list -> 'a list free

  (* DSL smart constructors *)
  val getKV : string -> string free
  val putKV : string -> string -> unit free
  val delKV : string -> unit free
  val log   : string -> unit free

  (* key/value store *)
  type store
  val emptyStore    : store
  val storeFromList : (string * string) list -> store
  val storeToList   : store -> (string * string) list
  val storeGet      : store -> string -> string option

  (* two interpreters of the same program *)
  val runPure : store -> 'a free -> 'a * store
  val runLog  : store -> 'a free -> 'a * string list
end
```

## Example

```sml
open Free
infix 1 >>= >>

val program =
  putKV "name" "Ada" >>
  putKV "lang" "SML" >>
  (getKV "name" >>= (fn nm =>
   log ("hello " ^ nm) >>
   putKV "greeted" "yes" >>
   getKV "lang"))

(* pure state interpreter: returns the result and the final store *)
val ("SML", store) = runPure emptyStore program

(* logging interpreter: returns the result and a transcript *)
val ("SML", trace) = runLog emptyStore program
```

The three **monad laws** hold (verified by interpreting both sides):

```sml
bind (pure a) f          =  f a                                 (* left identity  *)
bind m pure              =  m                                   (* right identity *)
bind (bind m f) g        =  bind m (fn x => bind (f x) g)       (* associativity  *)
```

Running [`examples/demo.sml`](examples/demo.sml) with `make example` prints:

```
Program: put name, put lang, get name, log, put greeted, get lang

Pure interpreter (runPure):
  result      = SML
  final store = [greeted=yes, lang=SML, name=Ada]

Logging interpreter (runLog):
  result      = SML
  transcript:
    put name = Ada
    put lang = SML
    get name -> Ada
    log hello Ada
    put greeted = yes
    get lang -> SML
```

## Build & test

Requires [MLton](http://mlton.org/) and/or [Poly/ML](https://polyml.org/).

```sh
make test        # build + run the suite under MLton
make test-poly   # run the suite under Poly/ML
make all-tests   # both
make example     # build + run the demo
make clean
```

## Installing with smlpkg

```sh
smlpkg add github.com/sjqtentacles/sml-free
smlpkg sync
```

Reference `lib/github.com/sjqtentacles/sml-free/free.mlb` from your own `.mlb`
(MLton / MLKit), or feed `sources.mlb` to `tools/polybuild` (Poly/ML).

## Layout

```
sml.pkg                                    smlpkg manifest
Makefile                                   MLton + Poly/ML targets
.github/workflows/ci.yml                   CI: MLton + Poly/ML
lib/github.com/sjqtentacles/sml-free/
  free.sig     FREE signature
  free.sml     free monad + KV DSL + interpreters
  sources.mlb  ordered source list
  free.mlb     public basis
examples/
  demo.sml     one program, two interpreters
test/
  harness.sml  shared assertion harness
  test.sml     DSL + interpreter + monad-law vectors (38 checks)
  entry.sml / main.sml
tools/polybuild  Poly/ML build wrapper
```

## Tests

38 deterministic checks: the key/value DSL run through `runPure` (result +
final store) and `runLog` (operation transcript), `getKV`/`putKV`/`delKV`/`log`
and `map`/`>>`/`seq`/`liftF` behaviour, the explicit functor map `fmapI`, and
the three monad laws (left identity, right identity, associativity) each
verified by interpreting both sides of the equation. Run `make all-tests` to
verify identical output under both compilers.

## License

MIT. See [LICENSE](LICENSE).
