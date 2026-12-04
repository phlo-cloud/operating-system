module View.Icons exposing
    ( arrowUpCircle
    , checkCircle
    , chevronLeft
    , close
    , download
    , externalOpen
    , grid
    , info
    , moon
    , plus
    , refresh
    , search
    , settings
    , sparkle
    , sun
    , trash
    )

import Html exposing (Html)
import Svg
import Svg.Attributes as SvgAttr


iconBase : Int -> List (Svg.Svg msg) -> Html msg
iconBase size children =
    Svg.svg
        [ SvgAttr.width (String.fromInt size)
        , SvgAttr.height (String.fromInt size)
        , SvgAttr.viewBox "0 0 24 24"
        , SvgAttr.fill "none"
        , SvgAttr.stroke "currentColor"
        , SvgAttr.strokeWidth "2"
        , SvgAttr.strokeLinecap "round"
        , SvgAttr.strokeLinejoin "round"
        ]
        children


refresh : Int -> Html msg
refresh size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M21 12a9 9 0 1 1-2.64-6.36" ] []
        , Svg.polyline [ SvgAttr.points "21 3 21 9 15 9" ] []
        ]


settings : Int -> Html msg
settings size =
    iconBase size
        [ Svg.circle [ SvgAttr.cx "12", SvgAttr.cy "12", SvgAttr.r "3" ] []
        , Svg.path [ SvgAttr.d "M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 1 1-2.83 2.83l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 1 1-4 0v-.09a1.65 1.65 0 0 0-1-1.51 1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 1 1-2.83-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 1 1 0-4h.09a1.65 1.65 0 0 0 1.51-1 1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 1 1 2.83-2.83l.06.06a1.65 1.65 0 0 0 1.82.33h.01a1.65 1.65 0 0 0 1-1.51V3a2 2 0 1 1 4 0v.09a1.65 1.65 0 0 0 1 1.51h.01a1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 1 1 2.83 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82v.01a1.65 1.65 0 0 0 1.51 1H21a2 2 0 1 1 0 4h-.09a1.65 1.65 0 0 0-1.51 1z" ] []
        ]


grid : Int -> Html msg
grid size =
    iconBase size
        [ Svg.rect [ SvgAttr.x "3", SvgAttr.y "3", SvgAttr.width "7", SvgAttr.height "7", SvgAttr.rx "1.5" ] []
        , Svg.rect [ SvgAttr.x "14", SvgAttr.y "3", SvgAttr.width "7", SvgAttr.height "7", SvgAttr.rx "1.5" ] []
        , Svg.rect [ SvgAttr.x "3", SvgAttr.y "14", SvgAttr.width "7", SvgAttr.height "7", SvgAttr.rx "1.5" ] []
        , Svg.rect [ SvgAttr.x "14", SvgAttr.y "14", SvgAttr.width "7", SvgAttr.height "7", SvgAttr.rx "1.5" ] []
        ]


search : Int -> Html msg
search size =
    iconBase size
        [ Svg.circle [ SvgAttr.cx "11", SvgAttr.cy "11", SvgAttr.r "7" ] []
        , Svg.line [ SvgAttr.x1 "21", SvgAttr.y1 "21", SvgAttr.x2 "16.65", SvgAttr.y2 "16.65" ] []
        ]


close : Int -> Html msg
close size =
    iconBase size
        [ Svg.line [ SvgAttr.x1 "18", SvgAttr.y1 "6", SvgAttr.x2 "6", SvgAttr.y2 "18" ] []
        , Svg.line [ SvgAttr.x1 "6", SvgAttr.y1 "6", SvgAttr.x2 "18", SvgAttr.y2 "18" ] []
        ]


chevronLeft : Int -> Html msg
chevronLeft size =
    iconBase size
        [ Svg.polyline [ SvgAttr.points "15 18 9 12 15 6" ] []
        ]


