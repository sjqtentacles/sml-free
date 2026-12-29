(* free.sml - a free monad over a key/value + console instruction functor.

   `FreeFn` defines `bind` once in terms of the instruction functor's `map`, for
   any instruction set; `Free` applies it to the key/value DSL. The DSL smart
   constructors `liftF` a single instruction; and each interpreter is a
   structural recursion over the `Pure`/`Free` tree. The pure and logging
   interpreters run *the same program value* with different effects. *)

functor FreeFn (F : INSTR_FUNCTOR) :> FREE_MONAD where type 'a F.t = 'a F.t =
struct
  structure F = F

  datatype 'a free = Pure of 'a | Free of ('a free) F.t

  fun pure a = Pure a

  fun bind (Pure a) k = k a
    | bind (Free node) k = Free (F.map (fn m => bind m k) node)

  infix 1 >>= >>
  fun m >>= k = bind m k
  fun a >> b = bind a (fn _ => b)

  fun map f m = bind m (fn x => Pure (f x))

  (* lift a single instruction into a one-step program *)
  fun liftF node = Free (F.map Pure node)

  fun seq [] = Pure []
    | seq (m :: ms) = bind m (fn x => bind (seq ms) (fn xs => Pure (x :: xs)))
end

structure Free :> FREE =
struct

  (* ---- instruction functor ---- *)
  datatype 'next instr =
      GetKV of string * (string -> 'next)
    | PutKV of string * string * 'next
    | DelKV of string * 'next
    | Log   of string * 'next

  fun fmapI f (GetKV (k, g)) = GetKV (k, fn s => f (g s))
    | fmapI f (PutKV (k, v, n)) = PutKV (k, v, f n)
    | fmapI f (DelKV (k, n)) = DelKV (k, f n)
    | fmapI f (Log (m, n)) = Log (m, f n)

  (* ---- free monad ---- *)
  structure M = FreeFn (struct type 'a t = 'a instr val map = fmapI end)
  open M

  (* ---- DSL smart constructors ---- *)
  fun getKV k = liftF (GetKV (k, fn s => s))
  fun putKV k v = liftF (PutKV (k, v, ()))
  fun delKV k = liftF (DelKV (k, ()))
  fun log m = liftF (Log (m, ()))

  (* ---- key/value store: most-recent-first assoc list (deduped on write) ---- *)
  type store = (string * string) list

  val emptyStore = []

  fun putS s k v = (k, v) :: List.filter (fn (k', _) => k' <> k) s
  fun delS s k = List.filter (fn (k', _) => k' <> k) s
  fun storeGet s k =
    Option.map #2 (List.find (fn (k', _) => k' = k) s)
  fun lookupS s k = case storeGet s k of SOME v => v | NONE => ""

  fun storeFromList xs = List.foldl (fn ((k, v), s) => putS s k v) emptyStore xs

  fun storeToList (s : store) =
    let
      fun ins p [] = [p]
        | ins (p as (k, _)) ((q as (k2, _)) :: rest) =
            if (k : string) <= k2 then p :: q :: rest else q :: ins p rest
    in List.foldr (fn (x, acc) => ins x acc) [] s end

  (* ---- pure interpreter: threads the store, ignores Log ---- *)
  fun runPure store (Pure a) = (a, store)
    | runPure store (Free (GetKV (k, g))) = runPure store (g (lookupS store k))
    | runPure store (Free (PutKV (k, v, n))) = runPure (putS store k v) n
    | runPure store (Free (DelKV (k, n))) = runPure (delS store k) n
    | runPure store (Free (Log (_, n))) = runPure store n

  (* ---- logging interpreter: threads the store, records a transcript ---- *)
  fun runLog store prog =
    let
      fun go s acc (Pure a) = (a, List.rev acc)
        | go s acc (Free (GetKV (k, g))) =
            let val v = lookupS s k
            in go s (("get " ^ k ^ " -> " ^ v) :: acc) (g v) end
        | go s acc (Free (PutKV (k, v, n))) =
            go (putS s k v) (("put " ^ k ^ " = " ^ v) :: acc) n
        | go s acc (Free (DelKV (k, n))) =
            go (delS s k) (("del " ^ k) :: acc) n
        | go s acc (Free (Log (m, n))) =
            go s (("log " ^ m) :: acc) n
    in go store [] prog end
end
