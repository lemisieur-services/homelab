#!/usr/bin/env python3
"""Reconcile domain lists into DNS forwarder zones and UniFi traffic routes."""

import io
import ipaddress
import os
import re
import sys
from html import escape
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import urlopen

from ruamel.yaml import YAML
from ruamel.yaml.comments import CommentedMap, CommentedSeq
from ruamel.yaml.scalarstring import DoubleQuotedScalarString


ROOT = Path(__file__).resolve().parents[2]
CONFIG = ROOT / "domain-reconciliation.yaml"
MAX_SOURCE_BYTES = 1024 * 1024
LABEL = re.compile(r"^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$")


def yaml_handler(dns=False):
    yaml = YAML()
    yaml.preserve_quotes = True
    yaml.indent(mapping=2, sequence=2 if dns else 4, offset=0 if dns else 2)
    yaml.width = 4096
    return yaml


def domains_from_text(text):
    domains = set()
    for line_number, line in enumerate(text.splitlines(), 1):
        domain = line.strip().lower()
        if not domain or domain.startswith("#"):
            continue
        labels = domain.split(".")
        if (len(domain) > 253 or len(labels) < 2
                or any(not LABEL.fullmatch(label) for label in labels)):
            raise ValueError(f"invalid domain on line {line_number}: {line!r}")
        try:
            ipaddress.ip_address(domain)
        except ValueError:
            pass
        else:
            raise ValueError(f"IP address on line {line_number}: {line!r}")
        domains.add(domain)
    if not domains:
        raise ValueError("source contains no domains")
    return sorted(domains)


def fetch_domains(url):
    parts = urlsplit(url)
    if parts.scheme != "https" or not parts.hostname or parts.username or parts.password:
        raise ValueError(f"source must be an HTTPS URL without credentials: {url!r}")
    with urlopen(url, timeout=30) as response:
        if urlsplit(response.geturl()).scheme != "https":
            raise ValueError("source redirected to a non-HTTPS URL")
        data = response.read(MAX_SOURCE_BYTES + 1)
    if len(data) > MAX_SOURCE_BYTES:
        raise ValueError("source exceeds 1 MiB")
    return domains_from_text(data.decode("utf-8-sig"))


def target_path(root, value):
    if not isinstance(value, str) or not value:
        raise ValueError("target path must be a non-empty string")
    path = (root / value).resolve()
    if not path.is_relative_to(root / "terraform") or path.suffix != ".yaml":
        raise ValueError(f"target must be a YAML file under terraform/: {value!r}")
    if not path.is_file():
        raise ValueError(f"target file does not exist: {value!r}")
    return path


def require_string(mapping, key):
    value = mapping.get(key)
    if not isinstance(value, str) or not value.strip():
        raise ValueError(f"{key} must be a non-empty string")
    return value


