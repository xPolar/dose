#!/usr/bin/env python3
"""Build Dose's bundled catalog from a Piru checkout.

Usage: python3 -I Tools/build_catalog.py /tmp/piru-ref Dose/Resources/catalog.json

Reads Piru's published substance database (Piru/Data/piru-substances.sqlite,
fetched by pipeline/fetch-db.sh) for resolved names, aliases, dose tiers,
durations and oral PK, and Piru's curated JSON for products, release
profiles, effect courses, food effects and interaction rules. Piru's data is
GPL-3.0; the output carries the license and source commit in its meta block.
"""
import json
import os
import sqlite3
import subprocess
import sys
from datetime import datetime, timezone

PIRU = sys.argv[1]
OUT = sys.argv[2]
HERE = os.path.dirname(os.path.abspath(__file__))
CUR = os.path.join(PIRU, "data", "curated")


def load(name):
    with open(os.path.join(CUR, name)) as f:
        return json.load(f)


def rnd(x):
    if x is None:
        return None
    return int(x) if float(x).is_integer() else round(float(x), 2)


db = sqlite3.connect(os.path.join(PIRU, "Piru", "Data", "piru-substances.sqlite"))
db.row_factory = sqlite3.Row

priority = {r["id"]: r["default_priority"] for r in db.execute("select id, default_priority from sources")}
slug = {r["id"]: r["slug"] for r in db.execute("select id, slug from sources")}
field_priority = {}
for r in db.execute("select field, source_id, priority from source_field_priority"):
    field_priority.setdefault(r["field"], {})[r["source_id"]] = r["priority"]


def prio(field, source_id):
    return field_priority.get(field, {}).get(source_id, priority.get(source_id, 99))


snapshot = {s["name"]: s for s in json.load(open(os.path.join(PIRU, "data", "snapshots", "substances.json")))}

rows = list(db.execute("select id, canonical_name, display_name from substances order by canonical_name collate nocase"))
id_to_name = {r["id"]: r["canonical_name"] for r in rows}

aliases = {}
for r in db.execute("select substance_id, alias, kind from aliases"):
    if r["kind"] in ("malformed", "distinct_substance"):
        continue
    aliases.setdefault(r["substance_id"], []).append(r["alias"])

doses = {}
for r in db.execute("select * from dose_ranges"):
    doses.setdefault((r["substance_id"], r["route"]), []).append(r)

durations = {}
for r in db.execute("select * from durations"):
    durations.setdefault((r["substance_id"], r["route"]), []).append(r)

pk = {}
for r in db.execute("select substance_id, route, tmax_min, bioavailability_pct from pk_routes where route = 'oral'"):
    pk.setdefault(r["substance_id"], []).append(r)

categories = {}
for r in db.execute("select substance_id, source_id, category from categories"):
    categories.setdefault(r["substance_id"], []).append((prio("category", r["source_id"]), r["category"]))


def median(xs):
    xs = sorted(x for x in xs if x is not None)
    if not xs:
        return None
    m = len(xs) // 2
    return xs[m] if len(xs) % 2 else (xs[m - 1] + xs[m]) / 2


def pick_dose(sid, route):
    cands = [r for r in doses.get((sid, route), []) if r["isomer"] is None and r["salt_form"] is None]
    cands = cands or doses.get((sid, route), [])
    if not cands:
        return None
    best = min(cands, key=lambda r: (prio("dose_ranges", r["source_id"]), r["salt_rank"] or 0))
    tiers = [best[k] for k in ("threshold", "light_lower", "light_upper", "common_lower", "common_upper", "strong_lower", "strong_upper", "heavy")]
    if all(t is None for t in tiers):
        return None
    return {"u": best["unit"], "t": [rnd(t) for t in tiers], "src": slug[best["source_id"]]}


PHASES = ("onset", "comeup", "peak", "offset", "total", "afterglow")


