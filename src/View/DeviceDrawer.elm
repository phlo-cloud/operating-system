module View.DeviceDrawer exposing
    ( Config
    , view
    )

import Domain.DeviceApp as DeviceApp exposing (DeviceApp)
import Domain.RepoApp as RepoApp
import Html exposing (Html, button, div, img, input, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons


type alias Config msg =
    { deviceApps : List DeviceApp
    , query : String
    , onQueryChanged : String -> msg
    , onClose : msg
    , onLaunchApp : String -> msg
    }


view : Config msg -> Html msg
view cfg =
    let
        filtered : List DeviceApp
        filtered =
            List.filter (DeviceApp.matchesQuery cfg.query) cfg.deviceApps
    in
    div [ Attr.class "drawer-overlay" ]
        [ div [ Attr.class "drawer-header" ]
            [ div []
                [ div [ Attr.class "drawer-title" ] [ text "All Device Apps" ]
                , div [ Attr.class "drawer-subtitle" ]
                    [ text (String.fromInt (List.length filtered) ++ " of " ++ String.fromInt (List.length cfg.deviceApps) ++ " installed") ]
                ]
            , button
                [ Attr.class "icon-btn"
                , Attr.type_ "button"
                , Attr.title "Close app drawer"
                , Attr.attribute "aria-label" "Close app drawer"
                , Events.onClick cfg.onClose
                ]
                [ Icons.close 18 ]
            ]
        , div [ Attr.class "drawer-search-wrap" ]
            [ span [ Attr.class "drawer-search-icon" ] [ Icons.search 17 ]
            , input
                [ Attr.class "drawer-search"
                , Attr.type_ "search"
                , Attr.placeholder "Filter device apps…"
                , Attr.value cfg.query
                , Events.onInput cfg.onQueryChanged
                ]
                []
            ]
        , if List.isEmpty filtered then
            div [ Attr.class "empty-state", Attr.style "margin" "20px" ]
                [ div [ Attr.class "empty-state-title" ] [ text "No matching apps" ]
                , div [ Attr.class "empty-state-body" ] [ text "Try a different app name or package filter." ]
                ]

          else
            div [ Attr.class "device-apps-grid" ]
                (List.map (viewDeviceAppTile cfg.onLaunchApp) filtered)
        ]


viewDeviceAppTile : (String -> msg) -> DeviceApp -> Html msg
viewDeviceAppTile onLaunch app =
    button
        [ Attr.class "device-app-tile"
        , Attr.type_ "button"
        , Attr.title app.packageName
        , Events.onClick (onLaunch app.packageName)
        ]
        [ div [ Attr.class "device-app-icon" ]
            [ case app.iconDataUrl of
                Just dataUrl ->
                    img [ Attr.src dataUrl, Attr.alt app.label ] []

                Nothing ->
                    text (RepoApp.initialMonogram app.label)
            ]
        , span [ Attr.class "device-app-label" ] [ text app.label ]
        ]
