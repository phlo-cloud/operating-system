module View.Home exposing
    ( Config
    , view
    )

import Dict exposing (Dict)
import Domain.RepoApp as RepoApp exposing (DownloadProgress, DownloadStage(..), RepoApp, RepoAppStatus(..))
import Domain.RepoSlug as RepoSlug
import Domain.Settings exposing (LauncherStatus)
import Domain.Theme exposing (ResolvedTheme(..))
import Html exposing (Html, button, div, form, img, input, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import Set exposing (Set)
import View.Icons as Icons


type alias Config msg =
    { clockTime : String
    , clockDate : String
    , repoApps : List RepoApp
    , deviceAppsCount : Int
    , updatesAvailableCount : Int
    , launcherStatus : LauncherStatus
    , repoInput : String
    , repoInputTouched : Bool
    , activeDownloads : Dict String DownloadProgress
    , expandedNotes : Set String
    , expandedMenus : Set String
    , isCheckingUpdates : Bool
    , isAddingRepo : Bool
    , resolvedTheme : ResolvedTheme
    , onToggleTheme : msg
    , onRepoInputChanged : String -> msg
    , onAddRepoSubmitted : msg
    , onUseExampleRepo : String -> msg
    , onCheckUpdates : msg
    , onOpenSettings : msg
    , onOpenHomeSettings : msg
    , onOpenDeviceDrawer : msg
    , onLaunchApp : String -> msg
    , onInstallOrUpdateRepo : String -> msg
    , onToggleNotes : String -> msg
    , onToggleMenu : String -> msg
    , onRemoveRepo : String -> msg
    , onOpenAppInfo : String -> msg
    , onUninstallApp : String -> msg
    }


view : Config msg -> Html msg
view cfg =
    div [ Attr.class "os-shell" ]
        [ viewHeader cfg
        , div [ Attr.class "home-scroll" ]
            [ viewHomeSetupBanner cfg
            , viewUpdatesSummaryBanner cfg
            , viewAddRepoCard cfg
            , viewRepoAppsSection cfg
            ]
        , viewSecondaryDock cfg
        ]


viewHeader : Config msg -> Html msg
viewHeader cfg =
    div [ Attr.class "os-header" ]
        [ div [ Attr.class "clock-block" ]
            [ div [ Attr.class "clock-time" ] [ text cfg.clockTime ]
            , div [ Attr.class "clock-date" ] [ text cfg.clockDate ]
            ]
        , div [ Attr.class "header-actions" ]
            [ button
                [ Attr.class "icon-btn"
                , Attr.type_ "button"
                , Attr.title
                    (case cfg.resolvedTheme of
                        Dark ->
                            "Switch to light mode"

                        Light ->
                            "Switch to dark mode"
                    )
                , Attr.attribute "aria-label"
                    (case cfg.resolvedTheme of
                        Dark ->
                            "Switch to light mode"

                        Light ->
                            "Switch to dark mode"
                    )
                , Events.onClick cfg.onToggleTheme
                ]
                [ span [ Attr.class "theme-icon-stack", Attr.attribute "aria-hidden" "true" ]
                    [ span [ Attr.class "theme-icon theme-icon--sun" ] [ Icons.sun 18 ]
                    , span [ Attr.class "theme-icon theme-icon--moon" ] [ Icons.moon 18 ]
                    ]
                ]
            , button
                [ Attr.class
                    (if cfg.isCheckingUpdates then
                        "icon-btn spin"

                     else
                        "icon-btn"
                    )
                , Attr.type_ "button"
                , Attr.title "Check for app updates"
                , Attr.attribute "aria-label" "Check for app updates"
                , Attr.disabled cfg.isCheckingUpdates
                , Events.onClick cfg.onCheckUpdates
                ]
                [ Icons.refresh 18 ]
            , button
                [ Attr.class "icon-btn"
                , Attr.type_ "button"
                , Attr.title "Settings"
                , Attr.attribute "aria-label" "Settings"
                , Events.onClick cfg.onOpenSettings
                ]
                [ Icons.settings 18
                , if cfg.launcherStatus.isAndroid && not cfg.launcherStatus.isDefaultHome then
                    span [ Attr.class "icon-btn-dot" ] []

                  else
                    text ""
                ]
            ]
        ]


viewHomeSetupBanner : Config msg -> Html msg
viewHomeSetupBanner cfg =
    if cfg.launcherStatus.isAndroid && not cfg.launcherStatus.isDefaultHome then
        div [ Attr.class "banner banner-setup" ]
            [ div [ Attr.class "banner-left" ]
                [ div [ Attr.class "banner-icon" ] [ Icons.home 16 ]
                , div [ Attr.class "banner-text" ]
                    [ div [ Attr.class "banner-title" ] [ text "Set Phlo OS as Home" ]
                    , div [ Attr.class "banner-subtitle" ] [ text "Use this screen as your default Android launcher" ]
                    ]
                ]
            , button
                [ Attr.class "btn btn-sm btn-primary"
                , Attr.type_ "button"
                , Events.onClick cfg.onOpenHomeSettings
                ]
                [ text "Set Default" ]
            ]

    else
        text ""


viewUpdatesSummaryBanner : Config msg -> Html msg
viewUpdatesSummaryBanner cfg =
    if cfg.updatesAvailableCount > 0 then
        let
            label : String
            label =
                if cfg.updatesAvailableCount == 1 then
                    "1 app update available"

                else
                    String.fromInt cfg.updatesAvailableCount ++ " app updates available"
        in
        div [ Attr.class "banner banner-update" ]
            [ div [ Attr.class "banner-left" ]
                [ div [ Attr.class "banner-icon" ] [ Icons.arrowUpCircle 18 ]
                , div [ Attr.class "banner-text" ]
                    [ div [ Attr.class "banner-title" ] [ text label ]
                    , div [ Attr.class "banner-subtitle" ] [ text "New GitHub release APKs are ready to install below" ]
                    ]
                ]
            , span [ Attr.class "pill pill-update" ]
                [ span [ Attr.class "pulse-dot" ] []
                , text "UPDATE"
                ]
            ]

    else
        text ""


viewAddRepoCard : Config msg -> Html msg
viewAddRepoCard cfg =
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
                case parsedInput of
                    Ok slug ->
                        Dict.get (String.toLower (RepoSlug.toString slug)) cfg.activeDownloads

                    Err _ ->
                        Nothing

            else
                Nothing
    in
    div [ Attr.class "add-repo-card" ]
        [ div [ Attr.class "add-repo-header" ]
            [ span [ Attr.class "section-label" ] [ text "Install from GitHub Repo" ] ]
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
                , Attr.placeholder "org/repo (e.g. madsbuch/learn-polish)"
                , Attr.value cfg.repoInput
                , Attr.autocomplete False
                , Attr.attribute "autocapitalize" "none"
                , Attr.attribute "spellcheck" "false"
                , Attr.disabled cfg.isAddingRepo
                , Events.onInput cfg.onRepoInputChanged
                ]
                []
            , button
                [ Attr.class "btn btn-primary"
                , Attr.type_ "submit"
                , Attr.disabled (not canSubmit)
                ]
                [ Icons.download 16
                , text
                    (if cfg.isAddingRepo then
                        "Installing…"

                     else
                        "Install"
                    )
                ]
            ]
        , case activeNewDownload of
            Just progress ->
                viewDownloadProgress progress

            Nothing ->
                case ( showValidationError, parsedInput ) of
                    ( True, Err errMsg ) ->
                        div [ Attr.class "input-hint input-hint-error" ] [ text errMsg ]

                    _ ->
                        div [ Attr.class "input-hint" ]
                            [ text "Downloads and installs the newest release APK automatically." ]
        ]


