module View.Home exposing
    ( Config
    , view
    )

import Dict exposing (Dict)
import Domain.ChangeOrder as ChangeOrder exposing (ChangeOrder)
import Domain.RepoApp as RepoApp exposing (DownloadProgress, DownloadStage(..), RepoApp)
import Domain.Settings exposing (LauncherStatus)
import Domain.Theme exposing (ResolvedTheme(..))
import Html exposing (Html, button, div, img, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons
import View.SetupChecklist as SetupChecklist


type alias Config msg =
    { clockTime : String
    , clockDate : String
    , repoApps : List RepoApp
    , deviceAppsCount : Int
    , updatesAvailableCount : Int
    , hasOsUpdate : Bool
    , launcherStatus : LauncherStatus
    , activeDownloads : Dict String DownloadProgress
    , changeOrders : List ChangeOrder
    , isCheckingUpdates : Bool
    , checklistDismissed : Bool
    , resolvedTheme : ResolvedTheme
    , onToggleTheme : msg
    , onDismissChecklist : msg
    , onOpenAddRepo : msg
    , onQuickAddExample : String -> msg
    , onCheckUpdates : msg
    , onOpenOsUpdate : msg
    , onOpenSettings : msg
    , onOpenHomeSettings : msg
    , onOpenInstallPermissions : msg
    , onOpenDeviceDrawer : msg
    , onLaunchApp : String -> msg
    , onInstallOrUpdateRepo : String -> msg
    , onOpenAppMenu : String -> msg
    , onOpenOrderComposer : String -> msg
    }


view : Config msg -> Html msg
view cfg =
    div [ Attr.class "os-shell" ]
        [ viewHeader cfg
        , div [ Attr.class "home-scroll" ]
            [ viewHomeSetupBanner cfg
            , viewUpdatesSummaryBanner cfg
            , viewSpringboardGrid cfg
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
            [ if cfg.hasOsUpdate then
                button
                    [ Attr.class "os-header-update-pill"
                    , Attr.type_ "button"
                    , Attr.title "Phlo OS update available"
                    , Attr.attribute "aria-label" "Phlo OS update available"
                    , Events.onClick cfg.onOpenOsUpdate
                    ]
                    [ span [ Attr.class "pulse-dot" ] []
                    , span [] [ text "OS ↑" ]
                    ]

              else
                text ""
            , button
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
                , if SetupChecklist.hasPendingItems cfg.launcherStatus then
                    span [ Attr.class "icon-btn-dot" ] []

                  else
                    text ""
                ]
            ]
        ]


viewHomeSetupBanner : Config msg -> Html msg
viewHomeSetupBanner cfg =
    if cfg.checklistDismissed then
        text ""

    else
        SetupChecklist.viewHomeCard
            { launcherStatus = cfg.launcherStatus
            , onOpenHomeSettings = cfg.onOpenHomeSettings
            , onOpenInstallPermissions = cfg.onOpenInstallPermissions
            }
            cfg.onDismissChecklist


viewUpdatesSummaryBanner : Config msg -> Html msg
viewUpdatesSummaryBanner cfg =
    if cfg.updatesAvailableCount > 0 then
        let
            label : String
            label =
                if cfg.updatesAvailableCount == 1 then
                    "1 app update ready"

                else
                    String.fromInt cfg.updatesAvailableCount ++ " app updates ready"
        in
        div [ Attr.class "banner banner-update" ]
            [ div [ Attr.class "banner-left" ]
                [ div [ Attr.class "banner-icon" ] [ Icons.arrowUpCircle 18 ]
                , div [ Attr.class "banner-text" ]
                    [ div [ Attr.class "banner-title" ] [ text label ]
                    , div [ Attr.class "banner-subtitle" ] [ text "Tap ↑ on an app icon or hold the icon to install" ]
                    ]
                ]
            , span [ Attr.class "pill pill-update" ]
                [ span [ Attr.class "pulse-dot" ] []
                , text "UPDATE"
                ]
            ]

    else
        text ""


viewSpringboardGrid : Config msg -> Html msg
viewSpringboardGrid cfg =
    div [ Attr.class "springboard-section" ]
        [ div [ Attr.class "home-app-grid" ]
            (List.map (viewAppGridTile cfg) cfg.repoApps
                ++ [ viewAddAppTile cfg.onOpenAddRepo ]
            )
        , if List.isEmpty cfg.repoApps then
            div [ Attr.class "springboard-starter" ]
                [ span [ Attr.class "springboard-hint" ]
                    [ text "No Phlo apps yet — tap Add App or start with:" ]
                , button
                    [ Attr.class "example-chip"
                    , Attr.type_ "button"
                    , Events.onClick (cfg.onQuickAddExample "phlo-cloud/learn-french")
                    ]
                    [ text "+ phlo-cloud/learn-french" ]
                ]

          else
            div [ Attr.class "springboard-hint" ]
                [ text "Hold any app for menu · Tap ✦ on an app to order a change" ]
        ]


viewAppGridTile : Config msg -> RepoApp -> Html msg
viewAppGridTile cfg app =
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

        maybeOrder : Maybe ChangeOrder
        maybeOrder =
            ChangeOrder.activeForRepo app.repo cfg.changeOrders

        orderInFlight : Bool
        orderInFlight =
            case maybeOrder of
                Just order ->
                    ChangeOrder.isInFlight order.stage

                Nothing ->
                    False

        primaryTapMsg : msg
        primaryTapMsg =
            case ( app.isInstalled, app.packageName ) of
                ( True, Just pkg ) ->
                    cfg.onLaunchApp pkg

                _ ->
                    if maybeProgress /= Nothing then
                        cfg.onOpenAppMenu app.repo

                    else
                        cfg.onInstallOrUpdateRepo app.repo

        squircleClass : String
        squircleClass =
            if orderInFlight then
                "home-squircle home-squircle--building"

            else if app.hasUpdate then
                "home-squircle home-squircle--update"

            else if not app.isInstalled then
                "home-squircle home-squircle--uninstalled"

            else
                "home-squircle"

        orderBadgeClass : String
        orderBadgeClass =
            case maybeOrder of
                Just order ->
                    if ChangeOrder.isInFlight order.stage then
                        "home-badge home-badge--order home-badge--order-busy"

                    else
                        "home-badge home-badge--order home-badge--order-ready"

                Nothing ->
                    "home-badge home-badge--order"
    in
    div [ Attr.class "home-app-cell" ]
        [ div [ Attr.class "home-squircle-stage" ]
            [ button
                [ Attr.class squircleClass
                , Attr.type_ "button"
                , Attr.attribute "data-longpress-repo" app.repo
                , Attr.title (app.displayName ++ " — tap to open, hold for actions")
                , Attr.attribute "aria-label" (app.displayName ++ " — tap to open, hold for actions")
                , Events.onClick primaryTapMsg
                ]
                [ case app.iconDataUrl of
                    Just dataUrl ->
                        img [ Attr.src dataUrl, Attr.alt app.displayName ] []

                    Nothing ->
                        span [ Attr.class "home-squircle-monogram" ]
                            [ text (RepoApp.initialMonogram app.displayName) ]
                , case maybeProgress of
                    Just progress ->
                        viewSquircleDownloadOverlay progress

                    Nothing ->
                        text ""
                ]
            , if app.hasUpdate then
                button
                    [ Attr.class "home-badge home-badge--update"
                    , Attr.type_ "button"
                    , Attr.title ("Update " ++ app.displayName)
                    , Attr.attribute "aria-label" ("Update " ++ app.displayName)
                    , Events.onClick (cfg.onInstallOrUpdateRepo app.repo)
                    ]
                    [ text "↑" ]

              else
                text ""
            , button
                [ Attr.class orderBadgeClass
                , Attr.type_ "button"
                , Attr.title ("Order a change to " ++ app.displayName)
                , Attr.attribute "aria-label" ("Order a change to " ++ app.displayName)
                , Events.onClick (cfg.onOpenOrderComposer app.repo)
                ]
                [ Icons.sparkle 11 ]
            ]
        , button
            [ Attr.class "home-app-label-btn"
            , Attr.type_ "button"
            , Events.onClick (cfg.onOpenAppMenu app.repo)
            ]
            [ span [ Attr.class "home-app-label" ] [ text app.displayName ]
            , viewSubLabel app maybeProgress maybeOrder
            ]
        ]


viewSquircleDownloadOverlay : DownloadProgress -> Html msg
viewSquircleDownloadOverlay progress =
    let
        pctLabel : String
        pctLabel =
            case RepoApp.progressPercent progress of
                Just pct ->
                    String.fromInt pct ++ "%"

                Nothing ->
                    "…"
    in
    div [ Attr.class "home-squircle-dl" ]
        [ span [ Attr.class "home-squircle-dl-pct" ] [ text pctLabel ] ]


viewSubLabel : RepoApp -> Maybe DownloadProgress -> Maybe ChangeOrder -> Html msg
viewSubLabel app maybeProgress maybeOrder =
    case maybeProgress of
        Just progress ->
            let
                shortStage : String
                shortStage =
                    case progress.stage of
                        FetchingRelease ->
                            "Fetching…"

                        Downloading ->
                            "Downloading…"

                        Inspecting ->
                            "Verifying…"

                        Idle ->
                            ""
            in
            span [ Attr.class "home-app-sublabel home-app-sublabel--active" ] [ text shortStage ]

        Nothing ->
            case maybeOrder of
                Just order ->
                    span
                        [ Attr.class
                            (if ChangeOrder.isInFlight order.stage then
                                "home-app-sublabel home-app-sublabel--order"

                             else
                                "home-app-sublabel home-app-sublabel--ready"
                            )
                        ]
                        [ text (ChangeOrder.stageShortLabel order.stage) ]

                Nothing ->
                    if app.hasUpdate then
                        span [ Attr.class "home-app-sublabel home-app-sublabel--update" ] [ text "Update ready" ]

                    else if not app.isInstalled then
                        span [ Attr.class "home-app-sublabel" ] [ text "Tap to install" ]

                    else
                        text ""


viewAddAppTile : msg -> Html msg
viewAddAppTile onOpenAdd =
    div [ Attr.class "home-app-cell" ]
        [ div [ Attr.class "home-squircle-stage" ]
            [ button
                [ Attr.class "home-squircle home-squircle--add"
                , Attr.type_ "button"
                , Attr.title "Add app from GitHub"
                , Attr.attribute "aria-label" "Add app from GitHub"
                , Events.onClick onOpenAdd
                ]
                [ Icons.plus 24 ]
            ]
        , button
            [ Attr.class "home-app-label-btn"
            , Attr.type_ "button"
            , Events.onClick onOpenAdd
            ]
            [ span [ Attr.class "home-app-label home-app-label--muted" ] [ text "Add App" ] ]
        ]


viewSecondaryDock : Config msg -> Html msg
viewSecondaryDock cfg =
    div [ Attr.class "dock-wrap" ]
        [ div [ Attr.class "ios-dock-pill" ]
            [ button
                [ Attr.class "dock-action-btn"
                , Attr.type_ "button"
                , Events.onClick cfg.onOpenAddRepo
                ]
                [ Icons.plus 17
                , span [] [ text "Add Repo" ]
                ]
            , div [ Attr.class "dock-divider" ] []
            , button
                [ Attr.class "dock-action-btn"
                , Attr.type_ "button"
                , Events.onClick cfg.onOpenDeviceDrawer
                ]
                [ Icons.grid 17
                , span [] [ text "All Apps" ]
                , span [ Attr.class "dock-count" ] [ text (String.fromInt cfg.deviceAppsCount) ]
                ]
            ]
        ]
