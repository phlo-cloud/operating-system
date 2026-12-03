module Domain.Theme exposing
    ( ResolvedTheme(..)
    , ThemePreference(..)
    , parsePreference
    , preferenceToString
    , resolve
    , resolvedToString
    , toggle
    )


type ThemePreference
    = SystemTheme
    | LightTheme
    | DarkTheme


type ResolvedTheme
    = Light
    | Dark


parsePreference : String -> ThemePreference
parsePreference raw =
    case String.toLower (String.trim raw) of
        "light" ->
            LightTheme

        "dark" ->
            DarkTheme

        _ ->
            SystemTheme


preferenceToString : ThemePreference -> String
preferenceToString pref =
    case pref of
        SystemTheme ->
            "system"

        LightTheme ->
            "light"

        DarkTheme ->
            "dark"


resolve : Bool -> ThemePreference -> ResolvedTheme
resolve systemPrefersDark pref =
    case pref of
        LightTheme ->
            Light

        DarkTheme ->
            Dark

        SystemTheme ->
            if systemPrefersDark then
                Dark

            else
                Light


resolvedToString : ResolvedTheme -> String
resolvedToString resolved =
    case resolved of
        Light ->
            "light"

        Dark ->
            "dark"


toggle : ResolvedTheme -> ThemePreference
toggle current =
    case current of
        Dark ->
            LightTheme

        Light ->
            DarkTheme
