module Main exposing (Flags, Model, Msg, Overlay, Toast, ToastKind, main)

import Browser
import Codec exposing (BackendEvent(..), OsSnapshot)
import Dict exposing (Dict)
import Domain.Catalogue exposing (AgentMessage, AgentRole(..), CatalogueEntry)
import Domain.ChangeOrder as ChangeOrder exposing (ChangeOrder, OrderStage(..))
import Domain.DeviceApp exposing (DeviceApp)
import Domain.RepoApp as RepoApp exposing (DownloadProgress, DownloadStage(..), OsUpdateStatus, RepoApp)
import Domain.RepoSlug as RepoSlug
import Domain.Settings exposing (LauncherStatus)
import Domain.Theme as Theme exposing (ThemePreference)
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Json.Decode as Decode
import Ports
import Time
import View.AppMenuModal as AppMenuModal exposing (AddSheetMode(..), PopoverMode(..))
import View.DeviceDrawer as DeviceDrawer
import View.Home as Home
import View.Icons as Icons
import View.OsUpdateModal as OsUpdateModal
import View.SettingsModal as SettingsModal


type alias Flags =
    { nowMs : Int
    , tzOffsetMinutes : Int
    , themePreference : String
    , systemPrefersDark : Bool
    , checklistDismissed : Bool
    }


type Overlay
    = NoOverlay
    | DeviceDrawerOverlay
    | SettingsOverlay
    | AddRepoOverlay AddSheetMode
    | AppPopoverOverlay String PopoverMode
    | OsUpdateOverlay


type ToastKind
    = InfoToast
    | ErrorToast


type alias Toast =
    { kind : ToastKind
    , message : String
    }


type alias Model =
    { now : Time.Posix
    , zone : Time.Zone
    , repoApps : List RepoApp
    , deviceApps : List DeviceApp
    , launcherStatus : LauncherStatus
    , hasGithubToken : Bool
    , hasOpenrouterKey : Bool
    , catalogue : List CatalogueEntry
    , isLoadingCatalogue : Bool
    , updatesAvailableCount : Int
    , osUpdate : OsUpdateStatus
    , dismissedOsUpdateTag : Maybe String
    , isUpdatingOs : Bool
    , repoInput : String
    , repoInputTouched : Bool
    , installingRepo : Maybe String
    , drawerQuery : String
    , tokenInput : String
    , openrouterKeyInput : String
    , agentMessages : List AgentMessage
    , agentDraft : String
    , isAgentThinking : Bool
    , agentModel : Maybe String
    , overlay : Overlay
    , activeDownloads : Dict String DownloadProgress
    , changeOrders : List ChangeOrder
    , orderDraft : String
    , nextOrderId : Int
    , isCheckingUpdates : Bool
    , isAddingRepo : Bool
    , themePreference : ThemePreference
    , systemPrefersDark : Bool
    , checklistDismissed : Bool
    , toast : Maybe Toast
    , nextReqId : Int
    }


type Msg
    = Tick Time.Posix
    | OrderProgressTick Time.Posix
    | BackendMessage Decode.Value
    | OpenAddRepoOverlay
    | SwitchAddSheetMode AddSheetMode
    | RefreshCatalogueClicked
    | InstallCatalogueApp String
    | QuickAddExampleRepo String
    | RepoInputChanged String
    | AddRepoSubmitted
    | AgentDraftChanged String
    | UseAgentPrompt String
    | SendAgentMessage
    | ClearAgentChat
    | OpenAppMenu String
    | OpenOrderComposer String
    | SwitchPopoverMode PopoverMode
    | OrderDraftChanged String
    | UseOrderSuggestion String
    | SubmitMockOrder
    | DismissMockOrder Int
    | OpenOsUpdateModal
    | DismissOsUpdateModal
    | InstallOsUpdateClicked
    | CheckUpdatesClicked
    | OpenDeviceDrawer
    | CloseOverlay
    | DrawerQueryChanged String
    | OpenSettings
    | OpenHomeSettings
    | OpenInstallPermissions
    | TokenInputChanged String
    | SaveTokenSubmitted
    | ClearTokenClicked
    | OpenrouterKeyInputChanged String
    | SaveOpenrouterKeySubmitted
    | ClearOpenrouterKeyClicked
    | LaunchAppClicked String
    | InstallOrUpdateRepoClicked String
    | RemoveRepoClicked String
    | OpenAppInfoClicked String
    | UninstallAppClicked String
    | SelectThemePreference ThemePreference
    | DismissSetupChecklist
    | DismissToast