plus : Int -> Html msg
plus size =
    iconBase size
        [ Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "5", SvgAttr.x2 "12", SvgAttr.y2 "19" ] []
        , Svg.line [ SvgAttr.x1 "5", SvgAttr.y1 "12", SvgAttr.x2 "19", SvgAttr.y2 "12" ] []
        ]


sparkle : Int -> Html msg
sparkle size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M12 3l1.9 4.8L18.7 9.7l-4.8 1.9L12 16.4l-1.9-4.8L5.3 9.7l4.8-1.9L12 3z" ] []
        , Svg.path [ SvgAttr.d "M19 15l.9 2.1L22 18l-2.1.9L19 21l-.9-2.1L16 18l2.1-.9L19 15z" ] []
        ]


externalOpen : Int -> Html msg
externalOpen size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M7 17L17 7" ] []
        , Svg.polyline [ SvgAttr.points "8 7 17 7 17 16" ] []
        ]


info : Int -> Html msg
info size =
    iconBase size
        [ Svg.circle [ SvgAttr.cx "12", SvgAttr.cy "12", SvgAttr.r "10" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "16", SvgAttr.x2 "12", SvgAttr.y2 "12" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "8", SvgAttr.x2 "12.01", SvgAttr.y2 "8" ] []
        ]


arrowUpCircle : Int -> Html msg
arrowUpCircle size =
    iconBase size
        [ Svg.circle [ SvgAttr.cx "12", SvgAttr.cy "12", SvgAttr.r "10" ] []
        , Svg.polyline [ SvgAttr.points "16 12 12 8 8 12" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "16", SvgAttr.x2 "12", SvgAttr.y2 "8" ] []
        ]


checkCircle : Int -> Html msg
checkCircle size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M22 11.08V12a10 10 0 1 1-5.93-9.14" ] []
        , Svg.polyline [ SvgAttr.points "22 4 12 14.01 9 11.01" ] []
        ]


download : Int -> Html msg
download size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4" ] []
        , Svg.polyline [ SvgAttr.points "7 10 12 15 17 10" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "15", SvgAttr.x2 "12", SvgAttr.y2 "3" ] []
        ]


trash : Int -> Html msg
trash size =
    iconBase size
        [ Svg.polyline [ SvgAttr.points "3 6 5 6 21 6" ] []
        , Svg.path [ SvgAttr.d "M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6" ] []
        , Svg.path [ SvgAttr.d "M10 11v6" ] []
        , Svg.path [ SvgAttr.d "M14 11v6" ] []
        ]


sun : Int -> Html msg
sun size =
    iconBase size
        [ Svg.circle [ SvgAttr.cx "12", SvgAttr.cy "12", SvgAttr.r "4" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "2", SvgAttr.x2 "12", SvgAttr.y2 "4" ] []
        , Svg.line [ SvgAttr.x1 "12", SvgAttr.y1 "20", SvgAttr.x2 "12", SvgAttr.y2 "22" ] []
        , Svg.line [ SvgAttr.x1 "4.93", SvgAttr.y1 "4.93", SvgAttr.x2 "6.34", SvgAttr.y2 "6.34" ] []
        , Svg.line [ SvgAttr.x1 "17.66", SvgAttr.y1 "17.66", SvgAttr.x2 "19.07", SvgAttr.y2 "19.07" ] []
        , Svg.line [ SvgAttr.x1 "2", SvgAttr.y1 "12", SvgAttr.x2 "4", SvgAttr.y2 "12" ] []
        , Svg.line [ SvgAttr.x1 "20", SvgAttr.y1 "12", SvgAttr.x2 "22", SvgAttr.y2 "12" ] []
        , Svg.line [ SvgAttr.x1 "6.34", SvgAttr.y1 "17.66", SvgAttr.x2 "4.93", SvgAttr.y2 "19.07" ] []
        , Svg.line [ SvgAttr.x1 "19.07", SvgAttr.y1 "4.93", SvgAttr.x2 "17.66", SvgAttr.y2 "6.34" ] []
        ]


moon : Int -> Html msg
moon size =
    iconBase size
        [ Svg.path [ SvgAttr.d "M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" ] []
        ]
