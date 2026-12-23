#!/usr/bin/env python3
import json
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
required=['index.html','app.js','config.js','config.example.js','data/questions.json','data/theory.json','data/figures.json','supabase/migrations/202612230002_gorenie_isolated_schema.sql','supabase/migrations/202612230003_gorenie_security_and_leaderboard.sql','supabase/seed.sql','scripts/build_question_bank.py','scripts/build_seed.py','data/questions_base.json']
missing=[x for x in required if not (ROOT/x).is_file() or (ROOT/x).stat().st_size==0]
if missing:
    raise SystemExit('Missing required files: '+', '.join(missing))
for f in ['data/questions.json','data/theory.json','data/figures.json']:
    json.loads((ROOT/f).read_text(encoding='utf-8'))
questions=json.loads((ROOT/'data/questions.json').read_text(encoding='utf-8'))
figures=json.loads((ROOT/'data/figures.json').read_text(encoding='utf-8'))
missing_images=[x['image'] for x in figures if not (ROOT/x['image']).is_file()]
if missing_images:
    raise SystemExit('Missing figure assets: '+', '.join(missing_images))
html=(ROOT/'index.html').read_text(encoding='utf-8')
for asset in ['app.js','config.js','data/questions.json','data/theory.json','data/figures.json']:
    if asset not in html and asset not in (ROOT/'app.js').read_text(encoding='utf-8'):
        raise SystemExit('Asset is not referenced: '+asset)
if 'service_role' in (ROOT/'config.js').read_text(encoding='utf-8'):
    raise SystemExit('Potential secret reference in config.js')
print(f'Static assets: PASS | {len(questions)} questions | {len(figures)} figures')