main : Program Flags Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , subscriptions = subscriptions
        , view = view
        }


init : Flags -> ( Model, Cmd Msg )
init flags =
    let
        initialModel : Model
        initialModel =
            { now = Time.millisToPosix flags.nowMs
            , zone = Time.customZone flags.tzOffsetMinutes []
            , repoApps = []
            , deviceApps = []
            , launcherStatus =
                { isAndroid = False
                , isDefaultHome = False
                , canRequestPackageInstalls = False
                , primaryAbi = "arm64-v8a"
                , supportedAbis = []
                }
            , hasGithubToken = False
            , hasOpenrouterKey = False
            , catalogue = []
            , isLoadingCatalogue = False
            , updatesAvailableCount = 0
            , osUpdate =
                { hasUpdate = False
                , currentVersion = Nothing
                , latestRelease = Nothing
                }
            , dismissedOsUpdateTag = Nothing
            , isUpdatingOs = False
            , repoInput = ""
            , repoInputTouched = False
            , installingRepo = Nothing
            , drawerQuery = ""
            , tokenInput = ""
            , openrouterKeyInput = ""
            , agentMessages = []
            , agentDraft = ""
            , isAgentThinking = False
            , agentModel = Nothing
            , overlay = NoOverlay
            , activeDownloads = Dict.empty
            , changeOrders = []
            , orderDraft = ""
            , nextOrderId = 1
            , isCheckingUpdates = True
            , isAddingRepo = False
            , themePreference = Theme.parsePreference flags.themePreference
            , systemPrefersDark = flags.systemPrefersDark
            , checklistDismissed = flags.checklistDismissed
            , toast = Nothing
            , nextReqId = 2
            }
    in
    ( initialModel
    , Cmd.batch
        [ Ports.getCachedSnapshot "init-cached"
        , Ports.getSnapshot "init-snapshot"
        , Ports.checkAllUpdates "init-check-updates"
        ]
    )


