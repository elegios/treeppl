-- The graph pass of `tpplc2`: prepares a whole program for partial
-- evaluation, then replaces each model (see `CTpplModel` in
-- `./consts.mc`) by a graph, via `mexpr/compute-graph/peval.mc` and
-- `mexpr/compute-graph/compile.mc`.

include "./consts.mc"

include "mexpr/ast.mc"
include "mexpr/ast-builder.mc"
include "mexpr/type-check.mc"
include "mexpr/free-vars.mc"
include "mexpr/lamlift.mc"
include "mexpr/extract.mc"
include "mexpr/shallow-patterns.mc"
include "mexpr/instantiated-vars.mc"
include "mexpr/deadcode.mc"
include "mexpr/pprint.mc"
include "mexpr/cmp.mc"
include "mexpr/compute-graph/peval.mc"
include "mexpr/compute-graph/compile.mc"

include "map.mc"
include "set.mc"
include "seq.mc"
include "name.mc"
include "lazy.mc"
include "thunk.mc"
include "list.mc"

-- The constants of `./consts.mc` during partial evaluation
lang Tppl2GraphPEval = Tppl2GraphConsts + PEvalGraphConst + GraphEventInstruction
  sem mkDeltaF +=
  | CTpplEvent x -> VConstF (lam env. lam st. lam ty. lam args.
    match args with [event] then
      let localStateTy =
        match unwrapType (pegValTy event) with TyApp {lhs = lhs} then
          match unwrapType lhs with TyApp {rhs = stateTy} then stateTy else tyunknown_
        else tyunknown_ in
      pegEmit ty st (IEvent
        { localStateTy = localStateTy
        , returnTy = ty
        , event = event
        , hasUpdate = x.hasUpdate
        , hasDelete = x.hasDelete
        })
    else error "Compiler error: wrong number of arguments to an event constant")
  | CTpplModel x ->
    errorSingle [x.info] "A model cannot be created inside another model."

  sem applyF env st ty += | (VRef _, _) ->
    error "A model calls a function that is only known at run-time, which is not supported. All functions called in a model must be known at compile-time; e.g., a function may not be picked by a function that returns one of several functions depending on a value drawn in the model, or be part of the input of the model."
end

