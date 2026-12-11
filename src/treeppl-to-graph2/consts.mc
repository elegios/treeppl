-- Constants standing in for the graph-related constructs of TreePPL
-- until they are replaced by `./graph.mc`.

include "mexpr/ast.mc"
include "mexpr/ast-builder.mc"
include "mexpr/const-types.mc"
include "mexpr/const-arity.mc"
include "mexpr/side-effect.mc"
include "mexpr/pprint.mc"
include "name.mc"

lang Tppl2GraphConsts =
  ConstAst + AppTypeAst + ConTypeAst + ConstSideEffectBase + ConstArity +
  ConstPrettyPrint + TyConst

  -- Overrides for the events of a particular model, keyed by the
  -- constructor of the event
  type Tppl2EventFlags = {hasUpdate : Option Bool, hasDelete : Option Bool}

  syn Const +=
  -- `event e : r` emits the event `e : GraphEvent s r`. Only
  -- meaningful in code reached from a model.
  | CTpplEvent
    { hasUpdate : Bool
    , hasDelete : Bool
    , tyConGraphEvent : Name
    }
  -- `model root gs` is the graph computing `root`. Note that `root`
  -- is never evaluated as written, it is compiled to a graph instead.
  | CTpplModel
    { name : String
    , info : Info
    , inline : Bool
    , eventFlags : Map Name Tppl2EventFlags
    , tyConGraphStructure : Name
    , tyConGraphStep : Name
    }

  sem tyConstBase d +=
  | CTpplEvent x ->
    tyall_ "s" (tyall_ "r"
      (tyarrow_
        (tyapp_ (tyapp_ (ntycon_ x.tyConGraphEvent) (tyvar_ "s")) (tyvar_ "r"))
        (tyvar_ "r")))
  | CTpplModel x ->
    tyall_ "m" (tyall_ "u" (tyall_ "o"
      (tyarrows_
        [ tyvar_ "o"
        -- NOTE: `GraphStructure m u` written out, since it is an
        -- alias, and aliases aren't resolved in the types of
        -- constants
        , let m = tyvar_ "m" in
          let u = tyvar_ "u" in
          tyrecord_
            [ ("addM", tyarrows_ [m, m, m])
            , ("zeroM", m)
            , ("addU", tyarrows_ [u, u, u])
            , ("zeroU", u)
            , ("swapM", tyarrows_ [m, m, u])
            , ("updateMU", tyarrows_ [m, u, m])
            ]
        , tyapp_ (tyapp_ (tyapp_ (ntycon_ x.tyConGraphStep) (tyvar_ "m")) (tyvar_ "u")) (tyvar_ "o")
        ])))

  sem getConstStringCode indent +=
  | CTpplEvent _ -> "tpplEvent"
  | CTpplModel x -> concat "tpplModel_" x.name

  sem constHasSideEffect +=
  | CTpplEvent _ -> true
  | CTpplModel _ -> true

  sem constArity +=
  | CTpplEvent _ -> 1
  | CTpplModel _ -> 2
end