subscriptions : Model -> Sub Msg
subscriptions model =
    Sub.batch
        [ Time.every 15000 Tick
        , if ChangeOrder.hasAnyInFlight model.changeOrders then
            Time.every 1000 OrderProgressTick

          else
            Sub.none
        , Ports.onBackendMessage BackendMessage
        ]


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        Tick newTime ->
            ( advanceOrdersWithTime newTime model, Cmd.none )

        OrderProgressTick newTime ->
            ( advanceOrdersWithTime newTime model, Cmd.none )

        BackendMessage rawValue ->
            case Decode.decodeValue Codec.decodeBackendEvent rawValue of
                Ok event ->
                    handleBackendEvent event model

                Err decodeErr ->
                    ( { model
                        | toast =
                            Just
                                { kind = ErrorToast
                                , message = "Bridge decode error: " ++ Decode.errorToString decodeErr
                                }
                      }
                    , Cmd.none
                    )

        OpenAddRepoOverlay ->
            ( { model
                | overlay = AddRepoOverlay CatalogueMode
                , isLoadingCatalogue = True
                , nextReqId = model.nextReqId + 1
              }
            , Ports.fetchCatalogue ("catalogue-" ++ String.fromInt model.nextReqId)
            )

        SwitchAddSheetMode nextMode ->
            ( { model | overlay = AddRepoOverlay nextMode }, Cmd.none )

        RefreshCatalogueClicked ->
            ( { model
                | isLoadingCatalogue = True
                , nextReqId = model.nextReqId + 1
              }
            , Ports.fetchCatalogue ("catalogue-" ++ String.fromInt model.nextReqId)
            )

        InstallCatalogueApp repo ->
            let
                reqId : String
                reqId =
                    "add-" ++ String.fromInt model.nextReqId
            in
            ( { model
                | isAddingRepo = True
                , installingRepo = Just repo
                , nextReqId = model.nextReqId + 1
                , toast = Nothing
              }
            , Ports.addRepoApp reqId repo
            )

        QuickAddExampleRepo example ->
            ( { model
                | overlay = AddRepoOverlay CatalogueMode
                , repoInput = example
                , repoInputTouched = True
                , isLoadingCatalogue = True
                , nextReqId = model.nextReqId + 1
              }
            , Ports.fetchCatalogue ("catalogue-" ++ String.fromInt model.nextReqId)
            )

        RepoInputChanged value ->
            ( { model
                | repoInput = value
                , repoInputTouched = True
              }
            , Cmd.none
            )

        AddRepoSubmitted ->
            case RepoSlug.parse model.repoInput of
                Ok slug ->
                    let
                        slugText : String
                        slugText =
                            RepoSlug.toString slug

                        reqId : String
                        reqId =
                            "add-" ++ String.fromInt model.nextReqId
                    in
                    ( { model
                        | isAddingRepo = True
                        , installingRepo = Just slugText
                        , nextReqId = model.nextReqId + 1
                        , toast = Nothing
                      }
                    , Ports.addRepoApp reqId slugText
                    )

                Err errMsg ->
                    ( { model
                        | repoInputTouched = True
                        , toast = Just { kind = ErrorToast, message = errMsg }
                      }
                    , Cmd.none
                    )

        AgentDraftChanged draft ->
            ( { model | agentDraft = draft }, Cmd.none )

        UseAgentPrompt promptText ->
            ( { model | agentDraft = promptText }, Cmd.none )

        SendAgentMessage ->
            let
                trimmed : String
                trimmed =
                    String.trim model.agentDraft
            in
            if String.isEmpty trimmed || model.isAgentThinking then
                ( model, Cmd.none )

            else
                let
                    nextMessages : List AgentMessage
                    nextMessages =
                        model.agentMessages ++ [ { role = UserRole, content = trimmed } ]

                    reqId : String
                    reqId =
                        "agent-" ++ String.fromInt model.nextReqId
                in
                ( { model
                    | agentMessages = nextMessages
                    , agentDraft = ""
                    , isAgentThinking = True
                    , nextReqId = model.nextReqId + 1
                    , toast = Nothing
                  }
                , Ports.sendAgentChat reqId nextMessages
                )

        ClearAgentChat ->
            ( { model
                | agentMessages = []
                , agentDraft = ""
                , isAgentThinking = False
              }
            , Cmd.none
            )

        OpenAppMenu repo ->
            ( { model
                | overlay = AppPopoverOverlay repo QuickMenuMode
              }
            , Cmd.none
            )

        OpenOrderComposer repo ->
            let
                nextDraft : String
                nextDraft =
                    case model.overlay of
                        AppPopoverOverlay prevRepo _ ->
                            if String.toLower prevRepo == String.toLower repo then
                                model.orderDraft

                            else
                                ""

                        _ ->
                            ""
            in
            ( { model
                | overlay = AppPopoverOverlay repo OrderComposerMode
                , orderDraft = nextDraft
              }
            , Cmd.none
            )

        SwitchPopoverMode nextMode ->
            case model.overlay of
                AppPopoverOverlay repo _ ->
                    ( { model | overlay = AppPopoverOverlay repo nextMode }, Cmd.none )

                _ ->
                    ( model, Cmd.none )

        OrderDraftChanged draft ->
            ( { model | orderDraft = draft }, Cmd.none )

        UseOrderSuggestion suggestion ->
            ( { model | orderDraft = suggestion }, Cmd.none )

        SubmitMockOrder ->
            case model.overlay of
                AppPopoverOverlay repo _ ->
                    let
                        trimmed : String
                        trimmed =
                            String.trim model.orderDraft
                    in
                    if String.isEmpty trimmed then
                        ( model, Cmd.none )

                    else
                        let
                            newOrder : ChangeOrder
                            newOrder =
                                { id = model.nextOrderId
                                , repo = repo
                                , prompt = trimmed
                                , createdAtMs = Time.posixToMillis model.now
                                , stage = Queued
                                }

                            appLabel : String
                            appLabel =
                                findAppDisplayName repo model.repoApps
                        in
                        ( { model
                            | changeOrders = newOrder :: model.changeOrders
                            , orderDraft = ""
                            , nextOrderId = model.nextOrderId + 1
                            , overlay = AppPopoverOverlay repo QuickMenuMode
                            , toast =
                                Just
                                    { kind = InfoToast
                                    , message = "✦ Order queued for " ++ appLabel
                                    }
                          }
                        , Cmd.none
                        )

                _ ->
                    ( model, Cmd.none )

        DismissMockOrder orderId ->
            ( { model
                | changeOrders = List.filter (\order -> order.id /= orderId) model.changeOrders
              }
            , Cmd.none
            )

        OpenOsUpdateModal ->
            ( { model | overlay = OsUpdateOverlay }, Cmd.none )

        DismissOsUpdateModal ->
            let
                latestTag : Maybe String
                latestTag =
                    Maybe.map .tagName model.osUpdate.latestRelease
            in
            ( { model
                | overlay = NoOverlay
                , dismissedOsUpdateTag = latestTag
              }
            , Cmd.none
            )

        InstallOsUpdateClicked ->
            let
                reqId : String
                reqId =
                    "os-update-" ++ String.fromInt model.nextReqId
            in
            ( { model
                | isUpdatingOs = True
                , nextReqId = model.nextReqId + 1
                , toast = Nothing
              }
            , Ports.installOsUpdate reqId
            )

        CheckUpdatesClicked ->
            let
                reqId : String
                reqId =
                    "check-" ++ String.fromInt model.nextReqId
            in
            ( { model
                | isCheckingUpdates = True
                , nextReqId = model.nextReqId + 1
              }
            , Ports.checkAllUpdates reqId
            )

        OpenDeviceDrawer ->
            ( { model
                | overlay = DeviceDrawerOverlay
                , drawerQuery = ""
                , nextReqId = model.nextReqId + 1
              }
            , Ports.refreshDeviceApps ("drawer-" ++ String.fromInt model.nextReqId)
            )

        OpenSettings ->
            ( { model
                | overlay = SettingsOverlay
                , tokenInput = ""
                , openrouterKeyInput = ""
              }
            , Ports.getSnapshot ("settings-" ++ String.fromInt model.nextReqId)
            )

        CloseOverlay ->
            ( { model | overlay = NoOverlay }, Cmd.none )

        DrawerQueryChanged query ->
            ( { model | drawerQuery = query }, Cmd.none )

        OpenHomeSettings ->
            ( { model | nextReqId = model.nextReqId + 1 }
            , Ports.openHomeSettings ("home-" ++ String.fromInt model.nextReqId)
            )

        OpenInstallPermissions ->
            ( { model | nextReqId = model.nextReqId + 1 }
            , Ports.openInstallPermissionSettings ("perm-" ++ String.fromInt model.nextReqId)
            )

        TokenInputChanged value ->
            ( { model | tokenInput = value }, Cmd.none )

        SaveTokenSubmitted ->
            let
                trimmed : String
                trimmed =
                    String.trim model.tokenInput
            in
            if String.isEmpty trimmed then
                ( model, Cmd.none )

            else
                ( { model
                    | tokenInput = ""
                    , nextReqId = model.nextReqId + 1
                    , toast = Just { kind = InfoToast, message = "GitHub token saved." }
                  }
                , Ports.setGithubToken ("token-" ++ String.fromInt model.nextReqId) (Just trimmed)
                )

        ClearTokenClicked ->
            ( { model
                | tokenInput = ""
                , nextReqId = model.nextReqId + 1
                , toast = Just { kind = InfoToast, message = "GitHub token removed." }
              }
            , Ports.setGithubToken ("token-clear-" ++ String.fromInt model.nextReqId) Nothing
            )

        OpenrouterKeyInputChanged value ->
            ( { model | openrouterKeyInput = value }, Cmd.none )

        SaveOpenrouterKeySubmitted ->
            let
                trimmed : String
                trimmed =
                    String.trim model.openrouterKeyInput
            in
            if String.isEmpty trimmed then
                ( model, Cmd.none )

            else
                ( { model
                    | openrouterKeyInput = ""
                    , nextReqId = model.nextReqId + 1
                    , toast = Just { kind = InfoToast, message = "OpenRouter API key saved." }
                  }
                , Ports.setOpenrouterApiKey ("openrouter-" ++ String.fromInt model.nextReqId) (Just trimmed)
                )

        ClearOpenrouterKeyClicked ->
            ( { model
                | openrouterKeyInput = ""
                , nextReqId = model.nextReqId + 1
                , toast = Just { kind = InfoToast, message = "OpenRouter API key removed." }
              }
            , Ports.setOpenrouterApiKey ("openrouter-clear-" ++ String.fromInt model.nextReqId) Nothing
            )

        LaunchAppClicked packageName ->
            ( { model
                | overlay = NoOverlay
                , nextReqId = model.nextReqId + 1
              }
            , Ports.launchApp ("launch-" ++ String.fromInt model.nextReqId) packageName
            )

        InstallOrUpdateRepoClicked repo ->
            let
                reqId : String
                reqId =
                    "install-" ++ String.fromInt model.nextReqId
            in
            ( { model
                | nextReqId = model.nextReqId + 1
                , toast = Nothing
              }
            , Ports.installOrUpdateRepoApp reqId repo
            )

        RemoveRepoClicked repo ->
            let
                key : String
                key =
                    String.toLower repo
            in
            ( { model
                | nextReqId = model.nextReqId + 1
                , overlay = NoOverlay
                , changeOrders = List.filter (\order -> String.toLower order.repo /= key) model.changeOrders
              }
            , Ports.removeRepoApp ("remove-" ++ String.fromInt model.nextReqId) repo
            )

        OpenAppInfoClicked packageName ->
            ( { model
                | overlay = NoOverlay
                , nextReqId = model.nextReqId + 1
              }
            , Ports.openAppInfo ("info-" ++ String.fromInt model.nextReqId) packageName
            )

        UninstallAppClicked packageName ->
            ( { model
                | overlay = NoOverlay
                , nextReqId = model.nextReqId + 1
              }
            , Ports.uninstallApp ("uninstall-" ++ String.fromInt model.nextReqId) packageName
            )

        SelectThemePreference nextPref ->
            let
                nextResolved : Theme.ResolvedTheme
                nextResolved =
                    Theme.resolve model.systemPrefersDark nextPref
            in
            ( { model | themePreference = nextPref }
            , Ports.setTheme
                (Theme.preferenceToString nextPref)
                (Theme.resolvedToString nextResolved)
            )

        DismissSetupChecklist ->
            ( { model | checklistDismissed = True }
            , Ports.dismissSetupChecklist
            )

        DismissToast ->
            ( { model | toast = Nothing }, Cmd.none )


