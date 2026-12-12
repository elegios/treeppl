-- I want you to make a prototype alternate version of `tpplc`
-- handling a slightly different language, based on compilation via
-- `miking/src/stdlib/mexpr/compute-graph.mc`. You may freely change
-- other library files in this repository, I have version control
-- outside the sandbox, but don't make changes in other repositories
-- without explicit permission. You do not need to update the normal
-- `tpplc` so that it compiles, only what's needed for the new
-- version.
--
-- The entry point should be in this file, it should use the same
-- command line option parsing library as the main `tpplc`. It should
-- take two required arguments: input `.tppl` file and output
-- executable, and an optional flag to supply a `.json` data input at
-- the same time. If no `.json` is supplied, then the compiled
-- executable should take it as a single argument.
--
-- There is some prior work on an alternate version of this prototype,
-- in `miking-dppl/coreppl/src/graph-experiment/main.mc`, with some
-- learnings about what's needed. However, it's for an old version of
-- the interface, and things may have changed since, so not all
-- findings are relevant for this new prototype. As part of the
-- prototype, make a new list with learnings/workarounds needed in
-- this file, written without reference to the old one.
--
-- The compilation should proceed roughly as follows:
-- * Use the loader pipeline, similar to what current tpplc does
-- * Prepare the program for graph transformation. This likely
--   involves lambda-lifting, shallow pattern compilation, and
--   extracting the portion that should be graph-transformed, at
--   minimum.
-- * Do the graph transformation, via `peval.mc` and `compile.mc`.
--
-- The TreePPL to be used in this new compiler should be a bit
-- different from the current version of TreePPL. First: remove the
-- `assume`, `weight`, `logWeight`, and `observe` statements, and the
-- `model` keyword. Next, read the rest of this file, which
-- exemplifies and describes the changes. After that, grill me on
-- further details of the design and how the implementation should be
-- done.
--
---------------------

/-
type Dist[a] = Dist {sample : Function(()) => a, logObserve : Function(a) => Real}

// New events can be declared with a top-level `event` declaration.
// Each of these look like a function plus a `with T` which specifies
// the `localState` of the event. These should extend the `GraphEvent`
// syn from `GraphRuntime`.
event assume[A](dist : Dist[A]) with Real => A

// Both `with` and `=>` are optional, and default to `()`
event log(msg : String)

function example() => Real {
  // (Assuming a function `beta(Real, Real) => Dist[Real]` exists)
  val dist = beta(1.0, 1.0);

  // Events can be called as though they are functions
  val x = assume(dist);
  // Also in statement position
  log("blub");

  return x;
}

