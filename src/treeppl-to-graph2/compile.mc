-- The frontend of `tpplc2`: translates a `.tppl` file (in the
-- language of `../treeppl2.syn`) to MExpr, added to a `Loader`. Graph
-- related constructs become the constants in `./consts.mc`, which
-- `./graph.mc` later replaces.

include "../treeppl2-ast.mc"
include "./ast-additions.mc"
include "./consts.mc"

include "mexpr/ast.mc"
include "mexpr/ast-builder.mc"
include "mexpr/boot-parser.mc"
include "mexpr/type-check.mc"
include "mexpr/type.mc"
include "mexpr/generate-json-serializers.mc"
include "mexpr/generate-pprint.mc"
include "mexpr/generate-utest.mc"
include "mexpr/generate-eq.mc"
include "mexpr/desugar.mc"
include "mexpr/op-overload.mc"
include "mexpr/utils.mc"
include "mexpr/uncurried.mc"
include "mexpr/ssa-block.mc"
include "mlang/loader.mc"

include "sys.mc"
include "json.mc"
include "set.mc"
include "map.mc"
include "seq.mc"
include "string.mc"
include "option.mc"
include "either.mc"


lang TreePPL2Compile
  = TreePPL2Ast + MExprAst + RecLetsDeclAst + MExprSym
  + GenerateJsonSerializers
  + SSABlockLang
  + MCoreLoader + JsonSerializationLoader + IncludeLoader
  + ProjMatchAst + TreePPLOperators
  + TyVarOrConAst
  + UncurriedAst
  + Tppl2GraphConsts
  + ResolveType + VarTypeSubstitute + AppTypeUtils

  -- Names from the libraries the generated code refers to
  type TpplGraphNames =
    { tyConGraphEvent : Name
    , tyConGraphStructure : Name
    , tyConGraphStep : Name
    , conCreateEvent : Name
    , conUpdateEvent : Name
    , conDeleteEvent : Name
    , conDone : Name
    , conUpdate : Name
    , conKeep : Name
    , tyConWithTyEq : Name
    , withTyEq : Name
    , tyEqUnpackEq : Name
    , tyEqUnpackVal : Name
    , tyEqL : Name
    , tyEqR : Name
    , tyEqFlip : Name
    , coerce : Name
    }

  -- a type with useful information passed down from compile
  type TpplCompileContext =
    { names : TpplGraphNames
    -- Everything in scope in the file being compiled (updated as
    -- declarations are added)
    , fileEnv : SymEnv
    , functionDepth : Int
    -- How to exit the closest enclosing loop, if there is one
    , breakLabel : Option SSABlock
    -- Whether we're directly in the `infer` block, i.e., where a
    -- `model` statement is allowed
    , modelOk : Bool
    }

  type TpplNameScope = Map Name {name : Name, depth : Int, info : Info}

  sem isemi_: Expr -> Expr -> Expr
  sem isemi_ l =
  | r ->
    let infoL = infoTm l in
    let infoR = infoTm r in
    let mergedInfo = mergeInfo infoL infoR in
    withInfo mergedInfo (semi_ l r)

  sem compileTpplTypeDecl : DeclTppl -> [Decl]
  sem compileTpplTypeDecl =
  | TypeDeclTppl (x & {constructor = Some c, alias = None _}) ->
    [ DeclType
      { ident = c.name.v
      , params = map (lam x. x.v) c.params
      , tyIdent = tyvariant_ []
      , info = x.info
      }
    ]
  | TypeDeclTppl (x & {alias = Some a, constructor = None _}) ->
    [ DeclType
      { ident = a.name.v
      , params = map (lam x. x.v) a.params
      , tyIdent = compileTypeTppl a.ty
      , info = x.info
      }
    ]
  | _ -> []

  sem compileTpplConDecl : DeclTppl -> [Decl]
  sem compileTpplConDecl =
  | TypeDeclTppl (x & {constructor = Some c}) ->
    let params = map (lam x. x.v) c.params in
    let f = lam constr.
      match constr with TypeCon constr in DeclConDef
      { ident = constr.name.v
      , tyIdent =
        let f = lam field. (field.name.v, compileTypeTppl field.ty) in
        let lhs = tyrecord_ (map f constr.fields) in
        let rhs = tyapps_ (ntycon_ c.name.v) (map ntyvar_ params) in
        foldr ntyall_ (tyarrow_ lhs rhs) params
      , info = constr.name.i
      } in
    map f c.cons
  | _ -> []

  -- The name of the constructor of an event
  sem tpplEventConStr : String -> String
  sem tpplEventConStr = | name -> concat "Event_" name

  -- Looks up the (symbolized) constructor of an event
  sem tpplEventCon : TpplCompileContext -> {i : Info, v : Name} -> Name
  sem tpplEventCon context = | event ->
    let str = tpplEventConStr (nameGetStr event.v) in
    match mapLookup str context.fileEnv.currentEnv.conEnv with Some n then n
    else errorSingle [event.i] (join ["Unknown event '", nameGetStr event.v, "'."])

  -- An event becomes a constructor of `GraphEvent` (whose argument
  -- hides the types of the arguments and connects the local state and
  -- return types to those declared, GADT-style), and a function that
  -- emits the event.
  sem compileTpplEvent : TpplCompileContext -> DeclTppl -> [Decl]
  sem compileTpplEvent context =
  | EventDeclTppl x ->
    let names = context.names in
    let ls = nameNoSym "$localState" in
    let ret = nameNoSym "$return" in
    let tyParams = map (lam p. p.v) x.tyParams in
    let stateTy = optionMapOr tyunit_ compileTypeTppl x.stateTy in
    let retTy = optionMapOr tyunit_ compileTypeTppl x.returnTy in
    let argTys = map (lam a. compileTypeTppl a.ty) x.args in
    let conName = nameNoSym (tpplEventConStr (nameGetStr x.name.v)) in
    let conTy =
      let lhs = tyapps_ (ntycon_ names.tyConWithTyEq)
        [ tytuple_ [ntyvar_ ls, ntyvar_ ret]
        , tytuple_ [stateTy, retTy]
        , tytuple_ argTys
        ] in
      let rhs = tyapps_ (ntycon_ names.tyConGraphEvent) [ntyvar_ ls, ntyvar_ ret] in
      foldr ntyall_ (tyarrow_ lhs rhs) (concat [ls, ret] tyParams) in
    let conDecl = DeclConDef {ident = conName, tyIdent = conTy, info = x.name.i} in
    let params = map
      (lam a.
        { ident = nameSetNewSym a.name.v
        , tyAnnot = compileTypeTppl a.ty
        , tyParam = tyunknown_
        , info = a.name.i
        })
      x.args in
    let const = CTpplEvent
      { hasUpdate = true
      , hasDelete = false
      , tyConGraphEvent = names.tyConGraphEvent
      } in
    let body = withInfo x.info
      (app_ (withInfo x.info (uconst_ const))
        (nconapp_ conName
          (app_ (nvar_ names.withTyEq) (utuple_ (map (lam p. nvar_ p.ident) params))))) in
    let fullTy = TyUncurriedArrow
      { positional = map (lam p. p.tyAnnot) params
      , ret = retTy
      , info = x.info
      } in
    -- NOTE: a `DeclRecLets` rather than a `DeclLet`, since type
    -- parameters are only in scope in the body of the former
    let funDecl = DeclRecLets
      { bindings =
        [ { ident = x.name.v
          , tyBody = tyunknown_
          , tyAnnot = foldr ntyall_ fullTy tyParams
          , body = TmUncurriedLam
            { positional = params
            , body = body
            , info = x.info
            , ty = tyunknown_
            }
          , info = x.info
          }
        ]
      , info = x.info
      } in
    [conDecl, funDecl]
  | _ -> []

  -- Binds a variable. Variables have function scope, i.e., binding a
  -- variable again in the same function rebinds it. There is no
  -- restriction on the types of the different bindings, but all paths
  -- to a point where a variable is read must agree on its type, which
  -- falls out of how `ssaFinalize` treats join points. A type
  -- annotation only applies to the binding it is written on.
  sem tpplBindingHelper : TpplCompileContext -> TpplNameScope -> {i : Info, v : Name} -> Option Type -> (TpplNameScope, Name, Expr -> Expr)
  sem tpplBindingHelper context scope binder = | ty ->
    let n = binder.v in
    let wrap = match ty with Some ty
      then lam tm. _tyAnnot (infoTy ty) tm ty
      else lam tm. tm in
    let prev = mapLookup n scope in
    let sameFunction = optionMapOr false (lam e. eqi e.depth context.functionDepth) prev in
    match (sameFunction, prev) with (true, Some entry) then
      (scope, entry.name, wrap)
    else
      let entry =
        { name = optionMapOr n (lam x. x.name) prev
        , depth = context.functionDepth
        , info = binder.i
        } in
      (mapInsert n entry scope, entry.name, wrap)

  -- Compiles the body of a function (or the `infer` block), given
  -- the initial value of each parameter. `context` is the context of
  -- the body, `outerScope` the scope around it.
  sem tpplBodyHelper
    : TpplCompileContext
    -> TpplNameScope
    -> [{source : {i : Info, v : Name}, ident : Name, init : Expr}]
    -> [StmtTppl]
    -> Expr
  sem tpplBodyHelper context outerScope params = | body ->
    let scope = foldl
      (lam scope. lam p.
        mapInsert p.source.v
          {name = p.ident, depth = context.functionDepth, info = p.source.i}
          scope)
      outerScope
      params in
    match mapAccumL (compileStmtTppl context) scope body with (scope, body) in
    ssaFinalize
      { ssaFinalizeOptsUntyped () with
        joinParam = lam args.
          let n = args.name in
          if any (lam x. match x with SSAOuter _ then true else false) args.sources then
            let v = join ["`", nameGetStr n, "`"] in
            let outer = mapChoose (mapFilter (lam x. nameEq x.name n) outerScope) in
            let extra = match outer with Some (_, x)
              then [(x.info, join [v, " is bound outside this function.\nIf you want to conditionally shadow it, add `val ", nameGetStr n, " = ", nameGetStr n, "` to the beginning of this function."])]
              else [] in
            let extra = cons (args.info, join ["This section might leave ", v, " unbound:"]) extra in
            errorExtra args.readInfo
              (join ["This use of ", v, " might not be bound:"])
              extra
          else ()
      }
      (ssaSeq (cons
        (ssaSetPar (mapFromSeq nameCmp (map (lam p. (p.ident, p.init)) params)))
        body))
      unit_

  sem tpplFunctionHelper
    : TpplCompileContext
    -> TpplNameScope
    -> Info
    -> [{name : {i : Info, v : Name}, ty : TypeTppl}]
    -> Option TypeTppl
    -> [StmtTppl]
    -> (Expr, Type)
  sem tpplFunctionHelper context scope info params retTy = | body ->
    let context =
      { context with functionDepth = addi context.functionDepth 1
      , breakLabel = None ()
      , modelOk = false
      } in
    let positional = map
      (lam x.
        { ident = nameSetNewSym x.name.v
        , tyAnnot = compileTypeTppl x.ty
        , tyParam = tyunknown_
        , info = x.name.i
        })
      params in
    let ret = optionMapOr tyunit_ compileTypeTppl retTy in
    let body = tpplBodyHelper context scope
      (zipWith
        (lam x. lam p. {source = x.name, ident = p.ident, init = nvar_ p.ident})
        params positional)
      body in
    let function = TmUncurriedLam
      { positional = positional
      , body = body
      , info = info
      , ty = tyunknown_
      } in
    let fullTy = TyUncurriedArrow
      { positional = map (lam x. x.tyAnnot) positional
      , ret = ret
      , info = info
      } in
    (function, fullTy)

  sem compileTpplFunction: TpplCompileContext -> DeclTppl -> [DeclLetRecord]
  sem compileTpplFunction (context: TpplCompileContext) =
  | FunDeclTppl f ->
    match tpplFunctionHelper context (mapEmpty nameCmp) f.info f.args f.returnTy f.body
      with (function, fullTy) in
    let fullTy = foldr (lam p. lam ty. ntyall_ p.v ty) fullTy f.tyParams in
    [ { ident = f.name.v
      , tyBody = tyunknown_
      , tyAnnot = fullTy
      , body = function
      , info = f.info
      }
    ]
  | _ -> []

  sem compileTypeTppl: TypeTppl -> Type

  sem compileTypeTppl =
  | NamedTypeTppl x -> TyVarOrCon {
      ident = x.name.v,
      info = x.name.i
    }

  | FunTypeTppl x -> TyUncurriedArrow
    { positional = map compileTypeTppl x.params
    , ret = compileTypeTppl x.ret
    , info = x.info
    }

  | AtomicRealTypeTppl x -> TyFloat {
      info = x.info
    }

  | AtomicBoolTypeTppl x -> TyBool {
      info = x.info
    }

  | AtomicIntTypeTppl x -> TyInt {
      info = x.info
    }

  | TypeAppOrSequenceTypeTppl (x & {args = []}) -> TySeq {
    info = x.info,
    ty = compileTypeTppl x.ty
  }
  | TypeAppOrSequenceTypeTppl x ->
    let tyapp_ = lam lhs. lam rhs.
      tyWithInfo x.info (tyapp_ lhs (compileTypeTppl rhs)) in
    foldl tyapp_ (compileTypeTppl x.ty) x.args

  | TpplStrTypeTppl x -> TySeq {
    info = x.info,
    ty = TyChar {
      info = x.info
    }
  }

  | NothingTypeTppl x -> tyunit_

  sem _tyAnnot : Info -> Expr -> Type -> Expr
  sem _tyAnnot info tm = | ty ->
    let n = nameSym "x" in
    TmDecl
    { decl = DeclLet {ident = n, tyAnnot = ty, tyBody = ty, body = tm, info = info}
    , inexpr = TmVar {ident = n, ty = ty, info = info, frozen = false}
    , ty = ty
    , info = info
    }

  -- Runs `f` with a way to exit the code it produces
  sem tpplWithBreak : all a. Info -> (SSABlock -> (a, SSABlock)) -> (a, SSABlock)
  sem tpplWithBreak info = | f ->
    let label = gensym () in
    match f [SEscape {info = info, label = label}] with (res, body) in
    (res, [SBlock {info = info, label = label, body = body, joinInfo = ssaJoinEmpty ()}])

  sem tpplUncurriedLam : Info -> [Name] -> Expr -> Expr
  sem tpplUncurriedLam info params = | body -> TmUncurriedLam
    { positional = map
      (lam n. {ident = n, tyAnnot = tyunknown_, tyParam = tyunknown_, info = info})
      params
    , body = body
    , info = info
    , ty = tyunknown_
    }

  sem tpplLiteralBool : String -> ExprTppl -> Bool
  sem tpplLiteralBool what =
  | TrueExprTppl _ -> true
  | FalseExprTppl _ -> false
  | e -> errorSingle [get_ExprTppl_info e] (join [what, " must be either `true` or `false`."])

  sem compileStmtTppl: TpplCompileContext -> TpplNameScope -> StmtTppl -> (TpplNameScope, SSABlock)
  sem compileStmtTppl (context: TpplCompileContext) scope =

  | ExprStmtTppl x ->
    (scope, ssaRun (compileExprTppl context scope x.e))

  | AssignStmtTppl a ->
    let body = compileExprTppl context scope a.val in
    match tpplBindingHelper context scope a.var (optionMap compileTypeTppl a.ty)
    with (scope, name, wrap) in
    (scope, ssaSetI a.info name (wrap body))

  | IfStmtTppl x ->
    let context = {context with modelOk = false} in
    let condition = compileExprTppl context scope x.condition in
    match mapAccumL (compileStmtTppl context) scope x.ifTrueStmts with (scope, ifTrue) in
    match mapAccumL (compileStmtTppl context) scope x.ifFalseStmts with (scope, ifFalse) in
    (scope, ssaMatchI x.info condition (withInfoPat (infoTm condition) ptrue_) (ssaSeq ifTrue) (ssaSeq ifFalse))

  | ForLoopStmtTppl x ->
    let range = compileExprTppl context scope x.range in
    let rangeN = nameSym "seq" in
    let elemN = nameSym "elem" in
    match tpplBindingHelper context scope x.iterator (None ()) with (scope, name, wrap) in
    match tpplWithBreak x.info (lam break.
      let context = {context with modelOk = false, breakLabel = Some break} in
      match mapAccumL (compileStmtTppl context) scope x.forStmts with (scope, forStmts) in
      let body = ssaChain
        (ssaSetI x.iterator.i name (wrap (withInfo x.iterator.i (nvar_ elemN))))
        (ssaSeq forStmts) in
      ( scope
      , ssaLoopI x.info
        (ssaMatch (nvar_ rangeN) (pseqedgen_ [npvar_ elemN] rangeN [])
          body
          break)
      ))
    with (scope, loop) in
    (scope, ssaChain (ssaSet rangeN range) loop)

  | LoopStmtTppl x ->
    tpplWithBreak x.info (lam break.
      let context = {context with modelOk = false, breakLabel = Some break} in
      match mapAccumL (compileStmtTppl context) scope x.body with (scope, body) in
      (scope, ssaLoopI x.info (ssaSeq body)))

  | BreakStmtTppl x ->
    match context.breakLabel with Some break then (scope, break)
    else errorSingle [x.info] "`break` may only be used inside a `loop` or a `for`."

  | ReturnStmtTppl r ->
    (scope, ssaReturn (optionMapOr (withInfo r.info unit_) (compileExprTppl context scope) r.return))

  | PrintStmtTppl x ->
    let processTerm : Bool -> ExprTppl -> (Bool, Expr) = lam maybeInsertSpace. lam expr.
      match expr with TpplStringExprTppl x then (false, printError_ (str_ x.val.v)) else
      let p = dprint_ (compileExprTppl context scope expr) in
      (true, if maybeInsertSpace then isemi_ (printError_ (str_ " ")) p else p) in
    let final = isemi_ (printError_ (str_ "\n")) (flushStderr_ unit_) in
    let print = foldr isemi_ final (mapAccumL processTerm false x.printable).1 in
    (scope, ssaRun print)

  | ModelStmtTppl x ->
    if not context.modelOk then
      errorSingle [x.info] "A `model` statement may only appear directly in the `infer` block (i.e., not inside, e.g., a function, a loop, or an `if`)."
    else
    let structureFields = ["zeroM", "addM", "zeroU", "addU", "swapM", "updateMU"] in
    type Acc =
      { fields : Map String Expr
      , inline : Option Bool
      , eventFlags : Map Name Tppl2EventFlags
      } in
    let noFlags = {hasUpdate = None (), hasDelete = None ()} in
    let setting : Acc -> {key : {i : Info, v : String}, value : ExprTppl, target : Option {i : Info, v : Name}} -> Acc
      = lam acc. lam s.
        let dup = lam.
          errorSingle [s.key.i] (join ["Duplicate setting '", s.key.v, "' in this model."]) in
        switch (s.key.v, s.target)
        case (key, None _) then
          if seqMem eqString structureFields key then
            (if mapMem key acc.fields then dup () else ());
            {acc with fields = mapInsert key (compileExprTppl context scope s.value) acc.fields}
          else if eqString key "inline" then
            (if optionIsSome acc.inline then dup () else ());
            {acc with inline = Some (tpplLiteralBool "`inline`" s.value)}
          else if or (eqString key "hasUpdate") (eqString key "hasDelete") then
            errorSingle [s.key.i] (join ["`", key, "` must be followed by the event it applies to, e.g., `", key, " someEvent = false;`."])
          else
            errorSingle [s.key.i] (join
              [ "Unknown model setting '", key, "'. Expected one of "
              , strJoin ", " structureFields
              , ", inline, hasUpdate, and hasDelete."
              ])
        case (key & ("hasUpdate" | "hasDelete"), Some event) then
          let evCon = tpplEventCon context event in
          let flag = tpplLiteralBool (join ["`", key, "`"]) s.value in
          let prev = mapLookupOr noFlags evCon acc.eventFlags in
          let new =
            if eqString key "hasUpdate" then
              (if optionIsSome prev.hasUpdate then dup () else ());
              {prev with hasUpdate = Some flag}
            else
              (if optionIsSome prev.hasDelete then dup () else ());
              {prev with hasDelete = Some flag} in
          {acc with eventFlags = mapInsert evCon new acc.eventFlags}
        case (key, Some _) then
          errorSingle [s.key.i] (join ["The model setting '", key, "' does not apply to an event (only hasUpdate and hasDelete do)."])
        end in
    let acc = foldl setting
      {fields = mapEmpty cmpString, inline = None (), eventFlags = mapEmpty nameCmp}
      x.settings in
    let missing = filter (lam f. not (mapMem f acc.fields)) structureFields in
    (if null missing then () else
      errorSingle [x.info] (join
        [ "This model lacks the following settings, which describe how parts of its graph are marked: "
        , strJoin ", " missing, "."
        ]));
    let const = CTpplModel
      { name = nameGetStr x.name.v
      , info = x.info
      , inline = optionGetOr false acc.inline
      , eventFlags = acc.eventFlags
      , tyConGraphStructure = context.names.tyConGraphStructure
      , tyConGraphStep = context.names.tyConGraphStep
      } in
    -- The functions of a `GraphStructure` are curried
    let curry = lam key. lam tm.
      if seqMem eqString ["zeroM", "zeroU"] key then tm else
      let f = nameSym key in
      let a = nameSym "a" in
      let b = nameSym "b" in
      let i = infoTm tm in
      bind_ (nulet_ f tm)
        (withInfo i (nulam_ a (nulam_ b (TmUncurriedApp
          { f = withInfo i (nvar_ f)
          , positional = [nvar_ a, nvar_ b]
          , info = i
          , ty = tyunknown_
          })))) in
    let structure = withInfo x.info (urecord_ (mapBindings (mapMapWithKey curry acc.fields))) in
    let body = withInfo x.info
      (appf2_ (withInfo x.info (uconst_ const))
        (compileExprTppl context scope x.root)
        structure) in
    match tpplBindingHelper context scope x.name (None ()) with (scope, name, wrap) in
    (scope, ssaSetI x.info name (wrap body))

  | InferStepStmtTppl x ->
    let names = context.names in
    let context = {context with modelOk = false} in
    let stepN = nameSym "step" in
    let proj = lam r. lam field. withInfo x.info (recordproj_ field (nvar_ r)) in
    let app1 = lam f. lam a. app_ (nvar_ f) a in
    let ulam = tpplUncurriedLam x.info in
    type Arm =
      { args : [{i : Info, v : Name}]
      , body : [StmtTppl]
      , binder : Option {i : Info, v : Name}
      , kind : {i : Info, v : String}
      , first : {i : Info, v : Name}
      , hasArgs : Option Info
      } in
    -- Binds `binder` to `value`, then runs `body`
    let bindThen : TpplNameScope -> {i : Info, v : Name} -> Expr -> [StmtTppl] -> (TpplNameScope, SSABlock)
      = lam scope. lam binder. lam value. lam body.
        match tpplBindingHelper context scope binder (None ()) with (scope, name, _) in
        match mapAccumL (compileStmtTppl context) scope body with (scope, body) in
        (scope, ssaChain (ssaSetI binder.i name value) (ssaSeq body)) in
    -- An arm for an event: `mkInfo r eq` builds the `info` given the
    -- record in the step and the proof connecting the types of the
    -- step to the types of the event
    let eventArm : Name -> (Name -> Name -> Expr) -> TpplNameScope -> Arm -> SSABlock -> (TpplNameScope, SSABlock)
      = lam r. lam mkInfo. lam scope. lam arm. lam els.
        match arm.binder with Some infoBinder then
          let evCon = tpplEventCon context arm.first in
          let w = nameSym "w" in
          let eq = nameSym "eq" in
          let tmps = map (lam a. nameSetNewSym a.v) arm.args in
          match mapAccumL
            (lam scope. lam a. match tpplBindingHelper context scope a (None ()) with (scope, name, _) in (scope, name))
            scope arm.args
          with (scope, argNames) in
          match bindThen scope infoBinder (withInfo infoBinder.i (mkInfo r eq)) arm.body
          with (scope, body) in
          let payload = withInfo arm.first.i (app1 names.tyEqUnpackVal (nvar_ w)) in
          let pat = withInfoPat arm.first.i (ptuple_ (map npvar_ tmps)) in
          let thn = ssaSeq
            [ ssaSetI arm.first.i eq (app1 names.tyEqUnpackEq (nvar_ w))
            , ssaMatchIrrefutableI arm.first.i payload pat (ssaEmpty ())
            , ssaSetParI (mapFromSeq nameCmp
              (zipWith (lam n. lam t. (n, (arm.first.i, nvar_ t))) argNames tmps))
            , body
            ] in
          ( scope
          , ssaMatchI arm.kind.i (proj r "event")
            (withInfoPat arm.first.i (npcon_ evCon (npvar_ w)))
            thn els
          )
        else errorSingle [arm.kind.i] (join
          ["A `", arm.kind.v, "` arm must name an event and its arguments, followed by a name for information about the step, e.g., `", arm.kind.v, " someEvent(x) info { ... }`."]) in
    let unhandled = lam what.
      ssaReturnI x.info (withInfo x.info
        (error_ (str_ (join [info2str x.info, ": this `infer` statement has no arm for ", what, "\n"])))) in
    let chain : Name -> String -> (Name -> Name -> Expr) -> TpplNameScope -> [Arm] -> (TpplNameScope, SSABlock)
      = lam r. lam what. lam mkInfo. lam scope. lam arms.
        foldr
          (lam arm. lam acc. eventArm r mkInfo acc.0 arm acc.1)
          (scope, unhandled what)
          arms in
    -- `TyEq`s for going between the types of the step and the types
    -- of the event
    let stIn = lam eq. app1 names.tyEqL (nvar_ eq) in
    let retIn = lam eq. app1 names.tyEqR (nvar_ eq) in
    let stOut = lam eq. app1 names.tyEqFlip (stIn eq) in
    let retOut = lam eq. app1 names.tyEqFlip (retIn eq) in
    let coerce = lam eq. lam tm. appf2_ (nvar_ names.coerce) eq tm in
    let conInfo = lam str. lam fields.
      match mapLookup str context.fileEnv.currentEnv.conEnv with Some evCon then
        nconapp_ evCon (urecord_ fields)
      else error (join ["Compiler error: expected the constructor \"", str, "\" to be in scope."]) in
    let createInfo = lam r. lam eq.
      let m = nameSym "m" in
      let s = nameSym "s" in
      let v = nameSym "v" in
      conInfo "CreateInfo"
        [ ("next", ulam [m, s, v]
            (appf3_ (proj r "cont") (nvar_ m) (coerce (stOut eq) (nvar_ s)) (coerce (retOut eq) (nvar_ v))))
        ] in
    let updateInfo = lam r. lam eq.
      let u = nameSym "u" in
      let s = nameSym "s" in
      let v = nameSym "v" in
      let u2 = nameSym "u" in
      let s2 = nameSym "s" in
      conInfo "UpdateInfo"
        [ ("prevReturn", coerce (retIn eq) (proj r "prevReturn"))
        , ("prevMarker", proj r "prevMarker")
        , ("localState", coerce (stIn eq) (proj r "localState"))
        , ("eventUpdated", proj r "eventUpdated")
        , ("targeted", proj r "targeted")
        , ("update", ulam [u, s, v]
            (appf3_ (proj r "cont") (nvar_ u) (coerce (stOut eq) (nvar_ s))
              (nconapp_ names.conUpdate (coerce (retOut eq) (nvar_ v)))))
        , ("keep", ulam [u2, s2]
            (appf3_ (proj r "cont") (nvar_ u2) (coerce (stOut eq) (nvar_ s2))
              (nconapp_ names.conKeep unit_)))
        ] in
    let deleteInfo = lam r. lam eq.
      conInfo "DeleteInfo"
        [ ("prevReturn", coerce (retIn eq) (proj r "prevReturn"))
        , ("localState", coerce (stIn eq) (proj r "localState"))
        , ("next", ulam [] (app_ (proj r "cont") unit_))
        ] in
    let doneInfo = lam r.
      let p = nameSym "p" in
      conInfo "DoneInfo"
        [ ("result", proj r "result")
        , ("resultUpdated", proj r "resultUpdated")
        , ("newMarker", proj r "newMarker")
        , ("markerUpdate", proj r "markerUpdate")
        , ("startUpdate", ulam [p] (app_ (proj r "startUpdate") (nvar_ p)))
        ] in
    let ofKind = lam kind. filter (lam arm : Arm. eqString arm.kind.v kind) x.arms in
    iter
      (lam arm : Arm.
        if seqMem eqString ["create", "update", "delete", "done"] arm.kind.v then () else
        errorSingle [arm.kind.i] (join ["Unknown kind of arm '", arm.kind.v, "', expected one of create, update, delete, and done."]))
      x.arms;
    let createR = nameSym "create" in
    let updateR = nameSym "update" in
    let deleteR = nameSym "delete" in
    let doneR = nameSym "done" in
    match chain createR "the creation of this event" createInfo scope (ofKind "create") with (scope, createArms) in
    match chain updateR "the update of this event" updateInfo scope (ofKind "update") with (scope, updateArms) in
    match chain deleteR "the deletion of this event" deleteInfo scope (ofKind "delete") with (scope, deleteArms) in
    match
      switch ofKind "done"
      case [] then (scope, unhandled "a graph that is done")
      case [arm] then
        (match arm.hasArgs with Some i
         then errorSingle [i] "A `done` arm takes only a name for information about the step, e.g., `done info { ... }`."
         else ());
        bindThen scope arm.first (withInfo arm.first.i (doneInfo doneR)) arm.body
      case [_, arm] ++ _ then
        errorSingle [arm.kind.i] "An `infer` statement can have at most one `done` arm."
      end
    with (scope, doneArm) in
    let step = withInfo x.info (nvar_ stepN) in
    let stepPat = lam evCon. lam r. withInfoPat x.info (npcon_ evCon (npvar_ r)) in
    ( scope
    , ssaChain
      (ssaSetI x.info stepN (compileExprTppl context scope x.target))
      (ssaMatchI x.info step (stepPat names.conCreateEvent createR) createArms
        (ssaMatchI x.info step (stepPat names.conUpdateEvent updateR) updateArms
          (ssaMatchI x.info step (stepPat names.conDeleteEvent deleteR) deleteArms
            (ssaMatchIrrefutableI x.info step (stepPat names.conDone doneR) doneArm))))
    )

  sem compileExprTppl: TpplCompileContext -> TpplNameScope -> ExprTppl -> Expr
  sem compileExprTppl (context: TpplCompileContext) scope =

  | AnonFunExprTppl x ->
    match tpplFunctionHelper context scope x.info x.args x.retTy x.stmts
      with (function, fullTy) in
    _tyAnnot x.info function fullTy

  | ProjectionExprTppl x ->
    TmProjMatch {
      info = x.info,
      target = compileExprTppl context scope x.target,
      field = stringToSid x.field.v,
      ty = tyunknown_
    }

  | PartialApplicationExprTppl x ->
    errorSingle [x.info] "'_' is only allowed in a (partial) function application."
  | FunCallExprTppl x ->
    let compileArg = lam e.
      match e with PartialApplicationExprTppl a
      then Left (nameSym "x", a.info)
      else Right (compileExprTppl context scope e) in
    let args = map compileArg x.args in
    match eitherLefts args with params & ![]
    then TmUncurriedLam
      { positional = map
        (lam p. {ident = p.0, tyAnnot = tyunknown_, tyParam = tyunknown_, info = p.1})
        params
      , body = TmUncurriedApp
        { f = compileExprTppl context scope x.f
        , positional = map (eitherEither (lam p. withInfo p.1 (nvar_ p.0)) (lam x. x)) args
        , info = x.info
        , ty = tyunknown_
        }
      , info = x.info
      , ty = tyunknown_
      }
    else TmUncurriedApp
      { f = compileExprTppl context scope x.f
      , positional = eitherRights args
      , info = x.info
      , ty = tyunknown_
      }

  | VariableExprTppl v ->
    TmVar {
      ident = optionMapOr v.ident.v (lam x. x.name) (mapLookup v.ident.v scope),
      ty = tyunknown_,
      info = v.info,
      frozen = false
    }

  | IsExprTppl x ->
    TmMatch {
      info = x.info,
      target = compileExprTppl context scope x.thing, -- and constructor
      pat = PatCon {
        info = x.constructor.i,
        ty = tyunknown_,
        ident = x.constructor.v,
        subpat = withInfoPat x.info pvarw_
      },
      thn = withInfo x.info true_,
      els = withInfo x.info false_,
      ty = tyunknown_
    }

  | ToExprTppl x ->
    let let_ = lam n. lam body. lam inexpr. TmDecl
      { decl = DeclLet
        { ident = n
        , tyAnnot = tyunknown_
        , tyBody = tyunknown_
        , body = body
        , info = x.info
        }
      , info = x.info
      , inexpr = inexpr
      , ty = tyunknown_
      } in
    let var_ = lam n. TmVar {ident = n, ty = tyunknown_, info = x.info, frozen = false} in
    let app_ = lam l. lam r. TmApp { lhs = l, rhs = r, info = x.info, ty = tyunknown_ } in
    let const_ = lam c. TmConst { info = x.info, val = c, ty = tyunknown_ } in
    let int_ = lam i. const_ (CInt { val = i }) in
    let lam_ = lam n. lam body. TmLam {ident = n, tyAnnot = tyunknown_, tyParam = tyunknown_, body = body, ty = tyunknown_, info = x.info} in
    let addi_ = lam l. lam r. app_ (app_ (const_ (CAddi ())) l) r in
    let subi_ = lam l. lam r. app_ (app_ (const_ (CSubi ())) l) r in
    let s = nameSym "start" in
    let e = nameSym "end" in
    let idx = nameSym "idx" in
    let_ s (compileExprTppl context scope x.beginVal)
      (let_ e (compileExprTppl context scope x.endVal)
        (app_ (app_ (const_ (CCreate {})) (addi_ (subi_ (var_ e) (var_ s)) (int_ 1)))
          (lam_ idx (addi_ (var_ idx) (var_ s)))))

  -- NOTE: `{}` is the value of type `()`
  | RecordExprTppl x ->
    let mkField : {key : {v:String, i:Info}, value : Option ExprTppl} -> (SID, Expr) = lam field.
      let n = nameNoSym field.key.v in
      let n = optionMapOr n (lam x. x.name) (mapLookup n scope) in
      ( stringToSid field.key.v
      , optionMapOr (withInfo field.key.i (nvar_ n)) (compileExprTppl context scope) field.value
      ) in
    TmRecord
    { bindings = mapFromSeq cmpSID (map mkField x.fields)
    , ty = tyunknown_
    , info = x.info
    }

  | ConstructorExprTppl x ->
    let mkField : {key : {v:String, i:Info}, value : Option ExprTppl} -> (SID, Expr) = lam field.
      let sid = stringToSid field.key.v in
      let ce = lam x.
        compileExprTppl context scope x
      in
      let n = nameNoSym field.key.v in
      let n = optionMapOr n (lam x. x.name) (mapLookup n scope) in
      let val = optionMapOr (withInfo field.key.i (nvar_ n)) ce field.value in
      (sid, val) in
    let fields = mapFromSeq cmpSID (map mkField x.fields) in
    let record = TmRecord { bindings = fields, ty = tyunknown_, info = x.info } in
    TmConApp { ident = x.name.v, body = record, ty = tyunknown_, info = x.info }

  | AddExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpAdd ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | SubExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpSub ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | NegExprTppl x ->
    TmApp {
      info = x.info,
      lhs = mkOp x.info (OpNeg ()),
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | MulExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpMul ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | PowerExprTppl x ->
   TmApp {
        info = x.info,
        lhs = TmApp {
          info = x.info,
          lhs = mkOp x.info (OpPow ()),
          rhs = compileExprTppl context scope x.left,
          ty = tyunknown_
        },
        rhs = compileExprTppl context scope x.right,
        ty = tyunknown_
      }

  | DivExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpDiv ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | ConvIntToRealExprTppl x ->
    withInfo x.info (int2float_ (compileExprTppl context scope x.val))

  | LessEqExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpLeq ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | LessExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpLt ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | GreaterExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpGt ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }


  | GreaterEqExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpGeq ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | EqualExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpEq ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | UnequalExprTppl x ->
    TmApp {
      info = x.info,
      lhs = TmApp {
        info = x.info,
        lhs = mkOp x.info (OpNeq ()),
        rhs = compileExprTppl context scope x.left,
        ty = tyunknown_
      },
      rhs = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | AndExprTppl x ->
    TmMatch {
      info = x.info,
      target = compileExprTppl context scope x.left,
      pat = PatBool { val = true, info = get_ExprTppl_info x.left, ty = tyunknown_ },
      thn = compileExprTppl context scope x.right,
      els = TmConst { info = x.info, ty = tyunknown_, val = CBool { val = false } },
      ty = tyunknown_
    }

  | OrExprTppl x ->
    TmMatch {
      info = x.info,
      target = compileExprTppl context scope x.left,
      pat = PatBool { val = true, info = get_ExprTppl_info x.left, ty = tyunknown_ },
      thn = TmConst { info = x.info, ty = tyunknown_, val = CBool { val = true } },
      els = compileExprTppl context scope x.right,
      ty = tyunknown_
    }

  | NotExprTppl x ->
    TmMatch {
      info = x.info,
      target = compileExprTppl context scope x.right,
      pat = PatBool { val = true, info = get_ExprTppl_info x.right, ty = tyunknown_ },
      thn = TmConst { info = x.info, ty = tyunknown_, val = CBool { val = false } },
      els = TmConst { info = x.info, ty = tyunknown_, val = CBool { val = true } },
      ty = tyunknown_
    }

  -- NOTE(vipa, 2023-05-05): Currently using 1-based indexing
  | SubscriptExprTppl x ->
    let app_ = lam l. lam r. TmApp { lhs = l, rhs = r, info = x.info, ty = tyunknown_ } in
    let const_ = lam c. TmConst { info = x.info, val = c, ty = tyunknown_ } in
    let int_ = lam i. const_ (CInt { val = i }) in
    let addi_ = lam l. lam r. app_ (app_ (const_ (CAddi ())) l) r in
    let var_ = lam n. TmVar {ident = n, ty = tyunknown_, info = x.info, frozen = false} in
    let subseq_ = lam seq. lam idx. lam len. app_ (app_ (app_ (const_ (CSubsequence ())) seq) idx) len in
    let let_ = lam n. lam body. lam inexpr. TmDecl
      { decl = DeclLet
        { ident = n
        , tyAnnot = tyunknown_
        , tyBody = tyunknown_
        , body = body
        , info = x.info
        }
      , inexpr = inexpr
      , ty = tyunknown_
      , info = x.info
      } in
    let idx = compileExprTppl context scope x.idx in
    match x.lastIdx with Some lastIdx then
      let n = nameSym "start" in
      let start = subi_ (var_ n) (int_ 1) in
      let len = addi_ (subi_ (compileExprTppl context scope lastIdx) (var_ n)) (int_ 1) in
      let_ n idx (subseq_ (compileExprTppl context scope x.left) start len)
    else
      app_ (app_ (const_ (CGet ())) (compileExprTppl context scope x.left)) (subi_ idx (int_ 1))

  | SequenceExprTppl x ->
    let ce = lam x.
      compileExprTppl context scope x
    in
    TmSeq {
      tms = map ce x.values,
      ty = tyunknown_,
      info = x.info
    }

  | RealExprTppl r ->
    TmConst {
      val = CFloat { val = r.val.v },
      ty = tyunknown_,
      info = r.info
    }

  | IntegerExprTppl r ->
    TmConst {
      val = CInt { val = r.val.v },
      ty = tyunknown_,
      info = r.info
    }

  | TrueExprTppl r ->
    TmConst {
      val = CBool { val = true },
      ty = tyunknown_,
      info = r.info
    }

  | FalseExprTppl r ->
    TmConst {
      val = CBool { val = false },
      ty = tyunknown_,
      info = r.info
    }

  | TpplStringExprTppl r ->
    TmSeq {
      tms = map char_ r.val.v,
      ty = tyunknown_,
      info = r.info
    }

  -- Converts json to an expression of the given (resolved) type,
  -- following the format of `generate-json-serializers.mc`. Used for
  -- input supplied at compile-time.
  sem tpplJsonToExpr : Info -> TCEnv -> String -> Type -> JsonValue -> Expr
  sem tpplJsonToExpr info tcEnv path ty = | json ->
    let fail = lam expected.
      errorSingle [info] (join
        [ "The data input does not fit the type of this parameter: expected "
        , expected, " at ", path, ", found ", json2string json
        ]) in
    let withTy = lam tm. withInfo info (withType ty tm) in
    switch (unwrapType ty, json)
    case (TyFloat _, JsonFloat f) then withTy (float_ f)
    case (TyFloat _, JsonInt i) then withTy (float_ (int2float i))
    case (TyFloat _, _) then fail "a real number"
    case (TyInt _, JsonInt i) then withTy (int_ i)
    case (TyInt _, _) then fail "an integer"
    case (TyBool _, JsonBool b) then withTy (bool_ b)
    case (TyBool _, _) then fail "a boolean"
    case (TySeq {ty = elemTy}, _) then
      switch (unwrapType elemTy, json)
      case (TyChar _, JsonString s) then withTy (str_ s)
      case (TyChar _, _) then fail "a string"
      case (_, JsonArray elems) then
        withTy (seq_
          (mapi
            (lam i. lam e. tpplJsonToExpr info tcEnv (join [path, "[", int2string (addi i 1), "]"]) elemTy e)
            elems))
      case _ then fail "an array"
      end
    case (TyRecord r, JsonObject fields) then
      let field = lam sid. lam fieldTy.
        let key = sidToString sid in
        match mapLookup key fields with Some e
        then tpplJsonToExpr info tcEnv (join [path, ".", key]) fieldTy e
        else fail (join ["an object with the field '", key, "'"]) in
      TmRecord {bindings = mapMapWithKey field r.fields, ty = ty, info = info}
    case (TyRecord _, _) then fail "an object"
    case (unwrapped & (TyCon _ | TyApp _), _) then
      match getTypeArgs unwrapped with (TyCon c, args) then
        match json with JsonObject fields then
          match (mapLookup "__constructor__" fields, mapLookup "__data__" fields)
          with (Some (JsonString conStr), Some data) then
            -- A constructor with the right name that builds the type
            -- we're looking for
            let findCon = lam acc. lam conName. lam entry.
              match acc with Some _ then acc else
              if not (eqString (nameGetStr conName) conStr) then acc else
              match stripTyAll entry.1 with (vars, TyArrow arr) then
                match getTypeArgs arr.to with (TyCon c2, params) then
                  if nameEq c.ident c2.ident then
                    let subst = foldl2
                      (lam subst. lam p. lam a.
                        match p with TyVar v then mapInsert v.ident a subst else subst)
                      (mapEmpty nameCmp)
                      params args in
                    Some (conName, substituteVars info subst arr.from)
                  else acc
                else acc
              else acc in
            match mapFoldWithKey findCon (None ()) tcEnv.conEnv with Some (conName, argTy) then
              let argTy = resolveType info tcEnv false argTy in
              let arg = tpplJsonToExpr info tcEnv (join [path, ".__data__"]) argTy data in
              TmConApp {ident = conName, body = arg, ty = ty, info = info}
            else fail (join ["a constructor of ", nameGetStr c.ident])
          else fail "an object with the fields '__constructor__' and '__data__'"
        else fail "an object"
      else errorSingle [info] (join ["Data input of this type cannot be given at compile-time (at ", path, ")."])
    case _ then
      errorSingle [info] (join ["Data input of this type cannot be given at compile-time (at ", path, ")."])
    end
end

lang TreePPL2Things = TreePPL2Ast + TreePPL2Compile
  + ProjMatchTypeCheck + ProjMatchPprint + MExprAst
  + TyVarOrConSym
  + MExprGenerateEq
  + OverloadedOpTypeCheck
  + OverloadedOpPrettyPrint
  + ProjMatchToJson + TyVarOrConToJson
  + JsonSerializationLoader
  + DPrintViaPprintLoader + MExprGeneratePprint + GeneratePprintMissingCase
  + TreePPLOperators
  + StripUtestLoader + PprintUnifyErrorNumArguments + UncurriedTypeCheck + SymUncurried + UncurriedPrettyPrint + LowerUncurryLoader
  + UnifyUncurriedMixed + UncurriedToJson
  + MLangTypeAlias + MLangSyn + MLangSem + TyUseSym + DeclUseSym
  + MExprPatAnalysis + MCoreKeywordMaker

  syn FileType =
  | FTreePPL2 ()

  syn Hook =
  | TreePPL2Hook
    { -- A json file with the input of the program, if it's supplied
      -- at compile-time
      data : Option String
    }

  sem _fileType = | _ ++ ".tppl" -> FTreePPL2 ()
  sem _loadFile path = | (FTreePPL2 _, loader) ->
    match getHookOpt (lam x. match x with TreePPL2Hook x then Some x else None ()) loader with Some hook in
    -- For things referencing the entirety of the file, and no
    -- particular part of it
    let fileInfo = infoVal path 0 0 0 0 in

    let content = readFile path in
    match parseTreePPL2Exn path content with DeclSequenceFileTppl top in

    -- Standard library (these should be in scope in the program)
    let autoImportDir = stdlibResolveFileOr (lam. never) "." "treeppl::auto-import2" in
    let autoImportPaths =
      -- NOTE(vipa, 2026-05-20): Do not autoimport anything if we're
      -- currently compiling a file in the auto-import dir
      if strStartsWith autoImportDir path then [] else
      let x = sysRunCommand ["find", autoImportDir, "-type", "f", "-a", "-name", "'*.tppl'"] "" "." in
      let x = strSplit "\n" x.stdout in
      filter (lam s. not (null s)) x in
    -- Compiler libraries (these should *not* be in scope in the program)
    match includeFileExn "." "stdlib::mexpr/compute-graph/runtime.mc" loader with (rtEnv, loader) in
    match includeFileExn "." "stdlib::gadt.mc" loader with (gadtEnv, loader) in
    match includeFileExn "." "treeppl::internal2/lib-compile2.mc" loader with (compileLibEnv, loader) in
    -- Explicit imports (these should be in scope in the program)
    let import = lam acc. lam imp.
      match includeFileExn (dirname path) imp acc.1 with (newEnv, loader) in
      (mergeSymEnv acc.0 newEnv.env, loader) in
    match foldl import (_symEnvEmpty, loader) (concat autoImportPaths (map (lam x. x.v) top.imports)) with (fileEnv, loader) in

    -- The type of a model is nameable in every file
    let fileEnv =
      { fileEnv with currentEnv =
        { fileEnv.currentEnv with tyConEnv =
          mapInsert "GraphStep" (_getTyConExn "GraphStep" rtEnv) fileEnv.currentEnv.tyConEnv
        }
      } in

    let context =
      { names =
        { tyConGraphEvent = _getTyConExn "GraphEvent" (_getLangEnvExn "GraphRuntime" rtEnv)
        , tyConGraphStructure = _getTyConExn "GraphStructure" rtEnv
        , tyConGraphStep = _getTyConExn "GraphStep" rtEnv
        , conCreateEvent = _getConExn "GraphCreateEvent" rtEnv
        , conUpdateEvent = _getConExn "GraphUpdateEvent" rtEnv
        , conDeleteEvent = _getConExn "GraphDeleteEvent" rtEnv
        , conDone = _getConExn "GraphDone" rtEnv
        , conUpdate = _getConExn "Update" rtEnv
        , conKeep = _getConExn "Keep" rtEnv
        , tyConWithTyEq = _getTyConExn "WithTyEq" gadtEnv
        , withTyEq = _getVarExn "withTyEq" gadtEnv
        , tyEqUnpackEq = _getVarExn "tyEqUnpackEq" gadtEnv
        , tyEqUnpackVal = _getVarExn "tyEqUnpackVal" gadtEnv
        , tyEqL = _getVarExn "tyEqL" gadtEnv
        , tyEqR = _getVarExn "tyEqR" gadtEnv
        , tyEqFlip = _getVarExn "tyEqFlip" gadtEnv
        , coerce = _getVarExn "coerce" gadtEnv
        }
      , fileEnv = fileEnv
      , functionDepth = 0
      , breakLabel = None ()
      , modelOk = false
      } in

    -- 1. Type and constructor definitions. *All* types are inserted
    -- before *all* constructors, which lets constructors refer to
    -- other types in mutually recursive ways.
    let work = lam f. lam acc. lam decl.
      foldl (lam acc. _addDeclExn acc.0 acc.1) acc (f decl) in
    match foldl (work compileTpplTypeDecl) (fileEnv, loader) top.decls with (fileEnv, loader) in
    match foldl (work compileTpplConDecl) (fileEnv, loader) top.decls with (fileEnv, loader) in

    -- 2. Events.
    match foldl (work (compileTpplEvent context)) (fileEnv, loader) top.decls with (fileEnv, loader) in
    let context = {context with fileEnv = fileEnv} in

    -- 3. Functions. These are inserted into a single recursive let,
    -- which enables mutual recursion.
    let functions = DeclRecLets {bindings = joinMap (compileTpplFunction context) top.decls, info = fileInfo} in
    match _addDeclExn fileEnv loader functions with (fileEnv, loader) in
    let context = {context with fileEnv = fileEnv} in

    -- 4. The entry point.
    let infers = mapOption (lam d. match d with InferDeclTppl x then Some x else None ()) top.decls in
    switch infers
    case [] then loader
    case [x] then
      let context =
        { context with functionDepth = addi context.functionDepth 1
        , modelOk = true
        } in
      let tcEnv = _getTCEnv loader in
      let params = map
        (lam a.
          let ty = compileTypeTppl a.ty in
          { source = a.name
          , ident = nameSetNewSym a.name.v
          , ty = ty
          , resolved = resolveType a.name.i tcEnv false (symbolizeType fileEnv ty)
          })
        x.args in
      -- NOTE: without parameters there is no data to read, neither
      -- at compile-time nor at run-time
      match (if null params then Some (optionGetOr "" hook.data) else hook.data) with Some dataPath then
        -- Each parameter becomes a top-level definition, which the
        -- partial evaluation of models can see
        let fields =
          if null params then mapEmpty cmpString else
          match jsonParseExn (readFile dataPath) with JsonObject fields then fields
          else errorSingle [x.info] (join ["The data input (", dataPath, ") must be a json object with one field per parameter of `infer`."]) in
        let mkGlobal = lam acc. lam p.
          match acc with (fileEnv, loader) in
          let key = nameGetStr p.source.v in
          let value = match mapLookup key fields with Some value then value
            else errorSingle [p.source.i] (join ["The data input (", dataPath, ") has no field '", key, "'."]) in
          let global = nameSym key in
          let decl = DeclLet
            { ident = global
            , tyAnnot = p.resolved
            , tyBody = tyunknown_
            , body = tpplJsonToExpr p.source.i tcEnv key p.resolved value
            , info = p.source.i
            } in
          ( _addDeclExn fileEnv loader decl
          , {source = p.source, ident = p.ident, init = withInfo p.source.i (nvar_ global)}
          ) in
        match mapAccumL mkGlobal (fileEnv, loader) params with ((fileEnv, loader), params) in
        let body = tpplBodyHelper context (mapEmpty nameCmp) params x.body in
        let body = semi_ (app_ (nvar_ (_getVarExn "tpplNoData" compileLibEnv)) unit_) body in
        let decl = DeclLet
          { ident = nameSym "", tyAnnot = tyunknown_, tyBody = tyunknown_
          , body = body, info = x.info
          } in
        (_addDeclExn fileEnv loader decl).1
      else
        let inputType = tyrecord_ (map (lam p. (nameGetStr p.source.v, p.resolved)) params) in
        match serializationPairsFor [inputType] loader with (loader, [inputSer]) in
        let dataN = nameSym "data" in
        let params = map
          (lam p.
            { source = p.source
            , ident = p.ident
            , init = withInfo p.source.i (recordproj_ (nameGetStr p.source.v) (nvar_ dataN))
            })
          params in
        let body = tpplBodyHelper context (mapEmpty nameCmp) params x.body in
        let body = bind_
          (nulet_ dataN (app_ (nvar_ (_getVarExn "tpplReadData" compileLibEnv)) inputSer.deserializer))
          body in
        let decl = DeclLet
          { ident = nameSym "", tyAnnot = tyunknown_, tyBody = tyunknown_
          , body = body, info = x.info
          } in
        (_addDeclExn fileEnv loader decl).1
    case [_, x] ++ _ then
      errorSingle [x.info] "A program can have at most one `infer` block."
    end
end