advanceOrdersWithTime : Time.Posix -> Model -> Model
advanceOrdersWithTime newTime model =
    let
        advanced : { orders : List ChangeOrder, newlyReady : List ChangeOrder }
        advanced =
            ChangeOrder.advanceAll (Time.posixToMillis newTime) model.changeOrders

        readyToast : Maybe Toast
        readyToast =
            case advanced.newlyReady of
                firstReady :: _ ->
                    Just
                        { kind = InfoToast
                        , message = "✦ Change ready for " ++ findAppDisplayName firstReady.repo model.repoApps ++ " (mocked)"
                        }

                [] ->
                    model.toast
    in
    { model
        | now = newTime
        , changeOrders = advanced.orders
        , toast = readyToast
    }


findAppDisplayName : String -> List RepoApp -> String
findAppDisplayName repo apps =
    let
        key : String
        key =
            String.toLower repo
    in
    case List.filter (\app -> String.toLower app.repo == key) apps of
        found :: _ ->
            found.displayName

        [] ->
            repo


findRepoApp : String -> List RepoApp -> Maybe RepoApp
findRepoApp repo apps =
    let
        key : String
        key =
            String.toLower repo
    in
    List.filter (\app -> String.toLower app.repo == key) apps
        |> List.head


handleBackendEvent : BackendEvent -> Model -> ( Model, Cmd Msg )
handleBackendEvent event model =
    case event of
        SnapshotReceived reqId snapshot ->
            let
                updatedModel : Model
                updatedModel =
                    applySnapshot snapshot model

                finishedCheck : Bool
                finishedCheck =
                    String.startsWith "check-" reqId || reqId == "init-check-updates"

                finishedCatalogue : Bool
                finishedCatalogue =
                    String.startsWith "catalogue-" reqId

                checkToast : Maybe Toast
                checkToast =
                    if String.startsWith "check-" reqId then
                        Just
                            { kind = InfoToast
                            , message =
                                if snapshot.updatesAvailableCount == 0 then
                                    "All apps are up to date."

                                else if snapshot.updatesAvailableCount == 1 then
                                    "1 update available."

                                else
                                    String.fromInt snapshot.updatesAvailableCount ++ " updates available."
                            }

                    else
                        model.toast
            in
            ( { updatedModel
                | isCheckingUpdates =
                    if finishedCheck then
                        False

                    else
                        updatedModel.isCheckingUpdates
                , isLoadingCatalogue =
                    if finishedCatalogue then
                        False

                    else
                        updatedModel.isLoadingCatalogue
                , toast = checkToast
              }
            , Cmd.none
            )

        InstallCompleted reqId result ->
            let
                updatedModel : Model
                updatedModel =
                    applySnapshot result.snapshot model

                addedFromSheet : Bool
                addedFromSheet =
                    String.startsWith "add-" reqId

                wasOsUpdate : Bool
                wasOsUpdate =
                    String.startsWith "os-update-" reqId

                clearedInput : String
                clearedInput =
                    if addedFromSheet then
                        ""

                    else
                        updatedModel.repoInput

                nextDismissedTag : Maybe String
                nextDismissedTag =
                    if wasOsUpdate then
                        Maybe.map .tagName result.snapshot.osUpdate.latestRelease

                    else
                        updatedModel.dismissedOsUpdateTag

                isAddOverlay : Bool
                isAddOverlay =
                    case updatedModel.overlay of
                        AddRepoOverlay _ ->
                            True

                        _ ->
                            False

                nextOverlay : Overlay
                nextOverlay =
                    if (addedFromSheet && isAddOverlay) || (wasOsUpdate && updatedModel.overlay == OsUpdateOverlay) then
                        NoOverlay

                    else
                        updatedModel.overlay
            in
            ( { updatedModel
                | isAddingRepo = False
                , installingRepo = Nothing
                , isUpdatingOs = False
                , dismissedOsUpdateTag = nextDismissedTag
                , repoInput = clearedInput
                , repoInputTouched = False
                , overlay = nextOverlay
                , activeDownloads = Dict.empty
                , toast =
                    Just
                        { kind = InfoToast
                        , message = result.message
                        }
              }
            , Cmd.none
            )

        AgentReplyReceived agentReply ->
            ( { model
                | isAgentThinking = False
                , agentModel = Just agentReply.model
                , agentMessages =
                    model.agentMessages
                        ++ [ { role = AssistantRole, content = agentReply.reply } ]
              }
            , Cmd.none
            )

        AckReceived ->
            ( model, Cmd.none )

        CommandFailed reqId message ->
            ( { model
                | isAddingRepo =
                    if String.startsWith "add-" reqId then
                        False

                    else
                        model.isAddingRepo
                , installingRepo =
                    if String.startsWith "add-" reqId then
                        Nothing

                    else
                        model.installingRepo
                , isUpdatingOs =
                    if String.startsWith "os-update-" reqId then
                        False

                    else
                        model.isUpdatingOs
                , isCheckingUpdates =
                    if String.startsWith "check-" reqId || reqId == "init-check-updates" then
                        False

                    else
                        model.isCheckingUpdates
                , isLoadingCatalogue =
                    if String.startsWith "catalogue-" reqId then
                        False

                    else
                        model.isLoadingCatalogue
                , isAgentThinking =
                    if String.startsWith "agent-" reqId then
                        False

                    else
                        model.isAgentThinking
                , activeDownloads = Dict.empty
                , toast = Just { kind = ErrorToast, message = message }
              }
            , Cmd.none
            )

        DownloadProgressReceived progress ->
            let
                key : String
                key =
                    String.toLower progress.repo

                nextDownloads : Dict String DownloadProgress
                nextDownloads =
                    if progress.stage == Idle then
                        Dict.remove key model.activeDownloads

                    else
                        Dict.insert key progress model.activeDownloads
            in
            ( { model | activeDownloads = nextDownloads }, Cmd.none )

        PackagesChanged ->
            ( { model | nextReqId = model.nextReqId + 2 }
            , Cmd.batch
                [ Ports.getSnapshot ("pkg-" ++ String.fromInt model.nextReqId)
                , Ports.refreshDeviceApps ("pkg-dev-" ++ String.fromInt (model.nextReqId + 1))
                ]
            )

        AppResumed ->
            ( { model | nextReqId = model.nextReqId + 1 }
            , Ports.getSnapshot ("resume-" ++ String.fromInt model.nextReqId)
            )

        SystemThemeChanged isDark ->
            let
                nextResolved : Theme.ResolvedTheme
                nextResolved =
                    Theme.resolve isDark model.themePreference
            in
            ( { model | systemPrefersDark = isDark }
            , Ports.setTheme
                (Theme.preferenceToString model.themePreference)
                (Theme.resolvedToString nextResolved)
            )

        AppLongPressed repo ->
            ( { model | overlay = AppPopoverOverlay repo QuickMenuMode }
            , Cmd.none
            )


