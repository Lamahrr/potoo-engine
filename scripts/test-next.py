#!/usr/bin/env python3
"""next.py with made-up versions"""
import importlib.util
from pathlib import Path

spec = importlib.util.spec_from_file_location('next_', Path(__file__).with_name('next.py'))
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

STABLE = {'156.0.35', '158.0.7', '158.0.8', '160.0.4', '160.0.9', '162.0.5', '164.0.3'}
for what, want, built, stable, extended in [
    ('to the extended branch, past 162', '160.0.9', ['158.0.7'], STABLE, {156, 160}),
    ('stays there', None, ['158.0.7', '160.0.9'], STABLE, {156, 160}),
    ('takes the next one', '164.0.3', ['160.0.9'], STABLE, {160, 164}),
    ('fixes for its own branch', '158.0.8', ['158.0.7'], {'158.0.7', '158.0.8'}, {156}),
    ('never back', None, ['158.0.8'], {'156.0.40'}, {156, 160}),
    ('numbers, not text', '160.0.10', ['160.0.9'], {'160.0.9', '160.0.10'}, {160}),
]:
    got = module.choose(built, stable, extended)
    assert got == want, f'{what}: {got} instead of {want}'
    print('ok    ', what)
assert module.beta(['158.0.7'], {'160.1.0', '162.0.0', '158.0.7'}, {'158.0.7'}) == '160.1.0'
print('ok     the beta after ours')
