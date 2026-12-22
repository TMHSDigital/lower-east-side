les.json is the map the game builds the city from: an OpenStreetMap (Overpass API)
export, taken December 2026, of the streets from East Houston Street down past Grand
Street and from Eldridge Street east to Pitt Street, around Delancey, Rivington,
Orchard, Ludlow, Essex and Clinton (about 890 m by 780 m).
It ships with the game, so no download is needed.

Map data (c) OpenStreetMap contributors, available under the Open Database License
(ODbL): https://www.openstreetmap.org/copyright

places.json (every place and tag gate) and zones.json (the turf zones) are where things
stand on this map, in metres from ORIGIN in scripts/city_builder.gd. The game wrote them:
tools/test.ps1 -BakeWorld adds missing places (and writes zones.json only if the whole
file is missing); it never changes what is there. Don't edit them by hand: saves
depend on the zones and tag gates staying where they are.

If les.json is missing, the game downloads the same area on first run and caches it
in the user data folder (les_cache.json). To build a different area, change BBOX (and START_AT) at
the top of scripts/city_builder.gd, set ORIGIN to its
middle, then delete les.json, places.json, zones.json and the cached copy.