applySnapshot : OsSnapshot -> Model -> Model
applySnapshot snapshot model =
    let
        shouldAutoPromptOsUpdate : Bool
        shouldAutoPromptOsUpdate =
            snapshot.osUpdate.hasUpdate
                && model.overlay
                == NoOverlay
                && (case snapshot.osUpdate.latestRelease of
                        Just latest ->
                            model.dismissedOsUpdateTag /= Just latest.tagName

                        Nothing ->
                            False
                   )

        nextOverlay : Overlay
        nextOverlay =
            if shouldAutoPromptOsUpdate then
                OsUpdateOverlay

            else
                model.overlay
    in
    { model
        | repoApps = snapshot.repoApps
        , deviceApps = snapshot.deviceApps
        , launcherStatus = snapshot.launcherStatus
        , hasGithubToken = snapshot.hasGithubToken
        , hasOpenrouterKey = snapshot.hasOpenrouterKey
        , catalogue = snapshot.catalogue
        , updatesAvailableCount = snapshot.updatesAvailableCount
        , osUpdate = snapshot.osUpdate
        , overlay = nextOverlay
    }


view : Model -> Html Msg
view model =
    div []
        [ Home.view
            { clockTime = formatClockTime model.zone model.now
            , clockDate = formatClockDate model.zone model.now
            , repoApps = model.repoApps
            , deviceAppsCount = List.length model.deviceApps
            , updatesAvailableCount = model.updatesAvailableCount
            , hasOsUpdate = model.osUpdate.hasUpdate
            , launcherStatus = model.launcherStatus
            , activeDownloads = model.activeDownloads
            , changeOrders = model.changeOrders
            , isCheckingUpdates = model.isCheckingUpdates
            , checklistDismissed = model.checklistDismissed
            , onDismissChecklist = DismissSetupChecklist
            , onOpenAddRepo = OpenAddRepoOverlay
            , onQuickAddExample = QuickAddExampleRepo
            , onCheckUpdates = CheckUpdatesClicked
            , onOpenOsUpdate = OpenOsUpdateModal
            , onOpenSettings = OpenSettings
            , onOpenHomeSettings = OpenHomeSettings
            , onOpenInstallPermissions = OpenInstallPermissions
            , onOpenDeviceDrawer = OpenDeviceDrawer
            , onLaunchApp = LaunchAppClicked
            , onInstallOrUpdateRepo = InstallOrUpdateRepoClicked
            , onOpenAppMenu = OpenAppMenu
            , onOpenOrderComposer = OpenOrderComposer
            }
        , case model.overlay of
            NoOverlay ->
                text ""

            DeviceDrawerOverlay ->
                DeviceDrawer.view
                    { deviceApps = model.deviceApps
                    , query = model.drawerQuery
                    , onQueryChanged = DrawerQueryChanged
                    , onClose = CloseOverlay
                    , onLaunchApp = LaunchAppClicked
                    }

            SettingsOverlay ->
                SettingsModal.view
                    { launcherStatus = model.launcherStatus
                    , themePreference = model.themePreference
                    , hasGithubToken = model.hasGithubToken
                    , tokenInput = model.tokenInput
                    , hasOpenrouterKey = model.hasOpenrouterKey
                    , openrouterKeyInput = model.openrouterKeyInput
                    , onSelectTheme = SelectThemePreference
                    , onTokenInputChanged = TokenInputChanged
                    , onSaveToken = SaveTokenSubmitted
                    , onClearToken = ClearTokenClicked
                    , onOpenrouterKeyInputChanged = OpenrouterKeyInputChanged
                    , onSaveOpenrouterKey = SaveOpenrouterKeySubmitted
                    , onClearOpenrouterKey = ClearOpenrouterKeyClicked
                    , onOpenHomeSettings = OpenHomeSettings
                    , onOpenInstallPermissions = OpenInstallPermissions
                    , onClose = CloseOverlay
                    }

            AddRepoOverlay addMode ->
                AppMenuModal.viewAddRepoSheet
                    { mode = addMode
                    , catalogue = model.catalogue
                    , isLoadingCatalogue = model.isLoadingCatalogue
                    , trackedRepos = List.map .repo model.repoApps
                    , hasOpenrouterKey = model.hasOpenrouterKey
                    , agentMessages = model.agentMessages
                    , agentDraft = model.agentDraft
                    , isAgentThinking = model.isAgentThinking
                    , agentModel = model.agentModel
                    , repoInput = model.repoInput
                    , repoInputTouched = model.repoInputTouched
                    , isAddingRepo = model.isAddingRepo
                    , installingRepo = model.installingRepo
                    , activeDownloads = model.activeDownloads
                    , onSwitchAddMode = SwitchAddSheetMode
                    , onInstallCatalogueApp = InstallCatalogueApp
                    , onRefreshCatalogue = RefreshCatalogueClicked
                    , onOpenSettings = OpenSettings
                    , onAgentDraftChanged = AgentDraftChanged
                    , onUseAgentPrompt = UseAgentPrompt
                    , onSendAgentMessage = SendAgentMessage
                    , onClearAgentChat = ClearAgentChat
                    , onRepoInputChanged = RepoInputChanged
                    , onAddRepoSubmitted = AddRepoSubmitted
                    , onClose = CloseOverlay
                    }

            AppPopoverOverlay repo mode ->
                case findRepoApp repo model.repoApps of
                    Just app ->
                        let
                            maybeProgress : Maybe DownloadProgress
                            maybeProgress =
                                Dict.get (String.toLower app.repo) model.activeDownloads
                                    |> Maybe.andThen
                                        (\p ->
                                            if p.stage == Idle then
                                                Nothing

                                            else
                                                Just p
                                        )
                        in
                        AppMenuModal.viewAppPopover
                            { app = app
                            , mode = mode
                            , orders = ChangeOrder.forRepo app.repo model.changeOrders
                            , orderDraft = model.orderDraft
                            , maybeDownload = maybeProgress
                            , onClose = CloseOverlay
                            , onSwitchMode = SwitchPopoverMode
                            , onOrderDraftChanged = OrderDraftChanged
                            , onUseSuggestion = UseOrderSuggestion
                            , onSubmitOrder = SubmitMockOrder
                            , onDismissOrder = DismissMockOrder
                            , onLaunchApp = LaunchAppClicked
                            , onInstallOrUpdateRepo = InstallOrUpdateRepoClicked
                            , onOpenAppInfo = OpenAppInfoClicked
                            , onUninstallApp = UninstallAppClicked
                            , onRemoveRepo = RemoveRepoClicked
                            }

                    Nothing ->
                        text ""

            OsUpdateOverlay ->
                let
                    maybeOsProgress : Maybe DownloadProgress
                    maybeOsProgress =
                        Dict.get RepoApp.osRepoSlug model.activeDownloads
                            |> Maybe.andThen
                                (\p ->
                                    if p.stage == Idle then
                                        Nothing

                                    else
                                        Just p
                                )
                in
                OsUpdateModal.view
                    { osUpdate = model.osUpdate
                    , maybeDownload = maybeOsProgress
                    , isUpdating = model.isUpdatingOs
                    , onUpdateNow = InstallOsUpdateClicked
                    , onDismiss = DismissOsUpdateModal
                    }
        , case model.toast of
            Just toast ->
                viewToast toast

            Nothing ->
                text ""
        ]


