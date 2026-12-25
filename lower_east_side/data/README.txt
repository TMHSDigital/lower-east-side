les.json is the map the game builds the city from: OpenStreetMap (Overpass API) data,
taken December 2026, for the whole Lower East Side: from East Houston Street and the
Bowery down past Chatham Square to the Brooklyn Bridge, and east to the East River
(about 2.4 km by 1.8 km). Where it ends is the outline in scripts/world/outline.gd.
It ships with the game, so no download is needed.

It is made of two exports. The first map's blocks (Houston to past Grand Street,
Eldridge to Pitt) come first in the file, exactly as they were, because the places and
zones below stand on them; the rest comes from a later export of the bigger area. To
rebuild it, from the top of the repository:

  git show 54cbc96:lower_east_side/data/les.json > OLD.json
  (download NEW.json from an Overpass server: ways with building, highway,
   natural=water, natural=coastline or leisure=park in the box
   40.7060,-74.0035,40.7250,-73.9720, with "out geom")
  python -I tools/make_map.py OLD.json NEW.json lower_east_side/data/les.json

Keep OLD.json and NEW.json outside the repository. The game itself leaves out the
stretches of street that run through buildings, and the buildings the map marks as
underground, such as the subway station below Delancey and Essex Streets
(scripts/world/street_trim.gd).

Map data (c) OpenStreetMap contributors, available under the Open Database License
(ODbL): https://www.openstreetmap.org/copyright

places.json (every place and tag gate) and zones.json (the turf zones) are where things
stand on this map, in metres from ORIGIN in scripts/city_builder.gd. The game wrote them:
tools/test.ps1 -BakeWorld adds missing places, and zones for ground inside the outline
that has none (cut as scripts/catalog/turf_areas.gd says); it never changes what is
there. They are made from the map data and under the same license. Don't edit them by hand: saves depend on the zones and tag gates staying where
they are.

streets.bin is the streets of les.json drawn as a picture from above: how far each spot is
from the curb, which way the street runs there, and where the paint and the manholes are
(scripts/world/ground.gd). It is made from the map data and under the same license.
tools/test.ps1 -BakeWorld writes it when the streets have changed; delete it first if only
the way ground.gd draws them did. Without it the game draws it at every start, which takes
a few seconds.

If les.json is missing, the game downloads the box round the outline on first run and
caches it in the user data folder, as les_cache_<area>.json: the name goes by the box
asked for, so a cache of another area (such as the first map's les_cache.json) is
ignored, and left where it is. To build a different area, change the outline (and
START_AT and M1_BBOX in scripts/city_builder.gd, with ORIGIN in the middle of it), then
delete les.json, places.json and zones.json, and run tools/test.ps1 -BakeWorld once:
without zones.json a run can't be saved.
