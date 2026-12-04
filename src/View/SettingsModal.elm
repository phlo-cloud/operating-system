module View.SettingsModal exposing
    ( Config
    , view
    )

import Domain.Settings exposing (LauncherStatus)
import Domain.Theme exposing (ThemePreference(..))
import Html exposing (Html, button, div, form, input, span, text)
import Html.Attributes as Attr
import Html.Events as Events
import View.Icons as Icons
import View.SetupChecklist as SetupChecklist


type alias Config msg =
    { launcherStatus : LauncherStatus
    , themePreference : ThemePreference
    , hasGithubToken : Bool
    , tokenInput : String
    , hasOpenrouterKey : Bool
    , openrouterKeyInput : String
    , onSelectTheme : ThemePreference -> msg
    , onTokenInputChanged : String -> msg
    , onSaveToken : msg
    , onClearToken : msg
    , onOpenrouterKeyInputChanged : String -> msg
    , onSaveOpenrouterKey : msg
    , onClearOpenrouterKey : msg
    , onOpenHomeSettings : msg
    , onOpenInstallPermissions : msg
    , onClose : msg
    }


view : Config msg -> Html msg
view cfg =
    div [ Attr.class "modal-backdrop" ]
        [ div [ Attr.class "modal-sheet" ]
            [ div [ Attr.class "modal-header" ]
                [ span [ Attr.class "modal-title" ] [ text "Phlo OS Settings" ]
                , button
                    [ Attr.class "icon-btn"
                    , Attr.type_ "button"
                    , Attr.attribute "aria-label" "Close settings"
                    , Events.onClick cfg.onClose
                    ]
                    [ Icons.close 18 ]
                ]
            , SetupChecklist.viewSettingsSection
                { launcherStatus = cfg.launcherStatus
                , onOpenHomeSettings = cfg.onOpenHomeSettings
                , onOpenInstallPermissions = cfg.onOpenInstallPermissions
                }
            , viewAppearanceSection cfg
            , viewOpenrouterKeySection cfg
            , viewGithubTokenSection cfg
            ]
        ]


viewAppearanceSection : Config msg -> Html msg
viewAppearanceSection cfg =
    div [ Attr.class "settings-group" ]
        [ div []
            [ div [ Attr.class "settings-title" ] [ text "Appearance" ]
            , div [ Attr.class "settings-desc" ] [ text "Follow the system theme or choose light or dark mode." ]
            ]
        , div [ Attr.class "theme-segmented", Attr.attribute "role" "radiogroup", Attr.attribute "aria-label" "Theme" ]
            [ themeOption cfg SystemTheme "Auto"
            , themeOption cfg LightTheme "Light"
            , themeOption cfg DarkTheme "Dark"
            ]
        ]


themeOption : Config msg -> ThemePreference -> String -> Html msg
themeOption cfg option label =
    let
        isActive : Bool
        isActive =
            cfg.themePreference == option
    in
    button
        [ Attr.class
            (if isActive then
                "theme-seg-btn theme-seg-btn-active"

             else
                "theme-seg-btn"
            )
        , Attr.type_ "button"
        , Attr.attribute "role" "radio"
        , Attr.attribute "aria-checked"
            (if isActive then
                "true"

             else
                "false"
            )
        , Events.onClick (cfg.onSelectTheme option)
        ]
        [ text label ]


viewOpenrouterKeySection : Config msg -> Html msg
viewOpenrouterKeySection cfg =
    div [ Attr.class "settings-group" ]
        [ div []
            [ div [ Attr.class "settings-title" ] [ text "OpenRouter API Key" ]
            , div [ Attr.class "settings-desc" ]
                [ text
                    (if cfg.hasOpenrouterKey then
                        "Your OpenRouter API key is saved and ready for the Phlo App Builder agent."

                     else
                        "Add an OpenRouter API key to make your own apps with the Phlo agent."
                    )
                ]
            ]
        , form
            [ Attr.class "add-repo-form"
            , Events.onSubmit cfg.onSaveOpenrouterKey
            ]
            [ input
                [ Attr.class "repo-input"
                , Attr.type_ "password"
                , Attr.placeholder "sk-or-v1-..."
                , Attr.value cfg.openrouterKeyInput
                , Events.onInput cfg.onOpenrouterKeyInputChanged
                ]
                []
            , button
                [ Attr.class "btn btn-sm btn-primary"
                , Attr.type_ "submit"
                , Attr.disabled (String.isEmpty (String.trim cfg.openrouterKeyInput))
                ]
                [ text "Save" ]
            ]
        , if cfg.hasOpenrouterKey then
            button
                [ Attr.class "btn btn-sm btn-danger"
                , Attr.type_ "button"
                , Events.onClick cfg.onClearOpenrouterKey
                ]
                [ text "Remove Saved Key" ]

          else
            text ""
        ]


viewGithubTokenSection : Config msg -> Html msg
viewGithubTokenSection cfg =
    div [ Attr.class "settings-group" ]
        [ div []
            [ div [ Attr.class "settings-title" ] [ text "GitHub Token (Optional)" ]
            , div [ Attr.class "settings-desc" ]
                [ text
                    (if cfg.hasGithubToken then
                        "A personal access token is saved for private repositories and higher API rate limits."

                     else
                        "Add a GitHub Personal Access Token to install APKs from private org/repo repositories or avoid rate limits."
                    )
                ]
            ]
        , form
            [ Attr.class "add-repo-form"
            , Events.onSubmit cfg.onSaveToken
            ]
            [ input
                [ Attr.class "repo-input"
                , Attr.type_ "password"
                , Attr.placeholder "ghp_... or github_pat_..."
                , Attr.value cfg.tokenInput
                , Events.onInput cfg.onTokenInputChanged
                ]
                []
            , button
                [ Attr.class "btn btn-sm btn-primary"
                , Attr.type_ "submit"
                , Attr.disabled (String.isEmpty (String.trim cfg.tokenInput))
                ]
                [ text "Save" ]
            ]
        , if cfg.hasGithubToken then
            button
                [ Attr.class "btn btn-sm btn-danger"
                , Attr.type_ "button"
                , Events.onClick cfg.onClearToken
                ]
                [ text "Remove Saved Token" ]

          else
            text ""
        ]
