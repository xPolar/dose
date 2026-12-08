# Notice

Dose bundles a catalog compiled from the Piru project (https://github.com/kageroumado/piru), licensed GPL-3.0. Because Dose ships that data, Dose is also licensed GPL-3.0 (see LICENSE).

- Source commit: `5d5cf3e0752c27b9a573b924f984ab746d0db85c` (kageroumado/piru), also recorded in `Dose/Resources/catalog.json` under `meta.commit` with the SHA-256 of Piru's published database.
- Inputs: Piru's published substance database (`Piru/Data/piru-substances.sqlite`, fetched by `pipeline/fetch-db.sh`) and the curated files `product-release.json`, `product-durations.json`, `product-effect-course.json`, `product-strengths.json`, `release-families.json`, `interaction-rules.json`, `food-effects.json`, `brands.json`, `isomer-families.json`, `substance-interaction-classes.json`, `category-interaction-classes.json`.
- Piru's rows cite their own sources (PsychonautWiki, TripSit, dose.wiki, DailyMed labels, published literature). The app shows the source of each dose tier and duration.
- `Tools/release-axis.json` is Dose's own addition: it groups products into IR/XR families and adds three release profiles Piru does not carry (Xanax XR, Dexedrine Spansule, Vyvanse), each with its label source.
