#!/usr/bin/env python3
"""Read Studio stories and reconcile their draft cards on a GitHub Project."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import quote


FIELDS = ("Stage", "Type", "Size", "Epic")
STAGES = {
    "backlog": "Backlog", "draft": "Backlog", "not started": "Backlog",
    "ready": "Ready", "in progress": "In Progress", "in review": "In Progress",
    "blocked": "Blocked", "complete": "Done", "completed": "Done", "done": "Done",
    "deferred": "Deferred",
}
TYPES = {
    "logic": "Logic", "integration": "Integration", "visual": "Visual",
    "visual/feel": "Visual", "ui": "UI", "config": "Config", "config/data": "Config",
}
HEADER = re.compile(
    r"^\s*(?:>\s*)?(?:\*\*)?(Status|Type|Estimate)(?:\*\*)?\s*:\s*(?:\*\*)?\s*(.*?)\s*$",
    re.IGNORECASE,
)
SOURCE = re.compile(r"[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9_.-]+")


def story_header(file):
    title = None
    metadata = {}
    with file.open(encoding="utf-8-sig") as lines:
        for line in lines:
            if line.startswith("# ") and title is None:
                title = line[2:].strip()
            elif line.startswith("#") or line.strip() == "---":
                break
            else:
                field = HEADER.match(line)
                if field:
                    key = field[1].lower()
                    if key in metadata:
                        raise ValueError(f"{file}: duplicate {field[1]} header")
                    metadata[key] = field[2].strip("*` ")
    return title, metadata


def read_stories(root, epic):
    stories = []
    epics = root / "production/epics"
    if epics.resolve() != epics:
        raise ValueError("production/epics must be inside the checkout without symlinks")
    for file in sorted(epics.glob("*/story-*.md")):
        if epic and file.parent.name != epic:
            continue
        path = file.relative_to(root).as_posix()
        if file.resolve() != file or not file.is_file():
            raise ValueError(f"{path}: expected a regular story file without symlinks")
        title, meta = story_header(file)
        raw_stage = meta.get("status", "")
        normalized = re.split(r"\s+[—–-]\s+|:\s*", raw_stage, maxsplit=1)[0]
        stage = STAGES.get(normalized.casefold())
        if not title or stage is None:
            raise ValueError(f"{path}: expected a title and known Status, got {raw_stage!r}")
        values = {"Stage": stage, "Epic": file.parent.name}
        kind = meta.get("type", "")
        if kind:
            if kind.casefold() not in TYPES:
                raise ValueError(f"{path}: unsupported Type {kind!r}")
            values["Type"] = TYPES[kind.casefold()]
        size = meta.get("estimate", "").upper()
        if size in ("S", "M", "L"):
            values["Size"] = size
        stories.append({"path": path, "title": title, "fields": values})
    return stories


def gh_json(args, payload=None):
    process = subprocess.run(
        ["gh", *args], input=json.dumps(payload) if payload is not None else None,
        capture_output=True, text=True, encoding="utf-8", timeout=90,
    )
    if process.returncode:
        raise ValueError(process.stderr.strip() or "GitHub CLI command failed")
    try:
        data = json.loads(process.stdout)
    except ValueError as error:
        raise ValueError("GitHub CLI returned invalid JSON") from error
    if not isinstance(data, dict):
        raise ValueError("GitHub CLI returned an unexpected response")
    if data.get("errors"):
        raise ValueError(f"GitHub GraphQL rejected the request: {data['errors'][0]['message']}")
    return data


def graphql(query, **variables):
    result = gh_json(["api", "graphql", "--input", "-"], {"query": query, "variables": variables})
    return result["data"]


ITEM_FIELDS = "\n".join(
    f'{name.lower()}: fieldValueByName(name: "{name}") '
    "{ ... on ProjectV2ItemFieldSingleSelectValue { name } }"
    for name in FIELDS
)


def project_nodes(project, connection, selection):
    query = (
        f"query($id: ID!, $after: String) {{ node(id: $id) {{ ... on ProjectV2 {{ "
        f"{connection}(first: 50, after: $after) {{ pageInfo {{ hasNextPage endCursor }} "
        f"nodes {{ {selection} }} }} }} }} }}"
    )
    cursor = None
    seen = set()
    while True:
        node = graphql(query, id=project, after=cursor)["node"]
        if not node:
            raise ValueError("GitHub project is unavailable")
        page = node[connection]
        yield from page["nodes"]
        info = page["pageInfo"]
        if not info["hasNextPage"]:
            return
        cursor = info["endCursor"]
        if not cursor or cursor in seen:
            raise ValueError(f"GitHub returned an invalid {connection} cursor")
        seen.add(cursor)


def marker(source, path):
    key = sha256(f"{source}\n{path}".encode()).hexdigest()
    return f"<!-- studio-board:{key} -->"


def plan(project, stories, source):
    field_nodes = project_nodes(
        project, "fields",
        "... on ProjectV2FieldCommon { id name } "
        "... on ProjectV2SingleSelectField { options { id name } }",
    )
    fields = {}
    errors = set()
    for field in field_nodes:
        name = field["name"]
        if name not in FIELDS:
            continue
        if name in fields:
            errors.add(f"Multiple project fields named {name}")
        fields[name] = field

    item_nodes = project_nodes(
        project, "items",
        "id isArchived content { ... on DraftIssue { id title body } } " + ITEM_FIELDS,
    )
    story_keys = {marker(source, story["path"]): story["path"] for story in stories}
    matched = {}
    for item in item_nodes:
        content = item.get("content") or {}
        paths = {
            story_keys[line] for line in (content.get("body") or "").splitlines()
            if line in story_keys
        }
        if not paths:
            continue
        if len(paths) > 1:
            errors.add(f"Managed draft {item['id']} identifies multiple source stories")
            continue
        path = paths.pop()
        if path in matched:
            errors.add(f"Multiple managed drafts match {path}")
        if item["isArchived"]:
            errors.add(f"Managed draft is archived for {path}")
        matched[path] = item

    changes = []
    for story in stories:
        path = story["path"]
        item = matched.get(path)
        current = item["content"]["title"] if item else None
        edits = {}
        for name, value in story["fields"].items():
            field = fields.get(name, {})
            options = field.get("options")
            uses = [opt["id"] for opt in options or [] if opt["name"] == value]
            if options is None:
                errors.add(f"Create a single-select field named {name}")
            elif len(uses) != 1:
                errors.add(f"{name} needs exactly one option named {value!r}")

            before = (item.get(name.lower()) or {}).get("name") if item else None
            if before != value:
                edits[name] = {
                    "before": before, "after": value,
                    "field_id": field.get("id"), "option_id": uses[0] if len(uses) == 1 else None,
                }

        if current != story["title"] or edits:
            changes.append({
                "path": path, "item_id": item["id"] if item else None,
                "draft_id": item["content"]["id"] if item else None,
                "title": {"before": current, "after": story["title"]},
                "fields": edits,
            })
    return changes, sorted(errors)


def mutation(name, output, value):
    input_type = name[0].upper() + name[1:] + "Input"
    query = f"mutation($input: {input_type}!) {{ {name}(input: $input) {{ {output} }} }}"
    return graphql(query, input=value)[name]


def apply(project, source, changes):
    for change in changes:
        item_id = change["item_id"]
        title = change["title"]
        if item_id is None:
            path = change["path"]
            url = f"https://github.com/{source}/blob/HEAD/{quote(path)}"
            body = f"{marker(source, path)}\n\n[View source story]({url})"
            result = mutation("addProjectV2DraftIssue", "projectItem { id }", {
                "projectId": project, "title": title["after"], "body": body,
            })
            item_id = result["projectItem"]["id"]
        elif title["before"] != title["after"]:
            mutation("updateProjectV2DraftIssue", "draftIssue { id }", {
                "draftIssueId": change["draft_id"], "title": title["after"],
            })
        for field in change["fields"].values():
            mutation("updateProjectV2ItemFieldValue", "projectV2Item { id }", {
                "projectId": project, "itemId": item_id, "fieldId": field["field_id"],
                "value": {"singleSelectOptionId": field["option_id"]},
            })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path.cwd())
    parser.add_argument("--epic", help="include only this epic directory")
    parser.add_argument("--owner", help="GitHub user or organization that owns the project")
    parser.add_argument("--project", type=int, help="existing GitHub Project number")
    parser.add_argument("--source", help="source repository as OWNER/REPO, used for draft identity")
    parser.add_argument("--expect", help="apply only if the preview fingerprint still matches")
    parser.add_argument("--apply", action="store_true", help="write the plan to the named GitHub Project")
    args = parser.parse_args()
    remote = args.project is not None
    if args.apply != (args.expect is not None):
        parser.error("--apply and --expect FINGERPRINT must be used together")
    if remote:
        if args.project < 1 or not args.owner or not args.source or not SOURCE.fullmatch(args.source):
            parser.error("--project requires a positive number, --owner and --source OWNER/REPO")
    elif args.apply or args.owner or args.source:
        parser.error("--owner, --source and --apply require --project")

    try:
        root = args.root.resolve(strict=True)
        if not root.is_dir():
            raise ValueError("--root must be a directory")
        stories = read_stories(root, args.epic)
        if not remote:
            print(json.dumps({"stories": stories}, indent=2, ensure_ascii=False))
            return 0

        source = args.source.lower()
        project = gh_json(["project", "view", str(args.project), "--owner", args.owner, "--format", "json"])
        changes, errors = plan(project["id"], stories, source)
        preview = {
            "project": project["url"], "project_id": project["id"], "source": source,
            "epic": args.epic, "changes": changes, "errors": errors,
        }
        encoded = json.dumps(preview, sort_keys=True, separators=(",", ":")).encode()
        preview["fingerprint"] = sha256(encoded).hexdigest()
        print(json.dumps(preview, indent=2, ensure_ascii=False), flush=True)
        if errors:
            return 1
        if args.apply:
            if args.expect != preview["fingerprint"]:
                raise ValueError("the preview changed; review the new plan before applying")
            apply(project["id"], source, changes)
            print(f"Synced {len(changes)} story changes.", file=sys.stderr)
    except (OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired) as error:
        print(f"board-sync: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
