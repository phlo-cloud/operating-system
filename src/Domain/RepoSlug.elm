module Domain.RepoSlug exposing
    ( RepoSlug
    , canonicalId
    , parse
    , toString
    )


type RepoSlug
    = RepoSlug
        { owner : String
        , name : String
        }


parse : String -> Result String RepoSlug
parse raw =
    let
        trimmed : String
        trimmed =
            String.trim raw
    in
    if String.isEmpty trimmed then
        Err "Enter a repository in org/repo format (e.g. phlo-cloud/learn-french)."

    else
        let
            withoutPrefix : String
            withoutPrefix =
                trimmed
                    |> stripPrefix "https://github.com/"
                    |> stripPrefix "http://github.com/"
                    |> stripPrefix "github.com/"
                    |> trimSlashes
        in
        case String.split "/" withoutPrefix of
            [ rawOwner, rawName ] ->
                validateOwner rawOwner
                    |> Result.andThen
                        (\validOwner ->
                            validateName (stripSuffix ".git" rawName)
                                |> Result.map
                                    (\validName ->
                                        RepoSlug
                                            { owner = validOwner
                                            , name = validName
                                            }
                                    )
                        )

            _ ->
                Err "Use org/repo format (e.g. phlo-cloud/learn-french)."


toString : RepoSlug -> String
toString (RepoSlug slug) =
    slug.owner ++ "/" ++ slug.name


canonicalId : RepoSlug -> String
canonicalId (RepoSlug slug) =
    String.toLower slug.owner ++ "/" ++ String.toLower slug.name


validateOwner : String -> Result String String
validateOwner value =
    if String.isEmpty value || String.length value > 39 then
        Err "Organization/owner must be 1 to 39 characters."

    else if String.startsWith "-" value || String.endsWith "-" value || String.contains "--" value then
        Err "Owner cannot start or end with '-' or contain '--'."

    else if not (List.all isOwnerChar (String.toList value)) then
        Err "Owner may only contain ASCII letters, digits, and '-'."

    else
        Ok value


validateName : String -> Result String String
validateName value =
    if String.isEmpty value || String.length value > 100 then
        Err "Repository name must be 1 to 100 characters."

    else if value == "." || value == ".." then
        Err "Repository name cannot be '.' or '..'."

    else if not (List.all isRepoChar (String.toList value)) then
        Err "Repository name may only contain ASCII letters, digits, '-', '_', and '.'."

    else
        Ok value


isOwnerChar : Char -> Bool
isOwnerChar ch =
    isAsciiAlphaNum ch || ch == '-'


isRepoChar : Char -> Bool
isRepoChar ch =
    isAsciiAlphaNum ch || ch == '-' || ch == '_' || ch == '.'


isAsciiAlphaNum : Char -> Bool
isAsciiAlphaNum ch =
    let
        code : Int
        code =
            Char.toCode ch
    in
    (code >= 48 && code <= 57)
        || (code >= 65 && code <= 90)
        || (code >= 97 && code <= 122)


stripPrefix : String -> String -> String
stripPrefix prefix value =
    if String.startsWith prefix value then
        String.dropLeft (String.length prefix) value

    else
        value


stripSuffix : String -> String -> String
stripSuffix suffix value =
    if String.endsWith suffix value then
        String.dropRight (String.length suffix) value

    else
        value


trimSlashes : String -> String
trimSlashes value =
    if String.startsWith "/" value then
        trimSlashes (String.dropLeft 1 value)

    else if String.endsWith "/" value then
        trimSlashes (String.dropRight 1 value)

    else
        value
