module View.AppMenuModal exposing
    ( AddRepoConfig
    , AddSheetMode(..)
    , AppPopoverConfig
    , PopoverMode(..)
    , viewAddRepoSheet
    , viewAppPopover
    )

import Dict exposing (Dict)
import Domain.Catalogue as Catalogue exposing (AgentMessage, AgentRole(..), CatalogueEntry)
import Domain.ChangeOrder as ChangeOrder exposing (ChangeOrder)
import Domain.RepoApp as RepoApp exposing (DownloadProgress, DownloadStage(..), RepoApp, RepoAppStatus(..))
import Domain.RepoSlug as RepoSlug
import Html exposing (Html, button, div, form, img, input, span, text, textarea)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons


type PopoverMode
    = QuickMenuMode
    | OrderComposerMode


type AddSheetMode
    = CatalogueMode
    | AgentBuilderMode


type alias AppPopoverConfig msg =
    { app : RepoApp
    , mode : PopoverMode
    , orders : List ChangeOrder
    , orderDraft : String
    , maybeDownload : Maybe DownloadProgress
    , onClose : msg
    , onSwitchMode : PopoverMode -> msg
    , onOrderDraftChanged : String -> msg
    , onUseSuggestion : String -> msg
    , onSubmitOrder : msg
    , onDismissOrder : Int -> msg
    , onLaunchApp : String -> msg
    , onInstallOrUpdateRepo : String -> msg
    , onOpenAppInfo : String -> msg
    , onUninstallApp : String -> msg
    , onRemoveRepo : String -> msg
    }


type alias AddRepoConfig msg =
    { mode : AddSheetMode
    , catalogue : List CatalogueEntry
    , isLoadingCatalogue : Bool
    , trackedRepos : List String
    , hasOpenrouterKey : Bool
    , agentMessages : List AgentMessage
    , agentDraft : String
    , isAgentThinking : Bool
    , agentModel : Maybe String
    , repoInput : String
    , repoInputTouched : Bool
    , isAddingRepo : Bool
    , installingRepo : Maybe String
    , activeDownloads : Dict String DownloadProgress
    , onSwitchAddMode : AddSheetMode -> msg
    , onInstallCatalogueApp : String -> msg
    , onRefreshCatalogue : msg
    , onOpenSettings : msg
    , onAgentDraftChanged : String -> msg
    , onUseAgentPrompt : String -> msg
    , onSendAgentMessage : msg
    , onClearAgentChat : msg
    , onRepoInputChanged : String -> msg
    , onAddRepoSubmitted : msg
    , onClose : msg
    }


viewAppPopover : AppPopoverConfig msg -> Html msg
viewAppPopover cfg =
    div [ Attr.class "ios-popover-layer" ]
        [ button
            [ Attr.class "overlay-scrim"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Close app menu"
            , Events.onClick cfg.onClose
            ]
            []
        , div [ Attr.class "ios-popover-stack" ]
            [ viewLiftedAppHeader cfg
            , case cfg.mode of
                QuickMenuMode ->
                    viewQuickMenuBody cfg

                OrderComposerMode ->
                    viewOrderComposerBody cfg
            ]
        ]


viewLiftedAppHeader : AppPopoverConfig msg -> Html msg
viewLiftedAppHeader cfg =
    div [ Attr.class "ios-lifted-app" ]
        [ div [ Attr.class "ios-lifted-squircle" ]
            [ case cfg.app.iconDataUrl of
                Just dataUrl ->
                    img [ Attr.src dataUrl, Attr.alt cfg.app.displayName ] []

                Nothing ->
                    span [ Attr.class "ios-lifted-monogram" ]
                        [ text (RepoApp.initialMonogram cfg.app.displayName) ]
            ]
        , div [ Attr.class "ios-lifted-meta" ]
            [ div [ Attr.class "ios-lifted-name" ] [ text cfg.app.displayName ]
            , div [ Attr.class "ios-lifted-repo" ] [ text cfg.app.repo ]
            , viewHeaderStatus cfg.app
            ]
        , button
            [ Attr.class "icon-btn"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Close"
            , Events.onClick cfg.onClose
            ]
            [ Icons.close 18 ]
        ]


