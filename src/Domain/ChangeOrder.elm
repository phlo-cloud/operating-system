module Domain.ChangeOrder exposing
    ( ChangeOrder
    , OrderStage(..)
    , activeForRepo
    , advanceAll
    , forRepo
    , hasAnyInFlight
    , isInFlight
    , stageAt
    , stageDetailLabel
    , stageShortLabel
    , stageStepIndex
    )


type OrderStage
    = Queued
    | Coding
    | BuildingApk
    | OrderReady


type alias ChangeOrder =
    { id : Int
    , repo : String
    , prompt : String
    , createdAtMs : Int
    , stage : OrderStage
    }


stageAt : Int -> Int -> OrderStage
stageAt createdAtMs nowMs =
    let
        elapsedMs : Int
        elapsedMs =
            max 0 (nowMs - createdAtMs)
    in
    if elapsedMs < 3000 then
        Queued

    else if elapsedMs < 8000 then
        Coding

    else if elapsedMs < 13000 then
        BuildingApk

    else
        OrderReady


isInFlight : OrderStage -> Bool
isInFlight stage =
    case stage of
        Queued ->
            True

        Coding ->
            True

        BuildingApk ->
            True

        OrderReady ->
            False


hasAnyInFlight : List ChangeOrder -> Bool
hasAnyInFlight orders =
    List.any (\order -> isInFlight order.stage) orders


advanceAll : Int -> List ChangeOrder -> { orders : List ChangeOrder, newlyReady : List ChangeOrder }
advanceAll nowMs orders =
    let
        step : ChangeOrder -> ( List ChangeOrder, List ChangeOrder ) -> ( List ChangeOrder, List ChangeOrder )
        step order ( accOrders, accReady ) =
            let
                nextStage : OrderStage
                nextStage =
                    stageAt order.createdAtMs nowMs

                updated : ChangeOrder
                updated =
                    { order | stage = nextStage }

                justFinished : Bool
                justFinished =
                    isInFlight order.stage && nextStage == OrderReady
            in
            ( updated :: accOrders
            , if justFinished then
                updated :: accReady

              else
                accReady
            )

        folded : ( List ChangeOrder, List ChangeOrder )
        folded =
            List.foldl step ( [], [] ) orders
    in
    { orders = List.reverse (Tuple.first folded)
    , newlyReady = List.reverse (Tuple.second folded)
    }


forRepo : String -> List ChangeOrder -> List ChangeOrder
forRepo repo orders =
    let
        key : String
        key =
            String.toLower repo
    in
    List.filter (\order -> String.toLower order.repo == key) orders


activeForRepo : String -> List ChangeOrder -> Maybe ChangeOrder
activeForRepo repo orders =
    let
        repoOrders : List ChangeOrder
        repoOrders =
            forRepo repo orders
    in
    case List.filter (\order -> isInFlight order.stage) repoOrders of
        firstInFlight :: _ ->
            Just firstInFlight

        [] ->
            List.head repoOrders


stageShortLabel : OrderStage -> String
stageShortLabel stage =
    case stage of
        Queued ->
            "Queued…"

        Coding ->
            "Coding…"

        BuildingApk ->
            "Building…"

        OrderReady ->
            "Change ready"


stageDetailLabel : OrderStage -> String
stageDetailLabel stage =
    case stage of
        Queued ->
            "Dispatching order to repo agent…"

        Coding ->
            "Editing code & running strict checks…"

        BuildingApk ->
            "Compiling & signing Android APK…"

        OrderReady ->
            "Mock build ready (backend hookup next)"


stageStepIndex : OrderStage -> Int
stageStepIndex stage =
    case stage of
        Queued ->
            1

        Coding ->
            2

        BuildingApk ->
            3

        OrderReady ->
            4
