module Codec exposing
    ( BackendEvent(..)
    , InstallResult
    , OsSnapshot
    , decodeBackendEvent
    , encodeAgentMessage
    , encodeCommand
    )

import Domain.Catalogue as Catalogue exposing (AgentMessage, AgentReply, CatalogueEntry)
import Domain.DeviceApp exposing (DeviceApp)
import Domain.RepoApp
    exposing
        ( ApkAsset
        , DownloadProgress
        , DownloadStage(..)
        , OsUpdateStatus
        , ReleaseInfo
        , RepoApp
        , RepoAppStatus(..)
        )
import Domain.Settings exposing (LauncherStatus)
import Json.Decode as Decode exposing (Decoder)
import Json.Encode as Encode


type alias OsSnapshot =
    { repoApps : List RepoApp
    , deviceApps : List DeviceApp
    , launcherStatus : LauncherStatus
    , hasGithubToken : Bool
    , hasOpenrouterKey : Bool
    , catalogue : List CatalogueEntry
    , updatesAvailableCount : Int
    , osUpdate : OsUpdateStatus
    }


type alias InstallResult =
    { snapshot : OsSnapshot
    , installStatus : String
    , message : String
    }


type BackendEvent
    = SnapshotReceived String OsSnapshot
    | InstallCompleted String InstallResult
    | AgentReplyReceived AgentReply
    | AckReceived
    | CommandFailed String String
    | DownloadProgressReceived DownloadProgress
    | PackagesChanged
    | AppResumed
    | SystemThemeChanged Bool
    | AppLongPressed String


encodeAgentMessage : AgentMessage -> Encode.Value
encodeAgentMessage msg =
    Encode.object
        [ ( "role", Encode.string (Catalogue.roleToString msg.role) )
        , ( "content", Encode.string msg.content )
        ]


encodeCommand : String -> String -> String -> List ( String, Encode.Value ) -> Encode.Value
encodeCommand requestId replyKind command args =
    Encode.object
        [ ( "requestId", Encode.string requestId )
        , ( "replyKind", Encode.string replyKind )
        , ( "command", Encode.string command )
        , ( "args", Encode.object args )
        ]


decodeBackendEvent : Decoder BackendEvent
decodeBackendEvent =
    Decode.field "kind" Decode.string
        |> Decode.andThen decodeByKind


decodeByKind : String -> Decoder BackendEvent
decodeByKind kind =
    case kind of
        "snapshot" ->
            Decode.field "payload"
                (Decode.map2 SnapshotReceived
                    (Decode.field "requestId" Decode.string)
                    (Decode.field "data" snapshotDecoder)
                )

        "installResult" ->
            Decode.field "payload"
                (Decode.map2 InstallCompleted
                    (Decode.field "requestId" Decode.string)
                    (Decode.field "data" installResultDecoder)
                )

        "agentReply" ->
            Decode.field "payload"
                (Decode.map AgentReplyReceived
                    (Decode.field "data" agentReplyDecoder)
                )

        "ack" ->
            Decode.succeed AckReceived

        "commandError" ->
            Decode.field "payload"
                (Decode.map2 CommandFailed
                    (Decode.field "requestId" Decode.string)
                    (Decode.field "message" Decode.string)
                )

        "downloadProgress" ->
            Decode.field "payload" (Decode.map DownloadProgressReceived downloadProgressDecoder)

        "packagesChanged" ->
            Decode.succeed PackagesChanged

        "appResumed" ->
            Decode.succeed AppResumed

        "systemThemeChanged" ->
            Decode.field "payload"
                (Decode.map SystemThemeChanged (Decode.field "isDark" Decode.bool))

        "appLongPressed" ->
            Decode.field "payload"
                (Decode.map AppLongPressed (Decode.field "repo" Decode.string))

        other ->
            Decode.fail ("Unknown backend event kind: " ++ other)


snapshotDecoder : Decoder OsSnapshot
snapshotDecoder =
    Decode.succeed OsSnapshot
        |> andMap (Decode.field "repoApps" (Decode.list repoAppDecoder))
        |> andMap (Decode.field "deviceApps" (Decode.list deviceAppDecoder))
        |> andMap (Decode.field "launcherStatus" launcherStatusDecoder)
        |> andMap (Decode.field "hasGithubToken" Decode.bool)
        |> andMap
            (Decode.oneOf
                [ Decode.field "hasOpenrouterKey" Decode.bool
                , Decode.succeed False
                ]
            )
        |> andMap
            (Decode.oneOf
                [ Decode.field "catalogue" (Decode.list catalogueEntryDecoder)
                , Decode.succeed []
                ]
            )
        |> andMap (Decode.field "updatesAvailableCount" Decode.int)
        |> andMap
            (Decode.oneOf
                [ Decode.field "osUpdate" osUpdateDecoder
                , Decode.succeed
                    { hasUpdate = False
                    , currentVersion = Nothing
                    , latestRelease = Nothing
                    }
                ]
            )


catalogueEntryDecoder : Decoder CatalogueEntry
catalogueEntryDecoder =
    Decode.map3 CatalogueEntry
        (Decode.field "title" Decode.string)
        (Decode.field "description" Decode.string)
        (Decode.field "github" Decode.string)


