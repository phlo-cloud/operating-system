module Domain.Settings exposing (LauncherStatus)


type alias LauncherStatus =
    { isAndroid : Bool
    , isDefaultHome : Bool
    , canRequestPackageInstalls : Bool
    , primaryAbi : String
    , supportedAbis : List String
    }