// The main entry point is now declared with the `infer` keword. It's
// "parameters" should be treated as inputs, and are specified either
// at compile-time (via an optional flag) or run-time (via a
// command-line argument, but only if not specified at
// compile-time). They are to be parsed in the same way as inputs to
// the `model` function in current treeppl.
infer(flips : Bool[]) {
  // This declares a model `m`, along with the `GraphStructure` to
  // use. After this, `m` has type `GraphStep m u Real`, where `m` and
  // `u` are fixed by the particular choice of functions in the
  // `GraphStructure`. These mark roots to be compiled as graphs. Note
  // that the type means that whatever computation is required to get
  // to the first `GraphStep` is done eagerly here.
  model m = example() {
    // The right-hand side of each of these needs to be declared ahead
    // of time, but I'm omitting that for this example.
    zeroM = zeroM;
    addM = addM;
    zeroU = zeroU;
    addU = addU;
    swapM = swapM;
    updateMU = updateMU;

    // By default, all events are created as `hasUpdate = true` and
    // `hasDelete = false`, but that can be overridden for this
    // particular instantiation of the model here:
    hasUpdate log = false;
  }

  // (Assuming the existence of a function `coinModel(Bool[]) =>
  // Real`). The expression forming the root can refer to more than
  // just a function. Partial evaluation should be able to see:
  // * Explicit constants
  // * The inference input, if it was passed at compile-time
  model coin = coinModel(flips) {
    // ...omitted for brevity...
  }

  // We add a new infinite loop
  loop {

    // We can match on a `GraphStep` with a new built-in statement
    // `infer`
    infer coin {
      // Each case is one kind of event. This should do the appropriate
      // GADT-style unwrapping required to get the correct types
      // everywhere. `info` is an arbitrary identifier.
      create assume(dist) info {
        // here `dist : Dist[a]` for an existential `a`
        val s = dist.sample();
        val prevWeight = dist.logObserve(s);
        // I'm not really coming up with a nice way to call the
        // continuation, give suggestions
        val coin = next(/* some m */, prevWeight, s);
      }
      update assume(dist) info {
        // here `dist : Dist[a]` for an existential `a`
        // `info` is of a type that can be projected from, with the
        // following fields:
        // prevReturn : a
        // prevMarker : m
        // localState : Real
        // eventUpdated : Bool
        // targeted : Bool
        if info.targeted {
          val s = dist.sample();
          val newWeight = dist.logObserve(s);
          val coin = update(/* some u */, newWeight, s);
        } else {
          // Here info.eventUpdated must be true
          val newWeight = dist.logObserve(info.prevReturn);
          // acceptance ratio update omitted
          val coin = noUpdate(/* some u */, newWeight);
        }
      }
      delete assume(dist) info {
        // here `dist : Dist[a]` for an existential `a`
        // and `info` has the fields:
        // prevReturn : a
        // prevMarker : m
        // localState : Real
        // continue() => GraphStep[m, u, Real]
        val coin = delete();
      }
      done info {
        // here `info` has fields:
        // result : Real
        // resultUpdated : Bool
        // newMarker : m
        // markerUpdate : u

        // Whatever the actual way to work with the continuation ends
        // up being, it needs to be possible to put it in a variable
        // without calling it.
        val startUpdate = startUpdate;
        // This aborts the closest containing loop
        break;
      }
    }
  }
  // Here `coin` is still the "done" step processed before breaking,
  // and `startUpdate` is the function to call to start a new update.
}
-/

