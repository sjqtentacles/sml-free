(* free.sig

   A free monad over a concrete instruction functor, with multiple
   interpreters, in pure Standard ML.

   The free monad turns any functor `f` into a monad `Free f` whose programs
   are inert data: a tree of instructions terminating in a `Pure` value. You
   build a program with the monadic combinators, then *interpret* it however
   you like — the same program can be run by a pure state interpreter, a
   logging interpreter, and so on.

   Standard ML has no type classes, so the instruction functor is passed
   explicitly: `FreeFn` takes a structure holding the instruction type and its
   map (`INSTR_FUNCTOR`) and returns the free monad over it (`FREE_MONAD`).

   `Free : FREE` is that monad for a small key/value + console DSL, with
   interpreters:

     GetKV (k, g)    read key k, continue with its value
     PutKV (k, v, n) set k := v, then n
     DelKV (k, n)    delete k, then n
     Log   (m, n)    emit a console line m, then n

   Pure and deterministic: identical results under MLton and Poly/ML. *)

(* An instruction set: 'next is the type of the rest of the program. *)
signature INSTR_FUNCTOR =
sig
  type 'next t
  val map : ('a -> 'b) -> 'a t -> 'b t
end

(* The free monad over an instruction set F; the result of FreeFn (F). *)
signature FREE_MONAD =
sig
  structure F : INSTR_FUNCTOR
  datatype 'a free = Pure of 'a | Free of ('a free) F.t

  val pure  : 'a -> 'a free
  val bind  : 'a free -> ('a -> 'b free) -> 'b free
  val >>=   : 'a free * ('a -> 'b free) -> 'b free
  val >>    : 'a free * 'b free -> 'b free            (* sequence, discard left *)
  val map   : ('a -> 'b) -> 'a free -> 'b free
  val liftF : 'a F.t -> 'a free
  val seq   : 'a free list -> 'a list free
end

signature FREE =
sig
  (* ---- the instruction functor (and its hand-written fmap) ---- *)
  datatype 'next instr =
      GetKV of string * (string -> 'next)
    | PutKV of string * string * 'next
    | DelKV of string * 'next
    | Log   of string * 'next
  val fmapI : ('a -> 'b) -> 'a instr -> 'b instr

  (* ---- the free monad ---- *)
  datatype 'a free = Pure of 'a | Free of ('a free) instr

  val pure  : 'a -> 'a free
  val bind  : 'a free -> ('a -> 'b free) -> 'b free
  val >>=   : 'a free * ('a -> 'b free) -> 'b free
  val >>    : 'a free * 'b free -> 'b free            (* sequence, discard left *)
  val map   : ('a -> 'b) -> 'a free -> 'b free
  val liftF : 'a instr -> 'a free
  val seq   : 'a free list -> 'a list free

  (* ---- DSL smart constructors ---- *)
  val getKV : string -> string free
  val putKV : string -> string -> unit free
  val delKV : string -> unit free
  val log   : string -> unit free

  (* ---- the key/value store (used by the pure interpreter) ---- *)
  type store
  val emptyStore    : store
  val storeFromList : (string * string) list -> store
  val storeToList   : store -> (string * string) list   (* sorted by key, deduped *)
  val storeGet      : store -> string -> string option

  (* ---- two interpreters of the same program ---- *)
  (* runPure: thread a key/value store, return (result, final store) *)
  val runPure : store -> 'a free -> 'a * store
  (* runLog: thread the store but also record a transcript of every operation *)
  val runLog  : store -> 'a free -> 'a * string list
end
