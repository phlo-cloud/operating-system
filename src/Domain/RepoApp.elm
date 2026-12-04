module Domain.RepoApp exposing
    ( ApkAsset
    , DownloadProgress
    , DownloadStage(..)
    , OsUpdateStatus
    , ReleaseInfo
    , RepoApp
    , RepoAppStatus(..)
    , formatBytes
    , initialMonogram
    , osRepoSlug
    , osVersionDeltaText
    , progressPercent
    , stageLabel
    , versionDeltaText
    )


type RepoAppStatus
    = InstalledUpToDate
    | UpdateAvailable
    | AwaitingConfirmation
    | NotInstalled


type DownloadStage
    = Idle
    | FetchingRelease
    | Downloading
    | Inspecting


type alias ApkAsset =
    { id : Int
    , name : String
    , size : Int
    , downloadUrl : String
    , updatedAt : String
    }


type alias ReleaseInfo =
    { tagName : String
    , name : String
    , body : String
    , publishedAt : String
    , htmlUrl : String
    , prerelease : Bool
    , apkAsset : ApkAsset
    }


type alias RepoApp =
    { repo : String
    , displayName : String
    , packageName : Maybe String
    , iconDataUrl : Maybe String
    , status : RepoAppStatus
    , hasUpdate : Bool
    , isInstalled : Bool
    , installedReleaseTag : Maybe String
    , installedVersionName : Maybe String
    , latestRelease : Maybe ReleaseInfo
    , lastCheckedAt : Maybe String
    , lastCheckError : Maybe String
    , pendingReleaseTag : Maybe String
    }


type alias DownloadProgress =
    { repo : String
    , stage : DownloadStage
    , downloadedBytes : Int
    , totalBytes : Int
    }


type alias OsUpdateStatus =
    { hasUpdate : Bool
    , currentVersion : Maybe String
    , latestRelease : Maybe ReleaseInfo
    }


osRepoSlug : String
osRepoSlug =
    "phlo-cloud/operating-system"


osVersionDeltaText : OsUpdateStatus -> String
osVersionDeltaText status =
    case ( status.currentVersion, status.latestRelease ) of
        ( Just current, Just latest ) ->
            current ++ " → " ++ latest.tagName

        ( Nothing, Just latest ) ->
            latest.tagName

        ( Just current, Nothing ) ->
            current

        ( Nothing, Nothing ) ->
            "New OS release"


progressPercent : DownloadProgress -> Maybe Int
progressPercent progress =
    if progress.totalBytes <= 0 then
        Nothing

    else
        Just (clamp 0 100 (round (toFloat progress.downloadedBytes * 100 / toFloat progress.totalBytes)))


stageLabel : DownloadStage -> String
stageLabel stage =
    case stage of
        Idle ->
            ""

        FetchingRelease ->
            "Fetching latest GitHub release…"

        Downloading ->
            "Downloading APK…"

        Inspecting ->
            "Verifying APK package…"


versionDeltaText : RepoApp -> String
versionDeltaText app =
    case ( app.installedReleaseTag, app.latestRelease ) of
        ( Just current, Just latest ) ->
            if current == latest.tagName then
                current ++ " → updated build"

            else
                current ++ " → " ++ latest.tagName

        ( Nothing, Just latest ) ->
            latest.tagName

        ( Just current, Nothing ) ->
            current

        ( Nothing, Nothing ) ->
            "New release"


formatBytes : Int -> String
formatBytes bytes =
    if bytes <= 0 then
        "0 B"

    else if bytes < 1024 then
        String.fromInt bytes ++ " B"

    else if bytes < 1024 * 1024 then
        String.fromInt (bytes // 1024) ++ " KB"

    else
        let
            tenthsMb : Int
            tenthsMb =
                round (toFloat bytes * 10 / (1024 * 1024))

            whole : Int
            whole =
                tenthsMb // 10

            frac : Int
            frac =
                modBy 10 tenthsMb
        in
        String.fromInt whole ++ "." ++ String.fromInt frac ++ " MB"


initialMonogram : String -> String
initialMonogram label =
    let
        trimmed : String
        trimmed =
            String.trim label
    in
    if String.isEmpty trimmed then
        "?"

    else
        String.toUpper (String.left 2 trimmed)
