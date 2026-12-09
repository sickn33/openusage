import os
import plistlib
import re
import sys
from pathlib import Path

app_path, feed_url, version, build = sys.argv[1:]
public_key = os.environ["ATLAS_SPARKLE_PUBLIC_KEY"].strip()
if not re.fullmatch(r"[a-zA-Z0-9+/]{43}=", public_key):
    raise SystemExit("Expected a base64-encoded Sparkle public key")

plist_path = Path(app_path) / "Contents" / "Info.plist"
plist = plistlib.loads(plist_path.read_bytes())
plist.update(
    CFBundleShortVersionString=version,
    CFBundleVersion=build,
    SUFeedURL=feed_url,
    SUPublicEDKey=public_key,
    SUEnableAutomaticChecks=True,
    SUAllowsAutomaticUpdates=True,
    SUAutomaticallyUpdate=True,
    SUScheduledCheckInterval=3600,
    SUVerifyUpdateBeforeExtraction=True,
    SURequireSignedFeed=True,
    SUSignedFeedFailureExpirationInterval=0,
)
plist_path.write_bytes(plistlib.dumps(plist, sort_keys=False))
