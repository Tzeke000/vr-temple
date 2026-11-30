"""Bold instances + glyph subsets of the sign fonts (street-1105, W11). Run with a venv that has fontTools:
   python make_fonts.py SRC_DIR PROJECT_DIR"""
import json, os, sys
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset

src, proj = sys.argv[1], sys.argv[2]
out = os.path.join(proj, "assets", "fonts"); os.makedirs(out, exist_ok=True)
def chars(city):
    d = json.load(open(os.path.join(proj, "data", "city2", city + ".json")))
    return "".join(sorted({c for r in d["roads"] for c in r.get("name", "")}))
latin = "".join(chr(c) for c in range(0x20, 0x7F)) + "·–—’é"
jobs = [
    ("Overpass[wght].ttf", "overpass_bold.ttf", {"wght": 700}, latin),
    ("NotoSansJP[wght].ttf", "notosansjp_bold_signs.ttf", {"wght": 700}, chars("shinjuku_tokyo") + "新通り" + latin),
    ("NotoSansArabic[wdth,wght].ttf", "notosansarabic_bold_signs.ttf", {"wght": 700, "wdth": 100}, chars("dubai_downtown") + "٠١٢٣٤٥٦٧٨٩"),
    ("Rajdhani-Bold.ttf", "rajdhani_bold.ttf", None, latin),
]
for s, d, loc, text in jobs:
    f = TTFont(os.path.join(src, s))
    if loc: f = instancer.instantiateVariableFont(f, loc)
    o = subset.Options(); o.layout_features = ["*"]; o.name_IDs = ["*"]; o.notdef_outline = True
    sub = subset.Subsetter(o); sub.populate(text=text); sub.subset(f)
    f.save(os.path.join(out, d)); print(d, os.path.getsize(os.path.join(out, d)), "bytes,", len(text), "chars")