viewHeaderStatus : RepoApp -> Html msg
viewHeaderStatus app =
    case app.status of
        UpdateAvailable ->
            span [ Attr.class "pill pill-update" ]
                [ span [ Attr.class "pulse-dot" ] []
                , text ("Update · " ++ RepoApp.versionDeltaText app)
                ]

        InstalledUpToDate ->
            let
                ver : String
                ver =
                    Maybe.withDefault "Installed" app.installedReleaseTag
            in
            span [ Attr.class "pill pill-ok" ]
                [ Icons.checkCircle 11
                , text ver
                ]

        AwaitingConfirmation ->
            span [ Attr.class "pill pill-pending" ]
                [ text "Confirm install in Android" ]

        NotInstalled ->
            span [ Attr.class "pill pill-muted" ]
                [ text "Not installed yet" ]


viewQuickMenuBody : AppPopoverConfig msg -> Html msg
viewQuickMenuBody cfg =
    let
        isBusy : Bool
        isBusy =
            cfg.maybeDownload /= Nothing
    in
    div [ Attr.class "ios-menu-card" ]
        [ button
            [ Attr.class "ios-order-hero-btn"
            , Attr.type_ "button"
            , Events.onClick (cfg.onSwitchMode OrderComposerMode)
            ]
            [ div [ Attr.class "ios-order-hero-icon" ] [ Icons.sparkle 18 ]
            , div [ Attr.class "ios-order-hero-copy" ]
                [ span [ Attr.class "ios-order-hero-title" ] [ text "Order a change…" ]
                , span [ Attr.class "ios-order-hero-sub" ] [ text "Ask for a feature, fix, or redesign" ]
                ]
            , span [ Attr.class "ios-order-hero-arrow" ] [ text "›" ]
            ]
        , case cfg.maybeDownload of
            Just progress ->
                div [ Attr.class "ios-menu-section" ]
                    [ viewDownloadProgress progress ]

            Nothing ->
                text ""
        , if List.isEmpty cfg.orders then
            text ""

          else
            div [ Attr.class "ios-orders-list" ]
                (List.map (viewOrderStatusCard cfg.onDismissOrder) cfg.orders)
        , div [ Attr.class "ios-action-group" ]
            [ case ( cfg.app.isInstalled, cfg.app.packageName ) of
                ( True, Just pkg ) ->
                    button
                        [ Attr.class "ios-action-row"
                        , Attr.type_ "button"
                        , Events.onClick (cfg.onLaunchApp pkg)
                        ]
                        [ span [] [ text "Open App" ]
                        , span [ Attr.class "ios-action-icon" ] [ Icons.externalOpen 16 ]
                        ]

                _ ->
                    text ""
            , if cfg.app.hasUpdate then
                button
                    [ Attr.class "ios-action-row ios-action-row--update"
                    , Attr.type_ "button"
                    , Attr.disabled isBusy
                    , Events.onClick (cfg.onInstallOrUpdateRepo cfg.app.repo)
                    ]
                    [ span []
                        [ text
                            (if isBusy then
                                "Updating…"

                             else
                                "Update to Latest Release"
                            )
                        ]
                    , span [ Attr.class "ios-action-icon" ] [ Icons.arrowUpCircle 16 ]
                    ]

              else if not cfg.app.isInstalled then
                button
                    [ Attr.class "ios-action-row ios-action-row--primary"
                    , Attr.type_ "button"
                    , Attr.disabled isBusy
                    , Events.onClick (cfg.onInstallOrUpdateRepo cfg.app.repo)
                    ]
                    [ span []
                        [ text
                            (if isBusy then
                                "Installing…"

                             else
                                "Install Latest APK"
                            )
                        ]
                    , span [ Attr.class "ios-action-icon" ] [ Icons.download 16 ]
                    ]

              else
                text ""
            , case cfg.app.packageName of
                Just pkg ->
                    button
                        [ Attr.class "ios-action-row"
                        , Attr.type_ "button"
                        , Events.onClick (cfg.onOpenAppInfo pkg)
                        ]
                        [ span [] [ text "App Info" ]
                        , span [ Attr.class "ios-action-icon" ] [ Icons.info 16 ]
                        ]

                Nothing ->
                    text ""
            , case ( cfg.app.isInstalled, cfg.app.packageName ) of
                ( True, Just pkg ) ->
                    button
                        [ Attr.class "ios-action-row ios-action-row--danger"
                        , Attr.type_ "button"
                        , Events.onClick (cfg.onUninstallApp pkg)
                        ]
                        [ span [] [ text "Uninstall App" ]
                        , span [ Attr.class "ios-action-icon" ] [ Icons.trash 15 ]
                        ]

                _ ->
                    text ""
            , button
                [ Attr.class "ios-action-row ios-action-row--danger"
                , Attr.type_ "button"
                , Events.onClick (cfg.onRemoveRepo cfg.app.repo)
                ]
                [ span [] [ text "Remove from Home Screen" ]
                , span [ Attr.class "ios-action-icon" ] [ Icons.close 15 ]
                ]
            ]
        ]


