#!/usr/bin/env python3
"""Copy Send messages to bull_ui or verify against the original ARBs."""

import argparse
import json
from pathlib import Path


def _unique_entries(entries):
    result = {}
    for key, value in entries:
        if key in result:
            raise ValueError(f'Duplicate ARB entry: {key}')
        result[key] = value
    return result


def _read(path):
    raw = path.read_text(encoding='utf-8')
    return raw, json.loads(raw, object_pairs_hook=_unique_entries)


def migrate(source, target, keys, *, verify=False, prefix='send'):
    prefix = f'{prefix}_'
    sources = {
        path.stem.removeprefix(prefix): path
        for path in source.glob(f'{prefix}*.arb')
    }
    if 'en' not in sources:
        raise ValueError(f'English template missing in {source}')

    entries = tuple(entry for key in keys for entry in (key, f'@{key}'))
    seen = set()
    writes = {}
    for locale, path in sorted(sources.items()):
        _, original = _read(path)
        seen.update(original.keys() & set(keys))
        destination = target / f'bull_ui_{locale}.arb'
        if destination.exists():
            previous, migrated = _read(destination)
        else:
            migrated = {'@@locale': locale}
            previous = json.dumps(migrated, indent=2)

        additions = {}
        for entry in entries:
            if entry in migrated and (
                entry not in original or migrated[entry] != original[entry]
            ):
                raise ValueError(
                    f'{locale}: existing {entry} differs from the source '
                    '(or fills an absent entry)'
                )
            if entry in original and entry not in migrated:
                if verify:
                    raise ValueError(f'{locale}: {entry} was lost')
                additions[entry] = original[entry]

        if additions:
            # Keep the existing catalogue's formatting and ordering intact.
            start = previous.rstrip().removesuffix('}').rstrip()
            suffix = json.dumps(additions, ensure_ascii=False, indent=2)[2:]
            content = start + (',\n' if migrated else '\n') + suffix + '\n'
            if json.loads(content) != migrated | additions:
                raise ValueError(f'{locale}: could not append the entries safely')
            writes[destination] = content

    if unknown := set(keys) - seen:
        raise ValueError('Keys absent from all source locales: ' + ', '.join(sorted(unknown)))

    for destination, content in writes.items():
        destination.write_text(content, encoding='utf-8')
    return len(sources)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('--source', type=Path, default=Path('features/send/lib/l10n'))
    cli.add_argument('--target', type=Path, default=Path('packages/bull_ui/lib/l10n'))
    cli.add_argument('--prefix', default='send', help='Source ARB filename prefix')
    cli.add_argument('--verify', action='store_true', help='Check without writing')
    cli.add_argument('keys', nargs='+', help='Message keys; @metadata is included')
    args = cli.parse_args()
    try:
        locales = migrate(
            args.source, args.target, args.keys,
            verify=args.verify, prefix=args.prefix,
        )
    except ValueError as exc:
        cli.error(str(exc))
    operation = 'Verified' if args.verify else 'Copied'
    print(f'{operation} {len(args.keys)} keys across {locales} locales.')


if __name__ == '__main__':
    main()
