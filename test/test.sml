(* Tests for sml-free: the key/value DSL run through the pure (state-map) and
   logging (transcript) interpreters, plus the three monad laws verified by
   interpreting both sides of each law. Reference values computed by hand. *)

(* A second DSL, sharing nothing with the key/value one but FreeFn. *)
structure Teletype =
struct
  datatype 'next instr =
      ReadLine of string -> 'next
    | WriteLine of string * 'next

  structure M = FreeFn (struct
    type 'a t = 'a instr
    fun map f (ReadLine g) = ReadLine (fn s => f (g s))
      | map f (WriteLine (s, n)) = WriteLine (s, f n)
  end)
  open M

  val readLine = liftF (ReadLine (fn s => s))
  fun writeLine s = liftF (WriteLine (s, ()))

  (* interpret over a list of input lines; "" once they run out *)
  fun runLines input prog =
    let
      fun go _ out (Pure a) = (a, List.rev out)
        | go [] out (Free (ReadLine g)) = go [] out (g "")
        | go (l :: ls) out (Free (ReadLine g)) = go ls out (g l)
        | go ls out (Free (WriteLine (s, n))) = go ls (s :: out) n
    in go input [] prog end
end

structure Tests =
struct
  open Harness
  open Free
  infix 1 >>= >>

  (* observe a program two ways *)
  fun pureRes store p = #1 (runPure store p)
  fun pureStore store p = storeToList (#2 (runPure store p))
  fun logTrace store p = #2 (runLog store p)

  val fixture = storeFromList [("x", "1"), ("k1", "v1"), ("k2", "v2"), ("name", "Ada")]

  (* the example program used in the README/demo *)
  val prog =
    putKV "name" "Ada" >>
    putKV "lang" "SML" >>
    (getKV "name" >>= (fn nm =>
     log ("hello " ^ nm) >>
     putKV "greeted" "yes" >>
     getKV "lang"))

  fun runAll () =
    let
      (* ------------------- smart constructors / store ------------------- *)
      val () = section "store basics"
      val () = checkString "getKV missing -> empty" ("", pureRes emptyStore (getKV "nope"))
      val () = checkString "put then get" ("v", pureRes emptyStore (putKV "k" "v" >> getKV "k"))
      val () = check "storeGet SOME" (storeGet fixture "x" = SOME "1")
      val () = check "storeGet NONE" (storeGet fixture "zzz" = NONE)
      val () = check "storeFromList later wins"
                 (storeGet (storeFromList [("a","1"),("a","2")]) "a" = SOME "2")
      val () = check "storeToList sorted/deduped"
                 ([("k1","v1"),("k2","v2"),("name","Ada"),("x","1")] = storeToList fixture)

      val () = section "delKV"
      val delProg = putKV "a" "1" >> putKV "b" "2" >> delKV "a" >> getKV "a"
      val () = checkString "get after delete -> empty" ("", pureRes emptyStore delProg)
      val () = check "delete leaves other keys"
                 ([("b","2")] = pureStore emptyStore (putKV "a" "1" >> putKV "b" "2" >> delKV "a"))
      val () = check "delete missing key is a no-op"
                 ([("b","2")] = pureStore emptyStore (putKV "b" "2" >> delKV "ghost"))

      (* ------------------- pure interpreter ------------------- *)
      val () = section "runPure (state-map interpreter)"
      val () = checkString "prog result" ("SML", pureRes emptyStore prog)
      val () = check "prog final store"
                 ([("greeted","yes"),("lang","SML"),("name","Ada")] = pureStore emptyStore prog)
      val () = checkString "Log ignored by runPure (result unaffected)"
                 ("v", pureRes emptyStore (log "noise" >> putKV "k" "v" >> getKV "k"))

      (* ------------------- logging interpreter ------------------- *)
      val () = section "runLog (transcript interpreter)"
      val () = checkStringList "prog transcript"
                 ([ "put name = Ada", "put lang = SML", "get name -> Ada",
                    "log hello Ada", "put greeted = yes", "get lang -> SML" ],
                  logTrace emptyStore prog)
      val () = checkString "runLog same result as runPure"
                 (pureRes emptyStore prog, #1 (runLog emptyStore prog))
      val () = checkStringList "liftF Log transcript" (["log hi"], logTrace emptyStore (liftF (Log ("hi", ()))))
      val () = checkStringList "delKV transcript"
                 (["put a = 1", "del a"], logTrace emptyStore (putKV "a" "1" >> delKV "a"))

      (* ------------------- map / >> / seq ------------------- *)
      val () = section "map / >> / seq"
      val () = checkInt "map over pure" (6, pureRes emptyStore (map (fn x => x + 1) (pure 5)))
      val () = checkInt "map String.size getKV"
                 (3, pureRes fixture (map String.size (getKV "name")))
      val () = checkInt ">> discards left value" (2, pureRes emptyStore (pure 1 >> pure 2))
      val () = check "seq collects results"
                 (["v1","v2"] = pureRes fixture (seq [getKV "k1", getKV "k2"]))
      val () = checkInt "seq empty" (0, List.length (pureRes emptyStore (seq [] : int list free)))

      (* ------------------- fmapI (the functor's explicit fmap) ------------------- *)
      val () = section "fmapI"
      val () = checkInt "fmapI over PutKV next"
                 (15, case fmapI (fn n => n + 10) (PutKV ("k", "v", 5)) of
                          PutKV (_, _, n) => n | _ => ~1)
      val () = checkString "fmapI threads GetKV continuation"
                 ("x!", case fmapI (fn s => s ^ "!") (GetKV ("k", fn s => s)) of
                            GetKV (_, g) => g "x" | _ => "?")
      val () = checkInt "fmapI over Log next"
                 (7, case fmapI (fn n => n + 1) (Log ("m", 6)) of Log (_, n) => n | _ => ~1)

      (* ------------------- monad law: left identity ------------------- *)
      (* bind (pure a) f  =  f a *)
      val () = section "law: left identity"
      val a0 = "hi"
      val f0 = fn s => putKV "k" s >> getKV "k"
      val () = check "left id: store" (pureStore emptyStore (pure a0 >>= f0) = pureStore emptyStore (f0 a0))
      val () = check "left id: result" (pureRes emptyStore (pure a0 >>= f0) = pureRes emptyStore (f0 a0))
      val () = check "left id: transcript" (logTrace emptyStore (pure a0 >>= f0) = logTrace emptyStore (f0 a0))

      (* ------------------- monad law: right identity ------------------- *)
      (* bind m pure  =  m *)
      val () = section "law: right identity"
      val () = check "right id: store" (pureStore emptyStore (prog >>= pure) = pureStore emptyStore prog)
      val () = check "right id: result" (pureRes emptyStore (prog >>= pure) = pureRes emptyStore prog)
      val () = check "right id: transcript" (logTrace emptyStore (prog >>= pure) = logTrace emptyStore prog)
      val () = check "right id (delProg): store"
                 (pureStore emptyStore (delProg >>= pure) = pureStore emptyStore delProg)

      (* ------------------- monad law: associativity ------------------- *)
      (* bind (bind m f) g  =  bind m (fn x => bind (f x) g) *)
      val () = section "law: associativity"
      val m1 = getKV "x"
      val f1 = fn v => putKV "y" (v ^ v) >> getKV "y"
      val g1 = fn w => log ("got " ^ w) >> pure (String.size w)
      val lhs = (m1 >>= f1) >>= g1
      val rhs = m1 >>= (fn x => f1 x >>= g1)
      val () = check "assoc: result" (pureRes fixture lhs = pureRes fixture rhs)
      val () = check "assoc: store" (pureStore fixture lhs = pureStore fixture rhs)
      val () = check "assoc: transcript" (logTrace fixture lhs = logTrace fixture rhs)
      (* a second associativity instance, different ops *)
      val m2 = putKV "p" "1" >> getKV "p"
      val f2 = fn v => delKV "p" >> pure (v ^ "!")
      val g2 = fn w => putKV "q" w >> getKV "q"
      val lhs2 = (m2 >>= f2) >>= g2
      val rhs2 = m2 >>= (fn x => f2 x >>= g2)
      val () = check "assoc2: result" (pureRes emptyStore lhs2 = pureRes emptyStore rhs2)
      val () = check "assoc2: store" (pureStore emptyStore lhs2 = pureStore emptyStore rhs2)
      val () = check "assoc2: transcript" (logTrace emptyStore lhs2 = logTrace emptyStore rhs2)

      (* concrete expected value for one associativity side, to pin it down *)
      val () = checkInt "assoc concrete result (size \"11\")" (2, pureRes fixture lhs)

      (* ------------------- FreeFn: another instruction set ------------------- *)
      val () = section "FreeFn (teletype DSL)"
      local
        open Teletype
        val chat =
          writeLine "name?" >> (readLine >>= (fn nm =>
          writeLine ("hello " ^ nm) >> pure (String.size nm)))
      in
        val (chatResult, chatOutput) = runLines ["Ada"] chat
        val (pairResult, _) = runLines ["a", "b"] (seq [readLine, readLine, readLine])
        val (mapped, _) = runLines ["abc"] (map String.size readLine)
      end
      val () = checkInt "teletype result" (3, chatResult)
      val () = checkStringList "teletype output" (["name?", "hello Ada"], chatOutput)
      val () = checkStringList "teletype seq" (["a", "b", ""], pairResult)
      val () = checkInt "teletype map" (3, mapped)
    in
      Harness.run ()
    end

  val run = runAll
end