-- === Performance: do these first ===
--
-- Measured on `crbd` (see `test/tppl2/crbd/README.md`). The cost of a
-- compiled model is mostly garbage collection of new graph versions
-- (85% of a global step, 55-65% of a local step), not the code that
-- computes them. Four things address that with little or no compiler
-- work, and they stack:
--
-- 1. Run with a larger minor heap, e.g., `OCAMLRUNPARAM=s=4M` (words)
--    or more. 2-4x faster, no code change. Not yet the default in
--    generated programs; it should be.
-- 2. Build with an flambda OCaml (`-O3`, which is already passed).
--    15-30% faster. Do NOT add `-unbox-closures`, it gives the gain
--    back and makes compilation much slower.
-- 3. `inline = true;` in the `model` block. It inlines what the root
--    of the model calls outside of any `if`/`match` into the top
--    layer; calls under a branch are blocks either way. On `crbd`:
--    20% less allocation and 26% less time on global steps, 13% and
--    27% on local steps of the base model, but 19% MORE allocation
--    (6% less time) on local steps of the aligned model. So it is not
--    a clear win; measure per model.
--    It used to give wrong results (stale weights), because the block
--    analysis in `compile.mc` numbered the values of the top layer
--    from 0 instead of from the number of inputs of the graph. That
--    is fixed; earlier measurements of it (35-61% less allocation)
--    were of the broken version and are void. With the fix, inlined
--    and not inlined give bit-identical chains on models without
--    unaligned draws, and the incrementally kept weight matches a
--    from-scratch computation. On `crbd` the chains still differ for
--    the same seed, since events of the top layer are created in a
--    different order, but acceptance rates and posterior means agree.
-- 4. In the runner library: use an integer marker, not a record
--    (25-30% faster), and reject as soon as the accumulated weight is
--    `-inf` (removes most of the cost of global steps).
--
-- Three more need small compiler changes. They were only tried in
-- scratch copies and are NOT in the code; they remove different
-- things, so their savings add up (together: 7-14% less allocation,
-- 18-25% less time, a 20% smaller stored graph):
--
-- 5. Unbox the `BAF` constructor (`[@@unboxed]` on its OCaml type, in
--    `ocaml/pprint.mc`). 5-8% less allocation, about 14% less time,
--    one object less per layer. Do it for `BAF` specifically or as an
--    opt-in: `constructorTag` reads the tag of the heap block, so
--    unboxing every single-constructor type would break comparisons.
-- 6. One closure per layer for both update and delete, with a flag
--    saying which (`compile.mc`). 7% less allocation and 21% less
--    promotion on local steps, little on global steps.
-- 7. A static graph structure: the fields of the `model` block as
--    top-level definitions used directly by the graph (`graph.mc`).
--    Only matters without flambda (5% less allocation), flambda
--    already resolves it.
--
-- Compile-time data (`--data`) is not one of them: it is slower to
-- run and much slower to compile.
--
-- === Learnings and workarounds ===
--
-- What was needed to make the above work, beyond what the task
-- description lists. Items marked (W) are workarounds for something
-- that could be fixed elsewhere, the others are properties of the
-- design. The code referred to is in `./treeppl-to-graph2/`.
--
-- Preparing the program (`graph.mc`):
--
-- * Only the code that models depend on can be lambda lifted. Lifting
--   the code that runs a model breaks its typing: an `infer` statement
--   matches on constructors with existential types (the `localState`
--   and `return` of an event), and a lifted function that captures a
--   value of such a type ends up in the same recursive group as the
--   `loop` it came from, where it is monomorphic, thus the
--   existential type escapes. The program is therefore split in two:
--   the declarations reachable from the root of some model (found via
--   `extractAstExpr`), which are lifted and placed first, and the
--   rest, which is left as written. The former cannot depend on the
--   latter. A function that is both called by a model and contains
--   an `infer` statement inside a loop would presumably still hit
--   the problem (not tried).
-- * To extract "what a model depends on" the root of each model is
--   first moved to a new top-level function, whose parameters are
--   the inputs of the graph: the variables of the root that aren't
--   top-level definitions. A local variable that is merely another
--   name for a top-level definition (which is how the parameters of
--   `infer` look when the data is given at compile-time) is replaced
--   by that definition first, otherwise the data would be an input
--   rather than a constant during partial evaluation.
-- * These root functions must be removed once the graphs are built;
--   the root of a model without inputs is not a function, it would
--   run the model (un-graphed) when the program starts.
-- * (W) Type-checking the whole program again directly after
--   `lowerAll` fails with an escaping type variable, also for a
--   program with a single trivial function (the cause was not
--   investigated), thus the program is only
--   type-checked by the loader, and once at the end. Everything in
--   between must keep (or produce) correct types by hand, in
--   particular for anything that ends up as a `PEGVal` or an input of
--   a graph.
-- * (W) `lowerAll` leaves `TmLazy` nodes, which most traversals
--   reject; `forceLazyExpr` is needed directly after.
-- * `LowerUncurryHook` used to skip patterns, leaving uncurried
--   function types in their inferred types. `lowerAll` copies those
--   types to the code it generates, and lambda lifting then uses
--   them to annotate the parameters it adds, which failed the final
--   type-check (`() => a` against `() -> a`). This is fixed in
--   `uncurried.mc` (which now also lowers the return type of an
--   uncurried function type), and is listed here since anything else
--   that puts types in places normal compilation never reads would
--   show up the same way.
-- * (W) `peval.mc` requires more than shallow patterns of the
--   program, each of which has its own small pass: the target of
--   each `match` must be a variable, there's no support for `never`
--   (which `lowerAll` introduces; it becomes a call to `error`) or
--   sequence patterns (they become checks of `length` followed by
--   `get`/`subsequence`), and every binder must be symbolized
--   (generated code contains, e.g., `let _ = e in ...` without a
--   symbol).
-- * (W) Both lambda lifting and `compile.mc` produce type annotations
--   that mention type variables that aren't in scope where the
--   annotation ends up (a type parameter of the function something
--   was lifted from, an existential type, a parameter of a block).
--   `tpplScrubTyVars` replaces such variables with wildcards before
--   the final type-check.
-- * (W) `compile.mc` emits `CResidualIdentity` when a model returns a
--   value that is known at compile-time. It has no implementation
--   outside of `peval.mc`, thus it is removed from the generated
--   code.
-- * The type of a `Const` cannot mention a type alias (they aren't
--   resolved there), thus the type of the constant that marks a
--   model spells out `GraphStructure` as a record.
-- * Two additions were made to the compute-graph library itself:
--   `VLam` now carries the name of its function, so that
--   `pegReadback` can read back a (partially applied) function as a
--   reference to its lambda lifted definition (needed for, e.g., a
--   `Dist` given to an event, since it contains functions); and
--   `compileGraph` takes `paramCount`, the number of inputs of the
--   graph, which become unchangeable parameters of the top layer.
--
-- Functions as values:
--
-- * Reading back functions as above covers a function value that is
--   the same function on every path, also when the captured values
--   differ or are only known at run-time. A value that is one of
--   several different functions depending on something only known at
--   run-time is a compile-time error; this is the main gap in
--   expressiveness. `peval.mc` reports it without a location, either
--   as "different functions flow to the same place" (two different
--   functions returned from the same function), or as a call of a
--   function that is only known at run-time (`applyF` on a `VRef`,
--   which `graph.mc` gives a message).
-- * This is less restrictive than it sounds: rebinding a variable to
--   different distributions in the branches of an `if` is fine, since
--   the code after the `if` is a block that is specialized to each
--   of them.
-- * A function that leaves the model as a value (e.g., inside an
--   argument to an event) cannot contain events itself.
--
-- The language:
--
-- * An event `event e[A](x : T) with S => R` becomes a constructor
--   `Event_e : all s. all r. all A. WithTyEq (s, r) (S, R) (T,) ->
--   GraphEvent s r` (see `gadt.mc`), plus an ordinary function `e`
--   that wraps it. The wrapper has to be in a `recursive let`: its
--   type parameters are only in scope in its body that way.
-- * Whether an event is used outside of a model is only known after
--   dead code elimination (the wrapper is still there), thus the
--   error for that points to the declaration of the event, not to
--   the offending call.
-- * `hasUpdate` defaults to `true` and `hasDelete` to `false`. An
--   `infer` statement can have a `delete` arm for an event that is
--   never deleted in some model; that cannot be checked, since an
--   `infer` statement isn't tied to a `model` statement. Also note
--   that an event without updates is created anew when targeted.
-- * `create`, `update`, `delete`, and `done` cannot be keywords,
--   since the continuations are fields with the same names
--   (`info.update`). The grammar takes any identifier there and the
--   compiler checks it. An event without parameters must still be
--   written with parentheses in an arm (`create tick() info`),
--   otherwise the event and the name for `info` are ambiguous.
-- * TreePPL has no syntax for record types, thus `info` has nominal
--   types (`CreateInfo`, etc., in `lib/auto-import2/graph.tppl`), and
--   a parameter of `infer` that should be a record needs a declared
--   type. The value of type `()` is written `{}`, which required
--   adding record expressions.
-- * The type of a variable is decided per binding, and bindings that
--   meet (after an `if`, at the start of a `loop`, after an `infer`
--   statement) must agree, which is checked as the type of a
--   parameter of the join point that `ssa-block.mc` creates. This is
--   what allows `dist` and `info` to have different (existential)
--   types in different arms. It has two costs:
--   - A mismatch is reported at the entire construct that creates the
--     join point, not at the offending binding.
--   - (W) The code after a join is type-checked before the jumps to
--     it, thus the type of a re-bound variable is not yet known
--     there. Field access needs to know the type, and fails with
--     "This type isn't known to be a custom type". The workaround in
--     a program is to bind the variable again with an annotation
--     (`val d : Dist[Real] = d;`). This is left as is for now; no
--     program written so far has needed the workaround. The intended
--     fix is to type-check the ssa form itself (`TmSSA`, the deep
--     embedding in `ssa-block.mc`), in program order, unifying the
--     parameters of a join as the jumps to it are seen. That would
--     also report a mismatch at the offending binding. (A cheaper
--     partial fix: have the join point tie the type of its parameter
--     to the binding in scope where the join point is created.)
-- * `GraphStep` has to be added to the type environment of each file
--   explicitly; things included by an auto-imported file aren't
--   visible otherwise.
-- * `mi syn` generates a field called `info` for each production,
--   thus a production cannot have a field of its own with that name
--   (the error shows up when compiling the generated file).
--
-- Writing runners in the language (see `test/tppl2`):
--
-- * A graph is a persistent value: every step, including each
--   `done`, can be continued from any number of times. Rejecting a
--   proposal thus takes nothing more than starting the next update
--   from the `startUpdate` of the last accepted `done` instead of the
--   latest one (see `test/tppl2/crbd/mcmc.tppl`). Nothing needs to be
--   undone, also when the proposal changed the shape of the graph.
--   (`coin.tppl` undoes a rejected proposal by hand, through the
--   `localState` of the event, and `branch.tppl` uses likelihood
--   weighting; both predate this observation, neither is needed.)
-- * A value whose type is existential in an arm (e.g., what an
--   `assume` returned) cannot be stored in a variable that outlives
--   the arm. A runner can only keep such values in the `localState`
--   of the event itself.
-- * The predicate given to `startUpdate` must distribute over `addM`,
--   which makes "the n:th event" inexpressible with a counting marker.
--   The small tests target everything and decide what to do per
--   event; `test/tppl2/crbd/markers.tppl` has two markers that can
--   target one particular event. Note that a marker cannot be a mere
--   flag for "something of this kind is here" if such things can be
--   deleted: it must be possible to remove one of them again.
-- * Reuse by dependency ("keep every value that still exists") is
--   not the reuse of `mcmc-lightweight` (by position, drawing anew
--   after the first divergence), and mixes differently: see
--   `test/tppl2/crbd/README.md`, where the port of an aligned `crbd`
--   is correct on a small tree but far slower to reach the posterior
--   on a large one, for reasons not yet known.
-- * A marker that is a record is noticeably slower than one that is
--   an integer (same file).
-- * Imports are not transitive: a file that uses an event must import
--   the file that declares it, also if another import already does.
--
-- The environment:
--
-- * `miking/build` must be built from the same sources as the
--   standard library in use, otherwise compilation fails with
--   unknown intrinsics (`make boot && make bootstrap` in `miking`).