viewOrderComposerBody : AppPopoverConfig msg -> Html msg
viewOrderComposerBody cfg =
    let
        canSubmit : Bool
        canSubmit =
            not (String.isEmpty (String.trim cfg.orderDraft))

        suggestions : List String
        suggestions =
            [ "Make buttons larger for one-handed use"
            , "Add a compact dark-mode summary card"
            , "Speed up startup and polish animations"
            ]
    in
    div [ Attr.class "ios-menu-card ios-composer-card" ]
        [ div [ Attr.class "ios-composer-nav" ]
            [ button
                [ Attr.class "ios-back-btn"
                , Attr.type_ "button"
                , Events.onClick (cfg.onSwitchMode QuickMenuMode)
                ]
                [ Icons.chevronLeft 16
                , span [] [ text "Actions" ]
                ]
            , span [ Attr.class "pill pill-muted" ] [ text "Mock preview" ]
            ]
        , form
            [ Attr.class "ios-composer-form"
            , Events.onSubmit cfg.onSubmitOrder
            ]
            [ div [ Attr.class "ios-composer-label" ]
                [ Icons.sparkle 14
                , span [] [ text ("Order a change to " ++ cfg.app.displayName) ]
                ]
            , textarea
                [ Attr.class "ios-composer-textarea"
                , Attr.rows 3
                , Attr.placeholder ("Describe what to add, tweak, or fix in " ++ cfg.app.displayName ++ "…")
                , Attr.value cfg.orderDraft
                , Events.onInput cfg.onOrderDraftChanged
                ]
                []
            , div [ Attr.class "ios-suggestion-row" ]
                (List.map (viewSuggestionChip cfg.onUseSuggestion) suggestions)
            , button
                [ Attr.class "btn btn-primary ios-submit-order-btn"
                , Attr.type_ "submit"
                , Attr.disabled (not canSubmit)
                ]
                [ Icons.sparkle 15
                , span [] [ text "Send Order" ]
                ]
            ]
        , if List.isEmpty cfg.orders then
            text ""

          else
            div [ Attr.class "ios-orders-list" ]
                (List.map (viewOrderStatusCard cfg.onDismissOrder) cfg.orders)
        ]


viewSuggestionChip : (String -> msg) -> String -> Html msg
viewSuggestionChip onPick label =
    button
        [ Attr.class "ios-suggestion-chip"
        , Attr.type_ "button"
        , Events.onClick (onPick label)
        ]
        [ text label ]


viewOrderStatusCard : (Int -> msg) -> ChangeOrder -> Html msg
viewOrderStatusCard onDismiss order =
    let
        stepIndex : Int
        stepIndex =
            ChangeOrder.stageStepIndex order.stage

        inFlight : Bool
        inFlight =
            ChangeOrder.isInFlight order.stage
    in
    div
        [ Attr.class
            (if inFlight then
                "order-status-card order-status-card--active"

             else
                "order-status-card order-status-card--ready"
            )
        ]
        [ div [ Attr.class "order-status-top" ]
            [ div [ Attr.class "order-status-badge" ]
                [ if inFlight then
                    span [ Attr.class "order-pulse-dot" ] []

                  else
                    Icons.checkCircle 13
                , span [] [ text (ChangeOrder.stageShortLabel order.stage) ]
                ]
            , button
                [ Attr.class "order-dismiss-btn"
                , Attr.type_ "button"
                , Attr.attribute "aria-label" "Dismiss order"
                , Events.onClick (onDismiss order.id)
                ]
                [ Icons.close 13 ]
            ]
        , div [ Attr.class "order-status-prompt" ] [ text ("“" ++ order.prompt ++ "”") ]
        , div [ Attr.class "order-steps-bar" ]
            [ viewStepSegment (stepIndex >= 1)
            , viewStepSegment (stepIndex >= 2)
            , viewStepSegment (stepIndex >= 3)
            , viewStepSegment (stepIndex >= 4)
            ]
        , div [ Attr.class "order-status-detail" ]
            [ text (ChangeOrder.stageDetailLabel order.stage) ]
        ]