viewToast : Toast -> Html Msg
viewToast toast =
    div
        [ Attr.class
            (case toast.kind of
                InfoToast ->
                    "toast"

                ErrorToast ->
                    "toast toast-error"
            )
        ]
        [ span [] [ text toast.message ]
        , button
            [ Attr.class "toast-close"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Dismiss notification"
            , Events.onClick DismissToast
            ]
            [ Icons.close 16 ]
        ]


formatClockTime : Time.Zone -> Time.Posix -> String
formatClockTime zone posix =
    padTwo (Time.toHour zone posix) ++ ":" ++ padTwo (Time.toMinute zone posix)


formatClockDate : Time.Zone -> Time.Posix -> String
formatClockDate zone posix =
    weekdayName (Time.toWeekday zone posix)
        ++ ", "
        ++ monthName (Time.toMonth zone posix)
        ++ " "
        ++ String.fromInt (Time.toDay zone posix)


padTwo : Int -> String
padTwo n =
    if n < 10 then
        "0" ++ String.fromInt n

    else
        String.fromInt n


weekdayName : Time.Weekday -> String
weekdayName day =
    case day of
        Time.Mon ->
            "Monday"

        Time.Tue ->
            "Tuesday"

        Time.Wed ->
            "Wednesday"

        Time.Thu ->
            "Thursday"

        Time.Fri ->
            "Friday"

        Time.Sat ->
            "Saturday"

        Time.Sun ->
            "Sunday"


monthName : Time.Month -> String
monthName month =
    case month of
        Time.Jan ->
            "Jan"

        Time.Feb ->
            "Feb"

        Time.Mar ->
            "Mar"

        Time.Apr ->
            "Apr"

        Time.May ->
            "May"

        Time.Jun ->
            "Jun"

        Time.Jul ->
            "Jul"

        Time.Aug ->
            "Aug"

        Time.Sep ->
            "Sep"

        Time.Oct ->
            "Oct"

        Time.Nov ->
            "Nov"

        Time.Dec ->
            "Dec"
