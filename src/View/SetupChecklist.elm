module View.SetupChecklist exposing
    ( Config
    , hasPendingItems
    , viewHomeCard
    , viewSettingsSection
    )

import Domain.Settings exposing (LauncherStatus)
import Html exposing (Html, button, div, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons


type alias Config msg =
    { launcherStatus : LauncherStatus
    , onOpenHomeSettings : msg
    , onOpenInstallPermissions : msg
    }


hasPendingItems : LauncherStatus -> Bool
hasPendingItems status =
    status.isAndroid
        && (not status.isDefaultHome || not status.canRequestPackageInstalls)


completedCount : LauncherStatus -> Int
completedCount status =
    (if status.isDefaultHome then
        1

     else
        0
    )
        + (if status.canRequestPackageInstalls then
            1

           else
            0
          )


viewHomeCard : Config msg -> msg -> Html msg
viewHomeCard cfg onDismiss =
    if hasPendingItems cfg.launcherStatus then
        div [ Attr.class "checklist-card" ]
            [ div [ Attr.class "checklist-header" ]
                [ div [ Attr.class "checklist-heading" ]
                    [ span [ Attr.class "section-label" ] [ text "Recommended" ]
                    , span [ Attr.class "checklist-progress" ]
                        [ text (String.fromInt (completedCount cfg.launcherStatus) ++ "/2") ]
                    ]
                , button
                    [ Attr.class "checklist-dismiss"
                    , Attr.type_ "button"
                    , Attr.title "Dismiss checklist"
                    , Attr.attribute "aria-label" "Dismiss checklist"
                    , Events.onClick onDismiss
                    ]
                    [ Icons.close 16 ]
                ]
            , viewItems cfg
            ]

    else
        text ""


viewSettingsSection : Config msg -> Html msg
viewSettingsSection cfg =
    div [ Attr.class "settings-group" ]
        [ div [ Attr.class "checklist-header" ]
            [ div [ Attr.class "checklist-heading" ]
                [ div [ Attr.class "settings-title" ] [ text "Recommended" ]
                , if cfg.launcherStatus.isAndroid then
                    span [ Attr.class "checklist-progress" ]
                        [ text (String.fromInt (completedCount cfg.launcherStatus) ++ "/2") ]

                  else
                    text ""
                ]
            ]
        , viewItems cfg
        ]


viewItems : Config msg -> Html msg
viewItems cfg =
    let
        status : LauncherStatus
        status =
            cfg.launcherStatus
    in
    div [ Attr.class "checklist-items" ]
        [ viewChecklistItem
            { done = status.isAndroid && status.isDefaultHome
            , title = "Set Phlo OS as Home"
            , desc =
                if not status.isAndroid then
                    "Available on Android."

                else if status.isDefaultHome then
                    "Active default Home screen."

                else
                    "Use Phlo OS as your Android Home screen."
            , actionLabel =
                if status.isDefaultHome then
                    "Settings"

                else
                    "Set Default"
            , disabled = not status.isAndroid
            , isPrimary = status.isAndroid && not status.isDefaultHome
            , onClick = cfg.onOpenHomeSettings
            }
        , viewChecklistItem
            { done = status.isAndroid && status.canRequestPackageInstalls
            , title = "Allow APK installations"
            , desc =
                if not status.isAndroid then
                    "Device ABI: " ++ status.primaryAbi

                else if status.canRequestPackageInstalls then
                    "Allowed · ABI " ++ status.primaryAbi

                else
                    "Required to install GitHub release APKs."
            , actionLabel =
                if status.canRequestPackageInstalls then
                    "Configure"

                else
                    "Allow"
            , disabled = not status.isAndroid
            , isPrimary = status.isAndroid && not status.canRequestPackageInstalls
            , onClick = cfg.onOpenInstallPermissions
            }
        ]


type alias ItemConfig msg =
    { done : Bool
    , title : String
    , desc : String
    , actionLabel : String
    , disabled : Bool
    , isPrimary : Bool
    , onClick : msg
    }


viewChecklistItem : ItemConfig msg -> Html msg
viewChecklistItem item =
    div
        [ Attr.class
            (if item.done then
                "checklist-item checklist-item-done"

             else
                "checklist-item"
            )
        ]
        [ span
            [ Attr.class
                (if item.done then
                    "checklist-check checklist-check-done"

                 else
                    "checklist-check"
                )
            , Attr.attribute "aria-hidden" "true"
            ]
            [ if item.done then
                Icons.checkCircle 16

              else
                span [ Attr.class "checklist-circle" ] []
            ]
        , div [ Attr.class "checklist-copy" ]
            [ div [ Attr.class "checklist-item-title" ] [ text item.title ]
            , div [ Attr.class "settings-desc" ] [ text item.desc ]
            ]
        , button
            [ Attr.class
                (if item.isPrimary then
                    "btn btn-sm btn-primary"

                 else
                    "btn btn-sm btn-secondary"
                )
            , Attr.type_ "button"
            , Attr.disabled item.disabled
            , Events.onClick item.onClick
            ]
            [ text item.actionLabel ]
        ]
