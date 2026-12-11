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