agentReplyDecoder : Decoder AgentReply
agentReplyDecoder =
    Decode.map2 AgentReply
        (Decode.field "reply" Decode.string)
        (Decode.field "model" Decode.string)


osUpdateDecoder : Decoder OsUpdateStatus
osUpdateDecoder =
    Decode.map3 OsUpdateStatus
        (Decode.field "hasUpdate" Decode.bool)
        (Decode.field "currentVersion" (Decode.nullable Decode.string))
        (Decode.field "latestRelease" (Decode.nullable releaseInfoDecoder))


installResultDecoder : Decoder InstallResult
installResultDecoder =
    Decode.map3 InstallResult
        (Decode.field "snapshot" snapshotDecoder)
        (Decode.field "installStatus" Decode.string)
        (Decode.field "message" Decode.string)


launcherStatusDecoder : Decoder LauncherStatus
launcherStatusDecoder =
    Decode.map5 LauncherStatus
        (Decode.field "isAndroid" Decode.bool)
        (Decode.field "isDefaultHome" Decode.bool)
        (Decode.field "canRequestPackageInstalls" Decode.bool)
        (Decode.field "primaryAbi" Decode.string)
        (Decode.field "supportedAbis" (Decode.list Decode.string))


deviceAppDecoder : Decoder DeviceApp
deviceAppDecoder =
    Decode.map5 DeviceApp
        (Decode.field "packageName" Decode.string)
        (Decode.field "label" Decode.string)
        (Decode.field "versionName" (Decode.nullable Decode.string))
        (Decode.field "versionCode" Decode.int)
        (Decode.field "iconDataUrl" (Decode.nullable Decode.string))


repoAppDecoder : Decoder RepoApp
repoAppDecoder =
    Decode.succeed RepoApp
        |> andMap (Decode.field "repo" Decode.string)
        |> andMap (Decode.field "displayName" Decode.string)
        |> andMap (Decode.field "packageName" (Decode.nullable Decode.string))
        |> andMap (Decode.field "iconDataUrl" (Decode.nullable Decode.string))
        |> andMap (Decode.field "status" repoAppStatusDecoder)
        |> andMap (Decode.field "hasUpdate" Decode.bool)
        |> andMap (Decode.field "isInstalled" Decode.bool)
        |> andMap (Decode.field "installedReleaseTag" (Decode.nullable Decode.string))
        |> andMap (Decode.field "installedVersionName" (Decode.nullable Decode.string))
        |> andMap (Decode.field "latestRelease" (Decode.nullable releaseInfoDecoder))
        |> andMap (Decode.field "lastCheckedAt" (Decode.nullable Decode.string))
        |> andMap (Decode.field "lastCheckError" (Decode.nullable Decode.string))
        |> andMap (Decode.field "pendingReleaseTag" (Decode.nullable Decode.string))


repoAppStatusDecoder : Decoder RepoAppStatus
repoAppStatusDecoder =
    Decode.string
        |> Decode.andThen
            (\raw ->
                case raw of
                    "installed_up_to_date" ->
                        Decode.succeed InstalledUpToDate

                    "update_available" ->
                        Decode.succeed UpdateAvailable

                    "awaiting_confirmation" ->
                        Decode.succeed AwaitingConfirmation

                    "not_installed" ->
                        Decode.succeed NotInstalled

                    other ->
                        Decode.fail ("Unknown RepoAppStatus: " ++ other)
            )


releaseInfoDecoder : Decoder ReleaseInfo
releaseInfoDecoder =
    Decode.map7 ReleaseInfo
        (Decode.field "tagName" Decode.string)
        (Decode.field "name" Decode.string)
        (Decode.field "body" Decode.string)
        (Decode.field "publishedAt" Decode.string)
        (Decode.field "htmlUrl" Decode.string)
        (Decode.field "prerelease" Decode.bool)
        (Decode.field "apkAsset" apkAssetDecoder)


apkAssetDecoder : Decoder ApkAsset
apkAssetDecoder =
    Decode.map5 ApkAsset
        (Decode.field "id" Decode.int)
        (Decode.field "name" Decode.string)
        (Decode.field "size" Decode.int)
        (Decode.field "downloadUrl" Decode.string)
        (Decode.field "updatedAt" Decode.string)


downloadProgressDecoder : Decoder DownloadProgress
downloadProgressDecoder =
    Decode.map4 DownloadProgress
        (Decode.field "repo" Decode.string)
        (Decode.field "stage" downloadStageDecoder)
        (Decode.field "downloadedBytes" Decode.int)
        (Decode.field "totalBytes" Decode.int)


downloadStageDecoder : Decoder DownloadStage
downloadStageDecoder =
    Decode.string
        |> Decode.map
            (\raw ->
                case raw of
                    "fetching_release" ->
                        FetchingRelease

                    "downloading" ->
                        Downloading

                    "inspecting" ->
                        Inspecting

                    _ ->
                        Idle
            )


andMap : Decoder a -> Decoder (a -> b) -> Decoder b
andMap =
    Decode.map2 (|>)
