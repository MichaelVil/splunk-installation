# Splunk `props.conf` Data Onboarding Guide ("Magic 8")

Copy-paste baseline for configuring custom sourcetypes in Splunk using the **Magic 8** (`Great Eight`) settings, optional index-time optimizations, and tier placement rules.

## References

- [Aplura Splunk Data Onboarding Cheat Sheet (v2.5)](https://aplura.com)
- [Somerford Associates: Overall Best Practice Data Onboarding Process](https://somerfordassociates.com)
- Regex testing: [regex101](https://regex101.com)
- Timestamp testing: [strftime.net](http://strftime.net)

## Copy-Paste `props.conf` Template

Name custom sourcetypes using `vendor:product:technology:format`. Keep `#` comments on their own lines—Splunk treats inline text after a value as part of the setting.

```ini
[vendor:product:technology:format]
# 1. Disable legacy line merging so LINE_BREAKER controls event boundaries
SHOULD_LINEMERGE = false

# 2. Regex whose capture group (...) matches the characters removed as the event break
LINE_BREAKER = ([\r\n]+)

# 3. Regex matching text immediately preceding the timestamp
TIME_PREFIX = ^

# 4. Maximum character length of the timestamp after TIME_PREFIX
MAX_TIMESTAMP_LOOKAHEAD = 23

# 5. Case-sensitive strptime() format matching the timestamp
TIME_FORMAT = %Y-%m-%d %H:%M:%S.%3N

# 6. High ceiling to prevent truncation (avoid 0; or size to max event length + 10%)
TRUNCATE = 999999

# 7–8. Whole-event load balancing on Universal Forwarders (> 6.5.0); match LINE_BREAKER
EVENT_BREAKER_ENABLE = true
EVENT_BREAKER = ([\r\n]+)

# Optional index-time settings (uncomment when applicable)
# CHARSET = UTF-8
# ANNOTATE_PUNCT = false
```

## Setting Breakdown

| Setting | Purpose | Notes |
| :--- | :--- | :--- |
| `SHOULD_LINEMERGE` | Turns off Aggregator line merging | Set `false` in almost all cases so `LINE_BREAKER` splits events directly |
| `LINE_BREAKER` | Splits raw stream into events | Requires a capture group `(...)` matching the discarded break characters (e.g., `([\r\n]+)`) |
| `TIME_PREFIX` | Anchors timestamp lookup | Regex for the exact text immediately before the timestamp (avoids scanning from byte 0) |
| `MAX_TIMESTAMP_LOOKAHEAD` | Caps timestamp scan length | Set to the exact length (or longest length for variable-width timestamps) after `TIME_PREFIX` |
| `TIME_FORMAT` | Explicit `strptime()` pattern | Case-sensitive (`%Y` = 4-digit year, `%y` = 2-digit year); skips Splunk's 30+ regex guesses |
| `TRUNCATE` | Max characters per event | Default is `10000`; use `999999` or `max_event_size * 1.10` (avoid `0`, which risks crashes on corrupt logs) |
| `EVENT_BREAKER_ENABLE` | Enables UF event-boundary detection | Applies to Universal Forwarders `> 6.5.0` so load balancing only switches on whole events |
| `EVENT_BREAKER` | UF boundary regex | Match the `LINE_BREAKER` pattern |
| `CHARSET` *(optional)* | Source character encoding | Defaults to `UTF-8`; override for encodings such as `UTF-7` or `CP874` |
| `ANNOTATE_PUNCT` *(optional)* | Controls index-time `punct` field | Set `false` to save indexing CPU and disk when `punct` is not used |

## Size `TRUNCATE` from Sample Data

Upload representative sample events (for example, 2 days of data) into a test index and calculate `max_event_size * 1.10`:

```spl
index="test" sourcetype="<your_new_sourcetype>"
| eval event_size=len(_raw)
| stats max(event_size) as max_event_size
| eval recommended_truncate=round(max_event_size * 1.10)
| fields - event_size
```

## Common `strptime()` Tokens

| Component | Directive |
| :--- | :--- |
| Year (4-digit / 2-digit) | `%Y` / `%y` |
| Month (number / full / abbr) | `%m` / `%B` / `%b` |
| Day (leading zero / space-padded) | `%d` / `%e` |
| Hour (24-hour / 12-hour) | `%H` / `%I` |
| Minute | `%M` |
| Second / Millisecond | `%S` / `%3N` |
| AM / PM | `%p` |
| Time zone (offset / `:` offset / name) | `%z` / `%:z` / `%Z` |
| Epoch time | `%s` |

## Where to Deploy `props.conf`

Package `props.conf` inside an app (`local/props.conf`) rather than `etc/system/local/`, and deploy the same app to:

- **Universal Forwarders** (alongside `inputs.conf`, for `EVENT_BREAKER*` and `CHARSET`)
- **Heavy Forwarders** (when collecting inputs or acting as the first full Splunk hop)
- **Indexers** (via Cluster Manager bundle in `manager-apps/`)
- **Search Heads** (via Deployer bundle in `shcluster/apps/` or directly on standalone SH)