viewRepoAppsSection : Config msg -> Html msg
viewRepoAppsSection cfg =
    div []
        [ div [ Attr.class "section-row" ]
            [ span [ Attr.class "section-label" ] [ text "Your Apps" ]
            , span [ Attr.class "section-meta" ]
                [ text (String.fromInt (List.length cfg.repoApps) ++ " tracked") ]
            ]
        , if List.isEmpty cfg.repoApps then
            div [ Attr.class "empty-state", Attr.style "margin-top" "10px" ]
                [ div [ Attr.class "empty-state-title" ] [ text "No repo apps installed yet" ]
                , div [ Attr.class "empty-state-body" ]
                    [ text "Enter any GitHub org/repo above to install its latest Android release APK and track future updates here." ]
                , button
                    [ Attr.class "example-chip"
                    , Attr.type_ "button"
                    , Events.onClick (cfg.onUseExampleRepo "madsbuch/learn-polish")
                    ]
                    [ text "Try madsbuch/learn-polish" ]
                ]

          else
            div [ Attr.class "repo-apps-list", Attr.style "margin-top" "10px" ]
                (List.map (viewRepoAppCard cfg) cfg.repoApps)
        ]


viewRepoAppCard : Config msg -> RepoApp -> Html msg
viewRepoAppCard cfg app =
    let
        repoKey : String
        repoKey =
            String.toLower app.repo

        maybeProgress : Maybe DownloadProgress
        maybeProgress =
            Dict.get repoKey cfg.activeDownloads
                |> Maybe.andThen
                    (\p ->
                        if p.stage == Idle then
                            Nothing

                        else
                            Just p
                    )

        isBusy : Bool
        isBusy =
            maybeProgress /= Nothing

        notesOpen : Bool
        notesOpen =
            Set.member repoKey cfg.expandedNotes

        menuOpen : Bool
        menuOpen =
            Set.member repoKey cfg.expandedMenus

        cardClass : String
        cardClass =
            if app.hasUpdate then
                "repo-card repo-card-update"

            else
                "repo-card"
    in
    div [ Attr.class cardClass ]
        [ div [ Attr.class "repo-card-top" ]
            [ viewAppAvatar app.displayName app.iconDataUrl
            , div [ Attr.class "repo-card-info" ]
                [ div [ Attr.class "repo-title-row" ]
                    [ span [ Attr.class "repo-name" ] [ text app.displayName ] ]
                , div [ Attr.class "repo-slug" ] [ text app.repo ]
                , viewStatusPill app
                ]
            , button
                [ Attr.class "icon-btn"
                , Attr.type_ "button"
                , Attr.title "More options"
                , Attr.attribute "aria-label" "More options"
                , Events.onClick (cfg.onToggleMenu repoKey)
                ]
                [ text "⋯" ]
            ]
        , if app.hasUpdate then
            viewUpdateCallout cfg app isBusy

          else
            text ""
        , case maybeProgress of
            Just progress ->
                viewDownloadProgress progress

            Nothing ->
                text ""
        , case app.lastCheckError of
            Just err ->
                div [ Attr.class "error-inline" ] [ text err ]

            Nothing ->
                text ""
        , if notesOpen then
            viewReleaseNotes app

          else
            text ""
        , viewCardActions cfg app isBusy notesOpen
        , if menuOpen then
            viewCardMenu cfg app

          else
            text ""
        ]


