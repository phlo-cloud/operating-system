module Domain.DeviceApp exposing
    ( DeviceApp
    , matchesQuery
    )


type alias DeviceApp =
    { packageName : String
    , label : String
    , versionName : Maybe String
    , versionCode : Int
    , iconDataUrl : Maybe String
    }


matchesQuery : String -> DeviceApp -> Bool
matchesQuery rawQuery app =
    let
        query : String
        query =
            String.toLower (String.trim rawQuery)
    in
    String.isEmpty query
        || String.contains query (String.toLower app.label)
        || String.contains query (String.toLower app.packageName)