include "sys.mc"
include "optparse-applicative.mc"

include "mexpr/ast.mc"
include "mexpr/ast-builder.mc"
include "mexpr/type-check.mc"
include "mexpr/shallow-patterns.mc"
include "mexpr/deadcode.mc"
include "mexpr/pprint.mc"
include "ocaml/mcore.mc"
include "ocaml/compile.mc"

include "treeppl-to-graph2/compile.mc"
include "treeppl-to-graph2/graph.mc"

type Tppl2Options =
  { input : String
  , output : String
  , data : Option String
  , debugPeval : Bool
  , debugGraph : Bool
  , debugProgram : Bool
  }

let tppl2Options : OptParser Tppl2Options =
  let mk = lam input. lam output. lam data. lam debugPeval. lam debugGraph. lam debugProgram.
    { input = input
    , output = output
    , data = data
    , debugPeval = debugPeval
    , debugGraph = debugGraph
    , debugProgram = debugProgram
    } in
  let input = optPos
    { optPosDefString with arg = "<program>"
    , description = "The TreePPL program to compile."
    } in
  let output = optPos
    { optPosDefString with arg = "<output>"
    , description = "Where to put the compiled executable."
    } in
  let data = optOptional (optArg
    { optArgDefString with long = "data"
    , arg = "<data.json>"
    , description = "The input of the program (the parameters of `infer`). If given, the compiled executable takes no arguments, otherwise it takes the input as its sole argument."
    }) in
  let debugPeval = optFlag
    { optFlagDef with long = "debug-peval"
    , description = "Print the result of partial evaluation for each model."
    } in
  let debugGraph = optFlag
    { optFlagDef with long = "debug-graph"
    , description = "Print the code generated for each model, before control flow is made explicit."
    } in
  let debugProgram = optFlag
    { optFlagDef with long = "debug-program"
    , description = "Print the entire program right before it is type-checked the final time."
    } in
  optApply (optMap5 mk input output data debugPeval debugGraph) debugProgram