lang Tppl2Graph =
  Tppl2GraphPEval +

  MExprAst + MExprTypeCheck + MExprLowerNestedPatterns + MExprPatAnalysis +
  MExprLambdaLiftAllowSpineCapture + MExprExtract + MExprFreeVars +
  MExprFindInstantiatedVars + MExprPrettyPrint + MExprDeadcodeElimination +

  PEvalGraphDecl + PEvalGraphLam + PEvalGraphLet + PEvalGraphRecLets +
  PEvalGraphType + PEvalGraphVar + PEvalGraphInstantiatedVar + PEvalGraphApp +
  PEvalGraphConst +
  PEvalGraphExt +
  PEvalGraphMatch + PEvalGraphInt + PEvalGraphIntPat +
  PEvalGraphChar + PEvalGraphCharPat + PEvalGraphFloat + PEvalGraphBool +
  PEvalGraphBoolPat + PEvalGraphData + PEvalGraphDataPat +
  PEvalGraphRecord + PEvalGraphRecordPat + PEvalGraphSeq + PEvalGraphArith +
  PEvalGraphIO + PEvalGraphSymb + PEvalGraphShiftInt + PEvalGraphBitwiseInt + PEvalGraphArithFloat +
  PEvalGraphFloatIntConversion + PEvalGraphIntCharConversion +
  PEvalGraphFloatStringConversion + PEvalGraphCmpInt + PEvalGraphCmpFloat +
  PEvalGraphCmpChar + PEvalGraphCmpSymb + PEvalGraphSeqOp +
  PEvalGraphSeqHigherOrderOp +
  PEvalGraphFileOp + PEvalGraphSys + PEvalGraphTime +
  PEvalGraphRandomNumberGenerator + PEvalGraphConTag + PEvalGraphOpaque +
  PEvalGraphUnsafeCoerce +

  ComputeGraphCompileIConstCall + ComputeGraphCompileIEvent + ComputeGraphCompileIExtCall +
  ComputeGraphCompileIBlockCall + ComputeGraphCompileIMatch + ComputeGraphCompileIOpaque

  type Tppl2GraphOptions =
    { names : CGCNames
    -- Print the result of partial evaluation for each model
    , debugPeval : Bool
    -- Print the code generated for each model, as a deep embedding
    -- (see `ssaDeepEmbedding`)
    , debugGraph : Bool
    }

  -- === Preparing a program for partial evaluation ===

  -- `peval.mc` requires the target of each `match` to be a variable
  sem tpplNameMatchTargets : Expr -> Expr
  sem tpplNameMatchTargets =
  | TmMatch x ->
    let x =
      { x with target = tpplNameMatchTargets x.target
      , thn = tpplNameMatchTargets x.thn
      , els = tpplNameMatchTargets x.els
      } in
    match x.target with TmVar _ then TmMatch x else
    let n = nameSym "target" in
    let ty = tyTm x.target in
    TmDecl
    { decl = DeclLet
      {ident = n, tyAnnot = tyunknown_, tyBody = ty, body = x.target, info = infoTm x.target}
    , inexpr = TmMatch {x with target = withInfo (infoTm x.target) (withType ty (nvar_ n))}
    , ty = x.ty
    , info = x.info
    }
  | tm -> smap_Expr_Expr tpplNameMatchTargets tm

  -- `peval.mc` has no case for `never`, which pattern lowering
  -- introduces, thus we make it a call to `error` instead
  sem tpplRemoveNever : Expr -> Expr
  sem tpplRemoveNever =
  | TmNever x ->
    let msg = withType tystr_ (str_ (join [info2str x.info, ": reached a point that should be unreachable\n"])) in
    let err = withType (tyarrow_ tystr_ x.ty) (uconst_ (CError ())) in
    withInfo x.info (withType x.ty (app_ err msg))
  | tm -> smap_Expr_Expr tpplRemoveNever tm

  -- `peval.mc` doesn't support sequence patterns, thus the shallow
  -- ones left by pattern lowering become explicit checks of the
  -- length. Assumes that match targets are variables.
  sem tpplLowerSeqPats : Expr -> Expr
  sem tpplLowerSeqPats =
  | TmMatch (x & {target = target & TmVar _, pat = PatSeqTot p}) ->
    let thn = tpplLowerSeqPats x.thn in
    let els = tpplLowerSeqPats x.els in
    let elemTy = tpplSeqElemTy target in
    let binds = mapi (lam i. lam pat. (pat, tpplApp2 elemTy (CGet ()) target (tpplInt i))) p.pats in
    tpplSeqCheck x.info x.ty target
      (lam len. tpplApp2 tybool_ (CEqi ()) len (tpplInt (length p.pats)))
      (lam. binds) thn els
  | TmMatch (x & {target = target & TmVar _, pat = PatSeqEdge p}) ->
    let thn = tpplLowerSeqPats x.thn in
    let els = tpplLowerSeqPats x.els in
    let elemTy = tpplSeqElemTy target in
    let pre = length p.prefix in
    let post = length p.postfix in
    let binds = lam len. join
      [ mapi (lam i. lam pat. (pat, tpplApp2 elemTy (CGet ()) target (tpplInt i))) p.prefix
      , mapi
        (lam i. lam pat.
          (pat, tpplApp2 elemTy (CGet ()) target (tpplApp2 tyint_ (CSubi ()) len (tpplInt (subi post i)))))
        p.postfix
      , match p.middle with PName n then
          let ty = tyTm target in
          let mid = withType ty (appf3_
            (withType (tyarrows_ [ty, tyint_, tyint_, ty]) (uconst_ (CSubsequence ())))
            target (tpplInt pre)
            (tpplApp2 tyint_ (CSubi ()) len (tpplInt (addi pre post)))) in
          -- NOTE: `appf3_` leaves the partial applications untyped,
          -- only the type of the full application matters
          [(withTypePat ty (npvar_ n), mid)]
        else []
      ] in
    tpplSeqCheck x.info x.ty target
      (lam len. tpplApp2 tybool_ (CGeqi ()) len (tpplInt (addi pre post)))
      binds thn els
  | tm -> smap_Expr_Expr tpplLowerSeqPats tm

  sem tpplSeqElemTy : Expr -> Type
  sem tpplSeqElemTy = | target ->
    match unwrapType (tyTm target) with TySeq s then s.ty
    else errorSingle [infoTm target] "Compiler error: a sequence pattern on a value that isn't known to be a sequence"

  sem tpplInt : Int -> Expr
  sem tpplInt = | i -> withType tyint_ (int_ i)

  -- A fully typed application of a binary constant
  sem tpplApp2 : Type -> Const -> Expr -> Expr -> Expr
  sem tpplApp2 ty c a = | b ->
    let cTy = tyarrows_ [tyTm a, tyTm b, ty] in
    withType ty (app_ (withType (tyarrow_ (tyTm b) ty) (app_ (withType cTy (uconst_ c)) a)) b)

  sem tpplLet : Name -> Expr -> Expr -> Expr
  sem tpplLet n body = | inexpr -> TmDecl
    { decl = DeclLet
      {ident = n, tyAnnot = tyunknown_, tyBody = tyTm body, body = body, info = infoTm body}
    , inexpr = inexpr
    , ty = tyTm inexpr
    , info = infoTm inexpr
    }

  sem tpplSeqCheck : Info -> Type -> Expr -> (Expr -> Expr) -> (Expr -> [(Pat, Expr)]) -> Expr -> Expr -> Expr
  sem tpplSeqCheck info ty target mkCond mkBinds thn = | els ->
    let lenN = nameSym "len" in
    let len = withType tyint_ (nvar_ lenN) in
    let condN = nameSym "lengthOk" in
    let bindOne = lam b. lam inexpr.
      switch b
      case (PatNamed {ident = PName n}, e) then tpplLet n e inexpr
      case (PatNamed {ident = PWildcard _}, _) then inexpr
      case (pat, _) then errorSingle [infoPat pat] "Compiler error: a sequence pattern that isn't shallow"
      end in
    let lengthTy = tyarrow_ (tyTm target) tyint_ in
    tpplLet lenN (withType tyint_ (app_ (withType lengthTy (uconst_ (CLength ()))) target))
      (tpplLet condN (mkCond len)
        (TmMatch
          { target = withType tybool_ (nvar_ condN)
          , pat = withTypePat tybool_ ptrue_
          , thn = foldr bindOne thn (mkBinds len)
          , els = els
          , ty = ty
          , info = info
          }))

  -- `peval.mc` requires every binder to be symbolized, but generated
  -- code sometimes binds a name that is never read without giving it
  -- a symbol (e.g., `let _ = e in ...`)
  sem tpplSymbolizeBinders : Expr -> Expr
  sem tpplSymbolizeBinders =
  | TmDecl (x & {decl = DeclLet d}) ->
    let d = if nameHasSym d.ident then d else {d with ident = nameSetNewSym d.ident} in
    smap_Expr_Expr tpplSymbolizeBinders (TmDecl {x with decl = DeclLet d})
  | TmLam x ->
    let x = if nameHasSym x.ident then x else {x with ident = nameSetNewSym x.ident} in
    smap_Expr_Expr tpplSymbolizeBinders (TmLam x)
  | tm -> smap_Expr_Expr tpplSymbolizeBinders tm

  -- Everything that must hold of a (type-checked) program before its
  -- models can be partially evaluated, except for lambda lifting
  sem tpplPrepare : Expr -> Expr
  sem tpplPrepare = | ast ->
    let ast = forceLazyExpr (lowerAll ast) in
    let ast = tpplNameMatchTargets ast in
    let ast = tpplRemoveNever ast in
    let ast = tpplLowerSeqPats ast in
    let ast = tpplSymbolizeBinders ast in
    ast

  -- === Finding models ===

  sem tpplDeclNames : Decl -> [Name]
  sem tpplDeclNames =
  | DeclLet x -> [x.ident]
  | DeclRecLets x -> map (lam b. b.ident) x.bindings
  | DeclExt x -> [x.ident]
  | DeclType x -> [x.ident]
  | DeclConDef x -> [x.ident]
  | _ -> []

  -- The type of the first occurrence of each of `names`
  sem tpplVarTypes : Set Name -> Map Name Type -> Expr -> Map Name Type
  sem tpplVarTypes names acc =
  | TmVar x ->
    if and (setMem x.ident names) (not (mapMem x.ident acc))
    then mapInsert x.ident x.ty acc
    else acc
  | tm -> sfold_Expr_Expr (tpplVarTypes names) acc tm

  sem tpplSubstVars : Map Name Name -> Expr -> Expr
  sem tpplSubstVars subst =
  | TmVar x ->
    match mapLookup x.ident subst with Some n then TmVar {x with ident = n} else TmVar x
  | tm -> smap_Expr_Expr (tpplSubstVars subst) tm

  type Tppl2ModelConst =
    { name : String, info : Info, inline : Bool
    , eventFlags : Map Name Tppl2EventFlags
    , tyConGraphStructure : Name, tyConGraphStep : Name
    }

  -- A model whose root has been moved to the top-level, as a
  -- function of its inputs
  type Tppl2Model =
    { const : Tppl2ModelConst
    , rootTy : Type
    , inputs : [(Name, Type)]
    }

  type Tppl2HoistEnv =
    { globals : Set Name
    -- Local variables known to be the same as a global one
    , aliases : Map Name Name
    -- The roots found in the current top-level declaration
    , roots : Ref [Decl]
    , models : Ref (Map Name Tppl2Model)
    }

  -- Moves the root of each model in an expression to the top-level;
  -- `tpplModel root structure` becomes `tpplModel (f i1 i2 ...)
  -- structure`, where `f` is a new top-level function, and `i1`,
  -- `i2`, etc. are the inputs of the graph: the variables used by
  -- the root that aren't known to be global.
  sem tpplHoistRoots : Tppl2HoistEnv -> Expr -> Expr
  sem tpplHoistRoots env =
  | TmApp (outer & {lhs = TmApp (inner & {lhs = TmConst {val = CTpplModel c}})}) ->
    let root = tpplSubstVars env.aliases inner.rhs in
    let inputs = setFilter (lam n. not (setMem n env.globals)) (freeVars root) in
    let inputs = mapBindings (tpplVarTypes inputs (mapEmpty nameCmp) root) in
    iter
      (lam i.
        match unwrapType i.1 with TyArrow _ then
          errorSingle [c.info] (join
            [ "The model '", c.name, "' refers to the local variable '", nameGetStr i.0
            , "', which is a function. A model can only refer to functions if they're defined at the top-level."
            ])
        else ())
      inputs;
    let rootName = nameSym c.name in
    let rootBody = foldr
      (lam i. lam body. withType (tyarrow_ i.1 (tyTm body)) (nlam_ i.0 i.1 body))
      root inputs in
    let rootTy = tyTm rootBody in
    let rootDecl = DeclLet
      { ident = rootName, tyAnnot = tyunknown_, tyBody = rootTy
      , body = rootBody, info = c.info
      } in
    modref env.roots (snoc (deref env.roots) rootDecl);
    modref env.models
      (mapInsert rootName {const = c, rootTy = rootTy, inputs = inputs} (deref env.models));
    let rootApp = foldl
      (lam f. lam i.
        match unwrapType (tyTm f) with TyArrow t
        then withType t.to (app_ f (withType i.1 (nvar_ i.0)))
        else app_ f (withType i.1 (nvar_ i.0)))
      (withType rootTy (nvar_ rootName))
      inputs in
    TmApp {outer with lhs = TmApp {inner with rhs = rootApp}, rhs = tpplHoistRoots env outer.rhs}
  | TmDecl (x & {decl = DeclLet (d & {body = TmVar v})}) ->
    let target = optionGetOr v.ident (mapLookup v.ident env.aliases) in
    let env =
      if setMem target env.globals
      then {env with aliases = mapInsert d.ident target env.aliases}
      else env in
    TmDecl {x with inexpr = tpplHoistRoots env x.inexpr}
  | tm -> smap_Expr_Expr (tpplHoistRoots env) tm

  sem tpplHoistRootsTop : Expr -> (Map Name Tppl2Model, Expr)
  sem tpplHoistRootsTop = | ast ->
    let roots = ref [] in
    let models = ref (mapEmpty nameCmp) in
    let wrap = lam inexpr. foldr
      (lam decl. lam inexpr. TmDecl {decl = decl, inexpr = inexpr, ty = tyTm inexpr, info = NoInfo ()})
      inexpr (deref roots) in
    recursive let work = lam globals. lam tm.
      let env = {globals = globals, aliases = mapEmpty nameCmp, roots = roots, models = models} in
      modref roots [];
      match tm with TmDecl x then
        let decl = smap_Decl_Expr (tpplHoistRoots env) x.decl in
        let wrap = wrap in
        let hoisted = deref roots in
        let globals = foldl (lam acc. lam n. setInsert n acc) globals (tpplDeclNames x.decl) in
        let inexpr = work globals x.inexpr in
        foldr
          (lam decl. lam inexpr. TmDecl {decl = decl, inexpr = inexpr, ty = tyTm inexpr, info = NoInfo ()})
          (TmDecl {x with decl = decl, inexpr = inexpr})
          hoisted
      else
        let tm = tpplHoistRoots env tm in
        wrap tm in
    let ast = work (setEmpty nameCmp) ast in
    (deref models, ast)

  -- === Splitting a program ===

  -- Only code that is part of a model is lambda lifted, the rest of
  -- the program is left as is. To that end we split the program in
  -- two: the declarations the models depend on, and the rest. The
  -- former cannot depend on the latter, thus they can be put first
  -- in the final program.

  sem tpplDeclsOf : Expr -> [Decl]
  sem tpplDeclsOf =
  | TmDecl x -> cons x.decl (tpplDeclsOf x.inexpr)
  | _ -> []

  sem tpplRemoveDecls : Set Name -> Expr -> Expr
  sem tpplRemoveDecls names =
  | TmDecl (x & {decl = DeclRecLets d}) ->
    let inexpr = tpplRemoveDecls names x.inexpr in
    match filter (lam b. not (setMem b.ident names)) d.bindings with bindings & ([_] ++ _)
    then TmDecl {x with decl = DeclRecLets {d with bindings = bindings}, inexpr = inexpr}
    else inexpr
  | TmDecl x ->
    let inexpr = tpplRemoveDecls names x.inexpr in
    match tpplDeclNames x.decl with [n] then
      if setMem n names then inexpr else TmDecl {x with inexpr = inexpr}
    else TmDecl {x with inexpr = inexpr}
  | tm -> tm

  sem tpplAppendProgram : Expr -> Expr -> Expr
  sem tpplAppendProgram rest =
  | TmDecl x -> TmDecl {x with inexpr = tpplAppendProgram rest x.inexpr}
  | _ -> rest

  -- === Compiling a model ===

  sem tpplSetEventFlags : Map Name Tppl2EventFlags -> Expr -> Expr
  sem tpplSetEventFlags flags =
  | TmApp (x & {lhs = TmConst (c & {val = CTpplEvent e}), rhs = TmConApp {ident = ident}}) ->
    match mapLookup ident flags with Some f then
      let e =
        { e with hasUpdate = optionGetOr e.hasUpdate f.hasUpdate
        , hasDelete = optionGetOr e.hasDelete f.hasDelete
        } in
      TmApp {x with lhs = TmConst {c with val = CTpplEvent e}}
    else TmApp x
  | tm -> smap_Expr_Expr (tpplSetEventFlags flags) tm

  -- Compiles one model, given a lambda lifted program containing its
  -- root, to a function of a `GraphStructure` and then the inputs of
  -- the model.
  sem tpplCompileModel : Tppl2GraphOptions -> Expr -> Name -> Tppl2Model -> Expr
  sem tpplCompileModel options program rootName = | model ->
    let c = model.const in
    let inputs = model.inputs in
    let rootVar = withType model.rootTy (nvar_ rootName) in
    let ast = (extractAstExpr (setOfSeq nameCmp [rootName]) rootVar program).1 in
    let ast = tpplSetEventFlags c.eventFlags ast in
    let ast = findInstantiatedVars (mapEmpty nameCmp) ast in

    -- Partial evaluation
    let finalBlocks = mkThunk (lazy (lam. "finalBlocks")) in
    let pegEnv : PEGEnv =
      { values = listEmpty
      , tyValues = mapEmpty nameCmp
      , finalBlocks = finalBlocks
      , inline = if c.inline then lam. true else lam. false
      } in
    let paramCount = length inputs in
    let pegSt : PEGState =
      { computedBlocks = mapEmpty cmpPEGBlockKey
      , requestedBlocks = mapEmpty cmpPEGBlockKey
      , instructions = []
      , nextVRef = paramCount
      , callStack = []
      } in
    match mkTopEvalF ast pegEnv pegSt with (pegSt, rootVal) in
    match
      if null inputs then (pegSt, rootVal) else
      -- The root is a function of the inputs, whose body belongs at
      -- the top of the graph
      match rootVal with VLam l then
        l.body pegSt l.instantiated (mapi (lam i. lam input. VRef {ty = input.1, ref = i}) inputs)
      else errorSingle [c.info] "Compiler error: the root of a model with inputs is not a function"
    with (pegSt, retVal) in
    let pegSt = forceAllBlocks pegSt in
    finalBlocks.write
      (mapFromSeq nameCmp
        (map (lam b. (b.name, b)) (mapValues pegSt.computedBlocks)));

    (if options.debugPeval then
      printLn (join ["=== Partial evaluation of the model '", c.name, "' (", info2str c.info, ") ==="]);
      iteri
        (lam i. lam input. printLn (join ["  input ", vrefToString i, " = ", nameGetStr input.0, " : ", type2str input.1]))
        inputs;
      mapFoldWithKey (lam. lam. lam b. print (pegBlockToString b)) () pegSt.computedBlocks;
      printLn "  top:";
      print (pegInstrsToString "    " paramCount pegSt.instructions);
      printLn (concat "    value " (pegValToString retVal))
     else ());

    let compile = lam deep. compileGraph
      { names = options.names
      , bitSetWidth = 63
      , deepEmbedding = deep
      , paramCount = paramCount
      } pegSt retVal in
    (if options.debugGraph then
      printLn (join ["=== Generated code for the model '", c.name, "' (", info2str c.info, ") ==="]);
      printLn (expr2str (compile true))
     else ());
    tpplRemoveResidualIdentity (compile false)

  -- `compile.mc` uses `CResidualIdentity` to give a name to a value
  -- that is known at compile-time (e.g., when a model returns a
  -- constant), but that constant can't be compiled further
  sem tpplRemoveResidualIdentity : Expr -> Expr
  sem tpplRemoveResidualIdentity =
  | TmApp {lhs = TmConst {val = CResidualIdentity _}, rhs = arg} ->
    tpplRemoveResidualIdentity arg
  | tm -> smap_Expr_Expr tpplRemoveResidualIdentity tm

  -- Replaces each `tpplModel (f i1 i2 ...) structure` by `graph
  -- structure i1 i2 ...`, where `graph` is the compiled model of `f`
  sem tpplInsertGraphs : Map Name Expr -> Expr -> Expr
  sem tpplInsertGraphs graphs =
  | TmApp (outer & {lhs = TmApp {lhs = TmConst {val = CTpplModel c}, rhs = rootApp}}) ->
    recursive let unApp = lam args. lam tm.
      match tm with TmApp x then unApp (cons x.rhs args) x.lhs else (tm, args) in
    match unApp [] rootApp with (TmVar v, args) then
      match mapLookup v.ident graphs with Some graph then
        withInfo c.info (appSeq_ graph (cons (tpplInsertGraphs graphs outer.rhs) args))
      else errorSingle [c.info] "Compiler error: no graph for a model"
    else errorSingle [c.info] "Compiler error: a model without a hoisted root"
  | tm -> smap_Expr_Expr (tpplInsertGraphs graphs) tm

  -- === The graph transformation ===

  -- Given a type-checked program, replaces each model with its
  -- graph. The result is not type-checked.
  sem tpplGraphTransform : Tppl2GraphOptions -> Expr -> Expr
  sem tpplGraphTransform options = | ast ->
    let ast = tpplPrepare ast in
    match tpplHoistRootsTop ast with (models, ast) in
    if mapIsEmpty models then ast else
    let modelPart = (extractAstExpr (setOfSeq nameCmp (mapKeys models)) unit_ ast).1 in
    let modelNames = setOfSeq nameCmp (join (map tpplDeclNames (tpplDeclsOf modelPart))) in
    let rest = tpplRemoveDecls modelNames ast in
    let modelPart = (liftLambdasWithSolutionsAllowSpineCapture modelPart).1 in
    let graphs = mapMapWithKey (tpplCompileModel options modelPart) models in
    let rest = tpplInsertGraphs graphs rest in
    -- The roots have served their purpose, and mustn't be run
    let modelPart = tpplRemoveDecls (setOfSeq nameCmp (mapKeys models)) modelPart in
    tpplAppendProgram rest modelPart

  -- === Making the result type-checkable ===

  -- Lambda lifting and graph compilation both produce type
  -- annotations that mention type variables outside their scope
  -- (e.g., a lifted function capturing something whose type mentions
  -- a type parameter of the function it was lifted from, or an
  -- existential type from a pattern). Those become wildcards, to be
  -- inferred instead.
  sem tpplScrubType : Set Name -> Type -> Type
  sem tpplScrubType bound =
  | TyVar x -> if setMem x.ident bound then TyVar x else TyUnknown {info = x.info}
  | TyAll x -> TyAll {x with ty = tpplScrubType (setInsert x.ident bound) x.ty}
  | ty -> smap_Type_Type (tpplScrubType bound) ty

  sem tpplBindTyAlls : Set Name -> Type -> Set Name
  sem tpplBindTyAlls bound =
  | TyAll x -> tpplBindTyAlls (setInsert x.ident bound) x.ty
  | _ -> bound

  sem tpplScrubTyVars : Set Name -> Expr -> Expr
  sem tpplScrubTyVars bound =
  | TmLam x -> TmLam
    { x with tyAnnot = tpplScrubType bound x.tyAnnot
    , body = tpplScrubTyVars bound x.body
    }
  | TmDecl (x & {decl = DeclLet d}) ->
    let d =
      { d with tyAnnot = tpplScrubType bound d.tyAnnot
      , body = tpplScrubTyVars (tpplBindTyAlls bound d.tyAnnot) d.body
      } in
    TmDecl {x with decl = DeclLet d, inexpr = tpplScrubTyVars bound x.inexpr}
  | TmDecl (x & {decl = DeclRecLets d}) ->
    let f = lam b.
      { b with tyAnnot = tpplScrubType bound b.tyAnnot
      , body = tpplScrubTyVars (tpplBindTyAlls bound b.tyAnnot) b.body
      } in
    TmDecl {x with decl = DeclRecLets {d with bindings = map f d.bindings}, inexpr = tpplScrubTyVars bound x.inexpr}
  | tm -> smap_Expr_Expr (tpplScrubTyVars bound) tm

  -- === Checking the result ===

  -- Events can only be answered when they are part of a graph
  sem tpplCheckNoEvents : () -> Expr -> ()
  sem tpplCheckNoEvents acc =
  | TmConst {val = CTpplEvent _, info = info} ->
    errorSingle [info] "This event can be reached from code that is not part of a model. Events may only happen in code called (directly or indirectly) by the root of a model, and not in a function that leaves the model as a value."
  | tm -> sfold_Expr_Expr tpplCheckNoEvents acc tm
end
