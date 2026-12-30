#!/usr/bin/env python3
"""Platina's App Store page in App Store Connect, from appstore/metadata.json (docs/app-store.md).

Through the App Store Connect API with the repository's key (Actions → App Store): the name,
subtitle and privacy policy of each language, the categories, the version's description, keywords,
promotional text and links, the screenshots (scripts/store_frames.py's frames), the age rating
answers, the notes for App Review, the copyright, the content rights answer, the price and the
countries, and Platina Pro's subscriptions (the subscriptions part). Without --apply it only reads App Store Connect and prints what it would change.

What the API cannot do stays in App Store Connect's web pages: App Privacy. The review contact and
the test account are typed there by the owner (the repository is public), and the build to submit
and the submission itself are the owner's.

Usage:
    ASC_KEY_ID=… ASC_ISSUER_ID=… ASC_KEY_PATH=AuthKey.p8 \\
      python3 scripts/asc_metadata.py [--apply] [--parts info,texts,…,rights,price,availability] \\
      [--frames screenshots/store]
"""

import argparse
import hashlib
import json
import os
import sys
import time
from urllib.parse import urlsplit

import jwt
import requests

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
API = "https://api.appstoreconnect.apple.com"
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
# A version in one of these states once reached the store: the next one is an update and needs
# "What's New"; the first version cannot have it (App Store Connect refuses the field).
RELEASED = {"READY_FOR_SALE", "READY_FOR_DISTRIBUTION", "REPLACED_WITH_NEW_VERSION",
            "REMOVED_FROM_SALE", "DEVELOPER_REMOVED_FROM_SALE"}
# A subscription in one of these states was never sent to App Review.
UNSENT = {"MISSING_METADATA", "READY_TO_SUBMIT"}
WHATS_NEW_LIMIT = 4000
ALL_PARTS = ["info", "texts", "screenshots", "age", "review", "rights", "price", "availability"]
# "submit" is never in the default: it picks --build for the version and sends it to App Review;
# "build" only picks it.
# "subscriptions" is not either: Platina Pro's group, products, prices and free trial (made once).


class ASC:
    def __init__(self, key_id, issuer, key_path, apply):
        self.key_id, self.issuer = key_id, issuer
        self.key = open(key_path).read()
        self.apply = apply
        self.token, self.expires = None, 0
        self.failures = []

    def _auth(self):
        if time.time() > self.expires - 60:
            now = int(time.time())
            self.expires = now + 15 * 60
            self.token = jwt.encode(
                {"iss": self.issuer, "iat": now, "exp": self.expires, "aud": "appstoreconnect-v1"},
                self.key, algorithm="ES256", headers={"kid": self.key_id, "typ": "JWT"},
            )
        return {"Authorization": f"Bearer {self.token}"}

    def request(self, method, path, body=None, params=None):
        url = path if path.startswith("http") else API + path
        for attempt in range(3):
            r = requests.request(method, url, headers=self._auth(), json=body, params=params, timeout=60)
            if r.status_code == 429 or r.status_code >= 500:
                time.sleep(2 ** attempt * 5)
                continue
            break
        if r.status_code >= 400:
            try:
                errors = r.json().get("errors", [])
                detail = "; ".join(f"{e.get('code')}: {e.get('detail') or e.get('title')}" for e in errors)
            except ValueError:
                detail = r.text[:300]
            raise RuntimeError(f"{method} {path} → {r.status_code} {detail}")
        return r.json() if r.content else {}

    def get(self, path, **params):
        return self.request("GET", path, params=params or None)

    def write(self, method, path, body, what):
        """A change: made with --apply, printed either way."""
        print(f"    {'→' if self.apply else '(would)'} {what}")
        if not self.apply:
            return None
        return self.request(method, path, body)

    def step(self, name, fn):
        print(f"\n━━ {name}")
        try:
            fn()
        except Exception as error:  # one part failing does not stop the others
            print(f"  ✗ {error}")
            self.failures.append(f"{name}: {error}")


def changed(current, wanted):
    return {k: v for k, v in wanted.items() if current.get(k) != v}


