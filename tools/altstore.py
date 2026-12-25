"""Catalogue lu par AltStore pour proposer Lemwincher, puis ses nouvelles versions, sur l'iPhone lui-même.
Il est publié avec chaque version, à côté de Lemwincher.ipa, et ne décrit que ce fichier.
Format : https://faq.altstore.io/developers/make-a-source

    python3 tools/altstore.py Lemwincher.ipa v60 notes.md > altstore.json
"""
import datetime
import hashlib
import json
import os
import plistlib
import re
import sys
import zipfile

REPOSITORY = "abasse-ali/lemwincher"
RAW = f"https://raw.githubusercontent.com/{REPOSITORY}/main"
SCREENSHOTS = "design/altstore"
SLOGAN = "Le moins cher, près de chez vous"

ipa, tag, notes = sys.argv[1:4]
with zipfile.ZipFile(ipa) as archive:
    names = archive.namelist()
    path = next(name for name in names if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", name))
    info = plistlib.loads(archive.read(path))
    # L'app et son extension (minuteurs de la Dynamic Island).
    plists = [info] + [plistlib.loads(archive.read(name)) for name in names
                       if re.fullmatch(r"Payload/[^/]+\.app/PlugIns/[^/]+\.appex/Info\.plist", name)]
with open(ipa, "rb") as file:
    sha256 = hashlib.sha256(file.read()).hexdigest()
with open(notes, encoding="utf-8") as file:
    # Sans le numéro de la modification sur GitHub : « … (#12) ».
    news = re.sub(r"\s*\(#\d+\)$", "", file.read().strip(), count=1, flags=re.M)

pictures = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), *SCREENSHOTS.split("/"))
screenshots = sorted(name for name in os.listdir(pictures) if name.endswith(".png")) if os.path.isdir(pictures) else []

catalog = {
    "name": "Lemwincher",
    "subtitle": SLOGAN,
    "website": f"https://github.com/{REPOSITORY}",
    "tintColor": "#17994F",
    "apps": [{
        "name": info["CFBundleDisplayName"],
        # AltStore y ajoute l'identifiant de l'équipe, comme Sideloadly : avec le même identifiant Apple,
        # l'app remplace celle déjà installée et garde ses données.
        "bundleIdentifier": info["CFBundleIdentifier"],
        "developerName": REPOSITORY.split("/")[0],
        "subtitle": SLOGAN,
        "localizedDescription": "Compare les prix des supermarchés et des carburants autour de vous, chiffre votre liste "
                                "de courses magasin par magasin, tient votre budget du mois et propose des recettes.",
        "iconURL": f"{RAW}/Lemwincher/Resources/Assets.xcassets/AppIcon.appiconset/icon-light.png",
        "tintColor": "#17994F",
        "category": "lifestyle",
        **({"screenshots": [f"{RAW}/{SCREENSHOTS}/{name}" for name in screenshots]} if screenshots else {}),
        # AltStore refuse un fichier qui ne correspond pas exactement à ces valeurs.
        "versions": [{
            "version": info["CFBundleShortVersionString"],
            "buildVersion": info["CFBundleVersion"],
            "date": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "localizedDescription": news,
            "downloadURL": f"https://github.com/{REPOSITORY}/releases/download/{tag}/{os.path.basename(ipa)}",
            "size": os.path.getsize(ipa),
            "sha256": sha256,
            "minOSVersion": info["MinimumOSVersion"],
        }],
        # Tout ce que l'app peut demander : AltStore refuse de l'installer s'il en manque.
        "appPermissions": {
            "entitlements": [],
            "privacy": {key: text for plist in plists for key, text in plist.items()
                        if re.fullmatch(r"NS\w+UsageDescription", key)},
        },
    }],
    "news": [],
}
sys.stdout.reconfigure(encoding="utf-8")
json.dump(catalog, sys.stdout, ensure_ascii=False, indent=2)
print()