def pick_durations(sid, route):
    rs = [r for r in durations.get((sid, route), []) if r["isomer"] is None and r["salt_form"] is None]
    by_src = {}
    for r in rs:
        by_src.setdefault(r["source_id"], {})[r["phase"]] = [rnd(r["min_minutes"]), rnd(r["max_minutes"])]
    if not by_src:
        return None
    full = [s for s, ph in by_src.items() if {"onset", "peak"} <= ph.keys() and ("total" in ph or "offset" in ph)]
    pool = full or list(by_src)
    best = min(pool, key=lambda s: prio("durations", s))
    return {"p": {k: v for k, v in by_src[best].items() if k in PHASES}, "src": slug[best]}


ic_groups = load("substance-interaction-classes.json")["groups"]
ic_by_name = {}
for g in ic_groups:
    for n in g["names"]:
        ic_by_name[n.lower()] = g["classes"]
cat_class = {c["category"]: c["drugClass"] for c in load("category-interaction-classes.json")["categories"]}


def interaction_classes(name, category, alias_list):
    for n in [name] + alias_list:
        hit = ic_by_name.get(n.lower())
        if hit:
            return [c for c in hit if c != "other"]
    c = cat_class.get(category)
    return [c] if c and c != "other" else []


substances = []
name_to_id = {}
for r in rows:
    sid = r["id"]
    name = r["canonical_name"]
    snap = snapshot.get(name, {})
    cats = sorted(categories.get(sid, []))
    category = snap.get("category") or (cats[0][1] if cats else "Other")
    al = sorted(set(aliases.get(sid, [])) - {name}, key=str.lower)
    routes = []
    route_names = sorted({k[1] for k in doses if k[0] == sid} | {k[1] for k in durations if k[0] == sid},
                         key=lambda x: (x != "oral", x != snap.get("default_route"), x))
    for route in route_names:
        d = pick_dose(sid, route)
        t = pick_durations(sid, route)
        if not d and not t:
            continue
        entry = {"r": route}
        if d:
            entry.update({"u": d["u"], "d": d["t"], "ds": d["src"]})
        if t:
            entry.update({"p": t["p"], "ps": t["src"]})
        routes.append(entry)
    pks = pk.get(sid, [])
    s = {
        "n": name,
        "c": category,
        "a": al,
        "hl": rnd(snap.get("half_life_minutes")),
        "tm": rnd(median([p["tmax_min"] for p in pks])),
        "ba": rnd(median([p["bioavailability_pct"] for p in pks])),
        "m": snap.get("mechanism_summary") or None,
        "tg": [t for t in snap.get("tags", []) if not t.startswith("class:")][:12],
        "e": snap.get("effects", [])[:24],
        "ic": interaction_classes(name, category, al),
        "rf": snap.get("references", [])[:4],
        "rt": routes,
    }
    if r["display_name"]:
        s["dn"] = r["display_name"]
    substances.append({k: v for k, v in s.items() if v not in (None, [], "")})
    name_to_id[name] = len(substances) - 1

axis = json.load(open(os.path.join(HERE, "release-axis.json")))
release = {p["product"]: p for p in load("product-release.json")["products"]}
pdur = {p["product"]: p for p in load("product-durations.json")["products"]}
course = {p["product"]: p for p in load("product-effect-course.json")["products"]}
strengths = {p["product"]: p for p in load("product-strengths.json")["products"]}
rel_brand = {b["brand"]: b for b in load("release-families.json")["brands"]}
food_json = load("food-effects.json")
food_sub = {}
food_prod = {}
for f in food_json["substances"]:
    if f["product"]:
        food_prod[f["product"]] = f
    else:
        food_sub[f["substance"]] = f

extra = {p["product"]: p for p in axis["products"]}
product_names = set(strengths) | set(release) | set(pdur) | set(course) | set(extra)
for fam in axis["families"]:
    for form in fam["forms"]:
        product_names.add(form["product"])

form_code = {}
for fam in axis["families"]:
    for form in fam["forms"]:
        form_code.setdefault(form["product"], form["code"])

