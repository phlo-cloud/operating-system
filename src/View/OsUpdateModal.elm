module View.OsUpdateModal exposing
    ( Config
    , view
    )

import Domain.RepoApp as RepoApp exposing (DownloadProgress, DownloadStage(..), OsUpdateStatus)
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons


type alias Config msg =
    { osUpdate : OsUpdateStatus
    , maybeDownload : Maybe DownloadProgress
    , isUpdating : Bool
    , onUpdateNow : msg
    , onDismiss : msg
    }


view : Config msg -> Html msg
view cfg =
    let
        busy : Bool
        busy =
            cfg.isUpdating || cfg.maybeDownload /= Nothing

        sizeMeta : String
        sizeMeta =
            case cfg.osUpdate.latestRelease of
                Just rel ->
                    RepoApp.formatBytes rel.apkAsset.size ++ " · Signed Android APK"

                Nothing ->
                    "Signed Android APK"

        notesText : String
        notesText =
            cfg.osUpdate.latestRelease
                |> Maybe.map (\r -> String.trim r.body)
                |> Maybe.withDefault ""
    in
    div [ Attr.class "ios-popover-layer" ]
        [ button
            [ Attr.class "overlay-scrim"
            , Attr.type_ "button"
            , Attr.attribute "aria-label" "Dismiss Phlo OS update prompt"
            , Attr.disabled busy
            , Events.onClick cfg.onDismiss
            ]
            []
        , div [ Attr.class "os-update-dialog" ]
            [ div [ Attr.class "os-update-badge-wrap" ]
                [ div [ Attr.class "os-update-emblem" ]
                    [ Icons.arrowUpCircle 24 ]
                , span [ Attr.class "pill pill-update" ]
                    [ span [ Attr.class "pulse-dot" ] []
                    , text "SYSTEM UPDATE"
                    ]
                ]
            , div [ Attr.class "os-update-copy" ]
                [ div [ Attr.class "os-update-title" ] [ text "Update Phlo OS?" ]
                , div [ Attr.class "os-update-subtitle" ]
                    [ text "A newer release of Phlo Operating System is available. Updating keeps your launcher and apps intact." ]
                ]
            , div [ Attr.class "os-update-meta-card" ]
                [ div [ Attr.class "os-update-version-line" ]
                    [ text (RepoApp.osVersionDeltaText cfg.osUpdate) ]
                , div [ Attr.class "os-update-size-line" ]
                    [ text sizeMeta ]
                ]
            , if String.isEmpty notesText then
                text ""

              else
                div [ Attr.class "release-notes os-update-notes" ]
                    [ text notesText ]
            , case cfg.maybeDownload of
                Just progress ->
                    viewDownloadProgress progress

                Nothing ->
                    text ""
            , div [ Attr.class "os-update-actions" ]
                [ button
                    [ Attr.class "btn btn-update os-update-primary-btn"
                    , Attr.type_ "button"
                    , Attr.disabled busy
                    , Events.onClick cfg.onUpdateNow
                    ]
                    [ Icons.download 16
                    , span []
                        [ text
                            (if busy then
                                "Downloading Update…"

                             else
                                "Update Now"
                            )
                        ]
                    ]
                , button
                    [ Attr.class "btn btn-secondary os-update-later-btn"
                    , Attr.type_ "button"
                    , Attr.disabled busy
                    , Events.onClick cfg.onDismiss
                    ]
                    [ text "Later" ]
                ]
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