viewStepSegment : Bool -> Html msg
viewStepSegment filled =
    div
        [ Attr.class
            (if filled then
                "order-step-seg order-step-seg--on"

             else
                "order-step-seg"
            )
        ]
        []


viewAddRepoSheet : AddRepoConfig msg -> Html msg
viewAddRepoSheet cfg =
    div [ Attr.class "modal-backdrop" ]
        [ button
            [ Attr.class "overlay-scrim"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Close add app sheet"
            , Events.onClick cfg.onClose
            ]
            []
        , div [ Attr.class "modal-sheet modal-sheet-elevated add-app-sheet" ]
            (case cfg.mode of
                CatalogueMode ->
                    viewCatalogueSheetBody cfg

                AgentBuilderMode ->
                    viewAgentBuilderBody cfg
            )
        ]


viewCatalogueSheetBody : AddRepoConfig msg -> List (Html msg)
viewCatalogueSheetBody cfg =
    let
        parsedInput : Result String RepoSlug.RepoSlug
        parsedInput =
            RepoSlug.parse cfg.repoInput

        showValidationError : Bool
        showValidationError =
            cfg.repoInputTouched && not (String.isEmpty (String.trim cfg.repoInput)) && isErr parsedInput

        canSubmit : Bool
        canSubmit =
            not cfg.isAddingRepo && isOk parsedInput

        activeNewDownload : Maybe DownloadProgress
        activeNewDownload =
            if cfg.isAddingRepo then
                case cfg.installingRepo of
                    Just repo ->
                        Dict.get (String.toLower repo) cfg.activeDownloads

                    Nothing ->
                        case parsedInput of
                            Ok slug ->
                                Dict.get (String.toLower (RepoSlug.toString slug)) cfg.activeDownloads

                            Err _ ->
                                Nothing

            else
                Nothing
    in
    [ div [ Attr.class "modal-header" ]
        [ span [ Attr.class "modal-title" ] [ text "Add App" ]
        , button
            [ Attr.class "icon-btn"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Close"
            , Events.onClick cfg.onClose
            ]
            [ Icons.close 18 ]
        ]
    , div [ Attr.class "add-app-sentiment" ]
        [ text "Start from one of these, or make your own with the agent." ]
    , button
        [ Attr.class "ios-order-hero-btn agent-launch-btn"
        , Attr.type_ "button"
        , Events.onClick (cfg.onSwitchAddMode AgentBuilderMode)
        ]
        [ div [ Attr.class "ios-order-hero-icon" ] [ Icons.sparkle 18 ]
        , div [ Attr.class "ios-order-hero-copy" ]
            [ span [ Attr.class "ios-order-hero-title" ] [ text "Make your own with the agent" ]
            , span [ Attr.class "ios-order-hero-sub" ]
                [ text
                    (if cfg.hasOpenrouterKey then
                        "Design and spec a personal app via OpenRouter"

                     else
                        "Connect your OpenRouter API key in Settings to start"
                    )
                ]
            ]
        , span [ Attr.class "ios-order-hero-arrow" ] [ text "›" ]
        ]
    , div [ Attr.class "catalogue-section" ]
        [ div [ Attr.class "catalogue-section-head" ]
            [ span [ Attr.class "catalogue-section-label" ] [ text "PHLO CATALOGUE" ]
            , button
                [ Attr.class
                    (if cfg.isLoadingCatalogue then
                        "catalogue-refresh-btn spin"

                     else
                        "catalogue-refresh-btn"
                    )
                , Attr.type_ "button"
                , Attr.attribute "aria-label" "Refresh catalogue"
                , Attr.disabled cfg.isLoadingCatalogue
                , Events.onClick cfg.onRefreshCatalogue
                ]
                [ Icons.refresh 14 ]
            ]
        , if List.isEmpty cfg.catalogue then
            div [ Attr.class "catalogue-empty" ]
                [ text
                    (if cfg.isLoadingCatalogue then
                        "Loading apps from Phlo Catalogue…"

                     else
                        "No catalogue apps loaded yet."
                    )
                ]

          else
            div [ Attr.class "catalogue-list" ]
                (List.map (viewCatalogueCard cfg) cfg.catalogue)
        ]
    , case activeNewDownload of
        Just progress ->
            viewDownloadProgress progress

        Nothing ->
            text ""
    , div [ Attr.class "catalogue-manual-section" ]
        [ div [ Attr.class "catalogue-section-label" ] [ text "OR INSTALL FROM GITHUB" ]
        , form
            [ Attr.class "add-repo-form"
            , Events.onSubmit cfg.onAddRepoSubmitted
            ]
            [ input
                [ Attr.class
                    (if showValidationError then
                        "repo-input repo-input-error"

                     else
                        "repo-input"
                    )
                , Attr.type_ "text"
                , Attr.placeholder "org/repo"
                , Attr.value cfg.repoInput
                , Attr.autocomplete False
                , Attr.attribute "autocapitalize" "none"
                , Attr.attribute "spellcheck" "false"
                , Attr.disabled cfg.isAddingRepo
                , Events.onInput cfg.onRepoInputChanged
                ]
                []
            , button
                [ Attr.class "btn btn-sm btn-primary"
                , Attr.type_ "submit"
                , Attr.disabled (not canSubmit)
                ]
                [ Icons.download 14
                , text
                    (if cfg.isAddingRepo then
                        "Installing…"

                     else
                        "Install"
                    )
                ]
            ]
        , case ( showValidationError, parsedInput ) of
            ( True, Err errMsg ) ->
                div [ Attr.class "input-hint input-hint-error" ] [ text errMsg ]

            _ ->
                text ""
        ]
    ]


