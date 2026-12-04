module DomainTest exposing (suite)

import Domain.Catalogue as Catalogue
import Domain.ChangeOrder as ChangeOrder exposing (ChangeOrder, OrderStage(..))
import Domain.DeviceApp as DeviceApp
import Domain.RepoApp as RepoApp
import Domain.RepoSlug as RepoSlug
import Domain.Theme as Theme
import Expect
import Test exposing (Test, describe, test)


suite : Test
suite =
    describe "Phlo OS Domain"
        [ describe "RepoSlug.parse"
            [ test "accepts standard org/repo" <|
                \_ ->
                    RepoSlug.parse "madsbuch/learn-polish"
                        |> Result.map RepoSlug.toString
                        |> Expect.equal (Ok "madsbuch/learn-polish")
            , test "normalizes full GitHub URL and strips .git" <|
                \_ ->
                    RepoSlug.parse "  https://github.com/MadsBuch/Learn-Polish.git/ "
                        |> Result.map RepoSlug.canonicalId
                        |> Expect.equal (Ok "madsbuch/learn-polish")
            , test "rejects empty or malformed input" <|
                \_ ->
                    [ "", "only-one", "a/b/c", "../evil", "-bad/repo", "owner/repo?x=1" ]
                        |> List.map RepoSlug.parse
                        |> List.all isErr
                        |> Expect.equal True
            ]
        , describe "RepoApp helpers"
            [ test "formats bytes cleanly" <|
                \_ ->
                    ( RepoApp.formatBytes 512
                    , RepoApp.formatBytes 20480
                    , RepoApp.formatBytes 5242880
                    )
                        |> Expect.equal ( "512 B", "20 KB", "5.0 MB" )
            , test "computes download percent" <|
                \_ ->
                    RepoApp.progressPercent
                        { repo = "phlo-cloud/learn-french"
                        , stage = RepoApp.Downloading
                        , downloadedBytes = 250
                        , totalBytes = 1000
                        }
                        |> Expect.equal (Just 25)
            ]
        , describe "DeviceApp.matchesQuery"
            [ test "matches label and package name case-insensitively" <|
                \_ ->
                    let
                        sample : DeviceApp.DeviceApp
                        sample =
                            { packageName = "org.mozilla.firefox"
                            , label = "Firefox"
                            , versionName = Just "130.0"
                            , versionCode = 130
                            , iconDataUrl = Nothing
                            }
                    in
                    ( DeviceApp.matchesQuery "fire" sample
                    , DeviceApp.matchesQuery "MOZILLA" sample
                    , DeviceApp.matchesQuery "chrome" sample
                    )
                        |> Expect.equal ( True, True, False )
            ]
        , describe "Theme"
            [ test "parses preferences and resolves against system dark mode" <|
                \_ ->
                    [ Theme.resolve True (Theme.parsePreference "system")
                    , Theme.resolve False (Theme.parsePreference "system")
                    , Theme.resolve True (Theme.parsePreference "light")
                    , Theme.resolve False (Theme.parsePreference "dark")
                    ]
                        |> Expect.equal [ Theme.Dark, Theme.Light, Theme.Light, Theme.Dark ]
            , test "toggles between dark and light preferences" <|
                \_ ->
                    ( Theme.toggle Theme.Dark
                    , Theme.toggle Theme.Light
                    )
                        |> Expect.equal ( Theme.LightTheme, Theme.DarkTheme )
            ]
        , describe "ChangeOrder mock flow"
            [ test "progresses through Queued -> Coding -> BuildingApk -> OrderReady" <|
                \_ ->
                    [ ChangeOrder.stageAt 1000 2000
                    , ChangeOrder.stageAt 1000 5000
                    , ChangeOrder.stageAt 1000 10000
                    , ChangeOrder.stageAt 1000 15000
                    ]
                        |> Expect.equal [ Queued, Coding, BuildingApk, OrderReady ]
            , test "advanceAll detects newly completed orders once" <|
                \_ ->
                    let
                        initial : ChangeOrder
                        initial =
                            { id = 1
                            , repo = "phlo-cloud/learn-french"
                            , prompt = "Make cards larger"
                            , createdAtMs = 1000
                            , stage = BuildingApk
                            }

                        firstTick : { orders : List ChangeOrder, newlyReady : List ChangeOrder }
                        firstTick =
                            ChangeOrder.advanceAll 15000 [ initial ]

                        secondTick : { orders : List ChangeOrder, newlyReady : List ChangeOrder }
                        secondTick =
                            ChangeOrder.advanceAll 16000 firstTick.orders
                    in
                    ( List.length firstTick.newlyReady
                    , List.length secondTick.newlyReady
                    , ChangeOrder.hasAnyInFlight firstTick.orders
                    )
                        |> Expect.equal ( 1, 0, False )
            ]
        , describe "Catalogue helpers"
            [ test "detects tracked repos case-insensitively" <|
                \_ ->
                    ( Catalogue.isTracked "phlo-cloud/learn-french" [ "Phlo-Cloud/Learn-French" ]
                    , Catalogue.isTracked "phlo-cloud/commonplace" [ "phlo-cloud/learn-french" ]
                    )
                        |> Expect.equal ( True, False )
            , test "serializes agent roles" <|
                \_ ->
                    ( Catalogue.roleToString Catalogue.UserRole
                    , Catalogue.roleToString Catalogue.AssistantRole
                    )
                        |> Expect.equal ( "user", "assistant" )
            ]
        ]


isErr : Result e a -> Bool
isErr res =
    case res of
        Ok _ ->
            False

        Err _ ->
            True
