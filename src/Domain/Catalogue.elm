module Domain.Catalogue exposing
    ( AgentMessage
    , AgentReply
    , AgentRole(..)
    , CatalogueEntry
    , isTracked
    , roleToString
    )


type alias CatalogueEntry =
    { title : String
    , description : String
    , github : String
    }


type AgentRole
    = UserRole
    | AssistantRole


type alias AgentMessage =
    { role : AgentRole
    , content : String
    }


type alias AgentReply =
    { reply : String
    , model : String
    }


roleToString : AgentRole -> String
roleToString role =
    case role of
        UserRole ->
            "user"

        AssistantRole ->
            "assistant"


isTracked : String -> List String -> Bool
isTracked github trackedRepos =
    let
        target : String
        target =
            String.toLower (String.trim github)
    in
    List.any (\repo -> String.toLower (String.trim repo) == target) trackedRepos
