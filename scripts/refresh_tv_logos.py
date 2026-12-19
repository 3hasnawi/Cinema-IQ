"""Build the optional MENA logo index from the public https://github.com/iptv-org/api data."""
import json
import re
import sys
import urllib.request
from pathlib import Path


def read(name):
    if len(sys.argv) > 1:
        return json.loads(Path(sys.argv[1] + name + ".json").read_bytes())
    with urllib.request.urlopen(f"https://iptv-org.github.io/api/{name}.json", timeout=30) as response:
        return json.load(response)


region = set("IQ JO AE KW QA SA BH LB SY YE PS OM EG SD MA TN LY DZ MR SO IR TR DJ KM".split())
logos = {}
for logo in read("logos"):
    match = re.fullmatch(r"https://i\.imgur\.com/([a-zA-Z0-9]+\.(?:png|jpg|jpeg|webp))", logo["url"])
    if match and logo["in_use"] and not logo["feed"] and logo["width"] <= 2048 and logo["height"] <= 2048:
        logos.setdefault(logo["channel"], match[1])

lines = []
for channel in read("channels"):
    key = channel["id"]
    if channel["country"] not in region or channel["closed"] or channel["is_nsfw"]:
        continue
    names = [channel["name"], *channel["alt_names"]]
    if key in logos and all(not re.search(r"[\r\n\t]", name) for name in names):
        lines.append("\t".join([key, logos[key], *names]))
assert len(lines) > 500
path = Path(__file__).resolve().parents[1] / "app/src/main/assets/tv-logos.tsv"
path.write_text("\n".join(sorted(lines)) + "\n", encoding="utf-8")
