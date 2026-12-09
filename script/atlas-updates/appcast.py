import argparse
import datetime
import email.utils
import os
from pathlib import Path
import xml.etree.ElementTree as ET

SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)

parser = argparse.ArgumentParser()
parser.add_argument("appcast", type=Path)
parser.add_argument("archive", type=Path)
parser.add_argument("url")
parser.add_argument("tag")
parser.add_argument("build")
args = parser.parse_args()
signature = os.environ["ATLAS_ARCHIVE_SIGNATURE"]

rss = ET.Element("rss", {"version": "2.0"})
channel = ET.SubElement(rss, "channel")
ET.SubElement(channel, "title").text = "OpenUsage with Atlas Cloud"
item = ET.SubElement(channel, "item")
ET.SubElement(item, "title").text = f"OpenUsage {args.tag.removeprefix('v')} with Atlas Cloud"
ET.SubElement(item, "pubDate").text = email.utils.format_datetime(
    datetime.datetime.now(datetime.timezone.utc), usegmt=True
)
ET.SubElement(item, f"{{{SPARKLE}}}version").text = args.build
ET.SubElement(item, f"{{{SPARKLE}}}shortVersionString").text = args.tag.removeprefix("v")
ET.SubElement(item, f"{{{SPARKLE}}}minimumSystemVersion").text = "15.0"
ET.SubElement(item, "description").text = (
    f"Based on upstream OpenUsage {args.tag}. Includes Atlas Cloud and the Settings packaging fix."
)
is_beta = "-beta." in args.tag
if is_beta:
    ET.SubElement(item, f"{{{SPARKLE}}}channel").text = "beta"
ET.SubElement(item, "enclosure", {
    "url": args.url,
    "type": "application/octet-stream",
    "length": str(args.archive.stat().st_size),
    f"{{{SPARKLE}}}edSignature": signature,
})

# Keep the latest tested build of the other channel so the in-app Beta Updates setting still works.
if args.appcast.exists():
    for other in ET.parse(args.appcast).findall("./channel/item"):
        if (other.findtext(f"{{{SPARKLE}}}channel") == "beta") != is_beta:
            channel.append(other)
            break

ET.indent(rss, space="  ")
ET.ElementTree(rss).write(args.appcast, encoding="utf-8", xml_declaration=True)