viewAppAvatar : String -> Maybe String -> Html msg
viewAppAvatar label maybeIcon =
    div [ Attr.class "app-avatar" ]
        [ case maybeIcon of
            Just dataUrl ->
                img [ Attr.src dataUrl, Attr.alt label ] []

            Nothing ->
                text (RepoApp.initialMonogram label)
        ]


viewStatusPill : RepoApp -> Html msg
viewStatusPill app =
    case app.status of
        UpdateAvailable ->
            span [ Attr.class "pill pill-update" ]
                [ span [ Attr.class "pulse-dot" ] []
                , text ("Update: " ++ RepoApp.versionDeltaText app)
                ]

        InstalledUpToDate ->
            let
                ver : String
                ver =
                    Maybe.withDefault "Installed" app.installedReleaseTag
            in
            span [ Attr.class "pill pill-ok" ]
                [ Icons.checkCircle 12
                , text (ver ++ " · Up to date")
                ]

        AwaitingConfirmation ->
            let
                tag : String
                tag =
                    Maybe.withDefault "new release" app.pendingReleaseTag
            in
            span [ Attr.class "pill pill-pending" ]
                [ text ("Confirm " ++ tag ++ " in Android") ]

        NotInstalled ->
            let
                tagText : String
                tagText =
                    app.latestRelease
                        |> Maybe.map (\r -> "Latest " ++ r.tagName ++ " · Not installed")
                        |> Maybe.withDefault "Not installed"
            in
            span [ Attr.class "pill pill-muted" ] [ text tagText ]


viewUpdateCallout : Config msg -> RepoApp -> Bool -> Html msg
viewUpdateCallout cfg app isBusy =
    div [ Attr.class "update-callout" ]
        [ div [ Attr.class "update-callout-meta" ]
            [ div [ Attr.class "update-callout-title" ]
                [ Icons.arrowUpCircle 14
                , text "New release ready"
                ]
            , div [ Attr.class "update-callout-versions" ]
                [ text (RepoApp.versionDeltaText app) ]
            ]
        , button
            [ Attr.class "btn btn-sm btn-update"
            , Attr.type_ "button"
            , Attr.disabled isBusy
            , Events.onClick (cfg.onInstallOrUpdateRepo app.repo)
            ]
            [ text
                (if isBusy then
                    "Updating…"

                 else
                    "Update Now"
                )
            ]
        ]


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


