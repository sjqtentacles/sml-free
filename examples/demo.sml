(* demo.sml - one key/value DSL program, two interpreters: a pure state-map
   interpreter (final store) and a logging interpreter (operation transcript).
   Deterministic: identical output on every run and both compilers. *)

open Free
infix 1 >>= >>

fun pairs xs =
  "[" ^ String.concatWith ", " (List.map (fn (k, v) => k ^ "=" ^ v) xs) ^ "]"

(* the same program value is run by both interpreters below *)
val program =
  putKV "name" "Ada" >>
  putKV "lang" "SML" >>
  (getKV "name" >>= (fn nm =>
   log ("hello " ^ nm) >>
   putKV "greeted" "yes" >>
   getKV "lang"))

val () = print "Program: put name, put lang, get name, log, put greeted, get lang\n"

val (result, finalStore) = runPure emptyStore program
val () = print "\nPure interpreter (runPure):\n"
val () = print ("  result      = " ^ result ^ "\n")
val () = print ("  final store = " ^ pairs (storeToList finalStore) ^ "\n")

val (result2, transcript) = runLog emptyStore program
val () = print "\nLogging interpreter (runLog):\n"
val () = print ("  result      = " ^ result2 ^ "\n")
val () = print "  transcript:\n"
val () = List.app (fn line => print ("    " ^ line ^ "\n")) transcript