viewCatalogueCard : AddRepoConfig msg -> CatalogueEntry -> Html msg
viewCatalogueCard cfg entry =
    let
        alreadyTracked : Bool
        alreadyTracked =
            Catalogue.isTracked entry.github cfg.trackedRepos
    in
    div [ Attr.class "catalogue-card" ]
        [ div [ Attr.class "catalogue-card-copy" ]
            [ div [ Attr.class "catalogue-card-title" ] [ text entry.title ]
            , div [ Attr.class "catalogue-card-desc" ] [ text entry.description ]
            , div [ Attr.class "catalogue-card-repo" ] [ text entry.github ]
            ]
        , div [ Attr.class "catalogue-card-action" ]
            [ if alreadyTracked then
                span [ Attr.class "pill pill-ok" ]
                    [ Icons.checkCircle 11
                    , text "Added"
                    ]

              else
                let
                    isInstallingThis : Bool
                    isInstallingThis =
                        cfg.isAddingRepo
                            && (Maybe.map String.toLower cfg.installingRepo == Just (String.toLower entry.github))
                in
                button
                    [ Attr.class "btn btn-sm btn-primary"
                    , Attr.type_ "button"
                    , Attr.disabled cfg.isAddingRepo
                    , Events.onClick (cfg.onInstallCatalogueApp entry.github)
                    ]
                    [ Icons.download 13
                    , text
                        (if isInstallingThis then
                            "Installing…"

                         else
                            "Install"
                        )
                    ]
            ]
        ]


