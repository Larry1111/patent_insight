"""Sort patents into topics by their CPC codes, as defined in fields.toml."""


def matcher(rules):
    """Return a function that says whether a code such as H01M10/613 falls under any rule."""
    tests = []
    for rule in rules:
        first, _, last = rule.partition("-")
        group, _, low = first.partition("/")
        high = last.partition("/")[2] or low
        tests.append((group, low, high))

    def matches(code):
        group, _, sub = code.partition("/")
        # Subgroups sort like decimals: 10/613 sits between 10/61 and 10/62.
        return any(group == g and (not low or (sub >= low and sub[:len(high)] <= high)) for g, low, high in tests)
    return matches


def rebuild(conn, config):
    """Recompute the topics of every patent."""
    with conn.transaction(), conn.cursor() as cur:
        cur.execute("truncate topics, document_topics")
        for field, settings in config.items():
            outside = matcher(settings.get("outside", {}).get("cpc", []))
            tests = []
            for kind in ("topics", "uses"):
                for position, (name, rules) in enumerate(settings.get(kind, {}).items(), 1):
                    cur.execute("insert into topics (field, name, kind, position) values (%s, %s, %s, %s)",
                                [field, name, kind[:-1], position])
                    tests.append((name, matcher(rules)))
            rows = cur.execute("select d.id, d.cpc from documents d join document_fields f on f.document_id = d.id "
                               "where f.field = %s", [field]).fetchall()
            not_core = []
            with cur.copy("copy document_topics (field, topic, document_id) from stdin") as copy:
                for id, codes in rows:
                    own = [c for c in codes if c.startswith(tuple(settings["cpc"]))]
                    if own and all(map(outside, own)):
                        not_core.append(id)
                    for name, matches in tests:
                        if any(map(matches, own)):
                            copy.write_row((field, name, id))
            cur.execute("update document_fields set core = not (document_id = any(%s)) "
                        "where field = %s and core = (document_id = any(%s))", [not_core, field, not_core])