viewReleaseNotes : RepoApp -> Html msg
viewReleaseNotes app =
    case app.latestRelease of
        Just release ->
            let
                bodyText : String
                bodyText =
                    if String.isEmpty (String.trim release.body) then
                        "No release notes provided for " ++ release.tagName ++ "."

                    else
                        release.body
            in
            div [ Attr.class "release-notes" ]
                [ text (release.name ++ " (" ++ release.apkAsset.name ++ " · " ++ RepoApp.formatBytes release.apkAsset.size ++ ")\n\n" ++ bodyText) ]

        Nothing ->
            text ""


viewCardActions : Config msg -> RepoApp -> Bool -> Bool -> Html msg
viewCardActions cfg app isBusy notesOpen =
    let
        hasNotes : Bool
        hasNotes =
            app.latestRelease /= Nothing

        primaryAction : Html msg
        primaryAction =
            case ( app.isInstalled, app.packageName ) of
                ( True, Just pkg ) ->
                    button
                        [ Attr.class
                            (if app.hasUpdate then
                                "btn btn-sm btn-secondary btn-grow"

                             else
                                "btn btn-sm btn-primary btn-grow"
                            )
                        , Attr.type_ "button"
                        , Events.onClick (cfg.onLaunchApp pkg)
                        ]
                        [ text "Open" ]

                _ ->
                    button
                        [ Attr.class "btn btn-sm btn-primary btn-grow"
                        , Attr.type_ "button"
                        , Attr.disabled isBusy
                        , Events.onClick (cfg.onInstallOrUpdateRepo app.repo)
                        ]
                        [ Icons.download 14
                        , text
                            (if app.status == AwaitingConfirmation then
                                "Install Again"

                             else
                                "Install Latest APK"
                            )
                        ]
    in
    div [ Attr.class "repo-card-actions" ]
        [ primaryAction
        , if hasNotes then
            button
                [ Attr.class "btn btn-sm btn-secondary"
                , Attr.type_ "button"
                , Events.onClick (cfg.onToggleNotes (String.toLower app.repo))
                ]
                [ text
                    (if notesOpen then
                        "Hide Notes"

                     else
                        "Release Notes"
                    )
                ]

          else
            text ""
        ]


viewCardMenu : Config msg -> RepoApp -> Html msg
viewCardMenu cfg app =
    div [ Attr.class "repo-card-actions" ]
        [ button
            [ Attr.class "btn btn-sm btn-secondary"
            , Attr.type_ "button"
            , Events.onClick (cfg.onInstallOrUpdateRepo app.repo)
            ]
            [ text "Reinstall APK" ]
        , case app.packageName of
            Just pkg ->
                button
                    [ Attr.class "btn btn-sm btn-secondary"
                    , Attr.type_ "button"
                    , Events.onClick (cfg.onOpenAppInfo pkg)
                    ]
                    [ text "App Info" ]

            Nothing ->
                text ""
        , case ( app.isInstalled, app.packageName ) of
            ( True, Just pkg ) ->
                button
                    [ Attr.class "btn btn-sm btn-danger"
                    , Attr.type_ "button"
                    , Events.onClick (cfg.onUninstallApp pkg)
                    ]
                    [ text "Uninstall" ]

            _ ->
                text ""
        , button
            [ Attr.class "btn btn-sm btn-danger"
            , Attr.type_ "button"
            , Events.onClick (cfg.onRemoveRepo app.repo)
            ]
            [ Icons.trash 13
            , text "Untrack"
            ]
        ]


viewSecondaryDock : Config msg -> Html msg
viewSecondaryDock cfg =
    div [ Attr.class "dock-wrap" ]
        [ button
            [ Attr.class "dock-btn"
            , Attr.type_ "button"
            , Events.onClick cfg.onOpenDeviceDrawer
            ]
            [ Icons.grid 17
            , span [] [ text "All Device Apps" ]
            , span [ Attr.class "dock-count" ] [ text (String.fromInt cfg.deviceAppsCount) ]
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