viewAgentBuilderBody : AddRepoConfig msg -> List (Html msg)
viewAgentBuilderBody cfg =
    [ div [ Attr.class "modal-header" ]
        [ button
            [ Attr.class "ios-back-btn"
            , Attr.type_ "button"
            , Events.onClick (cfg.onSwitchAddMode CatalogueMode)
            ]
            [ Icons.chevronLeft 16
            , span [] [ text "Catalogue" ]
            ]
        , span [ Attr.class "modal-title" ] [ text "Phlo Agent" ]
        , div [ Attr.class "agent-header-actions" ]
            [ if List.isEmpty cfg.agentMessages then
                text ""

              else
                button
                    [ Attr.class "ios-back-btn"
                    , Attr.type_ "button"
                    , Attr.disabled cfg.isAgentThinking
                    , Events.onClick cfg.onClearAgentChat
                    ]
                    [ text "Clear" ]
            , button
                [ Attr.class "icon-btn"
                , Attr.type_ "button"
                , Attr.attribute "aria-label" "Close"
                , Events.onClick cfg.onClose
                ]
                [ Icons.close 18 ]
            ]
        ]
    , if not cfg.hasOpenrouterKey then
        div [ Attr.class "agent-key-missing" ]
            [ div [ Attr.class "ios-order-hero-icon" ] [ Icons.sparkle 18 ]
            , div [ Attr.class "agent-key-missing-title" ] [ text "OpenRouter API key needed" ]
            , div [ Attr.class "agent-key-missing-desc" ]
                [ text "Add your OpenRouter API key in Settings to chat with the Phlo Agent and design your own apps." ]
            , button
                [ Attr.class "btn btn-primary"
                , Attr.type_ "button"
                , Events.onClick cfg.onOpenSettings
                ]
                [ Icons.settings 16
                , text "Open Settings"
                ]
            ]

      else
        let
            canSend : Bool
            canSend =
                not cfg.isAgentThinking
                    && not (String.isEmpty (String.trim cfg.agentDraft))
        in
        div [ Attr.class "agent-chat-shell" ]
            [ div [ Attr.class "agent-messages" ]
                (if List.isEmpty cfg.agentMessages then
                    let
                        starterPrompts : List String
                        starterPrompts =
                            [ "Design a minimalist habit tracker"
                            , "Build a daily reading & quotes log"
                            , "Remix Français for learning Spanish"
                            ]
                    in
                    [ div [ Attr.class "agent-bubble agent-bubble--assistant" ]
                        [ text "What personal app should we make? Describe an idea — or pick a catalogue app to remix — and we'll shape it together." ]
                    , div [ Attr.class "ios-suggestion-row" ]
                        (List.map (viewSuggestionChip cfg.onUseAgentPrompt) starterPrompts)
                    ]

                 else
                    List.map viewAgentBubble cfg.agentMessages
                        ++ (if cfg.isAgentThinking then
                                [ div [ Attr.class "agent-bubble agent-bubble--assistant agent-bubble--thinking" ]
                                    [ span [ Attr.class "order-pulse-dot" ] []
                                    , span [] [ text "Thinking…" ]
                                    ]
                                ]

                            else
                                []
                           )
                )
            , form
                [ Attr.class "agent-composer-form"
                , Events.onSubmit cfg.onSendAgentMessage
                ]
                [ input
                    [ Attr.class "repo-input"
                    , Attr.type_ "text"
                    , Attr.placeholder "Describe the app you want to make…"
                    , Attr.value cfg.agentDraft
                    , Attr.disabled cfg.isAgentThinking
                    , Events.onInput cfg.onAgentDraftChanged
                    ]
                    []
                , button
                    [ Attr.class "btn btn-sm btn-primary"
                    , Attr.type_ "submit"
                    , Attr.disabled (not canSend)
                    ]
                    [ Icons.sparkle 14
                    , text "Send"
                    ]
                ]
            , case cfg.agentModel of
                Just modelName ->
                    div [ Attr.class "agent-model-footnote" ]
                        [ text ("OpenRouter · " ++ modelName) ]

                Nothing ->
                    div [ Attr.class "agent-model-footnote" ]
                        [ text "Powered by OpenRouter" ]
            ]
    ]


viewAgentBubble : AgentMessage -> Html msg
viewAgentBubble message =
    div
        [ Attr.class
            (case message.role of
                UserRole ->
                    "agent-bubble agent-bubble--user"

                AssistantRole ->
                    "agent-bubble agent-bubble--assistant"
            )
        ]
        [ text message.content ]


viewDownloadProgress : DownloadProgress -> Html msg
viewDownloadProgress progress =
    let
        sizeText : String
        sizeText =
            if progress.stage == Downloading && progress.totalBytes > 0 then
                let
                    percentText : String
                    percentText =
                        case RepoApp.progressPercent progress of
                            Just pct ->
                                String.fromInt pct ++ "%"

                            Nothing ->
                                ""
                in
                RepoApp.formatBytes progress.downloadedBytes
                    ++ " / "
                    ++ RepoApp.formatBytes progress.totalBytes
                    ++ " ("
                    ++ percentText
                    ++ ")"

            else
                ""
    in
    div [ Attr.class "progress-wrap" ]
        [ div [ Attr.class "progress-header" ]
            [ span [] [ text (RepoApp.stageLabel progress.stage) ]
            , span [] [ text sizeText ]
            ]
        , div [ Attr.class "progress-track" ]
            [ case ( progress.stage, RepoApp.progressPercent progress ) of
                ( Downloading, Just pct ) ->
                    div
                        [ Attr.class "progress-fill"
                        , Attr.style "width" (String.fromInt pct ++ "%")
                        ]
                        []

                _ ->
                    div [ Attr.class "progress-fill progress-fill-indeterminate" ] []
            ]
        ]


isOk : Result e a -> Bool
isOk res =
    case res of
        Ok _ ->
            True

        Err _ ->
            False


isErr : Result e a -> Bool
isErr res =
    not (isOk res)