def reconcile(root, config, fetch=fetch_domains):
    root = root.resolve()
    if not isinstance(config, dict) or not isinstance(config.get("sources"), dict) or not config["sources"]:
        raise ValueError("config must contain a non-empty sources mapping")

    documents = {}
    kinds = {}
    changed = set()
    dns_targets = set()
    route_targets = set()
    results = []

    def load(path, kind):
        if path in kinds and kinds[path] != kind:
            raise ValueError(f"file used as both DNS and route target: {path}")
        if path not in documents:
            kinds[path] = kind
            with path.open(encoding="utf-8") as file:
                documents[path] = yaml_handler(kind == "dns").load(file)
        return documents[path]

    for name, source in config["sources"].items():
        if not isinstance(source, dict):
            raise ValueError(f"source {name!r} must be a mapping")
        url = require_string(source, "url")
        dns_path = target_path(root, require_string(source, "dns_file"))
        route_path = target_path(root, require_string(source, "route_file"))
        route_name = require_string(source, "route")
        forwarder = require_string(source, "forwarder")
        if dns_path in dns_targets or (route_path, route_name) in route_targets:
            raise ValueError(f"duplicate target in source {name!r}")
        dns_targets.add(dns_path)
        route_targets.add((route_path, route_name))

        additional = source.get("additional_domains", [])
        if not isinstance(additional, list) or not all(
                isinstance(domain, str) and len(domain.splitlines()) == 1 for domain in additional):
            raise ValueError(f"source {name!r}: additional_domains must be a list of domains")
        additional_domains = set()
        for domain in additional:
            additional_domains.update(domains_from_text(domain))
        domains = sorted(set(fetch(url)) | additional_domains)
        zones = load(dns_path, "dns")
        if not isinstance(zones, list):
            raise ValueError(f"{dns_path}: expected a list of forwarder zones")
        existing = {}
        for zone in zones:
            if (not isinstance(zone, dict) or not isinstance(zone.get("zone"), str)
                    or zone.get("type") != "Forwarder" or not zone.get("forwarder")):
                raise ValueError(f"{dns_path}: every entry must be a forwarder zone")
            zone_name = zone["zone"]
            if zone_name in existing:
                raise ValueError(f"{dns_path}: duplicate zone {zone_name!r}")
            existing[zone_name] = zone
        if list(existing) != domains:
            zones[:] = [
                existing[domain] if domain in existing else CommentedMap(
                    [("zone", domain), ("type", "Forwarder"), ("forwarder", forwarder)]
                )
                for domain in domains
            ]
            changed.add(dns_path)

        routes = load(route_path, "route")
        try:
            destination = routes["traffic_routes"][route_name]["destination"]
            current_domains = destination["domain"]
        except (KeyError, TypeError) as error:
            raise ValueError(f"{route_path}: route {route_name!r} has no destination.domain") from error
        if not isinstance(current_domains, list) or not all(isinstance(item, str) for item in current_domains):
            raise ValueError(f"{route_path}: destination.domain must be a list of strings")
        domain_set = set(domains)
        dns_changed = list(existing) != domains
        route_changed = current_domains != domains
        results.append({
            "name": name,
            "count": len(domains),
            "dns": str(dns_path.relative_to(root)),
            "route": f"{route_path.relative_to(root)}:{route_name}",
            "dns_changed": dns_changed,
            "route_changed": route_changed,
            "dns_added": sorted(domain_set - existing.keys()),
            "dns_removed": sorted(existing.keys() - domain_set),
            "route_added": sorted(domain_set - set(current_domains)),
            "route_removed": sorted(set(current_domains) - domain_set),
        })
        if current_domains != domains:
            destination["domain"] = CommentedSeq(DoubleQuotedScalarString(domain) for domain in domains)
            changed.add(route_path)

    rendered = {}
    for path in changed:
        output = io.StringIO()
        yaml_handler(kinds[path] == "dns").dump(documents[path], output)
        rendered[path] = output.getvalue()
    for path, content in rendered.items():
        path.write_text(content, encoding="utf-8")
        print(f"Updated {path.relative_to(root)}")
    return results


def render_summary(results):
    lines = ["## Domain reconciliation", ""]
    for result in results:
        lines.extend([
            f"### {escape(str(result['name']))}",
            "",
            f"Source domains: {result['count']}",
            "",
        ])
        for kind, label in (("dns", "DNS zones"), ("route", "UniFi route")):
            added = result[f"{kind}_added"]
            removed = result[f"{kind}_removed"]
            status = "updated" if result[f"{kind}_changed"] else "unchanged"
            target = escape(result[kind])
            lines.append(
                f"- {label} <code>{target}</code>: {status} "
                f"({len(added)} added, {len(removed)} removed)"
            )
            for action, domains in (("Added", added), ("Removed", removed)):
                if domains:
                    names = ", ".join(f"<code>{escape(domain)}</code>" for domain in domains[:20])
                    suffix = f" and {len(domains) - 20} more" if len(domains) > 20 else ""
                    lines.append(f"  - {action}: {names}{suffix}")
        lines.append("")
    return "\n".join(lines) + "\n"


def main():
    try:
        with CONFIG.open(encoding="utf-8") as file:
            config = yaml_handler().load(file)
        results = reconcile(ROOT, config)
        summary = render_summary(results)
        print(summary, end="")
        if os.environ.get("GITHUB_STEP_SUMMARY"):
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as file:
                file.write(summary)
    except (OSError, UnicodeError, ValueError, TypeError) as error:
        print(f"Domain reconciliation failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