lang Tppl2Lang =
  TreePPL2Things + Tppl2Graph + MCoreCompileLang
end

let compileTppl2ToExecutable : Tppl2Options -> () = lam options.
  use Tppl2Lang in
  -- === Loading ===
  let loader = mkLoader typcheckEnvDefault [StripUtestHook ()] in
  let loader = enableEqGeneration loader in
  let loader = enableDesugar loader in
  let loader = enableJsonSerialization loader in
  let loader = enableDPrintViaPprint loader in
  let loader = addHook loader (TreePPL2Hook {data = options.data}) in
  let loader = addHook loader (LowerUncurryHook ()) in
  match includeFileExn "." "stdlib::mexpr/compute-graph/runtime.mc" loader with (rt, loader) in
  let loader = (includeFileExn "." options.input loader).1 in
  let ast = buildFullAst loader in

  -- === The graph transformation ===
  let names : CGCNames =
    { tyConUpdate = _getTyConExn "Update" rt
    , conUpdate = _getConExn "Update" rt
    , conKeep = _getConExn "Keep" rt
    , tyConGraphEvent = _getTyConExn "GraphEvent" (_getLangEnvExn "GraphRuntime" rt)
    , tyConGraphStructure = _getTyConExn "GraphStructure" rt
    , tyConGraphStep = _getTyConExn "GraphStep" rt
    , conCreateEvent = _getConExn "GraphCreateEvent" rt
    , conUpdateEvent = _getConExn "GraphUpdateEvent" rt
    , conDeleteEvent = _getConExn "GraphDeleteEvent" rt
    , conDone = _getConExn "GraphDone" rt
    , varWrapGraphStep = nameSym "wrapGraphStep"
    , tyConBackAndForth = _getTyConExn "BackAndForth" rt
    , conBAF = _getConExn "BAF" rt
    , varCallBAF = _getVarExn "callBAF" rt
    , varGraphStructure = nameSym "gs"
    } in
  let ast = tpplGraphTransform
    {names = names, debugPeval = options.debugPeval, debugGraph = options.debugGraph}
    ast in
  let ast = deadcodeElimination ast in
  tpplCheckNoEvents () ast;

  -- === Compiling the result ===
  (if options.debugProgram then
    printLn "=== The program after the graph transformation ===";
    printLn (expr2str ast)
   else ());
  let ast = tpplScrubTyVars (setEmpty nameCmp) ast in
  let ast = typeCheck ast in
  let ast = lowerAll ast in
  let ocamlCompile : [String] -> [String] -> String -> String = lam libs. lam clibs. lam prog.
    let opts =
      { defaultCompileOptions
      with libraries = libs
      , cLibraries = clibs
      } in
    let res = ocamlCompileWithConfig opts prog in
    sysMoveFile res.binaryPath options.output;
    sysChmodWriteAccessFile options.output;
    res.cleanup ();
    options.output in
  compileMCore ast (mkEmptyHooks ocamlCompile);
  ()

mexpr

let options = optParseWithHelp
  { optParserHelpDef "tpplc2" with description = "Compile a TreePPL program whose models are turned into recomputable graphs."
  }
  tppl2Options (tail argv) in
compileTppl2ToExecutable options