products = []
for pname in sorted(product_names):
    src = []
    parent = None
    for table in (extra, release, pdur, course, strengths):
        if pname in table:
            parent = table[pname]["parent"]
            break
    if parent not in name_to_id:
        print("skip product without parent", pname, parent, file=sys.stderr)
        continue
    st = strengths.get(pname) or extra.get(pname) or {}
    is_xr = pname in release or pname in pdur or rel_brand.get(pname, {}).get("release") == "XR" or extra.get(pname, {}).get("release") == "XR"
    p = {
        "n": pname,
        "p": parent,
        "rel": "XR" if is_xr else "IR",
        "code": form_code.get(pname, "XR" if is_xr else "IR"),
        "f": st.get("form"),
        "s": [rnd(x) for x in st.get("strengths_mg", [])],
    }
    if pname in release:
        p["in"] = release[pname]["inputs"]
        src.append("Release: " + release[pname].get("check", "Piru product-release.json"))
    elif "inputs" in extra.get(pname, {}):
        p["in"] = extra[pname]["inputs"]
        src.append("Release: " + extra[pname]["source"])
    elif is_xr:
        p["ax"] = True
    if pname in pdur:
        p["dur"] = {k: [v["min"], v["max"]] for k, v in pdur[pname]["duration"].items()}
        src.append("Duration: " + pdur[pname].get("note", "Piru product-durations.json"))
    if pname in course:
        p["ec"] = [[pt["hours"], pt["effect"]] for pt in course[pname]["points"]]
        src.append("Effect course: " + course[pname]["source"])
    fp = food_prod.get(pname)
    if fp and fp.get("tmaxDelayMin") is not None:
        p["fd"] = fp["tmaxDelayMin"]
        src.append("Food: " + fp["citation"])
    p["src"] = src
    products.append({k: v for k, v in p.items() if v not in (None, [], "")})

food = {"generic": food_json["generic"]["tmaxDelayMin"], "substances": {}}
for name, f in food_sub.items():
    if name in name_to_id and f.get("tmaxDelayMin") is not None:
        food["substances"][name] = f["tmaxDelayMin"]

rules = []
for r in load("interaction-rules.json")["rules"]:
    rr = {"a": r["classA"], "b": r["classB"], "s": r["severity"], "n": r["note"]}
    if r.get("citation"):
        rr["c"] = r["citation"]
    rules.append(rr)

families = [f for f in axis["families"] if f["parent"] in name_to_id]
known_products = {p["n"] for p in products}
for f in families:
    f["forms"] = [x for x in f["forms"] if x["product"] in known_products]

brands = {}
for b in load("brands.json")["brands"]:
    if b["parent"] in name_to_id:
        brands.setdefault(b["brand"], b["parent"])
for fam in load("isomer-families.json")["families"]:
    if fam["parent"] not in name_to_id:
        continue
    for v in fam["variants"]:
        brands.setdefault(v["displayName"], fam["parent"])
        for b in v.get("brands", []):
            brands.setdefault(b, fam["parent"])

commit = subprocess.run(["git", "-C", PIRU, "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip()
manifest = json.load(open(os.path.join(PIRU, "Piru", "Data", "manifest.json")))
catalog = {
    "meta": {
        "source": "https://github.com/kageroumado/piru",
        "commit": commit,
        "database_sha256": manifest.get("sqlite_sha256"),
        "license": "GPL-3.0-only. Substance data by the Piru project and the sources it cites (PsychonautWiki, TripSit, dose.wiki, DailyMed, published literature, and others named per row).",
        "built": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "counts": {"substances": len(substances), "products": len(products), "rules": len(rules)},
    },
    "substances": substances,
    "products": products,
    "families": families,
    "brands": brands,
    "rules": rules,
    "food": food,
}
with open(OUT, "w") as f:
    json.dump(catalog, f, ensure_ascii=False, separators=(",", ":"))
print(json.dumps(catalog["meta"]["counts"]), os.path.getsize(OUT), "bytes")
