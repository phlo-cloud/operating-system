port module Ports exposing
    ( addRepoApp
    , checkAllUpdates
    , dismissSetupChecklist
    , fetchCatalogue
    , getCachedSnapshot
    , getSnapshot
    , installOrUpdateRepoApp
    , installOsUpdate
    , launchApp
    , onBackendMessage
    , openAppInfo
    , openHomeSettings
    , openInstallPermissionSettings
    , refreshDeviceApps
    , removeRepoApp
    , sendAgentChat
    , setGithubToken
    , setOpenrouterApiKey
    , setTheme
    , uninstallApp
    )

import Codec
import Domain.Catalogue exposing (AgentMessage)
import Json.Decode as Decode
import Json.Encode as Encode


port sendCommand : Encode.Value -> Cmd msg


port applyTheme : Encode.Value -> Cmd msg


port saveChecklistDismissed : Bool -> Cmd msg


port onBackendMessage : (Decode.Value -> msg) -> Sub msg


dismissSetupChecklist : Cmd msg
dismissSetupChecklist =
    saveChecklistDismissed True


setTheme : String -> String -> Cmd msg
setTheme preference resolved =
    applyTheme
        (Encode.object
            [ ( "preference", Encode.string preference )
            , ( "resolved", Encode.string resolved )
            ]
        )


getCachedSnapshot : String -> Cmd msg
getCachedSnapshot requestId =
    sendCommand (Codec.encodeCommand requestId "snapshot" "get_cached_snapshot" [])


getSnapshot : String -> Cmd msg
getSnapshot requestId =
    sendCommand (Codec.encodeCommand requestId "snapshot" "get_snapshot" [])


refreshDeviceApps : String -> Cmd msg
refreshDeviceApps requestId =
    sendCommand (Codec.encodeCommand requestId "snapshot" "refresh_device_apps" [])


addRepoApp : String -> String -> Cmd msg
addRepoApp requestId repo =
    sendCommand
        (Codec.encodeCommand requestId
            "installResult"
            "add_repo_app"
            [ ( "repo", Encode.string repo ) ]
        )


installOrUpdateRepoApp : String -> String -> Cmd msg
installOrUpdateRepoApp requestId repo =
    sendCommand
        (Codec.encodeCommand requestId
            "installResult"
            "install_or_update_repo_app"
            [ ( "repo", Encode.string repo ) ]
        )


installOsUpdate : String -> Cmd msg
installOsUpdate requestId =
    sendCommand
        (Codec.encodeCommand requestId
            "installResult"
            "install_os_update"
            []
        )


checkAllUpdates : String -> Cmd msg
checkAllUpdates requestId =
    sendCommand (Codec.encodeCommand requestId "snapshot" "check_all_updates" [])


removeRepoApp : String -> String -> Cmd msg
removeRepoApp requestId repo =
    sendCommand
        (Codec.encodeCommand requestId
            "snapshot"
            "remove_repo_app"
            [ ( "repo", Encode.string repo ) ]
        )


setGithubToken : String -> Maybe String -> Cmd msg
setGithubToken requestId maybeToken =
    let
        encodedToken : Encode.Value
        encodedToken =
            case maybeToken of
                Just token ->
                    Encode.string token

                Nothing ->
                    Encode.null
    in
    sendCommand
        (Codec.encodeCommand requestId
            "snapshot"
            "set_github_token"
            [ ( "token", encodedToken ) ]
        )


setOpenrouterApiKey : String -> Maybe String -> Cmd msg
setOpenrouterApiKey requestId maybeKey =
    let
        encodedKey : Encode.Value
        encodedKey =
            case maybeKey of
                Just key ->
                    Encode.string key

                Nothing ->
                    Encode.null
    in
    sendCommand
        (Codec.encodeCommand requestId
            "snapshot"
            "set_openrouter_api_key"
            [ ( "apiKey", encodedKey ) ]
        )


fetchCatalogue : String -> Cmd msg
fetchCatalogue requestId =
    sendCommand (Codec.encodeCommand requestId "snapshot" "fetch_catalogue" [])


sendAgentChat : String -> List AgentMessage -> Cmd msg
sendAgentChat requestId messages =
    sendCommand
        (Codec.encodeCommand requestId
            "agentReply"
            "agent_chat"
            [ ( "messages", Encode.list Codec.encodeAgentMessage messages ) ]
        )


launchApp : String -> String -> Cmd msg
launchApp requestId packageName =
    sendCommand
        (Codec.encodeCommand requestId
            "ack"
            "launch_app"
            [ ( "packageName", Encode.string packageName ) ]
        )


openHomeSettings : String -> Cmd msg
openHomeSettings requestId =
    sendCommand (Codec.encodeCommand requestId "ack" "open_home_settings" [])


openInstallPermissionSettings : String -> Cmd msg
openInstallPermissionSettings requestId =
    sendCommand (Codec.encodeCommand requestId "ack" "open_install_permission_settings" [])


openAppInfo : String -> String -> Cmd msg
openAppInfo requestId packageName =
    sendCommand
        (Codec.encodeCommand requestId
            "ack"
            "open_app_info"
            [ ( "packageName", Encode.string packageName ) ]
        )


uninstallApp : String -> String -> Cmd msg
uninstallApp requestId packageName =
    sendCommand
        (Codec.encodeCommand requestId
            "ack"
            "uninstall_app"
            [ ( "packageName", Encode.string packageName ) ]
        )