def show(value, limit=70):
    text = json.dumps(value, ensure_ascii=False)
    return text if len(text) <= limit else text[:limit] + "…"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--apply", action="store_true", help="write to App Store Connect (otherwise only show)")
    parser.add_argument("--parts", default=",".join(ALL_PARTS), help="comma-separated: " + ",".join(ALL_PARTS))
    parser.add_argument("--frames", default=os.path.join(ROOT, "screenshots/store"))
    parser.add_argument("--build", default="", help="with the build or submit part: the build number")
    parser.add_argument("--metadata", default=os.path.join(ROOT, "appstore/metadata.json"))
    args = parser.parse_args()
    parts = [p.strip() for p in args.parts.split(",") if p.strip()]
    meta = json.load(open(args.metadata, encoding="utf-8"))

    asc = ASC(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"], os.environ["ASC_KEY_PATH"], args.apply)
    print("Mode:", "APPLY" if args.apply else "dry run (nothing is written)")

    apps = asc.get("/v1/apps", **{"filter[bundleId]": meta["bundleId"]})["data"]
    if not apps:
        sys.exit(f"No app with the bundle id {meta['bundleId']} in App Store Connect")
    app = apps[0]
    print(f"App: {app['attributes']['name']} ({app['id']}), primary language {app['attributes'].get('primaryLocale')}, "
          f"content rights: {app['attributes'].get('contentRightsDeclaration')}")

    infos = asc.get(f"/v1/apps/{app['id']}/appInfos")["data"]
    info = next((i for i in infos if (i["attributes"].get("state") or i["attributes"].get("appStoreState")) != "READY_FOR_DISTRIBUTION"), infos[0])
    print(f"App info: {info['id']} ({info['attributes'].get('state') or info['attributes'].get('appStoreState')})")

    versions = asc.get(f"/v1/apps/{app['id']}/appStoreVersions", **{"filter[platform]": "IOS", "limit": 20})["data"]
    for v in versions:
        print(f"Version {v['attributes']['versionString']}: {v['attributes'].get('appStoreState')} / {v['attributes'].get('appVersionState')}, "
              f"release: {v['attributes'].get('releaseType')}")
    version = next((v for v in versions if v["attributes"].get("appStoreState") in EDITABLE), None)
    is_update = any(
        v["attributes"].get("appStoreState") in RELEASED or v["attributes"].get("appVersionState") in RELEASED
        for v in versions
    )
    if version and version["attributes"]["versionString"] != meta["versionString"] and set(parts) - {"subscriptions"}:
        # A version not sent yet takes the number of the builds: a build of 1.1 cannot go with 1.0.
        asc.write("PATCH", f"/v1/appStoreVersions/{version['id']}", {"data": {
            "type": "appStoreVersions", "id": version["id"],
            "attributes": {"versionString": meta["versionString"]},
        }}, f"version {version['attributes']['versionString']} → {meta['versionString']}")
    if version is None and set(parts) - {"subscriptions"}:  # subscriptions need no new version
        version = asc.write("POST", "/v1/appStoreVersions", {"data": {
            "type": "appStoreVersions",
            "attributes": {"platform": "IOS", "versionString": meta["versionString"]},
            "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}},
        }}, f"create version {meta['versionString']}")
        version = version["data"] if version else None

    # MARK: Names, privacy policy, categories

    def info_part():
        current = {l["attributes"]["locale"]: l for l in asc.get(f"/v1/appInfos/{info['id']}/appInfoLocalizations")["data"]}
        for locale, m in meta["locales"].items():
            wanted = {"name": m["name"], "subtitle": m["subtitle"], "privacyPolicyUrl": m["privacyPolicyUrl"]}
            if locale in current:
                diff = changed(current[locale]["attributes"], wanted)
                print(f"  {locale}: " + (", ".join(f"{k} {show(current[locale]['attributes'].get(k), 40)} → {show(v, 40)}" for k, v in diff.items()) or "as wanted"))
                if diff:
                    asc.write("PATCH", f"/v1/appInfoLocalizations/{current[locale]['id']}",
                              {"data": {"type": "appInfoLocalizations", "id": current[locale]["id"], "attributes": diff}},
                              f"{locale} app info")
            else:
                print(f"  {locale}: missing")
                asc.write("POST", "/v1/appInfoLocalizations", {"data": {
                    "type": "appInfoLocalizations", "attributes": {"locale": locale, **wanted},
                    "relationships": {"appInfo": {"data": {"type": "appInfos", "id": info["id"]}}},
                }}, f"add {locale} app info")
        primary = asc.get(f"/v1/appInfos/{info['id']}/primaryCategory").get("data")
        secondary = asc.get(f"/v1/appInfos/{info['id']}/secondaryCategory").get("data")
        cats = meta["categories"]
        print(f"  categories: {primary and primary['id']} / {secondary and secondary['id']} → {cats['primary']} / {cats['secondary']}")
        if (primary or {}).get("id") != cats["primary"] or (secondary or {}).get("id") != cats["secondary"]:
            asc.write("PATCH", f"/v1/appInfos/{info['id']}", {"data": {"type": "appInfos", "id": info["id"], "relationships": {
                "primaryCategory": {"data": {"type": "appCategories", "id": cats["primary"]}},
                "secondaryCategory": {"data": {"type": "appCategories", "id": cats["secondary"]}},
            }}}, "categories")

    # MARK: The version's texts

    version_localizations = {}

    def load_version_localizations():
        if version and not version_localizations:
            for l in asc.get(f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]:
                version_localizations[l["attributes"]["locale"]] = l
        return version_localizations

    def texts_part():
        if not version:
            print("  no version to edit")
            return
        current = load_version_localizations()
        errors = []
        for locale, m in meta["locales"].items():
            try:
                text_locale(current, locale, m)
            except RuntimeError as error:  # the other language still goes
                print(f"  ✗ {locale}: {error}")
                errors.append(f"{locale}: {error}")
        if errors:
            raise RuntimeError("; ".join(errors))

    def text_locale(current, locale, m):
        wanted = {k: m[k] for k in ("description", "keywords", "promotionalText", "supportUrl", "marketingUrl")}
        whats_new = whats_new_for(locale, m)
        if whats_new is not None:
            wanted["whatsNew"] = whats_new
        if locale in current:
            diff = changed(current[locale]["attributes"], wanted)
            print(f"  {locale}: " + (", ".join(f"{k} {show(current[locale]['attributes'].get(k), 30)} → {show(v, 30)}" for k, v in diff.items()) or "as wanted"))
            if diff:
                asc.write("PATCH", f"/v1/appStoreVersionLocalizations/{current[locale]['id']}",
                          {"data": {"type": "appStoreVersionLocalizations", "id": current[locale]["id"], "attributes": diff}},
                          f"{locale} texts")
        else:
            print(f"  {locale}: missing")
            made = asc.write("POST", "/v1/appStoreVersionLocalizations", {"data": {
                "type": "appStoreVersionLocalizations", "attributes": {"locale": locale, **wanted},
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version["id"]}}},
            }}, f"add {locale} texts")
            if made:
                current[locale] = made["data"]

    def whats_new_for(locale, m):
        """The version's "What's New" to write, or None to leave the field alone."""
        text = (m.get("whatsNew") or "").strip()
        if len(text) > WHATS_NEW_LIMIT:
            raise RuntimeError(f"whatsNew is {len(text)} characters, App Store Connect takes {WHATS_NEW_LIMIT}")
        if not is_update:
            if text:
                print(f"  {locale}: whatsNew skipped: the first version in the store has none")
            return None
        if not text:
            raise RuntimeError("whatsNew is empty: an update needs release notes (appstore/metadata.json)")
        return text

    # MARK: Screenshots

    def upload(set_id, path):
        data = open(path, "rb").read()
        made = asc.request("POST", "/v1/appScreenshots", {"data": {
            "type": "appScreenshots",
            "attributes": {"fileName": os.path.basename(path), "fileSize": len(data)},
            "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": set_id}}},
        }})["data"]
        for op in made["attributes"]["uploadOperations"]:
            chunk = data[op["offset"]:op["offset"] + op["length"]]
            headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
            r = requests.request(op["method"], op["url"], headers=headers, data=chunk, timeout=120)
            if r.status_code >= 300:
                raise RuntimeError(f"upload {os.path.basename(path)}: {r.status_code}")
        asc.request("PATCH", f"/v1/appScreenshots/{made['id']}", {"data": {
            "type": "appScreenshots", "id": made["id"],
            "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()},
        }})

    def screenshots_part():
        if not version:
            print("  no version to edit")
            return
        current = load_version_localizations()
        for locale, m in meta["locales"].items():
            if locale not in current:
                print(f"  {locale}: no texts yet (run texts first)")
                continue
            loc_id = current[locale]["id"]
            sets = {s["attributes"]["screenshotDisplayType"]: s
                    for s in asc.get(f"/v1/appStoreVersionLocalizations/{loc_id}/appScreenshotSets")["data"]}
            for device, display in meta["screenshotDisplayTypes"].items():
                folder = os.path.join(args.frames, device, m["screenshots"])
                files = sorted(f for f in os.listdir(folder) if f.endswith(".png")) if os.path.isdir(folder) else []
                if not files:
                    print(f"  {locale} {display}: no frames in {folder}")
                    continue
                existing = []
                if display in sets:
                    existing = asc.get(f"/v1/appScreenshotSets/{sets[display]['id']}/appScreenshots")["data"]
                print(f"  {locale} {display}: {len(existing)} in App Store Connect → {len(files)} ({', '.join(files)})")
                if not asc.apply:
                    print(f"    (would) replace them")
                    continue
                if display in sets:
                    set_id = sets[display]["id"]
                else:
                    set_id = asc.request("POST", "/v1/appScreenshotSets", {"data": {
                        "type": "appScreenshotSets", "attributes": {"screenshotDisplayType": display},
                        "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc_id}}},
                    }})["data"]["id"]
                for shot in existing:
                    asc.request("DELETE", f"/v1/appScreenshots/{shot['id']}")
                for name in files:
                    upload(set_id, os.path.join(folder, name))
                    print(f"    → {name}")

    # MARK: Age rating

    def age_part():
        declaration = asc.get(f"/v1/appInfos/{info['id']}/ageRatingDeclaration")["data"]
        wanted = {k: v for k, v in meta["ageRating"].items() if not k.startswith("_")}
        diff = changed(declaration["attributes"], wanted)
        print("  " + (", ".join(f"{k} {declaration['attributes'].get(k)} → {v}" for k, v in diff.items()) or "as wanted"))
        if diff:
            asc.write("PATCH", f"/v1/ageRatingDeclarations/{declaration['id']}",
                      {"data": {"type": "ageRatingDeclarations", "id": declaration["id"], "attributes": diff}}, "age rating")

    # MARK: App Review

    def review_part():
        if not version:
            print("  no version to edit")
            return
        try:
            detail = asc.get(f"/v1/appStoreVersions/{version['id']}/appStoreReviewDetail").get("data")
        except RuntimeError as error:
            if "404" not in str(error):
                raise
            detail = None
        wanted = {"notes": meta["review"]["notes"], "demoAccountRequired": meta["review"]["demoAccountRequired"]}
        if detail:
            a = detail["attributes"]
            print(f"  contact: {'set' if a.get('contactEmail') and a.get('contactPhone') else 'missing'}, "
                  f"test account: {'set' if a.get('demoAccountName') else 'missing'}")
            diff = changed(a, wanted)
            print("  " + (", ".join(f"{k} → {show(v, 50)}" for k, v in diff.items()) or "notes as wanted"))
            if diff:
                asc.write("PATCH", f"/v1/appStoreReviewDetails/{detail['id']}",
                          {"data": {"type": "appStoreReviewDetails", "id": detail["id"], "attributes": diff}}, "review notes")
        else:
            print("  no review information yet")
            asc.write("POST", "/v1/appStoreReviewDetails", {"data": {
                "type": "appStoreReviewDetails", "attributes": wanted,
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version["id"]}}},
            }}, "review notes")


    # MARK: Copyright, content rights

    def rights_part():
        wanted = meta["contentRights"]
        current = app["attributes"].get("contentRightsDeclaration")
        print(f"  content rights: {current} → {wanted}")
        if current != wanted:
            asc.write("PATCH", f"/v1/apps/{app['id']}", {"data": {
                "type": "apps", "id": app["id"], "attributes": {"contentRightsDeclaration": wanted}}}, "content rights")
        copyright = meta.get("copyright")
        if not version or not copyright:
            print("  copyright: " + ("no version to edit" if not version else "not set in metadata.json"))
            return
        current = version["attributes"].get("copyright")
        print(f"  copyright: {show(current, 40)} → {show(copyright, 40)}")
        if current != copyright:
            asc.write("PATCH", f"/v1/appStoreVersions/{version['id']}", {"data": {
                "type": "appStoreVersions", "id": version["id"], "attributes": {"copyright": copyright}}}, "copyright")

    # MARK: Price

    def price_part():
        territory, wanted = meta["price"]["baseTerritory"], meta["price"]["customerPrice"]
        try:
            schedule = asc.get(f"/v1/apps/{app['id']}/appPriceSchedule").get("data")
        except RuntimeError as error:
            if "404" not in str(error):
                raise
            schedule = None
        prices = None
        if schedule:
            try:
                prices = asc.get(f"/v1/appPriceSchedules/{schedule['id']}/manualPrices",
                                 include="appPricePoint", **{"filter[territory]": territory})
            except RuntimeError as error:  # an app with no price yet still answers the schedule
                if "404" not in str(error):
                    raise
        if prices:
            points = [i["attributes"].get("customerPrice") for i in prices.get("included", []) if i["type"] == "appPricePoints"]
            print(f"  {territory} price: {', '.join(points) or 'none'} → {wanted}")
            if points and all(float(p) == float(wanted) for p in points):
                return
        else:
            print(f"  no price yet → {wanted} in {territory}")
        point, url = None, f"/v1/apps/{app['id']}/appPricePoints"
        params = {"filter[territory]": territory, "limit": 200}
        while url and not point:
            page = asc.request("GET", url, params=params)
            point = next((p for p in page["data"] if float(p["attributes"]["customerPrice"]) == float(wanted)), None)
            url, params = page.get("links", {}).get("next"), None
        if not point:
            raise RuntimeError(f"no price point {wanted} in {territory}")
        asc.write("POST", "/v1/appPriceSchedules", {
            "data": {"type": "appPriceSchedules", "relationships": {
                "app": {"data": {"type": "apps", "id": app["id"]}},
                "baseTerritory": {"data": {"type": "territories", "id": territory}},
                "manualPrices": {"data": [{"type": "appPrices", "id": "${price}"}]},
            }},
            "included": [{"type": "appPrices", "id": "${price}", "attributes": {"startDate": None},
                          "relationships": {"appPricePoint": {"data": {"type": "appPricePoints", "id": point["id"]}}}}],
        }, f"price {wanted} ({territory} base)")

    # MARK: Countries

    def availability_part():
        excluded = set(meta["availability"]["excludedTerritories"])
        try:
            current = asc.get(f"/v1/apps/{app['id']}/appAvailabilityV2").get("data")
        except RuntimeError as error:
            if "404" not in str(error):
                raise
            current = None
        if current:
            found, url, params = [], f"/v2/appAvailabilities/{current['id']}/territoryAvailabilities", {"include": "territory", "limit": 200}
            while url:
                page = asc.request("GET", url, params=params)
                found += [(t["relationships"]["territory"]["data"]["id"], t) for t in page["data"]]
                url, params = page.get("links", {}).get("next"), None
            on = [code for code, t in found if t["attributes"].get("available")]
            print(f"  available in {len(on)} of {len(found)} countries, new ones: {current['attributes'].get('availableInNewTerritories')}")
            for code, t in found:
                want = code not in excluded
                if t["attributes"].get("available") != want:
                    asc.write("PATCH", f"/v1/territoryAvailabilities/{t['id']}", {"data": {
                        "type": "territoryAvailabilities", "id": t["id"], "attributes": {"available": want}}},
                        f"{code} {'on' if want else 'off'}")
            return
        territories, url, params = [], "/v1/territories", {"limit": 200}
        while url:
            page = asc.request("GET", url, params=params)
            territories += [t["id"] for t in page["data"]]
            url, params = page.get("links", {}).get("next"), None
        chosen = [t for t in territories if t not in excluded]
        print(f"  no countries yet → {len(chosen)} of {len(territories)} (not {', '.join(sorted(excluded)) or 'none'})")
        asc.write("POST", "/v2/appAvailabilities", {
            "data": {"type": "appAvailabilities", "attributes": {"availableInNewTerritories": meta["availability"]["availableInNewTerritories"]},
                     "relationships": {
                         "app": {"data": {"type": "apps", "id": app["id"]}},
                         "territoryAvailabilities": {"data": [{"type": "territoryAvailabilities", "id": f"${{{t}}}"} for t in territories]},
                     }},
            # Every country goes in, the excluded ones as not available: the API wants them all.
            "included": [{"type": "territoryAvailabilities", "id": f"${{{t}}}", "attributes": {"available": t in chosen},
                          "relationships": {"territory": {"data": {"type": "territories", "id": t}}}} for t in territories],
        }, f"countries: {len(chosen)}")


    # MARK: Subscriptions (Platina Pro)

    def pages(url, **params):
        """Every item of a paged list."""
        items, params = [], {"limit": 200, **params}
        while url:
            page = asc.request("GET", url, params=params)
            items += page["data"]
            url, params = page.get("links", {}).get("next"), None
        return items

    def subscriptions_part():
        # Where Apple tells of renewals and cancellations: only the host, the address itself is private
        # and this log is public.
        for name, key in (("live", "subscriptionStatusUrl"), ("sandbox", "subscriptionStatusUrlForSandbox")):
            url = app["attributes"].get(key)
            print(f"  Apple's notifications, {name}: {urlsplit(url).hostname if url else 'not set'}")
        conf = meta["subscriptions"]
        excluded = set(meta["availability"]["excludedTerritories"])
        groups = pages(f"/v1/apps/{app['id']}/subscriptionGroups")
        group = next((g for g in groups if g["attributes"]["referenceName"] == conf["group"]["referenceName"]), None)
        if group:
            print(f"  group {conf['group']['referenceName']}: {group['id']}")
        else:
            made = asc.write("POST", "/v1/subscriptionGroups", {"data": {
                "type": "subscriptionGroups", "attributes": {"referenceName": conf["group"]["referenceName"]},
                "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}},
                f"create group {conf['group']['referenceName']}")
            if not made:
                print("  (the rest needs the group: run with apply)")
                return
            group = made["data"]
        have = {l["attributes"]["locale"]: l for l in pages(f"/v1/subscriptionGroups/{group['id']}/subscriptionGroupLocalizations")}
        print("  people see: " + "; ".join(f"{k} {show(l['attributes'].get('name'))}" for k, l in sorted(have.items())))
        for locale, texts in conf["group"]["localizations"].items():
            if locale in have:
                wanted = changed(have[locale]["attributes"], texts)
                if wanted:
                    asc.write("PATCH", f"/v1/subscriptionGroupLocalizations/{have[locale]['id']}", {"data": {
                        "type": "subscriptionGroupLocalizations", "id": have[locale]["id"], "attributes": wanted}},
                        f"group name {locale}: {show(wanted)}")
            else:
                asc.write("POST", "/v1/subscriptionGroupLocalizations", {"data": {
                    "type": "subscriptionGroupLocalizations", "attributes": {"locale": locale, **texts},
                    "relationships": {"subscriptionGroup": {"data": {"type": "subscriptionGroups", "id": group["id"]}}}}},
                    f"group name {locale}: {texts['name']}")

        territories = [t["id"] for t in pages("/v1/territories")]
        chosen = [t for t in territories if t not in excluded]
        existing = {s["attributes"]["productId"]: s for s in pages(f"/v1/subscriptionGroups/{group['id']}/subscriptions")}
        for product in conf["products"]:
            pid = product["productId"]
            print(f"\n  {pid}")
            sub = existing.get(pid)
            if sub:
                print(f"    exists: {sub['id']} ({sub['attributes'].get('state')})")
                wanted = changed(sub["attributes"], {"name": product["referenceName"], "reviewNote": product["reviewNote"]})
                if wanted:
                    asc.write("PATCH", f"/v1/subscriptions/{sub['id']}", {"data": {
                        "type": "subscriptions", "id": sub["id"], "attributes": wanted}}, f"update {show(wanted)}")
            else:
                made = asc.write("POST", "/v1/subscriptions", {"data": {
                    "type": "subscriptions",
                    "attributes": {"name": product["referenceName"], "productId": pid,
                                   "subscriptionPeriod": product["period"], "groupLevel": product["groupLevel"],
                                   "familySharable": False, "reviewNote": product["reviewNote"]},
                    "relationships": {"group": {"data": {"type": "subscriptionGroups", "id": group["id"]}}}}},
                    f"create {pid} ({product['period']})")
                if not made:
                    continue
                sub = made["data"]

            have = {l["attributes"]["locale"]: l for l in pages(f"/v1/subscriptions/{sub['id']}/subscriptionLocalizations")}
            print("    people see: " + "; ".join(f"{k} {show(l['attributes'].get('name'))}" for k, l in sorted(have.items())))
            for locale, texts in product["localizations"].items():
                if locale in have:
                    wanted = changed(have[locale]["attributes"], texts)
                    if wanted:
                        asc.write("PATCH", f"/v1/subscriptionLocalizations/{have[locale]['id']}", {"data": {
                            "type": "subscriptionLocalizations", "id": have[locale]["id"], "attributes": wanted}},
                            f"{locale}: {show(wanted)}")
                else:
                    asc.write("POST", "/v1/subscriptionLocalizations", {"data": {
                        "type": "subscriptionLocalizations", "attributes": {"locale": locale, **texts},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}},
                        f"{locale}: {texts['name']}")

            # Countries: the app's own.
            try:
                availability = asc.get(f"/v1/subscriptions/{sub['id']}/subscriptionAvailability").get("data")
            except RuntimeError as error:
                if "404" not in str(error):
                    raise
                availability = None
            if availability:
                print("    countries: set")
            else:
                asc.write("POST", "/v1/subscriptionAvailabilities", {"data": {
                    "type": "subscriptionAvailabilities", "attributes": {"availableInNewTerritories": True},
                    "relationships": {
                        "subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                        "availableTerritories": {"data": [{"type": "territories", "id": t} for t in chosen]}}}},
                    f"countries: {len(chosen)}")

            # Prices: the base price in the USA and Apple's equal prices everywhere else, the countries
            # the app is not sold in too: without all of them the subscription stays MISSING_METADATA.
            # Where it is on sale is the availability above, a price adds no country.
            priced = set()
            for price in pages(f"/v1/subscriptions/{sub['id']}/prices", include="territory"):
                territory = (price["relationships"].get("territory", {}).get("data") or {}).get("id")
                if territory:
                    priced.add(territory)
            todo = [t for t in territories if t not in priced]
            print(f"    prices: {len(priced)} countries set, {len(todo)} to set")
            if todo:
                base = conf["baseTerritory"]
                point = next((p for p in pages(f"/v1/subscriptions/{sub['id']}/pricePoints", **{"filter[territory]": base})
                              if float(p["attributes"]["customerPrice"]) == float(product["price"])), None)
                if not point:
                    raise RuntimeError(f"no price point {product['price']} in {base}")
                points = {base: point["id"]}
                for eq in pages(f"/v1/subscriptionPricePoints/{point['id']}/equalizations", include="territory"):
                    territory = (eq["relationships"].get("territory", {}).get("data") or {}).get("id")
                    if territory:
                        points.setdefault(territory, eq["id"])
                missing = [t for t in todo if t not in points]
                if missing:
                    print(f"    no equal price in: {', '.join(missing)}")
                print(f"    {'→' if asc.apply else '(would)'} price {product['price']} {base} and equal prices in {len(todo) - len(missing)} countries: {', '.join(todo[:5])}{'…' if len(todo) > 5 else ''}")
                if asc.apply:
                    for territory in todo:
                        if territory in points:
                            asc.request("POST", "/v1/subscriptionPrices", {"data": {
                                "type": "subscriptionPrices", "attributes": {"startDate": None, "preserveCurrentPrice": False},
                                "relationships": {
                                    "subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                                    "subscriptionPricePoint": {"data": {"type": "subscriptionPricePoints", "id": points[territory]}},
                                    "territory": {"data": {"type": "territories", "id": territory}}}}})

            # App Review's picture of the subscription: Platina Pro's screen from a Screenshots run.
            try:
                shot = asc.get(f"/v1/subscriptions/{sub['id']}/appStoreReviewScreenshot").get("data")
            except RuntimeError as error:
                if "404" not in str(error):
                    raise
                shot = None
            picture = os.path.join(ROOT, conf["reviewScreenshot"])
            # A picture from screenshots_run takes the place of another one that is there.
            stale = shot and os.path.exists(picture) and (
                shot["attributes"].get("sourceFileChecksum") != hashlib.md5(open(picture, "rb").read()).hexdigest())
            if shot and not stale and shot["attributes"].get("assetDeliveryState", {}).get("state") != "FAILED":
                print(f"    review screenshot: set ({shot['attributes'].get('assetDeliveryState', {}).get('state')})")
            elif not os.path.exists(picture):
                print(f"    review screenshot: missing, and no {conf['reviewScreenshot']} (screenshots_run)")
            else:
                print(f"    {'→' if asc.apply else '(would)'} review screenshot {conf['reviewScreenshot']}")
                if asc.apply:
                    data = open(picture, "rb").read()
                    if shot:
                        asc.request("DELETE", f"/v1/subscriptionAppStoreReviewScreenshots/{shot['id']}")
                    made = asc.request("POST", "/v1/subscriptionAppStoreReviewScreenshots", {"data": {
                        "type": "subscriptionAppStoreReviewScreenshots",
                        "attributes": {"fileName": os.path.basename(picture), "fileSize": len(data)},
                        "relationships": {"subscription": {"data": {"type": "subscriptions", "id": sub["id"]}}}}})["data"]
                    for op in made["attributes"]["uploadOperations"]:
                        chunk = data[op["offset"]:op["offset"] + op["length"]]
                        headers = {h["name"]: h["value"] for h in op.get("requestHeaders", [])}
                        r = requests.request(op["method"], op["url"], headers=headers, data=chunk, timeout=120)
                        if r.status_code >= 300:
                            raise RuntimeError(f"upload {os.path.basename(picture)}: {r.status_code}")
                    asc.request("PATCH", f"/v1/subscriptionAppStoreReviewScreenshots/{made['id']}", {"data": {
                        "type": "subscriptionAppStoreReviewScreenshots", "id": made["id"],
                        "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})

            # The free trial for new subscribers, everywhere.
            trial = product.get("freeTrial")
            if trial:
                offered = set()
                for offer in pages(f"/v1/subscriptions/{sub['id']}/introductoryOffers", include="territory"):
                    territory = (offer["relationships"].get("territory", {}).get("data") or {}).get("id")
                    if territory:
                        offered.add(territory)
                todo = [t for t in chosen if t not in offered]
                print(f"    {'→' if asc.apply else '(would)'} free trial {trial} in {len(todo)} countries ({len(offered)} have it)")
                if asc.apply:
                    for territory in todo:
                        asc.request("POST", "/v1/subscriptionIntroductoryOffers", {"data": {
                            "type": "subscriptionIntroductoryOffers",
                            "attributes": {"duration": trial, "offerMode": "FREE_TRIAL", "numberOfPeriods": 1,
                                           "startDate": None, "endDate": None},
                            "relationships": {
                                "subscription": {"data": {"type": "subscriptions", "id": sub["id"]}},
                                "territory": {"data": {"type": "territories", "id": territory}}}}})


    # MARK: Build and App Review submission

    def build_part():
        if not version:
            raise RuntimeError("no version to pick a build for")
        if not args.build:
            raise RuntimeError("a build number is needed")
        builds = asc.get("/v1/builds", **{"filter[app]": app["id"], "filter[version]": args.build,
                                          "filter[preReleaseVersion.version]": meta["versionString"]})["data"]
        if not builds:
            raise RuntimeError(f"no build {args.build} of {meta['versionString']}")
        build = builds[0]
        state = build["attributes"].get("processingState")
        print(f"  build {args.build}: {build['id']} ({state})")
        if state != "VALID":
            raise RuntimeError(f"build {args.build} is {state}")
        current = asc.get(f"/v1/appStoreVersions/{version['id']}/build").get("data")
        if (current or {}).get("id") != build["id"]:
            asc.write("PATCH", f"/v1/appStoreVersions/{version['id']}/relationships/build",
                      {"data": {"type": "builds", "id": build["id"]}}, f"build {args.build} for {meta['versionString']}")
        else:
            print(f"  build {args.build} already chosen")

    def submit_part():
        # Apple takes an app's first subscriptions only with a version, sent on the App Store Connect
        # site (docs/release.md, step 8): sent from here, the version would go without them.
        names = {p["productId"] for p in meta["subscriptions"]["products"]}
        for group in pages(f"/v1/apps/{app['id']}/subscriptionGroups"):
            for product in pages(f"/v1/subscriptionGroups/{group['id']}/subscriptions"):
                if product["attributes"]["productId"] in names and product["attributes"].get("state") in UNSENT:
                    raise RuntimeError(f"{product['attributes']['productId']} was never reviewed: send the version with the "
                                       "subscriptions on the App Store Connect site (docs/release.md, step 8)")
        build_part()
        made = asc.write("POST", "/v1/reviewSubmissions", {"data": {
            "type": "reviewSubmissions", "attributes": {"platform": "IOS"},
            "relationships": {"app": {"data": {"type": "apps", "id": app["id"]}}}}}, "new review submission")
        if not made:
            return
        submission = made["data"]["id"]
        asc.write("POST", "/v1/reviewSubmissionItems", {"data": {
            "type": "reviewSubmissionItems", "relationships": {
                "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": submission}},
                "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version["id"]}}}}}, "add the version")
        asc.write("PATCH", f"/v1/reviewSubmissions/{submission}", {"data": {
            "type": "reviewSubmissions", "id": submission, "attributes": {"submitted": True}}}, "submit for review")

    steps = {"info": ("Names, privacy policy, categories", info_part), "texts": ("Description, keywords, links", texts_part),
             "screenshots": ("Screenshots", screenshots_part), "age": ("Age rating", age_part), "review": ("App Review", review_part),
             "rights": ("Copyright, content rights", rights_part), "price": ("Price", price_part),
             "availability": ("Countries", availability_part),
             "subscriptions": ("Subscriptions", subscriptions_part),
             "build": ("Build", build_part), "submit": ("Build and App Review", submit_part)}
    for part in parts:
        asc.step(*steps[part])

    print()
    if asc.failures:
        print("✗ Not done:\n  " + "\n  ".join(asc.failures))
        sys.exit(1)
    print("✓ Done" if args.apply else "✓ Dry run: run with apply to write these changes")


if __name__ == "__main__":
    main()
