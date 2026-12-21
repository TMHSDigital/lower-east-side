les.json is the map the game builds the city from: an OpenStreetMap (Overpass API)
export, taken December 2026, of the streets from East Houston Street down past Grand
Street and from Eldridge Street east to Pitt Street, around Delancey, Rivington,
Orchard, Ludlow, Essex and Clinton (about 890 m by 780 m).
It ships with the game, so no download is needed.

Map data (c) OpenStreetMap contributors, available under the Open Database License
(ODbL): https://www.openstreetmap.org/copyright

If les.json is missing, the game downloads the same area on first run and caches it
in the user data folder (les_cache.json). To build a different area, change BBOX (and START_AT) at
the top of scripts/city_builder.gd, then delete les.json and the cached copy.
